import SwiftUI

/// Draws one frame of the chart into a SwiftUI `GraphicsContext`.
/// Everything of one colour goes into a single path, so a frame is a handful of draw calls.
enum ChartRenderer {
    static let labelFont = Font.system(size: 10, weight: .regular, design: .monospaced)
    static let boldLabelFont = Font.system(size: 10, weight: .semibold, design: .monospaced)

    static func draw(
        _ ctx: inout GraphicsContext,
        size: CGSize,
        frame f: ChartFrame,
        data: ChartData,
        viewport v: Viewport,
        layout: ChartLayout,
        theme: ChartTheme,
        options: ChartOptions,
        drawings: [Drawing] = [],
        selectedDrawingID: UUID? = nil,
        references: [ReferenceLine] = []
    ) {
        let scale = max(1, ctx.environment.displayScale)
        let px = 1 / scale
        let plotWidth = Double(layout.plotWidth)
        let pr = layout.priceRect

        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(theme.background))
        guard !f.range.isEmpty, pr.height > 20, plotWidth > 20 else { return }

        let ps = f.priceScale
        let yPrice: (Double) -> Double = { ps.y(for: $0, top: pr.minY, height: pr.height) }
        let xIndex: (Double) -> Double = { v.x(forIndex: $0, plotWidth: plotWidth) }
        let crisp: (Double) -> Double = { (($0 * scale).rounded(.down) + 0.5) / scale }

