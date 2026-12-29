import SwiftUI

/// Interactive candlestick chart.
///
/// - Drag to scroll (flick for momentum), pinch to zoom, long-press or hover for the crosshair.
/// - Drag the price axis up or down to stretch it; double-tap the axis to fit it again.
///   While the axis is stretched, dragging the chart also moves it up and down.
/// - Trackpad: two-finger swipe sideways to scroll, up and down to zoom.
/// - Drawings: pick a tool, then tap (level) or drag (trend line). Tap a drawing to select it,
///   drag it or its end points to move it.
/// - Double-tap the chart to jump back to the newest bars.
public struct ChartView: View {
    let model: ChartModel
    @State private var tracker = GestureTracker()
    /// 0...1: how much of the chart is revealed, for the left-to-right draw-in on first load.
    @State private var reveal: CGFloat = 1
    @State private var canvasOpacity: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: ChartModel) {
        self.model = model
    }

    public var body: some View {
        GeometryReader { geo in
            let layout = ChartLayout(size: geo.size, rsiHeight: model.showRSI ? 112 : 0)
            ZStack(alignment: .topLeading) {
                ChartCanvas(model: model, layout: layout)
                    .opacity(canvasOpacity)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: max(geo.size.width * reveal, 0))
                    }
                LiveDot(model: model, layout: layout)
                CrosshairOverlay(model: model, layout: layout)
                ChartLegend(model: model)
                    .padding(.leading, 10)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            #if os(macOS)
            // Hovering shows the crosshair, so a press that lingers before dragging still draws or scrolls.
            .gesture(dragGesture)
            #else
            .gesture(crosshairGesture.exclusively(before: dragGesture))
            #endif
            .simultaneousGesture(pinchGesture)
            // Simultaneous, so the long-press and drag above don't swallow taps (placing levels, selecting lines).
            .simultaneousGesture(tapGesture)
            .modifier(ScrollWheelModifier(
                onScroll: { delta, location in
                    model.stopMomentum()
                    if abs(delta.x) > 0 { model.pan(byPoints: delta.x) }
                    if abs(delta.y) > 0 { model.zoom(by: exp(-delta.y * 0.006), anchorX: location.x) }
                    if model.crosshair != nil { model.setCrosshair(x: location.x, y: location.y) }
                },
                onEnd: { velocity in model.fling(velocity: velocity.x) }
            ))
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): model.setCrosshair(x: point.x, y: point.y)
                case .ended: model.clearCrosshair()
                }
            }
            .onChange(of: model.dataVersion) { animateNewData() }
            .onAppear { model.updateLayout(layout) }
            .onChange(of: layout) { _, newLayout in model.updateLayout(newLayout) }
        }
        .background(model.theme.background)
    }

    /// First load draws the series in from the left; later swaps (a new timeframe, fresh data over the cache)
    /// dip and fade back so the change reads without a blank frame.
    private func animateNewData() {
        guard !reduceMotion, !model.data.bars.isEmpty else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        if model.lastSetWasFromEmpty {
            withTransaction(instant) { reveal = 0; canvasOpacity = 1 }
            withAnimation(.easeOut(duration: 0.35)) { reveal = 1 }
        } else {
            withTransaction(instant) { canvasOpacity = 0.3; reveal = 1 }
            withAnimation(.easeOut(duration: 0.22)) { canvasOpacity = 1 }
        }
    }

    private var tapGesture: some Gesture {
        #if os(macOS)
        // Clicks act at once instead of waiting to see whether a second one follows.
        doubleTapGesture.simultaneously(with: singleTapGesture)
        #else
        doubleTapGesture.exclusively(before: singleTapGesture)
        #endif
    }

    private var singleTapGesture: some Gesture {
        SpatialTapGesture(count: 1, coordinateSpace: .local)
            .onEnded { value in handleTap(at: value.location) }
    }

    private var doubleTapGesture: some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .local)
            .onEnded { value in
                let p = value.location
                if model.isOnPriceAxis(x: p.x, y: p.y) { model.autoFitPrice() } else { model.resetView() }
            }
    }

    private func handleTap(at p: CGPoint) {
        model.clearCrosshair()
        switch model.tool {
        case .horizontal:
            guard model.isInPricePane(x: p.x, y: p.y) else { return }
            model.addDrawing(.horizontal(price: model.chartPoint(atX: p.x, y: p.y).price))
            model.tool = .none
        case .trendLine:
            break // placed by dragging
        case .none:
            model.selectedDrawingID = model.hitTestDrawing(x: p.x, y: p.y)?.id
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                if case .idle = tracker.drag { beginDrag(value) }
                switch tracker.drag {
                case .idle:
                    break
                case .pan:
                    let dx = value.translation.width - tracker.lastTranslation.width
                    let dy = value.translation.height - tracker.lastTranslation.height
                    tracker.lastTranslation = value.translation
                    model.pan(byPoints: dx)
                    model.panPrice(byPoints: dy)
                case .stretchAxis(let start):
                    model.setPriceScale(start.stretched(by: exp(value.translation.height / 180)))
                case .drawTrend(let id, let origin):
                    model.updateDrawing(id: id, shape: .trendLine(origin, model.chartPoint(atX: value.location.x, y: value.location.y)))
                case .move(let original, let part):
                    moveDrawing(original, part: part, value: value)
                }
            }
            .onEnded { value in
                let drag = tracker.drag
                tracker.drag = .idle
                tracker.lastTranslation = .zero
                switch drag {
                case .pan:
                    if !tracker.isPinching { model.fling(velocity: value.velocity.width) }
                case .drawTrend:
                    model.tool = .none
                default:
                    break
                }
                model.isDraggingDrawing = false
            }
    }

    private func beginDrag(_ value: DragGesture.Value) {
        let p = value.startLocation
        model.stopMomentum()
        tracker.lastTranslation = .zero
        if model.isOnPriceAxis(x: p.x, y: p.y) {
            tracker.drag = .stretchAxis(start: model.currentPriceScale)
        } else if model.tool == .trendLine, model.isInPricePane(x: p.x, y: p.y) {
            let origin = model.chartPoint(atX: p.x, y: p.y)
            let id = model.addDrawing(.trendLine(origin, origin))
            tracker.drag = .drawTrend(id: id, origin: origin)
            model.isDraggingDrawing = true
        } else if let hit = model.hitTestDrawing(x: p.x, y: p.y),
                  hit.id == model.selectedDrawingID || hit.part != .body,
                  let drawing = model.drawings.first(where: { $0.id == hit.id }) {
            tracker.drag = .move(original: drawing, part: hit.part)
            model.isDraggingDrawing = true
        } else {
            tracker.drag = .pan
        }
    }

    private func moveDrawing(_ original: Drawing, part: DrawingPart, value: DragGesture.Value) {
        let t = value.translation
        func shifted(_ point: ChartPoint) -> ChartPoint {
            let s = model.screenPoint(for: point)
            return model.chartPoint(atX: s.x + t.width, y: s.y + t.height)
        }
        let shape: DrawingShape
        switch (original.shape, part) {
        case (.horizontal(let price), _):
            let y = model.screenY(forPrice: price) + t.height
            shape = .horizontal(price: model.chartPoint(atX: 0, y: y).price)
        case (.trendLine(let a, let b), .body):
            shape = .trendLine(shifted(a), shifted(b))
        case (.trendLine(_, let b), .start):
            shape = .trendLine(model.chartPoint(atX: value.location.x, y: value.location.y), b)
        case (.trendLine(let a, _), .end):
            shape = .trendLine(a, model.chartPoint(atX: value.location.x, y: value.location.y))
        }
        model.updateDrawing(id: original.id, shape: shape)
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.005)
            .onChanged { value in
                if !tracker.isPinching {
                    tracker.isPinching = true
                    tracker.lastMagnification = 1
                    model.stopMomentum()
                }
                let factor = value.magnification / tracker.lastMagnification
                tracker.lastMagnification = value.magnification
                model.zoom(by: factor, anchorX: value.startLocation.x)
            }
            .onEnded { _ in
                tracker.isPinching = false
                tracker.lastMagnification = 1
            }
    }

    private var crosshairGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25, maximumDistance: 8)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second(true, let drag?) = value {
                    model.setCrosshair(x: drag.location.x, y: drag.location.y)
                }
            }
    }
}

