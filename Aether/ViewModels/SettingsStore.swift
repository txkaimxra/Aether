import Combine
import SwiftUI

@MainActor
final class SettingsStore: ObservableObject {
    @AppStorage("appLanguage", store: AppGroup.defaults) var appLanguageRaw = AppLanguage.russian.rawValue
    @AppStorage("autoFallback", store: AppGroup.defaults) var autoFallback = false
    @AppStorage("packetLossThreshold", store: AppGroup.defaults) var packetLossThreshold = 10
    @AppStorage("pingSpikeTimeout", store: AppGroup.defaults) var pingSpikeTimeout = 10
    @AppStorage("truePingEnabled", store: AppGroup.defaults) var truePingEnabled = false
    @AppStorage("truePingURL", store: AppGroup.defaults) var truePingURL = "https://cp.cloudflare.com/generate_204"
    @AppStorage("killSwitch", store: AppGroup.defaults) var killSwitch = false
    @AppStorage("onDemandEnabled", store: AppGroup.defaults) var onDemandEnabled = false
    @AppStorage("autoConnectCellular", store: AppGroup.defaults) var autoConnectCellular = false
    @AppStorage("autoConnectUntrustedWiFi", store: AppGroup.defaults) var autoConnectUntrustedWiFi = false
    @AppStorage("preferredCellularNode", store: AppGroup.defaults) var preferredCellularNode = ""
    @AppStorage("routingMode", store: AppGroup.defaults) var routingModeRaw = RoutingMode.smart.rawValue
    @AppStorage("bypassLAN", store: AppGroup.defaults) var bypassLAN = true
    @AppStorage("directBanks", store: AppGroup.defaults) var directBanks = true
    @AppStorage("proxyMedia", store: AppGroup.defaults) var proxyMedia = true
    @AppStorage("blockAds", store: AppGroup.defaults) var blockAds = false
    @AppStorage("snoozeEnabled", store: AppGroup.defaults) var snoozeEnabled = true
    @AppStorage("liveActivityEnabled", store: AppGroup.defaults) var liveActivityEnabled = false
    @AppStorage("asciiBackgroundEnabled", store: AppGroup.defaults) var asciiBackgroundEnabled = true
    @AppStorage("asciiScene", store: AppGroup.defaults) var asciiSceneRaw = ASCIIScene.globe.rawValue
    @AppStorage("asciiStyle", store: AppGroup.defaults) var asciiStyleRaw = ASCIIRenderStyle.filled.rawValue
    @AppStorage("asciiOpacity", store: AppGroup.defaults) var asciiOpacity = 0.42
    @AppStorage("asciiDensity", store: AppGroup.defaults) var asciiDensityRaw = ASCIIDensity.medium.rawValue
    @AppStorage("accentTheme", store: AppGroup.defaults) var accentThemeRaw = AccentTheme.emerald.rawValue
    @AppStorage("forceDirectDomains", store: AppGroup.defaults) var forceDirectDomains = ""
    @AppStorage("forceProxyDomains", store: AppGroup.defaults) var forceProxyDomains = ""

    var appLanguage: AppLanguage {
        get { AppLanguage(rawValue: appLanguageRaw) ?? .russian }
        set {
            appLanguageRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var routingMode: RoutingMode {
        get { RoutingMode(rawValue: routingModeRaw) ?? .smart }
        set {
            routingModeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var asciiScene: ASCIIScene {
        get {
            if asciiSceneRaw == "Custom Art" { return .custom }
            return ASCIIScene(rawValue: asciiSceneRaw) ?? .globe
        }
        set {
            asciiSceneRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var asciiStyle: ASCIIRenderStyle {
        get { ASCIIRenderStyle(rawValue: asciiStyleRaw) ?? .filled }
        set {
            asciiStyleRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var asciiDensity: ASCIIDensity {
        get { ASCIIDensity(rawValue: asciiDensityRaw) ?? .medium }
        set {
            asciiDensityRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var accentTheme: AccentTheme {
        get { AccentTheme(rawValue: accentThemeRaw) ?? .emerald }
        set {
            accentThemeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    func force(_ domain: String, mark: RouteMark) {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }

        var direct = Set(forceDirectDomains.split(separator: ",").map { String($0).lowercased() }.filter { !$0.isEmpty })
        var proxy = Set(forceProxyDomains.split(separator: ",").map { String($0).lowercased() }.filter { !$0.isEmpty })
        direct.remove(normalized)
        proxy.remove(normalized)
        if mark == .direct {
            direct.insert(normalized)
        } else {
            proxy.insert(normalized)
        }
        forceDirectDomains = direct.sorted().joined(separator: ",")
        forceProxyDomains = proxy.sorted().joined(separator: ",")
        objectWillChange.send()
    }

    func forcedMark(for domain: String) -> RouteMark? {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if forceDirectDomains.split(separator: ",").contains(where: { $0.lowercased() == normalized }) { return .direct }
        if forceProxyDomains.split(separator: ",").contains(where: { $0.lowercased() == normalized }) { return .proxy }
        return nil
    }

    func snapshot() -> TunnelSettingsSnapshot {
        TunnelSettingsSnapshot.load(from: AppGroup.defaults)
    }
}