        // Grid
        let tickTarget = max(2, Int(pr.height / 56))
        let priceTicks = ps.ticks(targetCount: tickTarget)
        let timeTicks = TimeAxis.ticks(
            bars: data.bars, levels: data.levels, range: f.range,
            barSpacing: v.barSpacing, calendar: data.calendar
        )
        var grid = Path()
        for p in priceTicks {
            let y = crisp(yPrice(p))
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: plotWidth, y: y))
        }
        for t in timeTicks {
            let x = crisp(xIndex(Double(t.index)))
            guard x >= 0, x <= plotWidth else { continue }
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: layout.chartBottom))
        }
        ctx.stroke(grid, with: .color(theme.grid), lineWidth: px)

        // Candle geometry: an odd number of pixels so the wick sits exactly in the middle.
        let step = v.barSpacing * Double(f.groupSize)
        var bodyPixels = max(1, (step * 0.72 * scale).rounded(.down))
        if Int(bodyPixels) % 2 == 0 { bodyPixels -= 1 }
        let drawBodies = bodyPixels >= 3

        ctx.drawLayer { layer in
            layer.clip(to: Path(pr))
            if options.showVolume, f.volumeMax > 0 {
                drawVolume(&layer, frame: f, rect: pr, x: xIndex, scale: scale, bodyPixels: bodyPixels, theme: theme)
            }
            drawCandles(&layer, candles: f.candles, x: xIndex, y: yPrice, scale: scale,
                        bodyPixels: bodyPixels, drawBodies: drawBodies, theme: theme)
            if options.showSMA {
                let style = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                layer.stroke(linePath(data.sma50, range: f.range, groupSize: f.groupSize, x: xIndex, y: yPrice),
                             with: .color(theme.sma50), style: style)
                layer.stroke(linePath(data.sma20, range: f.range, groupSize: f.groupSize, x: xIndex, y: yPrice),
                             with: .color(theme.sma20), style: style)
            }
            if let last = data.bars.last {
                let y = crisp(yPrice(last.close))
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: plotWidth, y: y))
                layer.stroke(line, with: .color((last.isUp ? theme.up : theme.down).opacity(0.6)),
                             style: StrokeStyle(lineWidth: px, dash: [3, 3]))
            }
            for ref in references {
                let y = crisp(yPrice(ref.price))
                guard y >= pr.minY, y <= pr.maxY else { continue }
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: plotWidth, y: y))
                layer.stroke(line, with: .color(ref.color.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                layer.draw(Text(ref.label).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(ref.color),
                           at: CGPoint(x: 6, y: y - 3), anchor: .bottomLeading)
            }
            if !drawings.isEmpty {
                drawDrawings(&layer, drawings: drawings, selectedID: selectedDrawingID, data: data,
                             x: xIndex, y: yPrice, plotWidth: plotWidth, px: px, theme: theme)
            }
        }

        // Axes (background first, so pane labels drawn afterwards stay visible)
        ctx.fill(Path(CGRect(x: plotWidth, y: 0, width: Double(layout.axisWidth), height: size.height)),
                 with: .color(theme.background))
        if options.showRSI, let rr = layout.rsiRect {
            drawRSI(&ctx, data: data, frame: f, rect: rr, x: xIndex, crisp: crisp, px: px, theme: theme)
        }
        var separators = Path()
        let axisX = crisp(plotWidth)
        separators.move(to: CGPoint(x: axisX, y: 0))
        separators.addLine(to: CGPoint(x: axisX, y: size.height))
        let bottomY = crisp(layout.chartBottom)
        separators.move(to: CGPoint(x: 0, y: bottomY))
        separators.addLine(to: CGPoint(x: size.width, y: bottomY))
        if let rr = layout.rsiRect {
            let y = crisp(rr.minY)
            separators.move(to: CGPoint(x: 0, y: y))
            separators.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.stroke(separators, with: .color(theme.separator), lineWidth: px)

        let decimals = NiceTicks.decimals(forStep: ps.tickStep(targetCount: tickTarget))
        for p in priceTicks {
            let y = yPrice(p)
            guard y > pr.minY + 8, y < pr.maxY - 8 else { continue }
            ctx.draw(Text(format(p, decimals: decimals)).font(labelFont).foregroundStyle(theme.axisText),
                     at: CGPoint(x: plotWidth + 6, y: y), anchor: .leading)
        }
        if let last = data.bars.last {
            let y = yPrice(last.close)
            if y >= pr.minY, y <= pr.maxY {
                drawTag(&ctx, text: format(last.close, decimals: priceDecimals(last.close)),
                        rect: CGRect(x: plotWidth + 1, y: y - 9, width: Double(layout.axisWidth) - 2, height: 18),
                        fill: last.isUp ? theme.up : theme.down, textColor: theme.background)
            }
        }

        for ref in references {
            let y = yPrice(ref.price)
            guard y >= pr.minY, y <= pr.maxY else { continue }
            drawTag(&ctx, text: format(ref.price, decimals: priceDecimals(ref.price)),
                    rect: CGRect(x: plotWidth + 1, y: y - 9, width: Double(layout.axisWidth) - 2, height: 18),
                    fill: ref.color, textColor: theme.background)
        }
        for drawing in drawings {
            guard case .horizontal(let price) = drawing.shape else { continue }
            let y = yPrice(price)
            guard y >= pr.minY, y <= pr.maxY else { continue }
            let selected = drawing.id == selectedDrawingID
            drawTag(&ctx, text: format(price, decimals: priceDecimals(price)),
                    rect: CGRect(x: plotWidth + 1, y: y - 9, width: Double(layout.axisWidth) - 2, height: 18),
                    fill: selected ? theme.accent : theme.tagBackground,
                    textColor: selected ? theme.background : theme.text)
        }

        let minLevel = timeTicks.map(\.level).min() ?? 0
        for t in timeTicks {
            let x = xIndex(Double(t.index))
            guard x > 14, x < plotWidth - 14 else { continue }
            let major = t.level > minLevel
            ctx.draw(Text(t.label).font(major ? boldLabelFont : labelFont)
                        .foregroundStyle(major ? theme.text : theme.axisText),
                     at: CGPoint(x: x, y: layout.chartBottom + layout.timeAxisHeight / 2), anchor: .center)
        }
    }

    static func drawDrawings(
        _ ctx: inout GraphicsContext, drawings: [Drawing], selectedID: UUID?, data: ChartData,
        x: (Double) -> Double, y: (Double) -> Double, plotWidth: Double, px: Double, theme: ChartTheme
    ) {
        var handles: [CGPoint] = []
        for drawing in drawings {
            let selected = drawing.id == selectedID
            let color = selected ? theme.accent : theme.drawing
            var path = Path()
            switch drawing.shape {
            case .horizontal(let price):
                let yy = y(price)
                path.move(to: CGPoint(x: 0, y: yy))
                path.addLine(to: CGPoint(x: plotWidth, y: yy))
            case .trendLine(let a, let b):
                let pa = CGPoint(x: x(data.index(for: a.time)), y: y(a.price))
                let pb = CGPoint(x: x(data.index(for: b.time)), y: y(b.price))
                path.move(to: pa)
                path.addLine(to: pb)
                if selected { handles += [pa, pb] }
            }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: selected ? 1.6 : 1.2, lineCap: .round))
        }
        for h in handles {
            let circle = Path(ellipseIn: CGRect(x: h.x - 5, y: h.y - 5, width: 10, height: 10))
            ctx.fill(circle, with: .color(theme.background))
            ctx.stroke(circle, with: .color(theme.accent), lineWidth: 1.5)
        }
    }

    static func drawCandles(
        _ ctx: inout GraphicsContext, candles: [DrawnCandle],
        x: (Double) -> Double, y: (Double) -> Double,
        scale: Double, bodyPixels: Double, drawBodies: Bool, theme: ChartTheme
    ) {
        var upWicks = Path(), downWicks = Path(), upBodies = Path(), downBodies = Path()
        let half = (bodyPixels - 1) / 2
        let minHeight = 1 / scale
        for candle in candles {
            let column = (x(candle.centerIndex) * scale).rounded(.down)
            let wickX = (column + 0.5) / scale
            let bar = candle.bar
            let top = CGPoint(x: wickX, y: y(bar.high))
            let bottom = CGPoint(x: wickX, y: y(bar.low))
            if bar.isUp {
                upWicks.move(to: top); upWicks.addLine(to: bottom)
            } else {
                downWicks.move(to: top); downWicks.addLine(to: bottom)
            }
            guard drawBodies else { continue }
            let yOpen = y(bar.open), yClose = y(bar.close)
            let rect = CGRect(x: (column - half) / scale, y: min(yOpen, yClose),
                              width: bodyPixels / scale, height: max(minHeight, abs(yOpen - yClose)))
            if bar.isUp { upBodies.addRect(rect) } else { downBodies.addRect(rect) }
        }
        let wickWidth = drawBodies ? 1 / scale : bodyPixels / scale
        ctx.stroke(upWicks, with: .color(theme.up), lineWidth: wickWidth)
        ctx.stroke(downWicks, with: .color(theme.down), lineWidth: wickWidth)
        ctx.fill(upBodies, with: .color(theme.up))
        ctx.fill(downBodies, with: .color(theme.down))
    }

    static func drawVolume(
        _ ctx: inout GraphicsContext, frame f: ChartFrame, rect pr: CGRect,
        x: (Double) -> Double, scale: Double, bodyPixels: Double, theme: ChartTheme
    ) {
        let maxHeight = pr.height * 0.18
        let half = (bodyPixels - 1) / 2
        var up = Path(), down = Path()
        for candle in f.candles {
            let h = candle.bar.volume / f.volumeMax * maxHeight
            guard h > 0.3 else { continue }
            let column = (x(candle.centerIndex) * scale).rounded(.down)
            let rect = CGRect(x: (column - half) / scale, y: pr.maxY - h, width: bodyPixels / scale, height: h)
            if candle.bar.isUp { up.addRect(rect) } else { down.addRect(rect) }
        }
        ctx.fill(up, with: .color(theme.up.opacity(0.22)))
        ctx.fill(down, with: .color(theme.down.opacity(0.22)))
    }

    static func drawRSI(
        _ ctx: inout GraphicsContext, data: ChartData, frame f: ChartFrame, rect rr: CGRect,
        x: (Double) -> Double, crisp: (Double) -> Double, px: Double, theme: ChartTheme
    ) {
        let yValue: (Double) -> Double = { rr.minY + 8 + (rr.height - 16) * (1 - $0 / 100) }
        let plotWidth = rr.width
        ctx.fill(Path(CGRect(x: 0, y: yValue(70), width: plotWidth, height: yValue(30) - yValue(70))),
                 with: .color(theme.rsi.opacity(0.06)))
        var levels = Path()
        for level in [30.0, 70.0] {
            let y = crisp(yValue(level))
            levels.move(to: CGPoint(x: 0, y: y))
            levels.addLine(to: CGPoint(x: plotWidth, y: y))
        }
        ctx.stroke(levels, with: .color(theme.separator), style: StrokeStyle(lineWidth: px, dash: [2, 3]))
        ctx.drawLayer { layer in
            layer.clip(to: Path(rr))
            layer.stroke(linePath(data.rsi14, range: f.range, groupSize: f.groupSize, x: x, y: yValue),
                         with: .color(theme.rsi), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
        ctx.draw(Text("RSI 14").font(boldLabelFont).foregroundStyle(theme.axisText),
                 at: CGPoint(x: 8, y: rr.minY + 4), anchor: .topLeading)
        let current = data.rsi14.last ?? nil
        for level in [30.0, 70.0] {
            // Skip a level label the current-value tag would cover.
            if let current, abs(yValue(level) - yValue(current)) < 16 { continue }
            ctx.draw(Text(String(Int(level))).font(labelFont).foregroundStyle(theme.axisText),
                     at: CGPoint(x: plotWidth + 6, y: yValue(level)), anchor: .leading)
        }
        if let current {
            drawTag(&ctx, text: String(format: "%.1f", current),
                    rect: CGRect(x: plotWidth + 1, y: yValue(current) - 9, width: 62, height: 18),
                    fill: theme.rsi, textColor: theme.background)
        }
    }

    /// Polyline through a series, sampled once per drawn candle and extended one step past each edge.
    static func linePath(
        _ series: [Double?], range: Range<Int>, groupSize: Int,
        x: (Double) -> Double, y: (Double) -> Double
    ) -> Path {
        var path = Path()
        guard !range.isEmpty, !series.isEmpty else { return path }
        let g = max(1, groupSize)
        let lower = max(0, ((range.lowerBound - g) / g) * g)
        let upper = min(series.count - 1, range.upperBound + g - 1)
        guard lower <= upper else { return path }
        var started = false
        var i = lower
        while i <= upper {
            if let value = series[i] {
                let point = CGPoint(x: x(Double(i)), y: y(value))
                if started { path.addLine(to: point) } else { path.move(to: point); started = true }
            } else {
                started = false
            }
            i += g
        }
        return path
    }

    static func drawTag(_ ctx: inout GraphicsContext, text: String, rect: CGRect, fill: Color, textColor: Color) {
        ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(fill))
        ctx.draw(Text(text).font(boldLabelFont).foregroundStyle(textColor),
                 at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
    }

    static func format(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(min(max(decimals, 0), 8))f", value)
    }

    static func priceDecimals(_ price: Double) -> Int {
        price < 1 ? 4 : (price < 10_000 ? 2 : 0)
    }
}
