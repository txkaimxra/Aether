import Combine
import Foundation

enum MockVPNServiceError: LocalizedError {
    case emptyPayload
    case invalidURI

    var errorDescription: String? {
        switch self {
        case .emptyPayload: return L10n.errorEmptyPayload
        case .invalidURI: return L10n.errorInvalidURI
        }
    }
}

/// Strictly for SwiftUI Previews.
final class MockVPNService: VPNServiceProtocol {
    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var stats: TrafficStats = .zero
    @Published private(set) var telemetry: PingTelemetry = .empty
    @Published private(set) var connectionLogs: [ConnectionLogEntry] = MockCatalog.seedLogs()

    var statePublisher: AnyPublisher<ConnectionState, Never> { $state.eraseToAnyPublisher() }
    var statsPublisher: AnyPublisher<TrafficStats, Never> { $stats.eraseToAnyPublisher() }
    var telemetryPublisher: AnyPublisher<PingTelemetry, Never> { $telemetry.eraseToAnyPublisher() }
    var connectionLogsPublisher: AnyPublisher<[ConnectionLogEntry], Never> { $connectionLogs.eraseToAnyPublisher() }
    var errorBannerPublisher: AnyPublisher<String?, Never> { Empty().eraseToAnyPublisher() }

    private var statsTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var connectedNode: ServerNode?
    private var livePingNode: ServerNode?

    func connect(to node: ServerNode) async throws {
        await setState(.connecting)
        try await Task.sleep(nanoseconds: 900_000_000)
        connectedNode = node
        await MainActor.run {
            self.stats = TrafficStats(
                downloadSpeedBytesPerSec: 0,
                uploadSpeedBytesPerSec: 0,
                totalBytes: 0,
                connectedSince: Date()
            )
        }
        await setState(.connected)
        startStatsLoop()
    }

    func disconnect() async throws {
        await setState(.disconnecting)
        statsTask?.cancel()
        statsTask = nil
        try await Task.sleep(nanoseconds: 350_000_000)
        connectedNode = nil
        await MainActor.run {
            self.stats = .zero
        }
        await setState(.disconnected)
    }

    func reloadRoutingConfiguration(for node: ServerNode?) async {}

    func clearConnectionLogs() async {
        await MainActor.run {
            self.connectionLogs = []
        }
    }

    func applyVPNProfileSettings(for node: ServerNode?) async {}

    func startLivePing(for node: ServerNode?) {
        livePingNode = node
        pingTask?.cancel()
        guard let node else {
            telemetry = .empty
            return
        }
        telemetry = seededTelemetry(for: node)
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let node = self.livePingNode else { return }
                let sample = await self.measureLivePing(node: node)
                await MainActor.run {
                    self.appendTelemetry(sample)
                }
                let delay = UInt64.random(in: 1_000_000_000...1_500_000_000)
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    func ping(node: ServerNode) async -> Int? {
        try? await Task.sleep(nanoseconds: UInt64.random(in: 150_000_000...350_000_000))
        if node.address.contains("invalid") { return nil }
        let base: Int
        switch node.countryCode {
        case "NL", "DE", "FI": base = 38
        case "GB", "FR": base = 52
        case "US": base = 118
        case "JP", "SG": base = 164
        default: base = 74
        }
        return max(18, base + Int.random(in: -12...28))
    }

    func fetchSubscription(url: String, userAgent: String?) async throws -> [ServerNode] {
        try await Task.sleep(nanoseconds: 400_000_000)
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MockVPNServiceError.emptyPayload }

        if SubscriptionParser.looksLikeRawURI(trimmed) {
            return try SubscriptionParser.parsePayload(trimmed)
        }

        _ = userAgent
        return MockCatalog.importedNodes(seed: trimmed)
    }

    private func seededTelemetry(for node: ServerNode) -> PingTelemetry {
        let base = node.pingMs ?? 42
        let history = (0..<20).map { index in
            max(16, base + ((index % 5) - 2) * 3)
        }
        return PingTelemetry(
            pingHistory: history,
            pingMs: history.last,
            jitterMs: 4,
            packetLossPercent: 0
        )
    }

    private func measureLivePing(node: ServerNode) async -> Int? {
        try? await Task.sleep(nanoseconds: UInt64.random(in: 40_000_000...120_000_000))
        if Int.random(in: 0...40) == 0 { return nil }
        let base = node.pingMs ?? 48
        return max(16, base + Int.random(in: -7...11))
    }

