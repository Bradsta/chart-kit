import Foundation

/// Maps prices to vertical positions, linearly or logarithmically.
public struct PriceScale: Equatable, Sendable {
    public private(set) var low: Double
    public private(set) var high: Double
    public let isLog: Bool

    public init(low: Double, high: Double, isLog: Bool = false) {
        var lo = low, hi = high
        if !(hi > lo) {
            let pad = max(abs(lo) * 0.01, 0.01)
            lo -= pad
            hi += pad
        }
        if isLog && lo <= 0 { lo = min(hi / 10, 0.0001) }
        self.low = lo
        self.high = hi
        self.isLog = isLog
    }

    /// Fits the visible bars (and optional overlay series) with some breathing room.
    public static func fitting(
        _ bars: [Bar],
        range: Range<Int>,
        extraSeries: [[Double?]] = [],
        padding: Double = 0.08,
        isLog: Bool = false
    ) -> PriceScale {
        var lo = Double.infinity
        var hi = -Double.infinity
        for i in range where i < bars.count {
            lo = min(lo, bars[i].low)
            hi = max(hi, bars[i].high)
        }
        for series in extraSeries {
            for i in range where i < series.count {
                if let value = series[i] {
                    lo = min(lo, value)
                    hi = max(hi, value)
                }
            }
        }
        guard lo.isFinite, hi.isFinite else { return PriceScale(low: 0, high: 1, isLog: false) }
        if isLog && lo > 0 {
            let a = log(lo), b = log(hi)
            let pad = max((b - a) * padding, 1e-6)
            return PriceScale(low: exp(a - pad), high: exp(b + pad), isLog: true)
        }
        let pad = max((hi - lo) * padding, abs(hi) * 0.001 + 1e-9)
        return PriceScale(low: lo - pad, high: hi + pad, isLog: false)
    }

    private func transform(_ price: Double) -> Double { isLog ? log(max(price, 1e-12)) : price }
    private func inverse(_ value: Double) -> Double { isLog ? exp(value) : value }

    public func y(for price: Double, top: Double, height: Double) -> Double {
        let a = transform(low), b = transform(high)
        return top + height * (1 - (transform(price) - a) / (b - a))
    }

    public func price(atY y: Double, top: Double, height: Double) -> Double {
        let a = transform(low), b = transform(high)
        return inverse(a + (1 - (y - top) / height) * (b - a))
    }

    /// Grows (`factor` > 1) or shrinks the visible price span around its middle.
    public func stretched(by factor: Double) -> PriceScale {
        guard factor.isFinite, factor > 0 else { return self }
        let a = transform(low), b = transform(high)
        let mid = (a + b) / 2
        let half = max((b - a) / 2 * factor, 1e-9)
        return PriceScale(low: inverse(mid - half), high: inverse(mid + half), isLog: isLog)
    }

    /// Moves the visible range by a fraction of its height. Positive values reveal higher prices.
    public func shifted(byFraction fraction: Double) -> PriceScale {
        guard fraction.isFinite else { return self }
        let a = transform(low), b = transform(high)
        let d = (b - a) * fraction
        return PriceScale(low: inverse(a + d), high: inverse(b + d), isLog: isLog)
    }

    public func tickStep(targetCount: Int) -> Double {
        NiceTicks.step(span: high - low, targetCount: targetCount)
    }

    public func ticks(targetCount: Int) -> [Double] {
        NiceTicks.values(from: low, to: high, targetCount: targetCount)
    }
}

/// Round-number axis ticks (steps of 1, 2, 2.5 or 5 times a power of ten).
public enum NiceTicks {
    public static func step(span: Double, targetCount: Int) -> Double {
        guard span > 0, span.isFinite else { return 1 }
        let rough = span / Double(max(targetCount, 1))
        let magnitude = pow(10, floor(log10(rough)))
        let normalized = rough / magnitude
        let nice: Double = if normalized <= 1 { 1 }
            else if normalized <= 2 { 2 }
            else if normalized <= 2.5 { 2.5 }
            else if normalized <= 5 { 5 }
            else { 10 }
        return nice * magnitude
    }

    public static func values(from low: Double, to high: Double, targetCount: Int) -> [Double] {
        guard high > low else { return [] }
        let s = step(span: high - low, targetCount: targetCount)
        let first = (low / s).rounded(.up)
        let last = (high / s).rounded(.down)
        guard last >= first, last - first < 1000 else { return [] }
        return stride(from: first, through: last, by: 1).map { $0 * s }
    }

    /// Decimal places needed to print values on a grid of this step.
    public static func decimals(forStep step: Double) -> Int {
        var digits = 0
        var scaled = step
        while digits < 8 && abs(scaled.rounded() - scaled) > 1e-9 * max(1, abs(scaled)) {
            scaled *= 10
            digits += 1
        }
        return digits
    }
}
