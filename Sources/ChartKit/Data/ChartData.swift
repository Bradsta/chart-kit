import Foundation

/// Bars plus everything derived from them once (time boundaries, indicators),
/// so drawing a frame never recomputes them.
public struct ChartData: Sendable {
    public private(set) var bars: [Bar]
    public private(set) var levels: [UInt8]
    public private(set) var sma20: [Double?] = []
    public private(set) var sma50: [Double?] = []
    public private(set) var rsi14: [Double?] = []
    public let calendar: Calendar

    public init(bars: [Bar], calendar: Calendar) {
        self.bars = bars
        self.calendar = calendar
        self.levels = TimeAxis.boundaryLevels(for: bars, calendar: calendar)
        recomputeIndicators()
    }

    public var isIntraday: Bool {
        bars.count > 1 && bars[1].time.timeIntervalSince(bars[0].time) < 20 * 3600
    }

    /// Typical gap between bars, from the newest few (used to place points past either end).
    public var barInterval: TimeInterval {
        guard bars.count > 1 else { return 86_400 }
        var smallest = TimeInterval.infinity
        for i in max(1, bars.count - 30)..<bars.count {
            let gap = bars[i].time.timeIntervalSince(bars[i - 1].time)
            if gap > 0 { smallest = min(smallest, gap) }
        }
        return smallest.isFinite ? smallest : 86_400
    }

    /// The time at a bar index. Indexes past either end are extended by `barInterval`.
    public func time(forIndex index: Int) -> Date {
        guard let first = bars.first, let last = bars.last else { return Date(timeIntervalSince1970: 0) }
        if index < 0 { return first.time.addingTimeInterval(Double(index) * barInterval) }
        if index >= bars.count { return last.time.addingTimeInterval(Double(index - bars.count + 1) * barInterval) }
        return bars[index].time
    }

    /// The (fractional) bar index for a time, the inverse of `time(forIndex:)`.
    public func index(for time: Date) -> Double {
        guard let first = bars.first, let last = bars.last else { return 0 }
        if time <= first.time { return time.timeIntervalSince(first.time) / barInterval }
        if time >= last.time { return Double(bars.count - 1) + time.timeIntervalSince(last.time) / barInterval }
        var lo = 0, hi = bars.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if bars[mid].time <= time { lo = mid } else { hi = mid }
        }
        let span = bars[hi].time.timeIntervalSince(bars[lo].time)
        return Double(lo) + (span > 0 ? time.timeIntervalSince(bars[lo].time) / span : 0)
    }

    public mutating func replaceLast(with bar: Bar) {
        guard !bars.isEmpty else { return }
        bars[bars.count - 1] = bar
        recomputeIndicators()
    }

    public mutating func append(_ bar: Bar) {
        levels.append(TimeAxis.level(previous: bars.last?.time, current: bar.time, calendar: calendar))
        bars.append(bar)
        recomputeIndicators()
    }

    private mutating func recomputeIndicators() {
        let closes = bars.map(\.close)
        sma20 = Indicators.sma(closes, period: 20)
        sma50 = Indicators.sma(closes, period: 50)
        rsi14 = Indicators.rsi(closes, period: 14)
    }
}
