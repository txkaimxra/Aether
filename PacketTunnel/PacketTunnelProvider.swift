import Foundation
import Network
import NetworkExtension
import os

#if canImport(Libbox)
import Libbox
#endif

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let logger = Logger(subsystem: AppGroup.tunnelBundleIdentifier, category: "PacketTunnel")
    private let stateLock = NSLock()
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

    private var statsSnapshot = TunnelStatsSnapshot.zero
    private var connectionsBuffer: [ConnectionLogEntry] = []
    private var connectedSince: Date?

    #if canImport(Libbox)
    private var commandServer: LibboxCommandServer?
    private var boxService: LibboxBoxService?
    private var platformInterface: AetherPlatformInterface?
    private var statusClient: LibboxCommandClient?
    private var connectionsClient: LibboxCommandClient?
    private var telemetryBridge: TunnelTelemetryBridge?
    #endif

    override func startTunnel(options: [String: NSObject]? = nil) async throws {
        let configJSON = try resolveConfigJSON(options: options)

        #if canImport(Libbox)
        LibboxClearServiceError()

        let setupOptions = LibboxSetupOptions()
        setupOptions.basePath = AppGroup.containerURL.path
        setupOptions.workingPath = AppGroup.workingDirectory.path
        setupOptions.tempPath = AppGroup.tempDirectory.path

        var setupError: NSError?
        LibboxSetup(setupOptions, &setupError)
        if let setupError {
            recordFatalError("LibboxSetup failed: \(setupError.localizedDescription)")
            throw setupError
        }

        var stderrError: NSError?
        LibboxRedirectStderr(AppGroup.tempDirectory.appendingPathComponent("stderr.log").path, &stderrError)
        LibboxSetMemoryLimit(true)

        let platform = AetherPlatformInterface(provider: self)
        self.platformInterface = platform

        if let server = LibboxNewCommandServer(platform, 200) {
            do {
                try server.start()
                self.commandServer = server
            } catch {
                logger.error("CommandServer start error: \(error.localizedDescription, privacy: .public)")
            }
        }

        try startBoxService(with: configJSON)
        #else
        throw NSError(
            domain: AppGroup.tunnelBundleIdentifier,
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "Libbox framework is unavailable on this architecture"]
        )
        #endif
    }

    override func stopTunnel(with reason: NEProviderStopReason) async {
        logger.info("Stopping tunnel, reason: \(reason.rawValue)")
        #if canImport(Libbox)
        stopTelemetryClients()
        stopBoxService()
        if let server = commandServer {
            try? await Task.sleep(nanoseconds: 80_000_000)
            try? server.close()
            commandServer = nil
        }
        #endif

        stateLock.lock()
        connectedSince = nil
        statsSnapshot = .zero
        stateLock.unlock()
        persistStatsSnapshot()
    }

    override func sleep() async {
        #if canImport(Libbox)
        boxService?.pause()
        #endif
    }

    override func wake() {
        #if canImport(Libbox)
        boxService?.wake()
        #endif
    }

    override func handleAppMessage(_ messageData: Data) async -> Data? {
        guard let request = try? decoder.decode(TunnelIPCRequest.self, from: messageData) else {
            return nil
        }

        switch request {
        case .getStats:
            let snapshot = currentStatsSnapshot()
            return try? encoder.encode(snapshot)

        case .getConnections:
            let snapshot = TunnelConnectionsSnapshot(entries: currentConnections())
            return try? encoder.encode(snapshot)

        case .clearConnections:
            stateLock.lock()
            connectionsBuffer.removeAll()
            stateLock.unlock()
            persistConnectionsSnapshot()
            return try? encoder.encode(TunnelAckResponse(ok: true, error: nil))

        case .reloadConfig:
            do {
                try await reloadRunningService()
                return try? encoder.encode(TunnelAckResponse(ok: true, error: nil))
            } catch {
                return try? encoder.encode(TunnelAckResponse(ok: false, error: error.localizedDescription))
            }

        case .pingURL(let urlString):
            let latency = await measureHTTP204(urlString: urlString)
            return try? encoder.encode(TunnelPingResponse(latencyMs: latency, error: latency == nil ? "Timeout" : nil))
        }
    }

    // MARK: - Config Resolution

    private func resolveConfigJSON(options: [String: NSObject]?) throws -> String {
        if let fromOptions = options?["config"] as? String, !fromOptions.isEmpty {
            return fromOptions
        }
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let fromProto = proto.providerConfiguration?["config"] as? String,
           !fromProto.isEmpty {
            return fromProto
        }
        if let fromFile = try? String(contentsOf: AppGroup.activeConfigURL, encoding: .utf8),
           !fromFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fromFile
        }
        // On-Demand start fallback: rebuild from persisted active node + current settings
        if let nodeData = try? Data(contentsOf: AppGroup.activeNodeFileURL),
           let node = try? decoder.decode(ServerNode.self, from: nodeData) {
            let settings = TunnelSettingsSnapshot.load()
            return try SingBoxConfigBuilder.buildJSON(for: node, settings: settings)
        }
        throw NSError(
            domain: AppGroup.tunnelBundleIdentifier,
            code: 404,
            userInfo: [NSLocalizedDescriptionKey: "Missing sing-box configuration"]
        )
    }

    #if canImport(Libbox)
    private func startBoxService(with configJSON: String) throws {
        guard let platformInterface else {
            throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing platform interface"])
        }

        var createError: NSError?
        guard let service = LibboxNewService(configJSON, platformInterface, &createError) else {
            let err = createError ?? NSError(domain: AppGroup.tunnelBundleIdentifier, code: 2, userInfo: [NSLocalizedDescriptionKey: "LibboxNewService returned nil"])
            recordFatalError("Create service error: \(err.localizedDescription)")
            throw err
        }
        if let createError {
            recordFatalError("Create service error: \(createError.localizedDescription)")
            throw createError
        }

        do {
            try service.start()
        } catch {
            recordFatalError("Start service error: \(error.localizedDescription)")
            throw error
        }

        boxService = service
        commandServer?.setService(service)

        let now = Date()
        stateLock.lock()
        connectedSince = now
        statsSnapshot = TunnelStatsSnapshot(
            downloadSpeedBytesPerSec: 0,
            uploadSpeedBytesPerSec: 0,
            totalBytes: 0,
            connectedSince: now,
            lastError: nil
        )
        stateLock.unlock()
        persistStatsSnapshot()

        startTelemetryClients()
    }

    private func stopBoxService() {
        if let service = boxService {
            do {
                try service.close()
            } catch {
                logger.error("Close service error: \(error.localizedDescription, privacy: .public)")
            }
            boxService = nil
            commandServer?.setService(nil)
        }
        platformInterface?.reset()
    }

    func reloadRunningService() async throws {
        reasserting = true
        defer { reasserting = false }

        stopTelemetryClients()
        stopBoxService()
        commandServer?.resetLog()

        let configJSON: String
        if let fromFile = try? String(contentsOf: AppGroup.activeConfigURL, encoding: .utf8),
           !fromFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            configJSON = fromFile
        } else {
            configJSON = try resolveConfigJSON(options: nil)
        }

        try startBoxService(with: configJSON)
    }

    func handleNetworkInterfaceChanged(interfaceName: String, interfaceIndex: Int32) {
        logger.info("Default interface changed -> \(interfaceName, privacy: .public) (index: \(interfaceIndex))")
        boxService?.resetNetwork()
    }

    func postServiceClose() {
        boxService = nil
    }

    func writeLogMessage(_ message: String) {
        commandServer?.writeMessage(message)
        logger.debug("\(message, privacy: .public)")
    }

    private func startTelemetryClients() {
        stopTelemetryClients()
        let bridge = TunnelTelemetryBridge(provider: self)
        self.telemetryBridge = bridge

        let statusOptions = LibboxCommandClientOptions()
        statusOptions.command = LibboxCommandStatus
        statusOptions.statusInterval = Int64(NSEC_PER_SEC)

        let connOptions = LibboxCommandClientOptions()
        connOptions.command = LibboxCommandConnections
        connOptions.statusInterval = Int64(NSEC_PER_SEC)

        let sClient = LibboxNewCommandClient(bridge, statusOptions)
        let cClient = LibboxNewCommandClient(bridge, connOptions)
        self.statusClient = sClient
        self.connectionsClient = cClient

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35) {
            try? sClient?.connect()
            try? cClient?.connect()
        }
    }

    private func stopTelemetryClients() {
        try? statusClient?.disconnect()
        try? connectionsClient?.disconnect()
        statusClient = nil
        connectionsClient = nil
        telemetryBridge = nil
    }

    fileprivate func updateStatus(downlink: Int64, uplink: Int64, downlinkTotal: Int64, uplinkTotal: Int64) {
        stateLock.lock()
        let since = connectedSince ?? Date()
        statsSnapshot = TunnelStatsSnapshot(
            downloadSpeedBytesPerSec: Double(max(0, downlink)),
            uploadSpeedBytesPerSec: Double(max(0, uplink)),
            totalBytes: UInt64(max(0, downlinkTotal + uplinkTotal)),
            connectedSince: since,
            lastError: nil
        )
        stateLock.unlock()
        persistStatsSnapshot()
    }

    fileprivate func updateConnections(_ entries: [ConnectionLogEntry]) {
        stateLock.lock()
        var merged = entries
        var seen = Set(entries.map { "\($0.domain)|\($0.protocolName)|\($0.mark.rawValue)" })
        for existing in connectionsBuffer {
            let key = "\(existing.domain)|\(existing.protocolName)|\(existing.mark.rawValue)"
            if !seen.contains(key) {
                seen.insert(key)
                merged.append(existing)
            }
            if merged.count >= 120 { break }
        }
        connectionsBuffer = Array(merged.prefix(120))
        stateLock.unlock()
        persistConnectionsSnapshot()
    }
    #endif

    private func recordFatalError(_ message: String) {
        logger.error("\(message, privacy: .public)")
        stateLock.lock()
        statsSnapshot.lastError = message
        stateLock.unlock()
        persistStatsSnapshot()
        #if canImport(Libbox)
        var err: NSError?
        LibboxWriteServiceError(message, &err)
        #endif
    }

    private func currentStatsSnapshot() -> TunnelStatsSnapshot {
        stateLock.lock()
        defer { stateLock.unlock() }
        return statsSnapshot
    }

    private func currentConnections() -> [ConnectionLogEntry] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return connectionsBuffer
    }

    private func persistStatsSnapshot() {
        let snapshot = currentStatsSnapshot()
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: AppGroup.statsSnapshotURL, options: .atomic)
        }
    }

    private func persistConnectionsSnapshot() {
        let snapshot = TunnelConnectionsSnapshot(entries: currentConnections())
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: AppGroup.connectionsSnapshotURL, options: .atomic)
        }
    }

    private func measureHTTP204(urlString: String) async -> Int? {
        guard let url = URL(string: urlString) else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 3.5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil

        let session = URLSession(configuration: config)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let start = CFAbsoluteTimeGetCurrent()
        return await withTaskCancellationHandler {
            defer { session.invalidateAndCancel() }
            do {
                let (_, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    return nil
                }
                let elapsed = Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded())
                return max(1, elapsed)
            } catch {
                return nil
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }
}

