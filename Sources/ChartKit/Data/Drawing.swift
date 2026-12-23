import SwiftUI

/// A point on the chart, stored as time and price so it stays put when data reloads or the view zooms.
public struct ChartPoint: Codable, Equatable, Hashable, Sendable {
    public var time: Date
    public var price: Double

    public init(time: Date, price: Double) {
        self.time = time
        self.price = price
    }
}

public enum DrawingShape: Codable, Equatable, Hashable, Sendable {
    case horizontal(price: Double)
    case trendLine(ChartPoint, ChartPoint)
}

/// Something the user drew on the chart.
public struct Drawing: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var shape: DrawingShape

    public init(id: UUID = UUID(), shape: DrawingShape) {
        self.id = id
        self.shape = shape
    }
}

/// A fixed price line the app supplies (a price target, say). Not editable, not saved with drawings.
public struct ReferenceLine: Hashable, Sendable {
    public var price: Double
    public var label: String
    public var color: Color
    public init(price: Double, label: String, color: Color) {
        self.price = price
        self.label = label
        self.color = color
    }
}

public enum DrawingTool: String, CaseIterable, Sendable {
    case none, horizontal, trendLine
}

/// Which part of a drawing a touch landed on.
public enum DrawingPart: Equatable, Sendable {
    case body, start, end
}

public enum DrawingGeometry {
    /// Distance from `p` to the segment `a`–`b`.
    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1)
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