/// Gesture bookkeeping that must not trigger view updates.
@MainActor
final class GestureTracker {
    enum Drag {
        case idle
        case pan
        case stretchAxis(start: PriceScale)
        case drawTrend(id: UUID, origin: ChartPoint)
        case move(original: Drawing, part: DrawingPart)
    }

    var drag = Drag.idle
    var lastTranslation = CGSize.zero
    var isPinching = false
    var lastMagnification: CGFloat = 1
}

/// Candles, panes and axes. Doesn't read the crosshair, so moving it doesn't redraw this.
struct ChartCanvas: View {
    let model: ChartModel
    let layout: ChartLayout

    var body: some View {
        let data = model.data
        let viewport = model.viewport
        let options = model.options
        let theme = model.theme
        let stats = model.stats
        let drawings = model.drawings
        let references = model.referenceLines
        let selected = model.selectedDrawingID
        Canvas { ctx, size in
            let clock = ContinuousClock()
            let start = clock.now
            let frame = ChartFrame.make(data: data, viewport: viewport, plotWidth: Double(layout.plotWidth), options: options)
            ChartRenderer.draw(&ctx, size: size, frame: frame, data: data, viewport: viewport,
                               layout: layout, theme: theme, options: options,
                               drawings: drawings, selectedDrawingID: selected, references: references)
            stats.record(duration: clock.now - start, visibleBars: frame.range.count,
                         drawnCandles: frame.candles.count, groupSize: frame.groupSize)
        }
    }
}

