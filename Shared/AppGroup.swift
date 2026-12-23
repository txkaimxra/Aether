import Foundation

enum AppGroup {
    static let identifier = "group.cbd506bf63b4b5f6.1"
    static let mainBundleIdentifier = "app.sapodilla733.ruby4928"
    static let tunnelBundleIdentifier = "app.sapodilla733.ruby4928.PacketTunnel"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return url
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AetherShared", isDirectory: true)
    }

    static var workingDirectory: URL {
        ensureDirectory(containerURL.appendingPathComponent("working", isDirectory: true))
    }

    static var tempDirectory: URL {
        ensureDirectory(containerURL.appendingPathComponent("temp", isDirectory: true))
    }

    static var activeConfigURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("active_config.json")
    }

    static var subscriptionsFileURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("subscriptions.json")
    }

    static var nodesFileURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("nodes.json")
    }

    static var statsSnapshotURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("tunnel_stats.json")
    }

    static var connectionsSnapshotURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("tunnel_connections.json")
    }

    static var activeNodeFileURL: URL {
        ensureDirectory(containerURL).appendingPathComponent("active_node.json")
    }

    static var selectedServerIDKey: String { "selectedServerID" }
    static var clashAPIPort: Int { 19090 }
    static var clashAPISecret: String { "aether-local-ipc" }

    @discardableResult
    private static func ensureDirectory(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
