import Foundation

/// One OHLCV candle. `time` is the start of the bar's period.
public struct Bar: Hashable, Sendable {
    public var time: Date
    public var open: Double
    public var high: Double
    public var low: Double
    public var close: Double
    public var volume: Double

    public init(time: Date, open: Double, high: Double, low: Double, close: Double, volume: Double) {
        self.time = time
        self.open = open
        self.high = high
        self.low = low
        self.close = close
        self.volume = volume
    }

    public var isUp: Bool { close >= open }

    /// Combines this bar with the bar that follows it in time.
    public func merged(with next: Bar) -> Bar {
        Bar(
            time: time,
            open: open,
            high: max(high, next.high),
            low: min(low, next.low),
            close: next.close,
            volume: volume + next.volume
        )
    }
}
