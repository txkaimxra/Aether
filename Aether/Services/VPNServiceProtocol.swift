import Combine
import Foundation

protocol VPNServiceProtocol: AnyObject {
    var state: ConnectionState { get }
    var stats: TrafficStats { get }
    var telemetry: PingTelemetry { get }
    var connectionLogs: [ConnectionLogEntry] { get }

    var statePublisher: AnyPublisher<ConnectionState, Never> { get }
    var statsPublisher: AnyPublisher<TrafficStats, Never> { get }
    var telemetryPublisher: AnyPublisher<PingTelemetry, Never> { get }
    var connectionLogsPublisher: AnyPublisher<[ConnectionLogEntry], Never> { get }
    var errorBannerPublisher: AnyPublisher<String?, Never> { get }

    func connect(to node: ServerNode) async throws
    func disconnect() async throws
    func ping(node: ServerNode) async -> Int?
    func startLivePing(for node: ServerNode?)
    func fetchSubscription(url: String, userAgent: String?) async throws -> [ServerNode]
    func reloadRoutingConfiguration(for node: ServerNode?) async
    func clearConnectionLogs() async
    func applyVPNProfileSettings(for node: ServerNode?) async
}
