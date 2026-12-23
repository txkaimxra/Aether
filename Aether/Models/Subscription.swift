import Foundation

struct Subscription: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var url: String
    var customUserAgent: String?
    var lastUpdated: Date?
    var autoUpdate: Bool

    init(
        id: UUID = UUID(),
        name: String,
        url: String,
        customUserAgent: String? = nil,
        lastUpdated: Date? = nil,
        autoUpdate: Bool = true
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.customUserAgent = customUserAgent
        self.lastUpdated = lastUpdated
        self.autoUpdate = autoUpdate
    }
}