// MARK: - Libbox Platform Bridge & Telemetry Client

#if canImport(Libbox)
private func runBlocking<T>(_ operation: @escaping () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<T, Error>?
    Task.detached(priority: .userInitiated) {
        do {
            let value = try await operation()
            result = .success(value)
        } catch {
            result = .failure(error)
        }
        semaphore.signal()
    }
    semaphore.wait()
    switch result! {
    case .success(let value): return value
    case .failure(let error): throw error
    }
}

private final class AetherPlatformInterface: NSObject, LibboxPlatformInterfaceProtocol, LibboxCommandServerHandlerProtocol {
    private weak var provider: PacketTunnelProvider?
    private var networkSettings: NEPacketTunnelNetworkSettings?

    private let monitorQueue = DispatchQueue(label: "\(AppGroup.tunnelBundleIdentifier).pathMonitor", qos: .utility)
    private let monitorLock = NSLock()
    private var nwMonitor: NWPathMonitor?
    private var lastInterfaceName: String?
    private var lastInterfaceIndex: Int32?

    init(provider: PacketTunnelProvider) {
        self.provider = provider
    }

    deinit {
        cancelPathMonitor()
    }

    func openTun(_ options: (any LibboxTunOptionsProtocol)?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        try runBlocking { [self] in
            try await openTunAsync(options, ret0_)
        }
    }

