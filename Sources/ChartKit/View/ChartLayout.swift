import SwiftUI

/// Where each pane sits inside the chart view.
public struct ChartLayout: Equatable, Sendable {
    public var size: CGSize
    public var axisWidth: CGFloat = 64
    public var timeAxisHeight: CGFloat = 22
    public var rsiHeight: CGFloat = 0

    public var plotWidth: CGFloat { max(0, size.width - axisWidth) }
    public var chartBottom: CGFloat { max(0, size.height - timeAxisHeight) }

    public var priceRect: CGRect {
        CGRect(x: 0, y: 0, width: plotWidth, height: max(0, chartBottom - rsiHeight))
    }

    public var rsiRect: CGRect? {
        rsiHeight > 0 ? CGRect(x: 0, y: priceRect.maxY, width: plotWidth, height: rsiHeight) : nil
    }
}

public struct ChartOptions: Equatable, Sendable {
    public var showSMA = true
    public var showVolume = true
    public var showRSI = true
    public var isLog = false
    /// A fixed price range set by stretching the price axis; nil fits the visible bars.
    public var priceRange: ClosedRange<Double>? = nil
}

/// What one frame draws: visible bars, combined candles and the price scale.
struct ChartFrame {
    let range: Range<Int>
    let groupSize: Int
    let candles: [DrawnCandle]
    let priceScale: PriceScale
    let volumeMax: Double

    static func priceScale(data: ChartData, range: Range<Int>, options: ChartOptions) -> PriceScale {
        if let fixed = options.priceRange {
            return PriceScale(low: fixed.lowerBound, high: fixed.upperBound, isLog: options.isLog)
        }
        return PriceScale.fitting(
            data.bars,
            range: range,
            extraSeries: options.showSMA ? [data.sma20, data.sma50] : [],
            isLog: options.isLog
        )
    }

    static func make(data: ChartData, viewport: Viewport, plotWidth: Double, options: ChartOptions) -> ChartFrame {
        let range = viewport.visibleRange(barCount: data.bars.count, plotWidth: plotWidth)
        let group = LevelOfDetail.groupSize(barSpacing: viewport.barSpacing)
        let candles = LevelOfDetail.candles(data.bars, range: range, groupSize: group)
        let volumeMax = candles.reduce(0) { max($0, $1.bar.volume) }
        return ChartFrame(
            range: range,
            groupSize: group,
            candles: candles,
            priceScale: priceScale(data: data, range: range, options: options),
            volumeMax: volumeMax
        )
    }
}