    @MainActor
    private func appendTelemetry(_ sample: Int?) {
        var history = telemetry.pingHistory
        if let sample {
            history.append(sample)
        } else if let last = history.last {
            history.append(last)
        }
        if history.count > 30 {
            history.removeFirst(history.count - 30)
        }

        let jitter: Int
        if history.count >= 2 {
            let deltas = zip(history.dropFirst(), history).map { abs($0 - $1) }
            jitter = deltas.reduce(0, +) / deltas.count
        } else {
            jitter = 0
        }

        let lost = sample == nil ? 1.0 : 0.0
        let previousLoss = telemetry.packetLossPercent
        let loss = min(8, (previousLoss * 0.82) + (lost * 18))

        telemetry = PingTelemetry(
            pingHistory: history,
            pingMs: sample ?? telemetry.pingMs,
            jitterMs: jitter,
            packetLossPercent: loss
        )
    }

    private func startStatsLoop() {
        statsTask?.cancel()
        statsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await MainActor.run {
                    let down = Double.random(in: 1_800_000...14_500_000)
                    let up = Double.random(in: 220_000...2_400_000)
                    self.stats.downloadSpeedBytesPerSec = down
                    self.stats.uploadSpeedBytesPerSec = up
                    self.stats.totalBytes += UInt64(down + up)
                }
            }
        }
    }

    @MainActor
    private func setState(_ newState: ConnectionState) {
        state = newState
    }
}

enum MockCatalog {
    static let mainSubID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    static let manualSubID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

    static func seedLogs() -> [ConnectionLogEntry] {
        [
            ConnectionLogEntry(domain: "youtube.com", protocolName: "TLS", mark: .proxy, bytes: 1_842_220),
            ConnectionLogEntry(domain: "discord.com", protocolName: "TLS", mark: .proxy, bytes: 420_112),
            ConnectionLogEntry(domain: "online.sberbank.ru", protocolName: "TLS", mark: .direct, bytes: 88_420),
            ConnectionLogEntry(domain: "ozon.ru", protocolName: "TLS", mark: .direct, bytes: 210_004),
            ConnectionLogEntry(domain: "api.github.com", protocolName: "HTTPS", mark: .proxy, bytes: 64_880),
            ConnectionLogEntry(domain: "captive.apple.com", protocolName: "HTTP", mark: .direct, bytes: 1_204)
        ]
    }

    static func seedSubscriptions() -> [Subscription] {
        [
            Subscription(
                id: mainSubID,
                name: "Main Sub",
                url: "https://example.invalid/sub/main",
                customUserAgent: "Happ/1.0",
                lastUpdated: Date().addingTimeInterval(-1800),
                autoUpdate: true
            ),
            Subscription(
                id: manualSubID,
                name: L10n.manualKeysGroup,
                url: "",
                customUserAgent: nil,
                lastUpdated: Date().addingTimeInterval(-8600),
                autoUpdate: false
            )
        ]
    }

    static func seedNodes() -> [ServerNode] {
        [
            node("Amsterdam, NL", "NL", "🇳🇱", "VLESS • Reality", "ams-01.example.net", 443, mainSubID, 42),
            node("Frankfurt, DE", "DE", "🇩🇪", "VLESS • Reality", "fra-02.example.net", 443, mainSubID, 51),
            node("Helsinki, FI", "FI", "🇫🇮", "VLESS • WS", "hel-01.example.net", 443, mainSubID, 47),
            node("London, UK", "GB", "🇬🇧", "VLESS • gRPC", "lon-03.example.net", 443, mainSubID, 63),
            node("Paris, FR", "FR", "🇫🇷", "Trojan", "par-01.example.net", 443, mainSubID, 71),
            node("New York, US", "US", "🇺🇸", "VLESS • Reality", "nyc-01.example.net", 443, mainSubID, 124),
            node("Tokyo, JP", "JP", "🇯🇵", "Hysteria2", "nrt-01.example.net", 443, mainSubID, 178),
            node("Singapore, SG", "SG", "🇸🇬", "VLESS • WS", "sin-02.example.net", 443, mainSubID, 169)
        ]
    }

    static func importedNodes(seed: String) -> [ServerNode] {
        let suffix = String(seed.suffix(4))
        return [
            node("Imported \(suffix) • NL", "NL", "🇳🇱", "VLESS • Reality", "imp-nl.example.net", 443, nil, nil),
            node("Imported \(suffix) • DE", "DE", "🇩🇪", "VLESS • WS", "imp-de.example.net", 443, nil, nil),
            node("Imported \(suffix) • US", "US", "🇺🇸", "VLESS • gRPC", "imp-us.example.net", 443, nil, nil)
        ]
    }

    private static func node(
        _ name: String,
        _ code: String,
        _ flag: String,
        _ proto: String,
        _ address: String,
        _ port: Int,
        _ sub: UUID?,
        _ ping: Int?
    ) -> ServerNode {
        ServerNode(
            name: name,
            countryCode: code,
            flag: flag,
            protocolType: proto,
            address: address,
            port: port,
            rawURI: "vless://00000000-0000-0000-0000-000000000000@\(address):\(port)?security=reality#\(name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name)",
            subscriptionId: sub,
            pingMs: ping
        )
    }
}
