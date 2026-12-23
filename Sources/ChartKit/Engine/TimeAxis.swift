import Foundation

public struct TimeTick: Equatable, Sendable {
    public let index: Int
    /// Boundary importance: 1 = 15 min, 2 = hour, 3 = day, 4 = month, 5 = year.
    public let level: Int
    public let label: String
}

/// Picks time-axis labels at natural boundaries (new year, month, day, hour)
/// spaced far enough apart to read.
public enum TimeAxis {
    /// Precomputed once per data set: how big a time boundary each bar starts.
    public static func boundaryLevels(for bars: [Bar], calendar: Calendar) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: bars.count)
        var previous: DateComponents?
        for (i, bar) in bars.enumerated() {
            let current = components(bar.time, calendar: calendar)
            out[i] = level(from: previous, to: current)
            previous = current
        }
        return out
    }

    static func components(_ date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    public static func level(previous: Date?, current: Date, calendar: Calendar) -> UInt8 {
        level(from: previous.map { components($0, calendar: calendar) }, to: components(current, calendar: calendar))
    }

    static func level(from p: DateComponents?, to c: DateComponents) -> UInt8 {
        guard let p else { return 5 }
        if p.year != c.year { return 5 }
        if p.month != c.month { return 4 }
        if p.day != c.day { return 3 }
        if p.hour != c.hour { return 2 }
        if (p.minute ?? 0) / 15 != (c.minute ?? 0) / 15 { return 1 }
        return 0
    }

    public static func ticks(
        bars: [Bar],
        levels: [UInt8],
        range: Range<Int>,
        barSpacing: Double,
        minLabelSpacing: Double = 72,
        calendar: Calendar
    ) -> [TimeTick] {
        guard !range.isEmpty, range.upperBound <= levels.count else { return [] }
        let minBars = max(1, Int((minLabelSpacing / barSpacing).rounded(.up)))
        let capacity = max(1, range.count / minBars)

        var counts = [Int](repeating: 0, count: 6)
        for i in range { counts[Int(levels[i])] += 1 }

        // Finest boundary level whose labels (plus all coarser ones) still fit.
        var chosen = 5
        var cumulative = 0
        for level in stride(from: 5, through: 1, by: -1) {
            cumulative += counts[level]
            if cumulative <= capacity { chosen = level } else { break }
        }

        var result: [TimeTick] = []
        for i in range where Int(levels[i]) >= chosen {
            let level = Int(levels[i])
            if let previous = result.last, i - previous.index < minBars {
                // Too close: keep whichever boundary matters more.
                guard level > previous.level else { continue }
                result.removeLast()
            }
            result.append(TimeTick(index: i, level: level, label: label(for: bars[i].time, level: level, calendar: calendar)))
        }
        return result
    }

    static func label(for date: Date, level: Int, calendar: Calendar) -> String {
        switch level {
        case 5:
            return String(calendar.component(.year, from: date))
        case 4:
            let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
            return date.formatted(style.month(.abbreviated))
        case 3:
            return String(calendar.component(.day, from: date))
        default:
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
    }

    /// Full date for the crosshair tag, e.g. "Tue 12 Mar '24" or "Tue 12 Mar 14:35".
    public static func crosshairLabel(for date: Date, intraday: Bool, calendar: Calendar) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
        let day = date.formatted(style.weekday(.abbreviated)) + " "
            + String(calendar.component(.day, from: date)) + " "
            + date.formatted(style.month(.abbreviated))
        if intraday {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return day + String(format: " %02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        return day + " '" + String(format: "%02d", calendar.component(.year, from: date) % 100)
    }
}
