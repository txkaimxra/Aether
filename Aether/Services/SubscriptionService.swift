import Foundation

enum SubscriptionServiceError: LocalizedError {
    case invalidURL
    case emptyPayload
    case invalidURI
    case httpStatus(Int)
    case networkFailure

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L10n.errorInvalidURL
        case .emptyPayload:
            return L10n.errorEmptyPayload
        case .invalidURI:
            return L10n.errorInvalidURI
        case .httpStatus(let code):
            return L10n.errorHTTPStatus(code)
        case .networkFailure:
            return L10n.errorNetworkUnavailable
        }
    }
}

final class SubscriptionService {
    static let shared = SubscriptionService()

    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func fetchNodes(from input: String, userAgent: String?) async throws -> [ServerNode] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SubscriptionServiceError.emptyPayload
        }

        // Direct URI or multi-line URI list
        if SubscriptionParser.looksLikeRawURI(trimmed) {
            do {
                return try SubscriptionParser.parsePayload(trimmed)
            } catch {
                throw SubscriptionServiceError.invalidURI
            }
        }

        // Remote subscription URL
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw SubscriptionServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let effectiveUA = userAgent?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let effectiveUA, !effectiveUA.isEmpty {
            request.setValue(effectiveUA, forHTTPHeaderField: "User-Agent")
        } else {
            request.setValue("Aether/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SubscriptionServiceError.networkFailure
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SubscriptionServiceError.httpStatus(http.statusCode)
        }

        guard let body = String(data: data, encoding: .utf8), !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SubscriptionServiceError.emptyPayload
        }

        do {
            return try SubscriptionParser.parsePayload(body)
        } catch {
            throw SubscriptionServiceError.emptyPayload
        }
    }

    // MARK: - App Groups Persistence

    func loadSubscriptions() -> [Subscription] {
        guard let data = try? Data(contentsOf: AppGroup.subscriptionsFileURL),
              let items = try? decoder.decode([Subscription].self, from: data) else {
            return []
        }
        return items
    }

    func saveSubscriptions(_ subscriptions: [Subscription]) {
        guard let data = try? encoder.encode(subscriptions) else { return }
        try? data.write(to: AppGroup.subscriptionsFileURL, options: .atomic)
    }

    func loadNodes() -> [ServerNode] {
        guard let data = try? Data(contentsOf: AppGroup.nodesFileURL),
              let items = try? decoder.decode([ServerNode].self, from: data) else {
            return []
        }
        return items
    }

    func saveNodes(_ nodes: [ServerNode]) {
        guard let data = try? encoder.encode(nodes) else { return }
        try? data.write(to: AppGroup.nodesFileURL, options: .atomic)
    }

    func loadSelectedServerID() -> UUID? {
        guard let raw = AppGroup.defaults.string(forKey: AppGroup.selectedServerIDKey) else {
            return nil
        }
        return UUID(uuidString: raw)
    }

    func saveSelectedServerID(_ id: UUID?) {
        if let id {
            AppGroup.defaults.set(id.uuidString, forKey: AppGroup.selectedServerIDKey)
        } else {
            AppGroup.defaults.removeObject(forKey: AppGroup.selectedServerIDKey)
        }
    }

    func loadSelectedServerURI() -> String? {
        AppGroup.defaults.string(forKey: "selectedServerURI")
    }

    func saveSelectedServerURI(_ uri: String?) {
        if let uri, !uri.isEmpty {
            AppGroup.defaults.set(uri, forKey: "selectedServerURI")
        } else {
            AppGroup.defaults.removeObject(forKey: "selectedServerURI")
        }
    }

    func loadFavoriteServerIDs() -> Set<UUID> {
        let raw = AppGroup.defaults.stringArray(forKey: "favoriteServerIDs") ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    func saveFavoriteServerIDs(_ ids: Set<UUID>) {
        let raw = ids.map(\.uuidString).sorted()
        AppGroup.defaults.set(raw, forKey: "favoriteServerIDs")
    }

    func saveActiveNode(_ node: ServerNode) {
        guard let data = try? encoder.encode(node) else { return }
        try? data.write(to: AppGroup.activeNodeFileURL, options: .atomic)
    }

    func loadActiveNode() -> ServerNode? {
        guard let data = try? Data(contentsOf: AppGroup.activeNodeFileURL),
              let node = try? decoder.decode(ServerNode.self, from: data) else {
            return nil
        }
        return node
    }
}
