import Foundation

struct TrafficStats: Equatable {
    var downloadSpeedBytesPerSec: Double
    var uploadSpeedBytesPerSec: Double
    var totalBytes: UInt64
    var connectedSince: Date?

    static let zero = TrafficStats(
        downloadSpeedBytesPerSec: 0,
        uploadSpeedBytesPerSec: 0,
        totalBytes: 0,
        connectedSince: nil
    )
}

enum RoutingMode: String, CaseIterable, Identifiable, Codable {
    case global = "Global"
    case bypassLAN = "Bypass LAN"
    case smart = "Smart"

    var id: String { rawValue }
}

enum AccentTheme: String, CaseIterable, Identifiable, Codable {
    case emerald = "Emerald"
    case iceBlue = "Ice Blue"
    case softViolet = "Soft Violet"

    var id: String { rawValue }
}
