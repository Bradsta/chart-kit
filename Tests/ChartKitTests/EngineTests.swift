import Foundation
import Testing
@testable import ChartKit

@Suite struct ViewportTests {
    @Test func indexAndXAreInverses() {
        let v = Viewport(barSpacing: 7, rightEdgeIndex: 120.3)
        for i in [0.0, 50, 119.5] {
            let x = v.x(forIndex: i, plotWidth: 700)
            #expect(abs(v.index(atX: x, plotWidth: 700) - i) < 1e-9)
        }
    }

    @Test func zoomKeepsAnchorBarInPlace() {
        var v = Viewport(barSpacing: 8, rightEdgeIndex: 200)
        let before = v.index(atX: 300, plotWidth: 700)
        v.zoom(by: 1.7, anchorX: 300, plotWidth: 700)
        #expect(abs(v.index(atX: 300, plotWidth: 700) - before) < 1e-9)
        #expect(abs(v.barSpacing - 13.6) < 1e-9)
    }

    @Test func zoomRespectsLimits() {
        var v = Viewport(barSpacing: 8, rightEdgeIndex: 200)
        v.zoom(by: 1000, anchorX: 100, plotWidth: 700)
        #expect(v.barSpacing == Viewport.maxBarSpacing)
        v.zoom(by: 0.00001, anchorX: 100, plotWidth: 700)
        #expect(v.barSpacing == Viewport.minBarSpacing)
    }

    @Test func draggingRightShowsOlderBars() {
        var v = Viewport(barSpacing: 8, rightEdgeIndex: 100)
        v.pan(byPoints: 80)
        #expect(v.rightEdgeIndex == 90)
    }

    @Test func visibleRangeCoversThePlot() {
        let v = Viewport(barSpacing: 10, rightEdgeIndex: 99)
        #expect(v.visibleRange(barCount: 100, plotWidth: 500) == 49..<100)
        #expect(v.visibleRange(barCount: 0, plotWidth: 500).isEmpty)
    }

    @Test func clampLimitsEmptySpaceOnBothSides() {
        var v = Viewport(barSpacing: 10, rightEdgeIndex: 10_000)
        let changed = v.clamp(barCount: 100, plotWidth: 500)
        #expect(changed)
        #expect(v.rightEdgeIndex == 99 + 25)
        v.rightEdgeIndex = -500
        v.clamp(barCount: 100, plotWidth: 500)
        #expect(v.rightEdgeIndex == 9.5)
        let changedAgain = v.clamp(barCount: 100, plotWidth: 500)
        #expect(!changedAgain)
    }

    @Test func followingLatest() {
        #expect(Viewport.fittingLatest(barCount: 50).isFollowingLatest(barCount: 50))
        #expect(!Viewport(barSpacing: 8, rightEdgeIndex: 20).isFollowingLatest(barCount: 50))
    }
}

@Suite struct PriceScaleTests {
    func bars(_ lows: [Double], _ highs: [Double]) -> [Bar] {
        zip(lows, highs).enumerated().map { i, pair in
            Bar(time: Date(timeIntervalSince1970: Double(i) * 60), open: pair.0, high: pair.1, low: pair.0, close: pair.1, volume: 1)
        }
    }

    @Test func fittingAddsPadding() {
        let scale = PriceScale.fitting(bars([10, 12], [15, 20]), range: 0..<2)
        #expect(abs(scale.low - 9.2) < 1e-9)
        #expect(abs(scale.high - 20.8) < 1e-9)
    }

    @Test func fittingIncludesOverlays() {
        let scale = PriceScale.fitting(bars([10, 12], [15, 20]), range: 0..<2, extraSeries: [[nil, 30]], padding: 0)
        // A tiny minimum pad always applies so the top bar never touches the edge.
        #expect(scale.high >= 30 && scale.high < 30.05)
    }

    @Test(arguments: [false, true])
    func yAndPriceAreInverses(isLog: Bool) {
        let scale = PriceScale(low: 50, high: 200, isLog: isLog)
        #expect(abs(scale.y(for: 200, top: 10, height: 300) - 10) < 1e-9)
        #expect(abs(scale.y(for: 50, top: 10, height: 300) - 310) < 1e-9)
        for price in [60.0, 100, 175] {
            let y = scale.y(for: price, top: 10, height: 300)
            #expect(abs(scale.price(atY: y, top: 10, height: 300) - price) < 1e-9)
        }
    }

    @Test func logScaleGivesEqualSpaceToEqualPercentMoves() {
        let scale = PriceScale(low: 10, high: 1000, isLog: true)
        let a = scale.y(for: 10, top: 0, height: 300) - scale.y(for: 100, top: 0, height: 300)
        let b = scale.y(for: 100, top: 0, height: 300) - scale.y(for: 1000, top: 0, height: 300)
        #expect(abs(a - b) < 1e-9)
    }

    @Test func degenerateRangeIsWidened() {
        let scale = PriceScale(low: 100, high: 100)
        #expect(scale.high > scale.low)
    }
}

