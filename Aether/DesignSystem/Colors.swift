import SwiftUI

enum AetherColor {
    static let amoled = Color.black
    static let graphite = Color(hex: 0x2C2C2E)
    static let amber = Color(hex: 0xD9A05B)
    static let emerald = Color(hex: 0x10B981)
    static let iceBlue = Color(hex: 0x7DD3FC)
    static let softViolet = Color(hex: 0xC4B5FD)
    static let danger = Color(hex: 0xEF4444)
    static let warning = Color(hex: 0xEAB308)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.56)
    static let textTertiary = Color.white.opacity(0.34)
    static let hairline = Color.white.opacity(0.08)

    static func accent(for theme: AccentTheme) -> Color {
        switch theme {
        case .emerald: return emerald
        case .iceBlue: return iceBlue
        case .softViolet: return softViolet
        }
    }

    static func glow(for state: ConnectionState, accent: Color) -> Color {
        switch state {
        case .disconnected: return graphite
        case .connecting, .disconnecting: return amber
        case .connected: return accent
        case .error: return danger
        }
    }

    static func glowOpacity(for state: ConnectionState) -> Double {
        switch state {
        case .disconnected: return 0.25
        case .connecting, .disconnecting: return 0.32
        case .connected: return 0.30
        case .error: return 0.25
        }
    }

    static func ping(_ ms: Int?) -> Color {
        guard let ms else { return textTertiary }
        if ms < 80 { return emerald }
        if ms <= 150 { return warning }
        return danger
    }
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
