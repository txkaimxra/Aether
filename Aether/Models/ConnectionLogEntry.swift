import Foundation

enum RouteMark: String, Codable, CaseIterable, Identifiable {
    case proxy = "PROXY"
    case direct = "DIRECT"

    var id: String { rawValue }
}

struct ConnectionLogEntry: Identifiable, Hashable, Codable {
    let id: UUID
    var domain: String
    var protocolName: String
    var mark: RouteMark
    var bytes: Int
    var timestamp: Date

    init(
        id: UUID = UUID(),
        domain: String,
        protocolName: String,
        mark: RouteMark,
        bytes: Int,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.domain = domain
        self.protocolName = protocolName
        self.mark = mark
        self.bytes = bytes
        self.timestamp = timestamp
    }
}