@Suite struct NiceTicksTests {
    @Test func steps() {
        #expect(NiceTicks.step(span: 100, targetCount: 5) == 20)
        #expect(abs(NiceTicks.step(span: 0.55, targetCount: 5) - 0.2) < 1e-12)
        #expect(NiceTicks.step(span: 11.6, targetCount: 5) == 2.5)
    }

    @Test func values() {
        #expect(NiceTicks.values(from: 9.2, to: 20.8, targetCount: 5) == [10, 12.5, 15, 17.5, 20])
        #expect(NiceTicks.values(from: 5, to: 5, targetCount: 5).isEmpty)
    }

    @Test func decimals() {
        #expect(NiceTicks.decimals(forStep: 20) == 0)
        #expect(NiceTicks.decimals(forStep: 2.5) == 1)
        #expect(NiceTicks.decimals(forStep: 0.25) == 2)
        #expect(NiceTicks.decimals(forStep: 0.0005) == 4)
    }
}

@Suite struct IndicatorTests {
    @Test func simpleMovingAverage() {
        #expect(Indicators.sma([1, 2, 3, 4, 5], period: 3) == [nil, nil, 2, 3, 4])
    }

    @Test func exponentialMovingAverage() {
        #expect(Indicators.ema([1, 2, 3, 4, 5], period: 3) == [nil, nil, 2, 3, 4])
        #expect(Indicators.ema([1, 2], period: 3) == [nil, nil])
    }

    @Test func rsiExtremes() {
        let rising = (0..<30).map(Double.init)
        #expect(Indicators.rsi(rising).last! == 100)
        #expect(Indicators.rsi(Array(repeating: 5, count: 30)).last! == 50)
        #expect(Indicators.rsi(rising)[13] == nil)
        #expect(Indicators.rsi(rising)[14] != nil)
    }

    @Test func rsiStaysInRange() {
        let closes = SampleData.bars(count: 500, timeframe: .daily).map(\.close)
        for value in Indicators.rsi(closes).compactMap({ $0 }) {
            #expect(value >= 0 && value <= 100)
        }
    }

    @Test func bollingerCollapsesOnFlatPrices() {
        let bands = Indicators.bollinger(Array(repeating: 10, count: 25))
        #expect(bands.upper.last! == 10)
        #expect(bands.lower.last! == 10)
    }

    @Test func macdIsZeroOnFlatPrices() {
        let macd = Indicators.macd(Array(repeating: 10, count: 60))
        #expect(abs(macd.line.last!! ) < 1e-12)
        #expect(abs(macd.histogram.last!!) < 1e-12)
    }
}

@Suite struct LevelOfDetailTests {
    @Test func groupSizes() {
        #expect(LevelOfDetail.groupSize(barSpacing: 8) == 1)
        #expect(LevelOfDetail.groupSize(barSpacing: 0.5) == 4)
        #expect(LevelOfDetail.groupSize(barSpacing: 0.3) == 7)
    }

    @Test func groupsAreAlignedAndMerged() {
        let bars = (0..<10).map { i in
            Bar(time: Date(timeIntervalSince1970: Double(i) * 60), open: Double(i), high: Double(i) + 10,
                low: Double(i) - 1, close: Double(i) + 0.5, volume: 1)
        }
        let candles = LevelOfDetail.candles(bars, range: 2..<9, groupSize: 4)
        #expect(candles.count == 3)
        #expect(candles[0].centerIndex == 1.5)
        #expect(candles[0].bar.open == 0)
        #expect(candles[0].bar.high == 13)
        #expect(candles[0].bar.low == -1)
        #expect(candles[0].bar.close == 3.5)
        #expect(candles[0].bar.volume == 4)
        #expect(candles[2].centerIndex == 8.5)
    }

    @Test func noGroupingPassesBarsThrough() {
        let bars = SampleData.bars(count: 20, timeframe: .daily)
        let candles = LevelOfDetail.candles(bars, range: 5..<10, groupSize: 1)
        #expect(candles.map(\.bar) == Array(bars[5..<10]))
    }
}

@Suite struct TimeAxisTests {
    let calendar = SampleData.marketCalendar

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 30) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    @Test func boundaryLevels() {
        let bars = [date(2024, 12, 31), date(2025, 1, 2), date(2025, 1, 3), date(2025, 2, 3),
                    date(2025, 2, 3, 10, 0), date(2025, 2, 3, 10, 5), date(2025, 2, 3, 10, 15)]
            .map { Bar(time: $0, open: 1, high: 1, low: 1, close: 1, volume: 1) }
        #expect(TimeAxis.boundaryLevels(for: bars, calendar: calendar) == [5, 5, 3, 4, 2, 0, 1])
    }

    @Test func ticksAreSpacedForReading() {
        let bars = SampleData.bars(count: 5000, timeframe: .daily)
        let levels = TimeAxis.boundaryLevels(for: bars, calendar: calendar)
        for spacing in [0.3, 2.0, 8.0, 30.0] {
            let ticks = TimeAxis.ticks(bars: bars, levels: levels, range: 1000..<4000, barSpacing: spacing, calendar: calendar)
            #expect(!ticks.isEmpty)
            let minBars = Int((72 / spacing).rounded(.up))
            for (a, b) in zip(ticks, ticks.dropFirst()) {
                #expect(b.index - a.index >= minBars)
            }
        }
    }

    @Test func labels() {
        #expect(TimeAxis.label(for: date(2025, 3, 12), level: 5, calendar: calendar) == "2025")
        #expect(TimeAxis.label(for: date(2025, 3, 12), level: 4, calendar: calendar) == "Mar")
        #expect(TimeAxis.label(for: date(2025, 3, 12), level: 3, calendar: calendar) == "12")
        #expect(TimeAxis.label(for: date(2025, 3, 12, 14, 5), level: 2, calendar: calendar) == "14:05")
        #expect(TimeAxis.crosshairLabel(for: date(2025, 3, 12), intraday: false, calendar: calendar) == "Wed 12 Mar '25")
        #expect(TimeAxis.crosshairLabel(for: date(2025, 3, 12, 14, 35), intraday: true, calendar: calendar) == "Wed 12 Mar 14:35")
    }
}

