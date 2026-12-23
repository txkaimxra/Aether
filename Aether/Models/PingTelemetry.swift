import Foundation

struct PingTelemetry: Equatable {
    var pingHistory: [Int]
    var pingMs: Int?
    var jitterMs: Int
    var packetLossPercent: Double

    static let empty = PingTelemetry(
        pingHistory: [],
        pingMs: nil,
        jitterMs: 0,
        packetLossPercent: 0
    )
}
