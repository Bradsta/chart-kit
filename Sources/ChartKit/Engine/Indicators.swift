import Foundation

/// Technical indicators. Each returns one value per input, `nil` where there isn't enough history yet.
public enum Indicators {
    public static func sma(_ values: [Double], period: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard period > 0 else { return out }
        var sum = 0.0
        for i in values.indices {
            sum += values[i]
            if i >= period { sum -= values[i - period] }
            if i >= period - 1 { out[i] = sum / Double(period) }
        }
        return out
    }

    /// Exponential moving average, seeded with the simple average of the first `period` values.
    public static func ema(_ values: [Double], period: Int) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard period > 0, values.count >= period else { return out }
        let k = 2.0 / Double(period + 1)
        var previous = values[0..<period].reduce(0, +) / Double(period)
        out[period - 1] = previous
        for i in period..<values.count {
            previous = values[i] * k + previous * (1 - k)
            out[i] = previous
        }
        return out
    }

    /// Relative Strength Index with Wilder smoothing.
    public static func rsi(_ values: [Double], period: Int = 14) -> [Double?] {
        var out = [Double?](repeating: nil, count: values.count)
        guard period > 0, values.count > period else { return out }
        var gain = 0.0
        var loss = 0.0
        for i in 1...period {
            let change = values[i] - values[i - 1]
            if change > 0 { gain += change } else { loss -= change }
        }
        gain /= Double(period)
        loss /= Double(period)
        out[period] = rsiValue(gain: gain, loss: loss)
        let p = Double(period)
        for i in (period + 1)..<values.count {
            let change = values[i] - values[i - 1]
            gain = (gain * (p - 1) + max(change, 0)) / p
            loss = (loss * (p - 1) + max(-change, 0)) / p
            out[i] = rsiValue(gain: gain, loss: loss)
        }
        return out
    }

    static func rsiValue(gain: Double, loss: Double) -> Double {
        if loss == 0 { return gain == 0 ? 50 : 100 }
        return 100 - 100 / (1 + gain / loss)
    }

    public struct Bands: Sendable {
        public var upper: [Double?]
        public var middle: [Double?]
        public var lower: [Double?]
    }

    public static func bollinger(_ values: [Double], period: Int = 20, deviations: Double = 2) -> Bands {
        let middle = sma(values, period: period)
        var upper = [Double?](repeating: nil, count: values.count)
        var lower = [Double?](repeating: nil, count: values.count)
        for i in values.indices {
            guard let mean = middle[i] else { continue }
            var sumSquares = 0.0
            for j in (i - period + 1)...i { sumSquares += (values[j] - mean) * (values[j] - mean) }
            let sd = (sumSquares / Double(period)).squareRoot()
            upper[i] = mean + deviations * sd
            lower[i] = mean - deviations * sd
        }
        return Bands(upper: upper, middle: middle, lower: lower)
    }

    public struct MACD: Sendable {
        public var line: [Double?]
        public var signal: [Double?]
        public var histogram: [Double?]
    }

    public static func macd(_ values: [Double], fast: Int = 12, slow: Int = 26, signal signalPeriod: Int = 9) -> MACD {
        let fastEMA = ema(values, period: fast)
        let slowEMA = ema(values, period: slow)
        let line: [Double?] = zip(fastEMA, slowEMA).map { f, s in
            guard let f, let s else { return nil }
            return f - s
        }
        var signal = [Double?](repeating: nil, count: values.count)
        if let first = line.firstIndex(where: { $0 != nil }) {
            let compact = line[first...].map { $0 ?? 0 }
            for (offset, value) in ema(compact, period: signalPeriod).enumerated() {
                signal[first + offset] = value
            }
        }
        let histogram: [Double?] = zip(line, signal).map { l, s in
            guard let l, let s else { return nil }
            return l - s
        }
        return MACD(line: line, signal: signal, histogram: histogram)
    }
}
