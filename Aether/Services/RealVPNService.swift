import Combine
import Foundation
import Network
import NetworkExtension

enum RealVPNServiceError: LocalizedError {
    case configBuildFailed
    case permissionDenied
    case tunnelStartFailed(String)
    case connectionTimeout
    case simulatorUnsupported

    var errorDescription: String? {
        switch self {
        case .configBuildFailed:
            return L10n.errorConfigBuildFailed
        case .permissionDenied:
            return L10n.errorVPNPermissionDenied
        case .tunnelStartFailed(let detail):
            return "\(L10n.errorTunnelStartFailed): \(detail)"
        case .connectionTimeout:
            return L10n.errorConnectionTimeout
        case .simulatorUnsupported:
            return L10n.errorSimulatorUnsupported
        }
    }
}

final class RealVPNService: VPNServiceProtocol {
    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var stats: TrafficStats = .zero
    @Published private(set) var telemetry: PingTelemetry = .empty
    @Published private(set) var connectionLogs: [ConnectionLogEntry] = []

    private let errorBannerSubject = PassthroughSubject<String?, Never>()

    var statePublisher: AnyPublisher<ConnectionState, Never> { $state.eraseToAnyPublisher() }
    var statsPublisher: AnyPublisher<TrafficStats, Never> { $stats.eraseToAnyPublisher() }
    var telemetryPublisher: AnyPublisher<PingTelemetry, Never> { $telemetry.eraseToAnyPublisher() }
    var connectionLogsPublisher: AnyPublisher<[ConnectionLogEntry], Never> { $connectionLogs.eraseToAnyPublisher() }
    var errorBannerPublisher: AnyPublisher<String?, Never> { errorBannerSubject.eraseToAnyPublisher() }

    private let subscriptionService: SubscriptionService
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private static let connectionTimeoutNanoseconds: UInt64 = 12_000_000_000

    private var manager: NETunnelProviderManager?
    private var statusCancellable: AnyCancellable?
    private var pollingTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var connectionWatchdogTask: Task<Void, Never>?
    private var livePingNode: ServerNode?
    private var connectedNode: ServerNode?
    private var recentAttempts: [Bool] = []
    private var userInitiatedDisconnect = false

    private let pathMonitorQueue = DispatchQueue(label: "\(AppGroup.mainBundleIdentifier).appPathMonitor", qos: .utility)
    private let pathMonitor = NWPathMonitor()
    private var lastAppInterfaceKey: String?

    init(subscriptionService: SubscriptionService = .shared) {
        self.subscriptionService = subscriptionService
        observeVPNStatus()
        startAppNetworkMonitor()
        Task {
            await loadExistingManager()
        }
    }

    deinit {
        pollingTask?.cancel()
        pingTask?.cancel()
        connectionWatchdogTask?.cancel()
        pathMonitor.pathUpdateHandler = nil
        pathMonitor.cancel()
    }

    // MARK: - Connection Control

    func connect(to node: ServerNode) async throws {
        #if targetEnvironment(simulator)
        throw RealVPNServiceError.simulatorUnsupported
        #else
        userInitiatedDisconnect = false
        await MainActor.run {
            self.state = .connecting
            self.startConnectionWatchdog()
        }

        let settings = TunnelSettingsSnapshot.load()
        let configJSON: String
        do {
            configJSON = try SingBoxConfigBuilder.buildJSON(for: node, settings: settings)
        } catch {
            await MainActor.run {
                self.cancelConnectionWatchdog()
                self.state = .disconnected
                self.errorBannerSubject.send(RealVPNServiceError.configBuildFailed.localizedDescription)
            }
            throw RealVPNServiceError.configBuildFailed
        }

        do {
            try configJSON.write(to: AppGroup.activeConfigURL, atomically: true, encoding: .utf8)
            subscriptionService.saveActiveNode(node)
        } catch {
            await MainActor.run {
                self.cancelConnectionWatchdog()
                self.state = .disconnected
                self.errorBannerSubject.send(error.localizedDescription)
            }
            throw error
        }

        let activeManager: NETunnelProviderManager
        do {
            activeManager = try await prepareManager(node: node, configJSON: configJSON, settings: settings)
        } catch {
            await MainActor.run {
                self.cancelConnectionWatchdog()
                self.state = .disconnected
                self.errorBannerSubject.send(error.localizedDescription)
            }
            throw error
        }

        self.manager = activeManager
        self.connectedNode = node

        guard let session = activeManager.connection as? NETunnelProviderSession else {
            await MainActor.run {
                self.cancelConnectionWatchdog()
                self.state = .disconnected
            }
            throw RealVPNServiceError.tunnelStartFailed("Invalid session")
        }

        do {
            try session.startVPNTunnel(options: ["config": configJSON as NSString])
        } catch {
            await disableOnDemandIfNeeded(for: activeManager)
            await MainActor.run {
                self.cancelConnectionWatchdog()
                self.state = .disconnected
                self.errorBannerSubject.send(RealVPNServiceError.tunnelStartFailed(error.localizedDescription).localizedDescription)
            }
            throw RealVPNServiceError.tunnelStartFailed(error.localizedDescription)
        }
        #endif
    }