    private func openTunAsync(_ options: (any LibboxTunOptionsProtocol)?, _ ret0_: UnsafeMutablePointer<Int32>?) async throws {
        guard let provider else {
            throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 10, userInfo: [NSLocalizedDescriptionKey: "Provider deallocated"])
        }
        guard let options else {
            throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 11, userInfo: [NSLocalizedDescriptionKey: "Nil TunOptions"])
        }
        guard let ret0_ else {
            throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 12, userInfo: [NSLocalizedDescriptionKey: "Nil fd pointer"])
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        if options.getAutoRoute() {
            settings.mtu = NSNumber(value: options.getMTU())

            if let dnsBox = try? options.getDNSServerAddress(), !dnsBox.value.isEmpty {
                let dnsSettings = NEDNSSettings(servers: [dnsBox.value])
                dnsSettings.matchDomains = [""]
                dnsSettings.matchDomainsNoSearch = true
                settings.dnsSettings = dnsSettings
            }

            var ipv4Addresses: [String] = []
            var ipv4Masks: [String] = []
            if let iter = options.getInet4Address() {
                while iter.hasNext() {
                    if let prefix = iter.next() {
                        ipv4Addresses.append(prefix.address())
                        ipv4Masks.append(prefix.mask())
                    }
                }
            }

            if !ipv4Addresses.isEmpty {
                let ipv4Settings = NEIPv4Settings(addresses: ipv4Addresses, subnetMasks: ipv4Masks)
                var included: [NEIPv4Route] = []
                var excluded: [NEIPv4Route] = []

                if let routeIter = options.getInet4RouteAddress(), routeIter.hasNext() {
                    while routeIter.hasNext() {
                        if let prefix = routeIter.next() {
                            included.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                        }
                    }
                } else {
                    included.append(NEIPv4Route.default())
                }

                if let excludeIter = options.getInet4RouteExcludeAddress() {
                    while excludeIter.hasNext() {
                        if let prefix = excludeIter.next() {
                            excluded.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                        }
                    }
                }

                let snapshot = TunnelSettingsSnapshot.load()
                if snapshot.bypassLAN {
                    excluded.append(NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"))
                    excluded.append(NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"))
                    excluded.append(NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"))
                }

                ipv4Settings.includedRoutes = included
                ipv4Settings.excludedRoutes = excluded
                settings.ipv4Settings = ipv4Settings
            }

            var ipv6Addresses: [String] = []
            var ipv6Prefixes: [NSNumber] = []
            if let iter = options.getInet6Address() {
                while iter.hasNext() {
                    if let prefix = iter.next() {
                        ipv6Addresses.append(prefix.address())
                        ipv6Prefixes.append(NSNumber(value: prefix.prefix()))
                    }
                }
            }

            if !ipv6Addresses.isEmpty {
                let ipv6Settings = NEIPv6Settings(addresses: ipv6Addresses, networkPrefixLengths: ipv6Prefixes)
                var included6: [NEIPv6Route] = []
                var excluded6: [NEIPv6Route] = []

                if let routeIter = options.getInet6RouteAddress(), routeIter.hasNext() {
                    while routeIter.hasNext() {
                        if let prefix = routeIter.next() {
                            included6.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                        }
                    }
                } else {
                    included6.append(NEIPv6Route.default())
                }

                if let excludeIter = options.getInet6RouteExcludeAddress() {
                    while excludeIter.hasNext() {
                        if let prefix = excludeIter.next() {
                            excluded6.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                        }
                    }
                }

                ipv6Settings.includedRoutes = included6
                ipv6Settings.excludedRoutes = excluded6
                settings.ipv6Settings = ipv6Settings
            }
        }

        networkSettings = settings
        try await provider.setTunnelNetworkSettings(settings)

        if let tunFd = provider.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, tunFd >= 0 {
            ret0_.pointee = tunFd
            return
        }

        let fallbackFd = LibboxGetTunnelFileDescriptor()
        if fallbackFd != -1 {
            ret0_.pointee = fallbackFd
        } else {
            throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 13, userInfo: [NSLocalizedDescriptionKey: "Unable to obtain TUN file descriptor"])
        }
    }

    func usePlatformAutoDetectControl() -> Bool {
        false
    }

    func autoDetectControl(_ fd: Int32) throws {}

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32,
        ret0_: UnsafeMutablePointer<Int32>?
    ) throws {
        throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 14, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
    }

    func packageName(byUid uid: Int32, error: NSErrorPointer) -> String {
        ""
    }

    func uid(byPackageName packageName: String?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw NSError(domain: AppGroup.tunnelBundleIdentifier, code: 14, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
    }

    func useProcFS() -> Bool {
        false
    }

    func writeLog(_ message: String?) {
        guard let message else { return }
        provider?.writeLogMessage(message)
    }

    func startDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        guard let listener else { return }

        cancelPathMonitor()

        let monitor = NWPathMonitor()
        monitorLock.lock()
        nwMonitor = monitor
        lastInterfaceName = nil
        lastInterfaceIndex = nil
        monitorLock.unlock()

        let semaphore = DispatchSemaphore(value: 0)
        var signaled = false

        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            guard let self, let monitor else { return }
            self.monitorLock.lock()
            let isCurrent = self.nwMonitor === monitor
            self.monitorLock.unlock()
            guard isCurrent else { return }

            let isInitial = !signaled
            self.notifyInterfaceUpdate(listener: listener, path: path, isInitial: isInitial)

            if !signaled {
                signaled = true
                semaphore.signal()
            }
        }

        monitor.start(queue: monitorQueue)
        _ = semaphore.wait(timeout: .now() + 2.0)
    }

    private func notifyInterfaceUpdate(
        listener: any LibboxInterfaceUpdateListenerProtocol,
        path: Network.NWPath,
        isInitial: Bool
    ) {
        let newName: String
        let newIndex: Int32
        let isExpensive: Bool
        let isConstrained: Bool

        if path.status == .satisfied {
            let primary = path.availableInterfaces.first(where: { path.usesInterfaceType($0.type) })
                ?? path.availableInterfaces.first
            if let iface = primary {
                newName = iface.name
                newIndex = Int32(iface.index)
                isExpensive = path.isExpensive
                isConstrained = path.isConstrained
            } else {
                newName = ""
                newIndex = -1
                isExpensive = false
                isConstrained = false
            }
        } else {
            newName = ""
            newIndex = -1
            isExpensive = false
            isConstrained = false
        }

        monitorLock.lock()
        let interfaceChanged = !isInitial && (lastInterfaceName != newName || lastInterfaceIndex != newIndex)
        lastInterfaceName = newName
        lastInterfaceIndex = newIndex
        monitorLock.unlock()

        listener.updateDefaultInterface(
            newName,
            interfaceIndex: newIndex,
            isExpensive: isExpensive,
            isConstrained: isConstrained
        )

        if interfaceChanged {
            provider?.handleNetworkInterfaceChanged(interfaceName: newName, interfaceIndex: newIndex)
        }
    }

    func closeDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        cancelPathMonitor()
    }

    private func cancelPathMonitor() {
        monitorLock.lock()
        let existing = nwMonitor
        nwMonitor = nil
        lastInterfaceName = nil
        lastInterfaceIndex = nil
        monitorLock.unlock()

        existing?.pathUpdateHandler = nil
        existing?.cancel()
    }

    func getInterfaces() throws -> any LibboxNetworkInterfaceIteratorProtocol {
        monitorLock.lock()
        let currentMonitor = nwMonitor
        monitorLock.unlock()

        guard let currentMonitor else {
            return NetworkInterfaceIterator([])
        }
        let path = currentMonitor.currentPath
        guard path.status == .satisfied else {
            return NetworkInterfaceIterator([])
        }
        let mapped: [LibboxNetworkInterface] = path.availableInterfaces.map { item in
            let iface = LibboxNetworkInterface()
            iface.name = item.name
            iface.index = Int32(item.index)
            switch item.type {
            case .wifi: iface.type = LibboxInterfaceTypeWIFI
            case .cellular: iface.type = LibboxInterfaceTypeCellular
            case .wiredEthernet: iface.type = LibboxInterfaceTypeEthernet
            default: iface.type = LibboxInterfaceTypeOther
            }
            return iface
        }
        return NetworkInterfaceIterator(mapped)
    }

    func underNetworkExtension() -> Bool {
        true
    }

    func includeAllNetworks() -> Bool {
        TunnelSettingsSnapshot.load().killSwitch
    }

    func clearDNSCache() {
        guard let provider, let settings = networkSettings else { return }
        provider.reasserting = true
        provider.setTunnelNetworkSettings(nil) { _ in }
        provider.setTunnelNetworkSettings(settings) { _ in }
        provider.reasserting = false
    }

    func readWIFIState() -> LibboxWIFIState? {
        nil
    }

    func send(_ notification: LibboxNotification?) throws {}

    // MARK: - LibboxCommandServerHandlerProtocol

    func serviceReload() throws {
        try runBlocking { [weak self] in
            try await self?.provider?.reloadRunningService()
        }
    }

    func postServiceClose() {
        reset()
        provider?.postServiceClose()
    }

    func getSystemProxyStatus() -> LibboxSystemProxyStatus? {
        let status = LibboxSystemProxyStatus()
        status.available = false
        status.enabled = false
        return status
    }

    func setSystemProxyEnabled(_ isEnabled: Bool) throws {}

    func reset() {
        cancelPathMonitor()
        networkSettings = nil
    }

    private final class NetworkInterfaceIterator: NSObject, LibboxNetworkInterfaceIteratorProtocol {
        private var iterator: IndexingIterator<[LibboxNetworkInterface]>
        private var current: LibboxNetworkInterface?

        init(_ items: [LibboxNetworkInterface]) {
            self.iterator = items.makeIterator()
        }

        func hasNext() -> Bool {
            current = iterator.next()
            return current != nil
        }

        func next() -> LibboxNetworkInterface? {
            current
        }
    }
}