@Suite struct SampleDataTests {
    @Test func isDeterministic() {
        #expect(SampleData.bars(count: 300, timeframe: .fiveMinute, seed: 3) ==
                SampleData.bars(count: 300, timeframe: .fiveMinute, seed: 3))
    }

    @Test(arguments: SampleTimeframe.allCases)
    func barsAreValid(timeframe: SampleTimeframe) {
        let calendar = SampleData.marketCalendar
        let bars = SampleData.bars(count: 2000, timeframe: timeframe)
        #expect(bars.count == 2000)
        for (a, b) in zip(bars, bars.dropFirst()) { #expect(b.time > a.time) }
        for bar in bars {
            #expect(bar.high >= max(bar.open, bar.close))
            #expect(bar.low <= min(bar.open, bar.close))
            #expect(bar.low > 0)
            let weekday = calendar.component(.weekday, from: bar.time)
            #expect(weekday != 1 && weekday != 7)
            if timeframe.isIntraday {
                let c = calendar.dateComponents([.hour, .minute], from: bar.time)
                let minutes = c.hour! * 60 + c.minute!
                #expect(minutes >= 9 * 60 + 30 && minutes < 16 * 60)
            }
        }
    }

    @Test func liveAppendKeepsDerivedDataInSync() {
        var data = ChartData(bars: SampleData.bars(count: 100, timeframe: .fiveMinute), calendar: SampleData.marketCalendar)
        let last = data.bars.last!
        data.append(Bar(time: last.time.addingTimeInterval(300), open: 1, high: 2, low: 0.5, close: 1.5, volume: 10))
        #expect(data.bars.count == 101)
        #expect(data.levels.count == 101)
        #expect(data.sma20.count == 101)
        #expect(data.rsi14.count == 101)
        data.replaceLast(with: Bar(time: data.bars.last!.time, open: 1, high: 3, low: 0.5, close: 2.5, volume: 20))
        #expect(data.bars.last!.close == 2.5)
    }
}

@Suite struct PriceAxisAndDrawingTests {
    @Test func stretchKeepsMiddle() {
        let s = PriceScale(low: 90, high: 110).stretched(by: 2)
        #expect(abs(s.low - 80) < 1e-9 && abs(s.high - 120) < 1e-9)
    }

    @Test func logStretchKeepsGeometricMiddle() {
        let s = PriceScale(low: 10, high: 1000, isLog: true).stretched(by: 0.5)
        #expect(abs(s.low * s.high - 10_000) < 1e-6)
    }

    @Test func shiftMovesWholeRange() {
        let s = PriceScale(low: 100, high: 200).shifted(byFraction: 0.1)
        #expect(abs(s.low - 110) < 1e-9 && abs(s.high - 210) < 1e-9)
    }

    @Test func timeIndexRoundTrip() {
        let bars = SampleData.bars(count: 300, timeframe: .fiveMinute, seed: 3)
        let data = ChartData(bars: bars, calendar: SampleData.marketCalendar)
        for i in [-5, 0, 17, 299, 305] {
            #expect(abs(data.index(for: data.time(forIndex: i)) - Double(i)) < 1e-9)
        }
        let mid = bars[10].time.addingTimeInterval(bars[11].time.timeIntervalSince(bars[10].time) / 2)
        #expect(abs(data.index(for: mid) - 10.5) < 1e-9)
        #expect(data.barInterval == 300)
    }

    @Test func segmentDistance() {
        let d = DrawingGeometry.distance(from: CGPoint(x: 5, y: 5), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0))
        #expect(d == 5)
        let beyond = DrawingGeometry.distance(from: CGPoint(x: 13, y: 4), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0))
        #expect(beyond == 5)
    }

    @Test func drawingRoundTripsThroughJSON() throws {
        let d = Drawing(shape: .trendLine(ChartPoint(time: Date(timeIntervalSince1970: 1000), price: 1.5),
                                          ChartPoint(time: Date(timeIntervalSince1970: 2000), price: 2.5)))
        let decoded = try JSONDecoder().decode(Drawing.self, from: JSONEncoder().encode(d))
        #expect(decoded == d)
    }
}
