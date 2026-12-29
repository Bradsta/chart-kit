import SwiftUI
import Observation

public struct Crosshair: Equatable, Sendable {
    public var index: Int
    public var y: Double
}

/// Rendering timings for the on-screen performance readout. Only touched on the main thread.
public final class RenderStats: @unchecked Sendable {
    public private(set) var averageDrawMs = 0.0
    public private(set) var visibleBars = 0
    public private(set) var drawnCandles = 0
    public private(set) var groupSize = 1
    private var stamps: [ContinuousClock.Instant] = []

    func record(duration: Duration, visibleBars: Int, drawnCandles: Int, groupSize: Int) {
        let ms = Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        averageDrawMs = averageDrawMs == 0 ? ms : averageDrawMs * 0.9 + ms * 0.1
        self.visibleBars = visibleBars
        self.drawnCandles = drawnCandles
        self.groupSize = groupSize
        let now = ContinuousClock.now
        stamps.append(now)
        stamps.removeAll { now - $0 > .seconds(1) }
    }

    /// Frames drawn in the last second.
    public var redrawsPerSecond: Int {
        let now = ContinuousClock.now
        return stamps.filter { now - $0 <= .seconds(1) }.count
    }
}

/// State for one chart: its data, what's on screen, and the crosshair.
@MainActor
@Observable
public final class ChartModel {
    public private(set) var data: ChartData
    public private(set) var viewport = Viewport()
    public private(set) var crosshair: Crosshair?
    public var showSMA = true
    public var showVolume = true
    public var showRSI = true
    public var isLogScale = false {
        didSet { if isLogScale != oldValue { priceRange = nil } }
    }
    /// Set by stretching or dragging the price axis; nil means the axis fits the visible bars.
    public private(set) var priceRange: ClosedRange<Double>?
    public var drawings: [Drawing] = []
    /// Fixed lines from the app, drawn dashed with a label.
    public var referenceLines: [ReferenceLine] = []
    public var selectedDrawingID: UUID?
    /// The tool the next tap or drag uses. Placing a drawing switches back to `.none`.
    public var tool: DrawingTool = .none
    /// True while a drag is drawing or moving a line. Wait for it to end before saving or recording an undo step.
    public internal(set) var isDraggingDrawing = false

    public let theme: ChartTheme
    public let stats = RenderStats()

    @ObservationIgnored private(set) var plotWidth: Double = 0
    @ObservationIgnored private(set) var priceRect: CGRect = .zero
    @ObservationIgnored private var momentum: MomentumDriver?

    public init(calendar: Calendar, theme: ChartTheme = .dense) {
        self.data = ChartData(bars: [], calendar: calendar)
        self.theme = theme
    }

    public var barCount: Int { data.bars.count }

    var options: ChartOptions {
        ChartOptions(showSMA: showSMA, showVolume: showVolume, showRSI: showRSI, isLog: isLogScale, priceRange: priceRange)
    }

    public var isPriceAutoScaled: Bool { priceRange == nil }

    /// Bumps each time `setData` swaps in a new series, so the view can animate the change.
    public private(set) var dataVersion = 0
    /// Whether the last `setData` replaced an empty chart (first load) rather than other bars.
    public private(set) var lastSetWasFromEmpty = false
    /// Bumps on every live price update, for the live dot's pulse.
    public private(set) var liveTick = 0

    public func setData(_ newData: ChartData) {
        lastSetWasFromEmpty = data.bars.isEmpty && !newData.bars.isEmpty
        if !newData.bars.isEmpty || !data.bars.isEmpty { dataVersion &+= 1 }
        stopMomentum()
        crosshair = nil
        priceRange = nil
        selectedDrawingID = nil
        data = newData
        viewport = .fittingLatest(barCount: newData.bars.count)
        clampViewport()
    }

    /// Swaps in data that has more history before the current bars (same newest bars),
    /// keeping the view, drawings and price axis where they are.
    public func extendHistory(_ newData: ChartData) {
        let added = newData.bars.count - data.bars.count
        guard added > 0 else { return }
        stopMomentum()
        crosshair = nil
        data = newData
        viewport.rightEdgeIndex += Double(added)
        clampViewport()
    }

    /// Swaps in a fresh copy of the same series, with bars added at either end, without moving the view.
    /// If the newest bar is on screen the chart stays with the newest bars; otherwise it stays at the same time.
    public func refreshData(_ newData: ChartData) {
        guard !data.bars.isEmpty, !newData.bars.isEmpty else { return setData(newData) }
        stopMomentum()
        crosshair = nil
        let edge = viewport.rightEdgeIndex
        if viewport.isFollowingLatest(barCount: data.bars.count) {
            viewport.rightEdgeIndex = edge + Double(newData.bars.count - data.bars.count)
        } else {
            let whole = edge.rounded(.down)
            viewport.rightEdgeIndex = newData.index(for: data.time(forIndex: Int(whole))) + (edge - whole)
        }
        data = newData
        clampViewport()
    }

    /// Updates the forming bar, or starts a new one. Scrolls along if the newest bar is on screen.
    public func applyLiveUpdate(_ bar: Bar, isNewBar: Bool) {
        let following = viewport.isFollowingLatest(barCount: data.bars.count)
        if isNewBar { data.append(bar) } else { data.replaceLast(with: bar) }
        if isNewBar && following { viewport.rightEdgeIndex += 1 }
        liveTick &+= 1
    }

    func updateLayout(_ layout: ChartLayout) {
        plotWidth = Double(layout.plotWidth)
        priceRect = layout.priceRect
        clampViewport()
    }

    // MARK: Price axis

