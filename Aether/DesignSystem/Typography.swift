import SwiftUI

enum AetherFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func body(_ size: CGFloat = 16, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }
}

enum Formatters {
    static func ping(_ ms: Int?) -> String {
        guard let ms else { return "—" }
        return "\(ms) \(L10n.unitMs)"
    }

    static func speed(_ bytesPerSec: Double) -> String {
        let mb = max(0, bytesPerSec) / 1_048_576
        return String(format: "%.1f", mb)
    }

    static func volume(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1_073_741_824 {
            return String(format: "%.2f %@", value / 1_073_741_824, L10n.unitGB)
        }
        return String(format: "%.1f %@", value / 1_048_576, L10n.unitMB)
    }

    static func bytesCompact(_ bytes: Int) -> String {
        let value = max(0, bytes)
        if value >= 1_048_576 {
            return String(format: "%.1f %@", Double(value) / 1_048_576, L10n.unitMB)
        }
        return String(format: "%.0f %@", Double(value) / 1024, L10n.unitKB)
    }

    static func session(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    static func countdown(_ interval: TimeInterval) -> String {
        let total = max(0, Int(ceil(interval)))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return L10n.never }
        if abs(date.timeIntervalSinceNow) < 8 {
            return L10n.justNow
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = L10n.locale
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