private final class TunnelTelemetryBridge: NSObject, LibboxCommandClientHandlerProtocol {
    private weak var provider: PacketTunnelProvider?

    init(provider: PacketTunnelProvider) {
        self.provider = provider
    }

    func connected() {}
    func disconnected(_ message: String?) {}
    func clearLogs() {}
    func writeLogs(_ messageList: (any LibboxStringIteratorProtocol)?) {}
    func writeGroups(_ message: (any LibboxOutboundGroupIteratorProtocol)?) {}
    func initializeClashMode(_ modeList: (any LibboxStringIteratorProtocol)?, currentMode: String?) {}
    func updateClashMode(_ newMode: String?) {}

    func writeStatus(_ message: LibboxStatusMessage?) {
        guard let message, message.trafficAvailable else { return }
        provider?.updateStatus(
            downlink: message.downlink,
            uplink: message.uplink,
            downlinkTotal: message.downlinkTotal,
            uplinkTotal: message.uplinkTotal
        )
    }

    func write(_ message: LibboxConnections?) {
        guard let message else { return }
        message.filterState(Int32(LibboxConnectionStateAll))
        message.sortByDate()
        guard let iterator = message.iterator() else { return }

        var entries: [ConnectionLogEntry] = []
        entries.reserveCapacity(64)

        while iterator.hasNext() && entries.count < 120 {
            guard let conn = iterator.next() else { continue }
            let rawDomain = conn.domain.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackDest = conn.displayDestination()
            let cleanHost: String
            if !rawDomain.isEmpty {
                cleanHost = rawDomain
            } else if let colon = fallbackDest.lastIndex(of: ":"), !fallbackDest.hasPrefix("[") {
                cleanHost = String(fallbackDest[..<colon])
            } else {
                cleanHost = fallbackDest
            }
            guard !cleanHost.isEmpty else { continue }

            let protoRaw = conn.`protocol`.trimmingCharacters(in: .whitespacesAndNewlines)
            let protoName = (protoRaw.isEmpty ? conn.network : protoRaw).uppercased()
            let mark: RouteMark = conn.outbound.lowercased() == "direct" ? .direct : .proxy
            let totalBytes = Int(max(0, conn.uplinkTotal + conn.downlinkTotal))
            let created = conn.createdAt > 0
                ? Date(timeIntervalSince1970: Double(conn.createdAt) / 1000.0)
                : Date()

            let entryID = UUID(uuidString: conn.id_) ?? UUID()
            entries.append(
                ConnectionLogEntry(
                    id: entryID,
                    domain: cleanHost,
                    protocolName: protoName.isEmpty ? "TCP" : protoName,
                    mark: mark,
                    bytes: totalBytes,
                    timestamp: created
                )
            )
        }

        provider?.updateConnections(entries)
    }
}
#endif
