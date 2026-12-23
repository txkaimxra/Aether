import SwiftUI

struct ConnectionControlView: View {
    let state: ConnectionState
    let accent: Color
    let sessionText: String
    let snoozeRemaining: TimeInterval?
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        VStack(spacing: 22) {
            Text(statusTitle)
                .font(AetherFont.mono(12, weight: .semibold))
                .tracking(3.2)
                .foregroundStyle(statusColor)

            Text(ASCIITimerMatrix.render(timerText))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .lineSpacing(-3)
                .multilineTextAlignment(.center)
                .foregroundStyle(timerColor)
                .fixedSize(horizontal: true, vertical: true)
                .minimumScaleFactor(0.75)
                .accessibilityLabel(timerText)

            Button(action: triggerPress) {
                Text(buttonTitle)
                    .font(AetherFont.mono(13, weight: .semibold))
                    .tracking(2.0)
                    .foregroundStyle(buttonColor)
                    .padding(.horizontal, 30)
                    .frame(minWidth: 204, minHeight: 48)
                    .interactiveGlassCapsule(accent: buttonColor, isPressed: isPressed)
                    .scaleEffect(isPressed ? 0.97 : 1.0)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(state == .disconnecting)
        }
        .padding(.horizontal, 16)
        .background(Color.clear)
    }

    private var statusTitle: String {
        if snoozeRemaining != nil {
            return L10n.actionPause
        }
        return state.telemetryTitle
    }

    private var timerText: String {
        if let remaining = snoozeRemaining {
            return Formatters.session(remaining)
        }
        return state == .connected ? sessionText : "00:00:00"
    }

    private var buttonTitle: String {
        if snoozeRemaining != nil {
            return L10n.actionConnect
        }
        switch state {
        case .connected: return L10n.actionDisconnect
        case .connecting: return L10n.actionCancelConnect
        case .disconnecting: return L10n.actionDisconnecting
        default: return L10n.actionConnect
        }
    }

    private var statusColor: Color {
        if snoozeRemaining != nil {
            return AetherColor.amber
        }
        switch state {
        case .connected: return accent
        case .connecting, .disconnecting: return AetherColor.amber
        case .error: return AetherColor.danger
        case .disconnected: return Color.white.opacity(0.76)
        }
    }

    private var timerColor: Color {
        if snoozeRemaining != nil {
            return AetherColor.amber
        }
        switch state {
        case .connected: return accent
        case .connecting, .disconnecting: return AetherColor.amber
        case .error: return AetherColor.danger
        case .disconnected: return Color.white
        }
    }

    private var buttonColor: Color {
        if snoozeRemaining != nil {
            return accent
        }
        switch state {
        case .connected: return accent
        case .connecting, .disconnecting: return AetherColor.amber
        case .error: return AetherColor.danger
        case .disconnected: return Color.white
        }
    }

    private func triggerPress() {
        withAnimation(.easeOut(duration: 0.12)) {
            isPressed = true
        }
        action()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            withAnimation(.easeIn(duration: 0.16)) {
                isPressed = false
            }
        }
    }
}

/// Dense 5-row block-matrix ASCII font with fixed 3-column digit width (and 1-column colon)
/// so the timer never shifts width as seconds tick.
private enum ASCIITimerMatrix {
    private static let glyphs: [Character: [String]] = [
        "0": [
            "█▀█",
            "█ █",
            "█ █",
            "█ █",
            "█▄█"
        ],
        "1": [
            "▄█ ",
            " █ ",
            " █ ",
            " █ ",
            "▄█▄"
        ],
        "2": [
            "▀▀█",
            "  █",
            "█▀▀",
            "█  ",
            "█▄▄"
        ],
        "3": [
            "▀▀█",
            "  █",
            "▀▀█",
            "  █",
            "▄▄█"
        ],
        "4": [
            "█ █",
            "█ █",
            "▀▀█",
            "  █",
            "  █"
        ],
        "5": [
            "█▀▀",
            "█  ",
            "▀▀█",
            "  █",
            "▄▄█"
        ],
        "6": [
            "█▀▀",
            "█  ",
            "█▀█",
            "█ █",
            "█▄█"
        ],
        "7": [
            "▀▀█",
            "  █",
            "  █",
            "  █",
            "  █"
        ],
        "8": [
            "█▀█",
            "█ █",
            "█▀█",
            "█ █",
            "█▄█"
        ],
        "9": [
            "█▀█",
            "█ █",
            "▀▀█",
            "  █",
            "▄▄█"
        ],
        ":": [
            " ",
            "▄",
            " ",
            "▀",
            " "
        ]
    ]

    private static let fallback = ["   ", "   ", "   ", "   ", "   "]

    static func render(_ text: String) -> String {
        let rowsCount = 5
        var rows = Array(repeating: "", count: rowsCount)
        let characters = Array(text)

        for (charIndex, char) in characters.enumerated() {
            let art = glyphs[char] ?? fallback
            for row in 0..<rowsCount {
                if charIndex > 0 {
                    rows[row].append(" ")
                }
                rows[row].append(art[row])
            }
        }
        return rows.joined(separator: "\n")
    }
}