struct CrosshairOverlay: View {
    let model: ChartModel
    let layout: ChartLayout

    var body: some View {
        let crosshair = model.crosshair
        let data = model.data
        let viewport = model.viewport
        let options = model.options
        let theme = model.theme
        Canvas { ctx, _ in
            guard let crosshair, crosshair.index < data.bars.count else { return }
            let scale = max(1, ctx.environment.displayScale)
            let plotWidth = Double(layout.plotWidth)
            let x = ((viewport.x(forIndex: Double(crosshair.index), plotWidth: plotWidth) * scale).rounded(.down) + 0.5) / scale
            let y = crosshair.y
            var lines = Path()
            lines.move(to: CGPoint(x: x, y: 0))
            lines.addLine(to: CGPoint(x: x, y: layout.chartBottom))
            if y < layout.chartBottom {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: plotWidth, y: y))
            }
            ctx.stroke(lines, with: .color(theme.crosshair), style: StrokeStyle(lineWidth: 1 / scale, dash: [4, 4]))

            let pr = layout.priceRect
            let tagRect = CGRect(x: plotWidth + 1, y: y - 9, width: Double(layout.axisWidth) - 2, height: 18)
            if y >= pr.minY && y <= pr.maxY {
                let range = viewport.visibleRange(barCount: data.bars.count, plotWidth: plotWidth)
                let ps = ChartFrame.priceScale(data: data, range: range, options: options)
                let price = ps.price(atY: y, top: pr.minY, height: pr.height)
                ChartRenderer.drawTag(&ctx, text: ChartRenderer.format(price, decimals: ChartRenderer.priceDecimals(price)),
                                      rect: tagRect, fill: theme.tagBackground, textColor: theme.text)
            } else if options.showRSI, let rr = layout.rsiRect, y >= rr.minY, y <= rr.maxY {
                let value = 100 * (1 - (y - rr.minY - 8) / (rr.height - 16))
                ChartRenderer.drawTag(&ctx, text: String(format: "%.1f", min(max(value, 0), 100)),
                                      rect: tagRect, fill: theme.tagBackground, textColor: theme.text)
            }

