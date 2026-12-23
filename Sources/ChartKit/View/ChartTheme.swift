import SwiftUI

public struct ChartTheme: Sendable {
    public var background: Color
    public var grid: Color
    public var separator: Color
    public var axisText: Color
    public var text: Color
    public var up: Color
    public var down: Color
    public var crosshair: Color
    public var tagBackground: Color
    public var sma20: Color
    public var sma50: Color
    public var rsi: Color
    public var accent: Color
    public var drawing: Color

    /// The default look: dense, dark and terminal-like. Copy it and change colours to make your own.
    public static let dense = ChartTheme(
        background: Color(hex: 0x08090A),
        grid: Color(hex: 0x15181B),
        separator: Color(hex: 0x23272C),
        axisText: Color(hex: 0x8E959E),
        text: Color(hex: 0xE6E8EB),
        up: Color(hex: 0x3FD17F),
        down: Color(hex: 0xFF6E5A),
        crosshair: Color(hex: 0x8E959E),
        tagBackground: Color(hex: 0x2A2E33),
        sma20: Color(hex: 0xF2B84B),
        sma50: Color(hex: 0xB48CFF),
        rsi: Color(hex: 0x7FB2FF),
        accent: Color(hex: 0x7FB2FF),
        drawing: Color(hex: 0xD9DDE2)
    )
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
