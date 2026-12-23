import Foundation

struct ServerNode: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var countryCode: String
    var flag: String
    var protocolType: String
    var address: String
    var port: Int
    var rawURI: String
    var subscriptionId: UUID?
    var pingMs: Int?

    init(
        id: UUID = UUID(),
        name: String,
        countryCode: String,
        flag: String,
        protocolType: String,
        address: String,
        port: Int,
        rawURI: String,
        subscriptionId: UUID? = nil,
        pingMs: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.countryCode = countryCode
        self.flag = flag
        self.protocolType = protocolType
        self.address = address
        self.port = port
        self.rawURI = rawURI
        self.subscriptionId = subscriptionId
        self.pingMs = pingMs
    }
}
