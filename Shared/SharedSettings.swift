import Foundation

struct TunnelSettingsSnapshot: Codable, Equatable {
    var routingMode: RoutingMode
    var bypassLAN: Bool
    var directBanks: Bool
    var proxyMedia: Bool
    var blockAds: Bool
    var killSwitch: Bool
    var onDemandEnabled: Bool
    var autoConnectCellular: Bool
    var autoConnectUntrustedWiFi: Bool
    var truePingEnabled: Bool
    var truePingURL: String
    var forceDirectDomains: [String]
    var forceProxyDomains: [String]

    static func load(from defaults: UserDefaults = AppGroup.defaults) -> TunnelSettingsSnapshot {
        let routingRaw = defaults.string(forKey: "routingMode") ?? RoutingMode.smart.rawValue
        let routingMode = RoutingMode(rawValue: routingRaw) ?? .smart

        func boolValue(_ key: String, default defaultValue: Bool) -> Bool {
            if defaults.object(forKey: key) == nil { return defaultValue }
            return defaults.bool(forKey: key)
        }

        let directRaw = defaults.string(forKey: "forceDirectDomains") ?? ""
        let proxyRaw = defaults.string(forKey: "forceProxyDomains") ?? ""

        let directDomains = directRaw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let proxyDomains = proxyRaw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        return TunnelSettingsSnapshot(
            routingMode: routingMode,
            bypassLAN: boolValue("bypassLAN", default: true),
            directBanks: boolValue("directBanks", default: true),
            proxyMedia: boolValue("proxyMedia", default: true),
            blockAds: boolValue("blockAds", default: false),
            killSwitch: boolValue("killSwitch", default: false),
            onDemandEnabled: boolValue("onDemandEnabled", default: false),
            autoConnectCellular: boolValue("autoConnectCellular", default: false),
            autoConnectUntrustedWiFi: boolValue("autoConnectUntrustedWiFi", default: false),
            truePingEnabled: boolValue("truePingEnabled", default: false),
            truePingURL: defaults.string(forKey: "truePingURL") ?? "https://cp.cloudflare.com/generate_204",
            forceDirectDomains: directDomains,
            forceProxyDomains: proxyDomains
        )
    }
}
