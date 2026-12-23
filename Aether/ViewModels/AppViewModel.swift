import Combine
import Foundation
import SwiftUI
import UIKit

enum AppTab: Int, CaseIterable, Identifiable {
    case home
    case servers
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return L10n.tabHome
        case .servers: return L10n.tabServers
        case .settings: return L10n.tabSettings
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "shield"
        case .servers: return "globe"
        case .settings: return "slider.horizontal.3"
        }
    }

    var activeSystemImage: String {
        switch self {
        case .home: return "shield.fill"
        case .servers: return "globe"
        case .settings: return "slider.horizontal.3"
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var stats: TrafficStats = .zero
    @Published private(set) var telemetry: PingTelemetry = .empty
    @Published var selectedTab: AppTab = .home
    @Published var servers: [ServerNode]
    @Published var subscriptions: [Subscription]
    @Published var favoriteServerIDs: Set<UUID> = []
    @Published var selectedServerID: UUID? {
        didSet {
            guard !isPreviewMode else { return }
            SubscriptionService.shared.saveSelectedServerID(selectedServerID)
            let matchedURI = servers.first(where: { $0.id == selectedServerID })?.rawURI
            if let matchedURI {
                SubscriptionService.shared.saveSelectedServerURI(matchedURI)
            }
        }
    }
    @Published var searchQuery = ""
    @Published var isPingingAll = false
    @Published var isAddingSubscription = false
    @Published var pingingIDs: Set<UUID> = []
    @Published var refreshingIDs: Set<UUID> = []
    @Published var showAddSubscription = false
    @Published var revealedURI: ServerNode?
    @Published var hideExternalIP = true
    @Published var autoUpdateSubscriptions = true
    @Published var sessionTick = Date()
    @Published var bannerMessage: String?
    @Published var serversToastMessage: String?
    @Published var customArtFrames: [[String]] = []
    @Published var hasUserCustomArt = false
    @Published var connectionLogs: [ConnectionLogEntry] = []
    @Published var snoozeRemaining: TimeInterval?
    @Published var externalIP: String = "—"
    @ObservedObject var settings = SettingsStore()

    private let service: VPNServiceProtocol
    private let isPreviewMode: Bool
    private var cancellables = Set<AnyCancellable>()
    private var sessionTimer: AnyCancellable?
    private var snoozeTask: Task<Void, Never>?
    private var bannerClearTask: Task<Void, Never>?
    private var toastClearTask: Task<Void, Never>?
    private var spikeStartedAt: Date?
    private var isAutoSwitching = false
    private var lastAutoSwitchDate: Date?

    init(service: VPNServiceProtocol) {
        self.service = service
        self.isPreviewMode = service is MockVPNService

        if isPreviewMode {
            let seededServers = MockCatalog.seedNodes()
            self.servers = seededServers
            self.subscriptions = MockCatalog.seedSubscriptions()
            self.selectedServerID = seededServers.first?.id
            if let firstID = seededServers.first?.id {
                self.favoriteServerIDs = [firstID]
            }
            self.connectionLogs = MockCatalog.seedLogs()
            self.externalIP = "203.0.113.42"
        } else {
            let store = SubscriptionService.shared
            let loadedSubs = store.loadSubscriptions()
            let loadedNodes = store.loadNodes()
            let savedSelection = store.loadSelectedServerID()
            let savedURI = store.loadSelectedServerURI()
            let savedFavorites = store.loadFavoriteServerIDs()

            self.subscriptions = loadedSubs
            self.servers = loadedNodes
            let validIDs = Set(loadedNodes.map(\.id))
            self.favoriteServerIDs = savedFavorites.intersection(validIDs)

            if let savedSelection, loadedNodes.contains(where: { $0.id == savedSelection }) {
                self.selectedServerID = savedSelection
            } else if let savedURI, let matched = loadedNodes.first(where: { $0.rawURI == savedURI }) {
                self.selectedServerID = matched.id
            } else {
                self.selectedServerID = loadedNodes.first?.id
            }
            self.connectionLogs = service.connectionLogs
        }

        service.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newState in
                guard let self else { return }
                let previous = self.state
                self.state = newState
                if case .connected = newState {
                    if previous != .connected {
                        Haptics.connected()
                    }
                    self.startSessionClock()
                    self.refreshExternalIP()
                } else if case .disconnected = newState {
                    self.stopSessionClock()
                    self.spikeStartedAt = nil
                    if previous == .connected {
                        self.refreshExternalIP()
                    }
                } else if case .error(let message) = newState {
                    self.stopSessionClock()
                    self.showBanner(message)
                }
            }
            .store(in: &cancellables)

        service.statsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] stats in
                self?.stats = stats
            }
            .store(in: &cancellables)

        service.telemetryPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] telemetry in
                guard let self else { return }
                self.telemetry = telemetry
                if let currentID = self.selectedServer?.id,
                   let ping = telemetry.pingMs,
                   let idx = self.servers.firstIndex(where: { $0.id == currentID }) {
                    self.servers[idx].pingMs = ping
                }
                self.evaluateAutoFallback(with: telemetry)
            }
            .store(in: &cancellables)

        service.connectionLogsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] logs in
                self?.connectionLogs = logs
            }
            .store(in: &cancellables)

        service.errorBannerPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                if let message, !message.isEmpty {
                    self?.showBanner(message)
                }
            }
            .store(in: &cancellables)

        reloadCustomArtFromStore()
        service.startLivePing(for: selectedServer)
        if !isPreviewMode {
            refreshExternalIP()
        }

        settings.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    var selectedServer: ServerNode? {
        servers.first(where: { $0.id == selectedServerID }) ?? servers.first
    }

    var accent: Color { AetherColor.accent(for: settings.accentTheme) }
    var asciiScene: ASCIIScene { settings.asciiScene }
    var killSwitch: Bool {
        get { settings.killSwitch }
        set {
            settings.killSwitch = newValue
            applyVPNSettingsChange()
        }
    }
    var routingMode: RoutingMode {
        get { settings.routingMode }
        set {
            settings.routingMode = newValue
            applyRoutingChange()
        }
    }
    var accentTheme: AccentTheme {
        get { settings.accentTheme }
        set { settings.accentTheme = newValue }
    }

    var sessionElapsed: TimeInterval {
        guard let since = stats.connectedSince else { return 0 }
        return max(0, sessionTick.timeIntervalSince(since))
    }

    // MARK: - Search & Grouping

    var filteredServers: [ServerNode] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return servers }
        return servers.filter { node in
            if node.name.lowercased().contains(query)
                || node.countryCode.lowercased().contains(query)
                || node.protocolType.lowercased().contains(query)
                || subscriptionName(for: node).lowercased().contains(query) {
                return true
            }
            return matchesLocalizedGeoQuery(query, node: node)
        }
    }

    var favoriteServers: [ServerNode] {
        filteredServers
            .filter { favoriteServerIDs.contains($0.id) }
            .sorted { ($0.pingMs ?? 9_999) < ($1.pingMs ?? 9_999) }
    }

    var nonFavoriteGroupedServers: [(title: String, nodes: [ServerNode])] {
        let remaining = filteredServers.filter { !favoriteServerIDs.contains($0.id) }
        let grouped = Dictionary(grouping: remaining) { node in
            subscriptionName(for: node)
        }
        return grouped.keys.sorted().map { key in
            (key, grouped[key]!.sorted { ($0.pingMs ?? 9_999) < ($1.pingMs ?? 9_999) })
        }
    }

    var groupedServers: [(title: String, nodes: [ServerNode])] {
        let grouped = Dictionary(grouping: filteredServers) { node in
            subscriptionName(for: node)
        }
        return grouped.keys.sorted().map { key in
            (key, grouped[key]!.sorted { ($0.pingMs ?? 9_999) < ($1.pingMs ?? 9_999) })
        }
    }

    func isFavorite(_ node: ServerNode) -> Bool {
        favoriteServerIDs.contains(node.id)
    }

    func toggleFavorite(_ node: ServerNode) {
        Haptics.light()
        if favoriteServerIDs.contains(node.id) {
            favoriteServerIDs.remove(node.id)
        } else {
            favoriteServerIDs.insert(node.id)
        }
        if !isPreviewMode {
            SubscriptionService.shared.saveFavoriteServerIDs(favoriteServerIDs)
        }
    }

    func selectTab(_ tab: AppTab) {
        guard selectedTab != tab else { return }
        Haptics.light()
        selectedTab = tab
    }

    func subscriptionName(for node: ServerNode) -> String {
        subscriptions.first(where: { $0.id == node.subscriptionId })?.name ?? L10n.manualKeysGroup
    }

    func serverCount(for subscription: Subscription) -> Int {
        servers.filter { $0.subscriptionId == subscription.id }.count
    }

    func refreshLivePingTarget() {
        service.startLivePing(for: selectedServer)
    }

    func applyRoutingChange() {
        Task {
            await service.reloadRoutingConfiguration(for: selectedServer)
        }
    }

    func applyVPNSettingsChange() {
        Task {
            await service.applyVPNProfileSettings(for: selectedServer)
        }
    }

    func applyTruePingChange() {
        service.startLivePing(for: selectedServer)
    }

    func cycleASCIIScene() {
        Haptics.light()
        settings.asciiScene = settings.asciiScene.next
        settings.asciiBackgroundEnabled = settings.asciiScene != .off
    }

    func importASCII(from image: UIImage) {
        ASCIIArtStore.saveSourceImage(image)
        let frame = ImageToASCIIConverter.convert(
            image,
            columns: settings.asciiDensity.columns,
            style: settings.asciiStyle
        )
        guard !frame.isEmpty else { return }
        customArtFrames = [frame]
        hasUserCustomArt = true
        ASCIIArtStore.save(customArtFrames)
        settings.asciiScene = .custom
        settings.asciiBackgroundEnabled = true
    }

    func rebuildCustomArt() {
        if let source = ASCIIArtStore.loadSourceImage() {
            let frame = ImageToASCIIConverter.convert(
                source,
                columns: settings.asciiDensity.columns,
                style: settings.asciiStyle
            )
            if !frame.isEmpty {
                customArtFrames = [frame]
                hasUserCustomArt = true
                ASCIIArtStore.save(customArtFrames)
                return
            }
        }
        reloadCustomArtFromStore()
    }

    func resetCustomArt() {
        ASCIIArtStore.clearCustomArt()
        customArtFrames = []
        hasUserCustomArt = false
    }

    private func reloadCustomArtFromStore() {
        let loaded = ASCIIArtStore.loadUserFrames()
        customArtFrames = loaded
        hasUserCustomArt = !loaded.isEmpty
    }

    // MARK: - Snooze / Pause Timer

    func snooze(minutes: Int) {
        Haptics.selection()
        snoozeTask?.cancel()
        let resumeNode = selectedServer

        snoozeTask = Task { [weak self] in
            guard let self else { return }
            try? await self.service.disconnect()
            let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
            while !Task.isCancelled {
                let remaining = end.timeIntervalSinceNow
                if remaining <= 0 { break }
                self.snoozeRemaining = remaining
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled else { return }
            self.snoozeRemaining = nil
            self.snoozeTask = nil
            if let node = resumeNode ?? self.selectedServer {
                do {
                    try await self.service.connect(to: node)
                } catch {
                    self.showBanner(error.localizedDescription)
                }
            }
        }
    }

    func cancelSnooze(reconnectNow: Bool = true) {
        Haptics.selection()
        snoozeTask?.cancel()
        snoozeTask = nil
        snoozeRemaining = nil
        if reconnectNow, let node = selectedServer {
            Task {
                do {
                    try await service.connect(to: node)
                } catch {
                    showBanner(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Connection Inspector Overrides

    func forceRoute(domain: String, mark: RouteMark) {
        Haptics.selection()
        settings.force(domain, mark: mark)
        for index in connectionLogs.indices where connectionLogs[index].domain.lowercased() == domain.lowercased() {
            connectionLogs[index].mark = mark
        }
        applyRoutingChange()
    }

    func clearConnectionLogs() {
        Task {
            await service.clearConnectionLogs()
        }
    }

    // MARK: - Connect / Disconnect

    func toggleConnection() {
        guard state != .disconnecting else { return }
        Haptics.connectPress()

        if snoozeRemaining != nil {
            cancelSnooze(reconnectNow: true)
            return
        }

        Task {
            do {
                switch state {
                case .connected, .connecting:
                    try await service.disconnect()
                case .disconnected, .error:
                    guard let node = selectedServer else {
                        showBanner(L10n.noServerToConnect)
                        selectedTab = .servers
                        return
                    }
                    bannerMessage = nil
                    try await service.connect(to: node)
                case .disconnecting:
                    break
                }
            } catch {
                state = .disconnected
                showBanner(error.localizedDescription)
            }
        }
    }

    func select(_ node: ServerNode) {
        Haptics.light()
        selectedServerID = node.id
        if !isPreviewMode {
            SubscriptionService.shared.saveSelectedServerID(node.id)
            SubscriptionService.shared.saveSelectedServerURI(node.rawURI)
        }
        spikeStartedAt = nil
        service.startLivePing(for: node)
        selectedTab = .home
        if case .connected = state {
            Task {
                do {
                    try await service.disconnect()
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    try await service.connect(to: node)
                } catch {
                    showBanner(error.localizedDescription)
                }
            }
        } else if case .error = state {
            state = .disconnected
            bannerMessage = nil
        }
    }

    func pingSingle(_ node: ServerNode) {
        guard !pingingIDs.contains(node.id) else { return }
        Haptics.light()
        pingingIDs.insert(node.id)
        Task {
            let value = await service.ping(node: node)
            if let index = servers.firstIndex(where: { $0.id == node.id }) {
                servers[index].pingMs = value
            }
            pingingIDs.remove(node.id)
            persistCatalog()
        }
    }

    func copyURI(for node: ServerNode) {
        Haptics.light()
        UIPasteboard.general.string = node.rawURI
        showServersToast(L10n.uriCopied)
    }

    func pingAll() {
        guard !isPingingAll else { return }
        isPingingAll = true
        let snapshot = servers
        Task {
            await withTaskGroup(of: (UUID, Int?).self) { group in
                for node in snapshot {
                    pingingIDs.insert(node.id)
                    group.addTask { [service] in
                        let value = await service.ping(node: node)
                        return (node.id, value)
                    }
                }
                for await (id, value) in group {
                    if let index = servers.firstIndex(where: { $0.id == id }) {
                        servers[index].pingMs = value
                    }
                    pingingIDs.remove(id)
                }
            }
            persistCatalog()
            isPingingAll = false
        }
    }

    func refreshVisiblePingsQuietly() async {
        guard !isPingingAll, !servers.isEmpty else { return }
        let snapshot = servers
        await withTaskGroup(of: (UUID, Int?).self) { group in
            for node in snapshot {
                group.addTask { [service] in
                    let value = await service.ping(node: node)
                    return (node.id, value)
                }
            }
            for await (id, value) in group {
                guard !Task.isCancelled else { break }
                if let index = servers.firstIndex(where: { $0.id == id }) {
                    servers[index].pingMs = value
                }
            }
        }
    }

    func delete(_ node: ServerNode) {
        servers.removeAll { $0.id == node.id }
        favoriteServerIDs.remove(node.id)
        if selectedServerID == node.id {
            selectedServerID = servers.first?.id
            service.startLivePing(for: selectedServer)
        }
        persistCatalog()
    }

    func refresh(_ subscription: Subscription) {
        guard !subscription.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        refreshingIDs.insert(subscription.id)
        let previous = selectedServer
        let previousFavoriteURIs = Set(
            servers.filter { $0.subscriptionId == subscription.id && favoriteServerIDs.contains($0.id) }.map(\.rawURI)
        )
        Task {
            do {
                let imported = try await service.fetchSubscription(
                    url: subscription.url,
                    userAgent: subscription.customUserAgent
                )
                let previousPings = Dictionary(uniqueKeysWithValues: servers.compactMap { node -> (String, Int)? in
                    guard node.subscriptionId == subscription.id, let ping = node.pingMs else { return nil }
                    return (node.rawURI, ping)
                })
                let removedIDs = Set(servers.filter { $0.subscriptionId == subscription.id }.map(\.id))
                favoriteServerIDs.subtract(removedIDs)
                servers.removeAll { $0.subscriptionId == subscription.id }

                let stamped = imported.map { node -> ServerNode in
                    var copy = node
                    copy.subscriptionId = subscription.id
                    copy.pingMs = previousPings[node.rawURI] ?? node.pingMs
                    return copy
                }
                for node in stamped where previousFavoriteURIs.contains(node.rawURI) {
                    favoriteServerIDs.insert(node.id)
                }
                servers.append(contentsOf: stamped)
                if let index = subscriptions.firstIndex(where: { $0.id == subscription.id }) {
                    subscriptions[index].lastUpdated = Date()
                }
                restoreSelection(previous)
                persistCatalog()
                bannerMessage = nil
            } catch {
                showBanner(error.localizedDescription)
            }
            refreshingIDs.remove(subscription.id)
        }
    }

    func addSubscription(name: String, value: String, userAgent: String, isSingleKey: Bool) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty, !isAddingSubscription else { return }

        isAddingSubscription = true
        bannerMessage = nil
        Task {
            defer { isAddingSubscription = false }
            do {
                let imported = try await service.fetchSubscription(
                    url: trimmedValue,
                    userAgent: trimmedUA.isEmpty ? nil : trimmedUA
                )
                if isSingleKey || SubscriptionParser.looksLikeRawURI(trimmedValue) {
                    let manualID = ensureManualSubscription()
                    let stamped = imported.map { node -> ServerNode in
                        var copy = node
                        copy.subscriptionId = manualID
                        return copy
                    }
                    servers.append(contentsOf: stamped)
                    if let first = stamped.first {
                        selectedServerID = first.id
                        service.startLivePing(for: first)
                    }
                } else {
                    let subscription = Subscription(
                        name: trimmedName.isEmpty ? L10n.defaultSubName : trimmedName,
                        url: trimmedValue,
                        customUserAgent: trimmedUA.isEmpty ? nil : trimmedUA,
                        lastUpdated: Date(),
                        autoUpdate: autoUpdateSubscriptions
                    )
                    subscriptions.append(subscription)
                    let stamped = imported.map { node -> ServerNode in
                        var copy = node
                        copy.subscriptionId = subscription.id
                        return copy
                    }
                    servers.append(contentsOf: stamped)
                    if selectedServerID == nil {
                        selectedServerID = stamped.first?.id
                        service.startLivePing(for: selectedServer)
                    }
                }
                persistCatalog()
                showAddSubscription = false
                bannerMessage = nil
            } catch {
                showBanner(error.localizedDescription)
            }
        }
    }

    func deleteSubscription(_ subscription: Subscription) {
        let removedIDs = Set(servers.filter { $0.subscriptionId == subscription.id }.map(\.id))
        favoriteServerIDs.subtract(removedIDs)
        subscriptions.removeAll { $0.id == subscription.id }
        servers.removeAll { $0.subscriptionId == subscription.id }
        if selectedServerID == nil || !servers.contains(where: { $0.id == selectedServerID }) {
            selectedServerID = servers.first?.id
            service.startLivePing(for: selectedServer)
        }
        persistCatalog()
    }

    // MARK: - Auto-Fallback

    private func evaluateAutoFallback(with telemetry: PingTelemetry) {
        guard settings.autoFallback,
              state == .connected,
              !isAutoSwitching,
              snoozeRemaining == nil,
              servers.count > 1 else {
            return
        }

        if let last = lastAutoSwitchDate, Date().timeIntervalSince(last) < 20 {
            return
        }

        let lossTriggered = telemetry.pingHistory.count >= 3
            && telemetry.packetLossPercent >= Double(settings.packetLossThreshold)

        var spikeTriggered = false
        let isDegraded = telemetry.pingMs == nil || (telemetry.pingMs ?? 0) >= 650
        if isDegraded {
            if let started = spikeStartedAt {
                if Date().timeIntervalSince(started) >= TimeInterval(settings.pingSpikeTimeout) {
                    spikeTriggered = true
                }
            } else {
                spikeStartedAt = Date()
            }
        } else {
            spikeStartedAt = nil
        }

        if lossTriggered || spikeTriggered {
            triggerAutoFallback()
        }
    }

    private func triggerAutoFallback() {
        guard let currentID = selectedServer?.id else { return }
        let candidates = servers.filter { $0.id != currentID }
        guard !candidates.isEmpty else {
            showBanner(L10n.autoFallbackNoAlternative)
            return
        }

        isAutoSwitching = true
        lastAutoSwitchDate = Date()
        spikeStartedAt = nil

        let probeCandidates = Array(candidates.sorted { ($0.pingMs ?? 9_999) < ($1.pingMs ?? 9_999) }.prefix(5))
        Task {
            defer { isAutoSwitching = false }

            var measured: [(ServerNode, Int)] = []
            await withTaskGroup(of: (ServerNode, Int?).self) { group in
                for candidate in probeCandidates {
                    group.addTask { [service] in
                        let ms = await service.ping(node: candidate)
                        return (candidate, ms)
                    }
                }
                for await (node, ms) in group {
                    if let idx = servers.firstIndex(where: { $0.id == node.id }) {
                        servers[idx].pingMs = ms
                    }
                    if let ms {
                        measured.append((node, ms))
                    }
                }
            }

            guard let best = measured.min(by: { $0.1 < $1.1 })?.0 ?? probeCandidates.first else {
                showBanner(L10n.autoFallbackNoAlternative)
                return
            }

            selectedServerID = best.id
            service.startLivePing(for: best)
            do {
                try await service.disconnect()
                try? await Task.sleep(nanoseconds: 300_000_000)
                try await service.connect(to: best)
                showBanner(L10n.autoFallbackSwitched(to: best.name))
            } catch {
                showBanner(error.localizedDescription)
            }
        }
    }

    // MARK: - Private Helpers

    private func matchesLocalizedGeoQuery(_ query: String, node: ServerNode) -> Bool {
        let code = node.countryCode.uppercased()
        let geoAliases: [String: [String]] = [
            "BE": ["бельгия", "брюссель", "belgium", "brussels"],
            "NL": ["нидерланды", "голландия", "амстердам", "netherlands", "amsterdam"],
            "DE": ["германия", "франкфурт", "берлин", "germany", "frankfurt", "berlin"],
            "FI": ["финляндия", "хельсинки", "finland", "helsinki"],
            "GB": ["великобритания", "англия", "лондон", "uk", "britain", "london"],
            "FR": ["франция", "париж", "france", "paris"],
            "US": ["сша", "америка", "нью-йорк", "нью йорк", "майами", "даллас", "usa", "united states", "america"],
            "JP": ["япония", "токио", "осака", "japan", "tokyo", "osaka"],
            "SG": ["сингапур", "singapore"],
            "PL": ["польша", "варшава", "poland", "warsaw"],
            "CH": ["швейцария", "цюрих", "switzerland", "zurich"],
            "SE": ["швеция", "стокгольм", "sweden", "stockholm"],
            "TR": ["турция", "стамбул", "turkey", "istanbul"],
            "RU": ["россия", "москва", "russia", "moscow"],
            "CA": ["канада", "торонто", "canada", "toronto"],
            "HK": ["гонконг", "hong kong"],
            "KR": ["корея", "сеул", "korea", "seoul"],
            "AU": ["австралия", "сидней", "australia", "sydney"],
            "AE": ["оаэ", "дубай", "uae", "dubai"],
            "KZ": ["казахстан", "алматы", "kazakhstan", "almaty"],
            "LV": ["латвия", "рига", "latvia", "riga"],
            "EE": ["эстония", "таллин", "estonia", "tallinn"],
            "CZ": ["чехия", "прага", "czech", "prague"],
            "AT": ["австрия", "вена", "austria", "vienna"],
            "IT": ["италия", "милан", "italy", "milan"],
            "ES": ["испания", "мадрид", "spain", "madrid"]
        ]
        if let aliases = geoAliases[code], aliases.contains(where: { $0.contains(query) }) {
            return true
        }
        return false
    }

    private func ensureManualSubscription() -> UUID {
        if let existing = subscriptions.first(where: { $0.url.isEmpty }) {
            return existing.id
        }
        let manual = Subscription(
            name: L10n.manualKeysGroup,
            url: "",
            customUserAgent: nil,
            lastUpdated: Date(),
            autoUpdate: false
        )
        subscriptions.append(manual)
        return manual.id
    }

    private func persistCatalog() {
        guard !isPreviewMode else { return }
        SubscriptionService.shared.saveSubscriptions(subscriptions)
        SubscriptionService.shared.saveNodes(servers)
        SubscriptionService.shared.saveSelectedServerID(selectedServerID)
        SubscriptionService.shared.saveSelectedServerURI(selectedServer?.rawURI)
        SubscriptionService.shared.saveFavoriteServerIDs(favoriteServerIDs)
    }

    private func restoreSelection(_ previous: ServerNode?) {
        if let previous, let match = servers.first(where: { $0.rawURI == previous.rawURI || ($0.name == previous.name && $0.address == previous.address) }) {
            selectedServerID = match.id
            return
        }
        if selectedServerID == nil || !servers.contains(where: { $0.id == selectedServerID }) {
            selectedServerID = servers.first?.id
        }
    }

    private func refreshExternalIP() {
        guard !isPreviewMode else { return }
        Task {
            if let ip = await PingProbe.fetchExternalIP() {
                self.externalIP = ip
            }
        }
    }

    private func showBanner(_ message: String) {
        bannerMessage = message
        bannerClearTask?.cancel()
        bannerClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.bannerMessage == message {
                self?.bannerMessage = nil
            }
        }
    }

    private func showServersToast(_ message: String) {
        serversToastMessage = message
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.serversToastMessage == message {
                self?.serversToastMessage = nil
            }
        }
    }

    private func startSessionClock() {
        sessionTimer?.cancel()
        sessionTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in
                self?.sessionTick = date
            }
    }

    private func stopSessionClock() {
        sessionTimer?.cancel()
        sessionTimer = nil
    }
}
