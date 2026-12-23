import Foundation

enum TunnelIPCRequest: Codable {
    case getStats
    case getConnections
    case reloadConfig
    case pingURL(String)
    case clearConnections
}

struct TunnelStatsSnapshot: Codable, Equatable {
    var downloadSpeedBytesPerSec: Double
    var uploadSpeedBytesPerSec: Double
    var totalBytes: UInt64
    var connectedSince: Date?
    var lastError: String?

    static let zero = TunnelStatsSnapshot(
        downloadSpeedBytesPerSec: 0,
        uploadSpeedBytesPerSec: 0,
        totalBytes: 0,
        connectedSince: nil,
        lastError: nil
    )
}

struct TunnelConnectionsSnapshot: Codable, Equatable {
    var entries: [ConnectionLogEntry]
}

struct TunnelPingResponse: Codable, Equatable {
    var latencyMs: Int?
    var error: String?
}

struct TunnelAckResponse: Codable, Equatable {
    var ok: Bool
    var error: String?
}
