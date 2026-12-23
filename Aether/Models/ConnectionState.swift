import Foundation

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case error(String)

    var title: String {
        switch self {
        case .disconnected: return L10n.stateDisconnected
        case .connecting: return L10n.stateConnecting
        case .connected: return L10n.stateConnected
        case .disconnecting: return L10n.stateDisconnecting
        case .error: return L10n.stateError
        }
    }

    var telemetryTitle: String {
        switch self {
        case .disconnected: return L10n.telemetryOffline
        case .connecting: return L10n.telemetryConnecting
        case .connected: return L10n.telemetryActive
        case .disconnecting: return L10n.telemetryClosing
        case .error: return L10n.telemetryError
        }
    }

    var isBusy: Bool {
        switch self {
        case .connecting, .disconnecting: return true
        default: return false
        }
    }
}