            let label = TimeAxis.crosshairLabel(for: data.bars[crosshair.index].time,
                                                intraday: data.isIntraday, calendar: data.calendar)
            let width = Double(label.count) * 6.2 + 12
            let left = min(max(x - width / 2, 0), plotWidth - width)
            ChartRenderer.drawTag(&ctx, text: label,
                                  rect: CGRect(x: left, y: layout.chartBottom + 2, width: width, height: layout.timeAxisHeight - 4),
                                  fill: theme.tagBackground, textColor: theme.text)
        }
        .allowsHitTesting(false)
        .sensoryFeedback(.selection, trigger: crosshair?.index)
        // A firmer tap when the crosshair crosses one of your price levels.
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: levelZone) { old, new in
            old != nil && new != nil && old != new
        }
    }

    /// How many horizontal levels sit below the crosshair's price; changes exactly when it crosses one.
    private var levelZone: Int? {
        guard let crosshair = model.crosshair, crosshair.y <= layout.priceRect.maxY else { return nil }
        let levels = model.drawings.compactMap { d -> Double? in
            if case .horizontal(let price) = d.shape { return price } else { return nil }
        }
        guard !levels.isEmpty else { return nil }
        let price = model.chartPoint(atX: 0, y: crosshair.y).price
        return levels.filter { price > $0 }.count
    }
}

/// A dot on the newest close that pulses on each live update, so it's clear the chart is following the price.
/// Hidden while the newest bar is scrolled off screen or the crosshair is up.
struct LiveDot: View {
    let model: ChartModel
    let layout: ChartLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bars = model.data.bars
        let viewport = model.viewport
        let plotWidth = Double(layout.plotWidth)
        if model.crosshair == nil, model.liveTick > 0, let last = bars.last {
            let x = viewport.x(forIndex: Double(bars.count - 1), plotWidth: plotWidth)
            let y = model.screenY(forPrice: last.close)
            let previous = bars.count > 1 ? bars[bars.count - 2].close : last.open
            let color = last.close >= previous ? model.theme.up : model.theme.down
            if x >= 0, x <= plotWidth, y >= layout.priceRect.minY, y <= layout.priceRect.maxY {
                ZStack {
                    Circle().fill(color.opacity(0.35)).frame(width: 14, height: 14)
                        .keyframeAnimator(initialValue: 1.0, trigger: model.liveTick) { [reduceMotion] view, scale in
                            view.scaleEffect(reduceMotion ? 1 : scale).opacity(reduceMotion ? 0.6 : 2 - scale)
                        } keyframes: { _ in
                            CubicKeyframe(0.6, duration: 0.01)
                            CubicKeyframe(1.9, duration: 0.7)
                        }
                    Circle().fill(color).frame(width: 5, height: 5)
                }
                .position(x: x, y: y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// OHLC readout for the crosshair bar, or the newest bar when there's no crosshair.
struct ChartLegend: View {
    let model: ChartModel

    var body: some View {
        let data = model.data
        let theme = model.theme
        let index = model.crosshair?.index ?? (data.bars.count - 1)
        if data.bars.indices.contains(index) {
            let bar = data.bars[index]
            let previous = index > 0 ? data.bars[index - 1].close : bar.open
            let change = previous == 0 ? 0 : (bar.close - previous) / previous * 100
            let decimals = ChartRenderer.priceDecimals(bar.close)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    field("O", bar.open, decimals, theme)
                    field("H", bar.high, decimals, theme)
                    field("L", bar.low, decimals, theme)
                    field("C", bar.close, decimals, theme)
                    Text(String(format: "%+.2f%%", change))
                        .foregroundStyle(change >= 0 ? theme.up : theme.down)
                }
                if model.showSMA {
                    HStack(spacing: 10) {
                        Text("SMA20 " + optionalFormat(data.sma20[index], decimals)).foregroundStyle(theme.sma20)
                        Text("SMA50 " + optionalFormat(data.sma50[index], decimals)).foregroundStyle(theme.sma50)
                    }
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .padding(6)
            .background(theme.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
        }
    }

    private func field(_ name: String, _ value: Double, _ decimals: Int, _ theme: ChartTheme) -> some View {
        HStack(spacing: 3) {
            Text(name).foregroundStyle(theme.axisText)
            Text(ChartRenderer.format(value, decimals: decimals)).foregroundStyle(theme.text)
        }
    }

    private func optionalFormat(_ value: Double?, _ decimals: Int) -> String {
        value.map { ChartRenderer.format($0, decimals: decimals) } ?? "—"
    }
}