    /// The price scale currently on screen.
    public var currentPriceScale: PriceScale {
        let range = viewport.visibleRange(barCount: data.bars.count, plotWidth: plotWidth)
        return ChartFrame.priceScale(data: data, range: range, options: options)
    }

    public func setPriceScale(_ scale: PriceScale) {
        let range = scale.low...scale.high
        if range != priceRange { priceRange = range }
    }

    /// Fits the price axis to the visible bars again.
    public func autoFitPrice() {
        if priceRange != nil { priceRange = nil }
    }

    /// Moves a fixed price range with a vertical drag (does nothing while auto-fitting).
    func panPrice(byPoints dy: Double) {
        guard priceRange != nil, priceRect.height > 0 else { return }
        setPriceScale(currentPriceScale.shifted(byFraction: dy / priceRect.height))
    }

    // MARK: Chart coordinates

    /// The chart point under a screen position, snapped to the nearest bar.
    public func chartPoint(atX x: Double, y: Double) -> ChartPoint {
        let index = Int(viewport.index(atX: x, plotWidth: plotWidth).rounded())
        let price = currentPriceScale.price(atY: y, top: priceRect.minY, height: priceRect.height)
        return ChartPoint(time: data.time(forIndex: index), price: price)
    }

    public func screenPoint(for point: ChartPoint) -> CGPoint {
        CGPoint(x: viewport.x(forIndex: data.index(for: point.time), plotWidth: plotWidth),
                y: screenY(forPrice: point.price))
    }

    public func screenY(forPrice price: Double) -> Double {
        currentPriceScale.y(for: price, top: priceRect.minY, height: priceRect.height)
    }

    public func isInPricePane(x: Double, y: Double) -> Bool {
        x >= 0 && x <= plotWidth && y >= priceRect.minY && y <= priceRect.maxY
    }

    public func isOnPriceAxis(x: Double, y: Double) -> Bool {
        x > plotWidth && y >= priceRect.minY && y <= priceRect.maxY
    }

    // MARK: Drawings

    /// The drawing (and part of it) near a screen position. Endpoints of the selected drawing win.
    public func hitTestDrawing(x: Double, y: Double, tolerance: Double = 14) -> (id: UUID, part: DrawingPart)? {
        let p = CGPoint(x: x, y: y)
        if let id = selectedDrawingID, let drawing = drawings.first(where: { $0.id == id }),
           case .trendLine(let a, let b) = drawing.shape {
            let sa = screenPoint(for: a), sb = screenPoint(for: b)
            if hypot(sa.x - x, sa.y - y) < tolerance * 1.6 { return (id, .start) }
            if hypot(sb.x - x, sb.y - y) < tolerance * 1.6 { return (id, .end) }
        }
        var best: (id: UUID, distance: Double)?
        for drawing in drawings {
            let d: Double
            switch drawing.shape {
            case .horizontal(let price):
                d = abs(screenY(forPrice: price) - y)
            case .trendLine(let a, let b):
                d = DrawingGeometry.distance(from: p, toSegment: screenPoint(for: a), screenPoint(for: b))
            }
            if d < tolerance, d < (best?.distance ?? .infinity) { best = (drawing.id, d) }
        }
        return best.map { ($0.id, .body) }
    }

    @discardableResult
    public func addDrawing(_ shape: DrawingShape) -> UUID {
        let drawing = Drawing(shape: shape)
        drawings.append(drawing)
        selectedDrawingID = drawing.id
        return drawing.id
    }

    public func updateDrawing(id: UUID, shape: DrawingShape) {
        guard let i = drawings.firstIndex(where: { $0.id == id }), drawings[i].shape != shape else { return }
        drawings[i].shape = shape
    }

    public func deleteAllDrawings() {
        drawings.removeAll()
        selectedDrawingID = nil
    }

    public func deleteSelectedDrawing() {
        guard let id = selectedDrawingID else { return }
        drawings.removeAll { $0.id == id }
        selectedDrawingID = nil
    }

    public func pan(byPoints dx: Double) {
        var v = viewport
        v.pan(byPoints: dx)
        v.clamp(barCount: data.bars.count, plotWidth: plotWidth)
        if v != viewport { viewport = v }
    }

    public func zoom(by factor: Double, anchorX: Double) {
        guard plotWidth > 0 else { return }
        var v = viewport
        v.zoom(by: factor, anchorX: min(max(anchorX, 0), plotWidth), plotWidth: plotWidth)
        v.clamp(barCount: data.bars.count, plotWidth: plotWidth)
        if v != viewport { viewport = v }
    }

    public func fling(velocity: Double) {
        stopMomentum()
        guard abs(velocity) > 80 else { return }
        let driver = MomentumDriver(velocity: velocity) { [weak self] dx in
            guard let self else { return false }
            let before = self.viewport
            self.pan(byPoints: dx)
            return self.viewport != before
        }
        momentum = driver
        driver.start()
    }

    public func stopMomentum() {
        momentum?.stop()
        momentum = nil
    }

    public func resetView() {
        stopMomentum()
        viewport = .fittingLatest(barCount: data.bars.count)
        clampViewport()
    }

    public func setCrosshair(x: Double, y: Double) {
        guard !data.bars.isEmpty, plotWidth > 0 else { return }
        let raw = viewport.index(atX: min(x, plotWidth), plotWidth: plotWidth).rounded()
        let index = Int(min(max(raw, 0), Double(data.bars.count - 1)))
        let next = Crosshair(index: index, y: y)
        if next != crosshair { crosshair = next }
    }

    public func clearCrosshair() {
        if crosshair != nil { crosshair = nil }
    }

    private func clampViewport() {
        guard plotWidth > 0 else { return }
        var v = viewport
        if v.clamp(barCount: data.bars.count, plotWidth: plotWidth) { viewport = v }
    }
}
