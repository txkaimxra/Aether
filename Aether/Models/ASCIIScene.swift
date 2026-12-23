import Foundation

enum ASCIIScene: String, CaseIterable, Identifiable, Codable {
    case globe = "Globe"
    case topo = "Topo"
    case warp = "Warp"
    case torus = "Torus"
    case wave = "Wave"
    case custom = "Custom"
    case off = "Off"

    var id: String { rawValue }

    var next: ASCIIScene {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

enum ASCIIRenderStyle: String, CaseIterable, Identifiable, Codable {
    case filled = "Filled"
    case outline = "Outline"

    var id: String { rawValue }
}

enum ASCIIDensity: String, CaseIterable, Identifiable, Codable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"

    var id: String { rawValue }

    var columns: Int {
        switch self {
        case .low: return 84
        case .medium: return 112
        case .high: return 136
        }
    }
}