    func disconnect() async throws {
        #if targetEnvironment(simulator)
        await MainActor.run {
            self.cancelConnectionWatchdog()
            self.state = .disconnected
            self.stats = .zero
        }
        #else
        userInitiatedDisconnect = true
        await MainActor.run {
            self.cancelConnectionWatchdog()
            self.stopTunnelPolling()
            if self.state == .connected {
                self.state = .disconnecting
            }
        }

        if manager == nil {
            await loadExistingManager()
        }

        guard let manager else {
            await MainActor.run {
                self.state = .disconnected
                self.stats = .zero
            }
            return
        }

        // Disable On-Demand before stopping so iOS does not force-loop a cancelled/disconnected tunnel
        await disableOnDemandIfNeeded(for: manager)

        manager.connection.stopVPNTunnel()
        connectedNode = nil

        // If aborting from .connecting/.reasserting, iOS may already be transitioning or slow to fire NEVPNStatusDidChange;
        // ensure UI unblocks immediately to .disconnected.
        let currentStatus = manager.connection.status
        if currentStatus == .connecting || currentStatus == .reasserting || currentStatus == .disconnected || currentStatus == .invalid {
            await MainActor.run {
                self.stats = .zero
                self.state = .disconnected
            }
        }
        #endif
    }

    func reloadRoutingConfiguration(for node: ServerNode?) async {
        let targetNode = node ?? connectedNode ?? subscriptionService.loadActiveNode()
        guard let targetNode else { return }

        let settings = TunnelSettingsSnapshot.load()
        guard let configJSON = try? SingBoxConfigBuilder.buildJSON(for: targetNode, settings: settings) else {
            return
        }
        try? configJSON.write(to: AppGroup.activeConfigURL, atomically: true, encoding: .utf8)
        subscriptionService.saveActiveNode(targetNode)

        guard state == .connected, let session = manager?.connection as? NETunnelProviderSession else {
            await applyVPNProfileSettings(for: targetNode)
            return
        }

        _ = await sendIPC(.reloadConfig, session: session)
    }

    func applyVPNProfileSettings(for node: ServerNode?) async {
        #if !targetEnvironment(simulator)
        let targetNode = node ?? connectedNode ?? subscriptionService.loadActiveNode()
        let settings = TunnelSettingsSnapshot.load()
        let configJSON: String? = targetNode.flatMap {
            try? SingBoxConfigBuilder.buildJSON(for: $0, settings: settings)
        }
        if let configJSON {
            try? configJSON.write(to: AppGroup.activeConfigURL, atomically: true, encoding: .utf8)
        }
        if let targetNode {
            subscriptionService.saveActiveNode(targetNode)
        }

        let existing: NETunnelProviderManager?
        if let current = manager {
            existing = current
        } else {
            existing = (try? await loadAllManagers())?.first(where: isAetherManager)
        }
        guard let existing else {
            return
        }
        configure(manager: existing, node: targetNode, configJSON: configJSON, settings: settings)
        try? await saveManagerPreferences(existing)
        try? await loadManagerPreferences(existing)
        self.manager = existing
        #endif
    }

    func clearConnectionLogs() async {
        await MainActor.run {
            self.connectionLogs = []
        }
        try? FileManager.default.removeItem(at: AppGroup.connectionsSnapshotURL)
        if let session = manager?.connection as? NETunnelProviderSession, state == .connected {
            _ = await sendIPC(.clearConnections, session: session)
        }
    }

