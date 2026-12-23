import Foundation

/// Small deterministic random generator so sample data is repeatable.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform value in [0, 1).
    public mutating func nextUnit() -> Double {
        Double(next() >> 11) / Double(UInt64(1) << 53)
    }

    /// Standard normal value (Box–Muller).
    public mutating func nextGaussian() -> Double {
        let u1 = max(nextUnit(), .leastNonzeroMagnitude)
        let u2 = nextUnit()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

public enum SampleTimeframe: String, CaseIterable, Sendable, Identifiable {
    case oneMinute = "1m"
    case fiveMinute = "5m"
    case daily = "1D"

    public var id: String { rawValue }

    public var seconds: TimeInterval {
        switch self {
        case .oneMinute: 60
        case .fiveMinute: 300
        case .daily: 86_400
        }
    }

    public var isIntraday: Bool { self != .daily }
}

/// Synthetic but realistic-looking market data for testing the chart without an API.
/// Uses volatility clustering, regular US market hours and weekday-only sessions.
public enum SampleData {
    public static let marketTimeZone = TimeZone(identifier: "America/New_York")!

    public static var marketCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = marketTimeZone
        return calendar
    }

    public static func bars(
        count: Int,
        timeframe: SampleTimeframe,
        startPrice: Double = 120,
        seed: UInt64 = 42
    ) -> [Bar] {
        guard count > 0 else { return [] }
        var rng = SplitMix64(seed: seed)
        let calendar = marketCalendar
        let times = sessionTimes(count: count, timeframe: timeframe, calendar: calendar)

        let baseVol: Double = switch timeframe {
        case .daily: 0.018
        case .fiveMinute: 0.0022
        case .oneMinute: 0.001
        }
        let baseVolume: Double = timeframe == .daily ? 40_000_000 : 300_000
        var variance = baseVol * baseVol
        var close = startPrice
        var lastReturn = 0.0
        var result: [Bar] = []
        result.reserveCapacity(count)

        for (i, time) in times.enumerated() {
            // GARCH(1,1)-style volatility clustering.
            variance = 0.05 * baseVol * baseVol + 0.10 * lastReturn * lastReturn + 0.85 * variance
            let vol = variance.squareRoot()
            let r = baseVol * 0.02 + vol * rng.nextGaussian()
            let gap = i == 0 ? 0 : vol * 0.15 * rng.nextGaussian()
            let open = max(0.01, close * (1 + gap))
            let newClose = max(0.01, open * exp(r))
            let high = max(open, newClose) * (1 + abs(rng.nextGaussian()) * vol * 0.6)
            let low = min(open, newClose) * (1 - min(0.5, abs(rng.nextGaussian()) * vol * 0.6))
            let shape = timeframe.isIntraday ? intradayVolumeShape(time, calendar: calendar) : 1
            let volume = baseVolume * shape * (0.6 + 0.75 * abs(r) / baseVol) * exp(0.3 * rng.nextGaussian())
            result.append(Bar(time: time, open: open, high: high, low: low, close: newClose, volume: volume))
            close = newClose
            lastReturn = r
        }
        return result
    }

    static func sessionTimes(count: Int, timeframe: SampleTimeframe, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        result.reserveCapacity(count)
        let startYear = timeframe == .daily ? 2006 : 2025
        var day = calendar.date(from: DateComponents(year: startYear, month: 1, day: 3))!
        let barsPerDay = Int(390 * 60 / timeframe.seconds)
        while result.count < count {
            let weekday = calendar.component(.weekday, from: day)
            if weekday != 1 && weekday != 7 {
                if timeframe == .daily {
                    result.append(calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day)!)
                } else {
                    let open = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: day)!
                    for k in 0..<barsPerDay where result.count < count {
                        result.append(open.addingTimeInterval(Double(k) * timeframe.seconds))
                    }
                }
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return result
    }

    /// Heavier volume near the open and close.
    static func intradayVolumeShape(_ time: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: time)
        let minutes = Double((c.hour ?? 9) * 60 + (c.minute ?? 30) - (9 * 60 + 30))
        return 1 + 1.5 * exp(-minutes / 30) + 1.0 * exp(-(390 - minutes) / 25)
    }
}
