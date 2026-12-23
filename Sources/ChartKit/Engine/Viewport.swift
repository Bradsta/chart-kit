import Foundation

/// Which bars are on screen. The x axis is bar-index based, so weekends and
/// overnight gaps take no space.
///
/// Bar `i` is centred at `plotWidth - (rightEdgeIndex - i + 0.5) * barSpacing`.
public struct Viewport: Equatable, Sendable {
    public static let minBarSpacing = 0.2
    public static let maxBarSpacing = 80.0

    /// Points per bar.
    public var barSpacing: Double
    /// Fractional bar index sitting at the right edge of the plot.
    public var rightEdgeIndex: Double

    public init(barSpacing: Double = 8, rightEdgeIndex: Double = 0) {
        self.barSpacing = barSpacing
        self.rightEdgeIndex = rightEdgeIndex
    }

    /// Shows the newest bars with a little empty space on the right.
    public static func fittingLatest(barCount: Int, barSpacing: Double = 8, rightMarginBars: Double = 4) -> Viewport {
        Viewport(barSpacing: barSpacing, rightEdgeIndex: Double(barCount - 1) + rightMarginBars)
    }

    public func x(forIndex index: Double, plotWidth: Double) -> Double {
        plotWidth - (rightEdgeIndex - index + 0.5) * barSpacing
    }

    public func index(atX x: Double, plotWidth: Double) -> Double {
        rightEdgeIndex + 0.5 - (plotWidth - x) / barSpacing
    }

    public func visibleRange(barCount: Int, plotWidth: Double) -> Range<Int> {
        guard barCount > 0, plotWidth > 0 else { return 0..<0 }
        let first = Int(floor(index(atX: 0, plotWidth: plotWidth)))
        let last = Int(ceil(index(atX: plotWidth, plotWidth: plotWidth)))
        let lower = min(max(0, first), barCount)
        let upper = min(barCount, max(lower, last + 1))
        return lower..<upper
    }

    /// Positive `dx` (dragging right) reveals older bars.
    public mutating func pan(byPoints dx: Double) {
        rightEdgeIndex -= dx / barSpacing
    }

    /// Zooms while keeping the bar under `anchorX` in place.
    public mutating func zoom(by factor: Double, anchorX: Double, plotWidth: Double) {
        guard factor.isFinite, factor > 0, plotWidth > 0 else { return }
        let anchorIndex = index(atX: anchorX, plotWidth: plotWidth)
        barSpacing = min(Self.maxBarSpacing, max(Self.minBarSpacing, barSpacing * factor))
        rightEdgeIndex = anchorIndex - 0.5 + (plotWidth - anchorX) / barSpacing
    }

    /// Keeps data on screen: the oldest bar can't move past 80% of the width, and
    /// the newest bar can't move left of the middle.
    @discardableResult
    public mutating func clamp(barCount: Int, plotWidth: Double) -> Bool {
        guard barCount > 0, plotWidth > 0 else { return false }
        let original = self
        let minSpacing = max(Self.minBarSpacing, min(Self.maxBarSpacing, plotWidth / Double(barCount) * 0.5))
        if barSpacing < minSpacing { barSpacing = minSpacing }
        let visibleBars = plotWidth / barSpacing
        let maxRight = Double(barCount - 1) + visibleBars * 0.5
        let minRight = min(visibleBars * 0.2 - 0.5, maxRight)
        rightEdgeIndex = min(max(rightEdgeIndex, minRight), maxRight)
        return self != original
    }

    /// True when the newest bar is on screen, so live updates should scroll with it.
    public func isFollowingLatest(barCount: Int) -> Bool {
        rightEdgeIndex >= Double(barCount - 1) - 0.5
    }
}