    // MARK: - Connection Watchdog (12s Timeout)

    @MainActor
    private func startConnectionWatchdog() {
        connectionWatchdogTask?.cancel()
        connectionWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.connectionTimeoutNanoseconds)
            guard !Task.isCancelled, let self else { return }

            let stillConnecting: Bool = {
                if case .connecting = self.state { return true }
                if let status = self.manager?.connection.status,
                   status == .connecting || status == .reasserting {
                    return true
                }
                return false
            }()
            guard stillConnecting else { return }

            self.stopTunnelPolling()
            if let manager = self.manager {
                await self.disableOnDemandIfNeeded(for: manager)
                manager.connection.stopVPNTunnel()
            }
            self.connectedNode = nil
            self.stats = .zero
            self.state = .disconnected
            self.errorBannerSubject.send(L10n.errorConnectionTimeout)
            self.connectionWatchdogTask = nil
        }
    }

    @MainActor
    private func cancelConnectionWatchdog() {
        connectionWatchdogTask?.cancel()
        connectionWatchdogTask = nil
    }

    private func disableOnDemandIfNeeded(for manager: NETunnelProviderManager) async {
        if manager.isOnDemandEnabled {
            manager.isOnDemandEnabled = false
            try? await saveManagerPreferences(manager)
        }
    }

    // MARK: - Subscriptions

    func fetchSubscription(url: String, userAgent: String?) async throws -> [ServerNode] {
        try await subscriptionService.fetchNodes(from: url, userAgent: userAgent)
    }

    // MARK: - Ping & Live Telemetry

    func ping(node: ServerNode) async -> Int? {
        let settings = TunnelSettingsSnapshot.load()
        if settings.truePingEnabled, state == .connected, connectedNode?.id == node.id {
            if let httpLatency = await measureTruePing(urlString: settings.truePingURL) {
                return httpLatency
            }
        }
        return await PingProbe.measureTCP(host: node.address, port: node.port, timeout: 3.0)
    }

    func startLivePing(for node: ServerNode?) {
        livePingNode = node
        pingTask?.cancel()
        recentAttempts.removeAll()

        guard let node else {
            Task { @MainActor in
                self.telemetry = .empty
            }
            return
        }

        Task { @MainActor in
            self.telemetry = PingTelemetry(
                pingHistory: node.pingMs.map { [$0] } ?? [],
                pingMs: node.pingMs,
                jitterMs: 0,
                packetLossPercent: 0
            )
        }

        launchLivePingLoop()
    }

    private func launchLivePingLoop() {
        pingTask?.cancel()
        guard livePingNode != nil else { return }

        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let target = self.livePingNode else { return }
                let settings = TunnelSettingsSnapshot.load()
                let sample: Int?
                if settings.truePingEnabled {
                    sample = await self.measureTruePing(urlString: settings.truePingURL)
                } else {
                    sample = await PingProbe.measureTCP(host: target.address, port: target.port, timeout: 3.0)
                }

                guard !Task.isCancelled else { return }
                await self.recordPingSample(sample)
                try? await Task.sleep(nanoseconds: 1_800_000_000)
            }
        }
    }

    private func startAppNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let primary = path.availableInterfaces.first(where: { path.usesInterfaceType($0.type) })
                ?? path.availableInterfaces.first
            let key: String
            if path.status == .satisfied, let primary {
                key = "\(primary.name):\(primary.index)"
            } else {
                key = "unsatisfied"
            }

            let previous = self.lastAppInterfaceKey
            self.lastAppInterfaceKey = key

            if previous != nil, previous != key, path.status == .satisfied {
                // Network switched (e.g. Wi-Fi <-> Cellular): cancel stale in-flight probes and reset recent loss window
                Task { @MainActor in
                    self.recentAttempts.removeAll()
                    self.launchLivePingLoop()
                }
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    private func measureTruePing(urlString: String) async -> Int? {
        if state == .connected, let session = manager?.connection as? NETunnelProviderSession,
           let responseData = await sendIPC(.pingURL(urlString), session: session),
           let decoded = try? decoder.decode(TunnelPingResponse.self, from: responseData) {
            return decoded.latencyMs
        }
        return await PingProbe.measureHTTP204(urlString: urlString, timeout: 3.0)
    }

    @MainActor
    private func recordPingSample(_ sample: Int?) {
        recentAttempts.append(sample != nil)
        if recentAttempts.count > 20 {
            recentAttempts.removeFirst(recentAttempts.count - 20)
        }

        var history = telemetry.pingHistory
        if let sample {
            history.append(sample)
            if history.count > 30 {
                history.removeFirst(history.count - 30)
            }
        }

        let jitter: Int
        if history.count >= 2 {
            let deltas = zip(history.dropFirst(), history).map { abs($0 - $1) }
            jitter = deltas.reduce(0, +) / max(deltas.count, 1)
        } else {
            jitter = 0
        }

        let failures = recentAttempts.filter { !$0 }.count
        let lossPercent = recentAttempts.isEmpty ? 0 : (Double(failures) / Double(recentAttempts.count)) * 100.0

        telemetry = PingTelemetry(
            pingHistory: history,
            pingMs: sample ?? (lossPercent >= 100 ? nil : telemetry.pingMs),
            jitterMs: jitter,
            packetLossPercent: lossPercent
        )
    }

    // MARK: - NETunnelProviderManager Helpers

    private func isAetherManager(_ candidate: NETunnelProviderManager) -> Bool {
        (candidate.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == AppGroup.tunnelBundleIdentifier
    }

    private func loadExistingManager() async {
        #if !targetEnvironment(simulator)
        guard let managers = try? await loadAllManagers(),
              let existing = managers.first(where: isAetherManager) else {
            return
        }
        self.manager = existing
        await syncStatus(from: existing.connection)
        #endif
    }

    private func prepareManager(
        node: ServerNode,
        configJSON: String,
        settings: TunnelSettingsSnapshot
    ) async throws -> NETunnelProviderManager {
        let managers = (try? await loadAllManagers()) ?? []
        let target = managers.first(where: isAetherManager) ?? NETunnelProviderManager()
        configure(manager: target, node: node, configJSON: configJSON, settings: settings)

        do {
            try await saveManagerPreferences(target)
            try await loadManagerPreferences(target)
        } catch let neError as NEVPNError where neError.code == .configurationReadWriteFailed {
            throw RealVPNServiceError.permissionDenied
        } catch {
            throw RealVPNServiceError.tunnelStartFailed(error.localizedDescription)
        }

        return target
    }

    private func configure(
        manager: NETunnelProviderManager,
        node: ServerNode?,
        configJSON: String?,
        settings: TunnelSettingsSnapshot
    ) {
        let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppGroup.tunnelBundleIdentifier
        proto.serverAddress = node?.address ?? "Aether"
        // Strictly false by default; true ONLY when user explicitly enables Kill Switch
        proto.includeAllNetworks = settings.killSwitch
        proto.excludeLocalNetworks = settings.bypassLAN

        var providerConfig = proto.providerConfiguration ?? [:]
        if let configJSON {
            providerConfig["config"] = configJSON
        }
        if let node {
            providerConfig["nodeId"] = node.id.uuidString
        }
        proto.providerConfiguration = providerConfig

        manager.protocolConfiguration = proto
        manager.localizedDescription = "Aether"
        manager.isEnabled = true

        if settings.onDemandEnabled {
            var rules: [NEOnDemandRule] = []
            if settings.autoConnectCellular {
                let cellularRule = NEOnDemandRuleConnect()
                cellularRule.interfaceTypeMatch = .cellular
                rules.append(cellularRule)
            }
            if settings.autoConnectUntrustedWiFi {
                let wifiRule = NEOnDemandRuleConnect()
                wifiRule.interfaceTypeMatch = .wiFi
                rules.append(wifiRule)
            }
            if rules.isEmpty {
                let anyRule = NEOnDemandRuleConnect()
                anyRule.interfaceTypeMatch = .any
                rules.append(anyRule)
            }
            manager.onDemandRules = rules
            manager.isOnDemandEnabled = true
        } else {
            manager.isOnDemandEnabled = false
            manager.onDemandRules = []
        }
    }

    private func loadAllManagers() async throws -> [NETunnelProviderManager] {
        try await withCheckedThrowingContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: managers ?? [])
                }
            }
        }
    }

    private func saveManagerPreferences(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.saveToPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private func loadManagerPreferences(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.loadFromPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    // MARK: - Status Observation & IPC Polling

    private func observeVPNStatus() {
        statusCancellable = NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)
            .sink { [weak self] notification in
                guard let self, let connection = notification.object as? NEVPNConnection else { return }
                Task {
                    await self.syncStatus(from: connection)
                }
            }
    }

    @MainActor
    private func syncStatus(from connection: NEVPNConnection) {
        switch connection.status {
        case .connected:
            userInitiatedDisconnect = false
            cancelConnectionWatchdog()
            state = .connected
            if stats.connectedSince == nil {
                stats.connectedSince = connection.connectedDate ?? Date()
            }
            startTunnelPolling()
            // Kick fresh pings right after tunnel stabilizes
            recentAttempts.removeAll()
            launchLivePingLoop()

        case .connecting, .reasserting:
            if userInitiatedDisconnect {
                // User already requested cancel/disconnect; ensure we don't bounce back to .connecting
                connection.stopVPNTunnel()
                return
            }
            state = .connecting
            if connectionWatchdogTask == nil {
                startConnectionWatchdog()
            }

        case .disconnecting:
            cancelConnectionWatchdog()
            state = .disconnecting
            stopTunnelPolling()

        case .disconnected, .invalid:
            cancelConnectionWatchdog()
            stopTunnelPolling()
            stats = .zero
            let wasConnecting = (state == .connecting)
            state = .disconnected

            if !userInitiatedDisconnect, wasConnecting,
               let lastError = readSharedStatsSnapshot()?.lastError, !lastError.isEmpty {
                errorBannerSubject.send(lastError)
                if let manager {
                    Task { await self.disableOnDemandIfNeeded(for: manager) }
                }
            }
            userInitiatedDisconnect = false

        @unknown default:
            cancelConnectionWatchdog()
            state = .disconnected
        }
    }

    private func startTunnelPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollTunnelTelemetry()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func stopTunnelPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func pollTunnelTelemetry() async {
        let session = manager?.connection as? NETunnelProviderSession

        var statsSnapshot: TunnelStatsSnapshot?
        if let session, let data = await sendIPC(.getStats, session: session) {
            statsSnapshot = try? decoder.decode(TunnelStatsSnapshot.self, from: data)
        }
        if statsSnapshot == nil {
            statsSnapshot = readSharedStatsSnapshot()
        }

        var connSnapshot: TunnelConnectionsSnapshot?
        if let session, let data = await sendIPC(.getConnections, session: session) {
            connSnapshot = try? decoder.decode(TunnelConnectionsSnapshot.self, from: data)
        }
        if connSnapshot == nil {
            connSnapshot = readSharedConnectionsSnapshot()
        }

        await MainActor.run {
            if let snap = statsSnapshot {
                self.stats = TrafficStats(
                    downloadSpeedBytesPerSec: snap.downloadSpeedBytesPerSec,
                    uploadSpeedBytesPerSec: snap.uploadSpeedBytesPerSec,
                    totalBytes: snap.totalBytes,
                    connectedSince: snap.connectedSince ?? self.stats.connectedSince ?? self.manager?.connection.connectedDate ?? Date()
                )
            }
            if let conns = connSnapshot {
                self.connectionLogs = conns.entries
            }
        }
    }

    private func sendIPC(_ request: TunnelIPCRequest, session: NETunnelProviderSession) async -> Data? {
        guard let payload = try? encoder.encode(request) else { return nil }
        return await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(payload) { response in
                    continuation.resume(returning: response)
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    private func readSharedStatsSnapshot() -> TunnelStatsSnapshot? {
        guard let data = try? Data(contentsOf: AppGroup.statsSnapshotURL) else { return nil }
        return try? decoder.decode(TunnelStatsSnapshot.self, from: data)
    }

    private func readSharedConnectionsSnapshot() -> TunnelConnectionsSnapshot? {
        guard let data = try? Data(contentsOf: AppGroup.connectionsSnapshotURL) else { return nil }
        return try? decoder.decode(TunnelConnectionsSnapshot.self, from: data)
    }
}
