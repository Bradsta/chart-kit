import Foundation

public struct DrawnCandle: Sendable, Equatable {
    /// Bar index of the candle's centre (fractional when several bars are combined).
    public let centerIndex: Double
    public let bar: Bar
}

/// When zoomed far out, combines neighbouring bars so each drawn candle stays
/// at least a couple of points wide. Groups are aligned to absolute indices so
/// candles don't shimmer while panning.
public enum LevelOfDetail {
    public static func groupSize(barSpacing: Double, minCandleWidth: Double = 2) -> Int {
        guard barSpacing > 0 else { return 1 }
        return barSpacing >= minCandleWidth ? 1 : Int((minCandleWidth / barSpacing).rounded(.up))
    }

    public static func candles(_ bars: [Bar], range: Range<Int>, groupSize: Int) -> [DrawnCandle] {
        guard !range.isEmpty, range.upperBound <= bars.count else { return [] }
        let g = max(1, groupSize)
        if g == 1 {
            return range.map { DrawnCandle(centerIndex: Double($0), bar: bars[$0]) }
        }
        var out: [DrawnCandle] = []
        out.reserveCapacity(range.count / g + 2)
        var start = (range.lowerBound / g) * g
        while start < range.upperBound {
            let end = min(start + g, bars.count)
            var merged = bars[start]
            if end - start > 1 {
                for i in (start + 1)..<end { merged = merged.merged(with: bars[i]) }
            }
            out.append(DrawnCandle(centerIndex: Double(start) + Double(end - start - 1) / 2, bar: merged))
            start += g
        }
        return out
    }
}
