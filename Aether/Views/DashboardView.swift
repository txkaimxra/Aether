import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var ipCopied = false
    @State private var ipCopiedTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            ASCIIBackgroundView(
                state: viewModel.state,
                accent: viewModel.accent,
                downloadSpeedBytesPerSec: viewModel.stats.downloadSpeedBytesPerSec,
                opacity: mutedASCIIOpacity,
                scene: viewModel.settings.asciiBackgroundEnabled ? viewModel.settings.asciiScene : .off,
                style: viewModel.settings.asciiStyle,
                density: viewModel.settings.asciiDensity,
                customFrames: viewModel.customArtFrames
            )

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                Spacer(minLength: 16)

                ConnectionControlView(
                    state: viewModel.state,
                    accent: viewModel.accent,
                    sessionText: Formatters.session(viewModel.sessionElapsed),
                    snoozeRemaining: viewModel.snoozeRemaining,
                    action: viewModel.toggleConnection
                )

                if viewModel.settings.snoozeEnabled, viewModel.state == .connected || viewModel.snoozeRemaining != nil {
                    snoozeBar
                        .padding(.top, 14)
                }

                if let banner = viewModel.bannerMessage {
                    Text(banner)
                        .font(AetherFont.mono(11, weight: .medium))
                        .foregroundStyle(AetherColor.danger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                }

                Spacer(minLength: 16)

                telemetryCard
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
        }
        .onChange(of: viewModel.selectedServerID) { _, _ in
            viewModel.refreshLivePingTarget()
        }
        .onDisappear {
            ipCopiedTask?.cancel()
        }
    }

    private var mutedASCIIOpacity: Double {
        max(0.04, min(0.48, viewModel.settings.asciiOpacity * 0.78))
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AETHER")
                        .font(AetherFont.mono(12, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(Color.white.opacity(0.92))
                    Text(activeNodeSubtitle)
                        .font(AetherFont.mono(10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.48))
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                viewModel.cycleASCIIScene()
            } label: {
                Text(L10n.sceneChip(viewModel.asciiScene))
                    .font(AetherFont.mono(9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .frame(minWidth: 52, minHeight: 30)
                    .padding(.horizontal, 10)
                    .interactiveGlassCapsule(accent: Color.white.opacity(0.24))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.asciiSceneLabel)
        }
    }

    private var activeNodeSubtitle: String {
        guard let server = viewModel.selectedServer else {
            return L10n.noNodeSelected
        }
        return "\(server.countryCode) · \(server.protocolType)"
    }

    private var statusColor: Color {
        if viewModel.snoozeRemaining != nil {
            return AetherColor.amber
        }
        switch viewModel.state {
        case .connected: return viewModel.accent
        case .connecting, .disconnecting: return AetherColor.amber
        case .error: return AetherColor.danger
        case .disconnected: return Color.white.opacity(0.35)
        }
    }

    private var telemetryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            LivePingChartView(history: viewModel.telemetry.pingHistory, accent: viewModel.accent)

            HStack(spacing: 10) {
                Text(Formatters.ping(viewModel.telemetry.pingMs))
                Text("|")
                    .foregroundStyle(Color.white.opacity(0.28))
                Text("±\(viewModel.telemetry.jitterMs) \(L10n.unitMs) \(L10n.jitterSuffix)")
                Text("|")
                    .foregroundStyle(Color.white.opacity(0.28))
                Text(String(format: "%.0f%% %@", viewModel.telemetry.packetLossPercent, L10n.lossSuffix))
            }
            .font(AetherFont.mono(12, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.82))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)

            HStack(spacing: 0) {
                metric(title: L10n.metricDown, value: Formatters.speed(viewModel.stats.downloadSpeedBytesPerSec), unit: L10n.unitMBps)
                metric(title: L10n.metricUp, value: Formatters.speed(viewModel.stats.uploadSpeedBytesPerSec), unit: L10n.unitMBps)
                metric(title: L10n.metricTotal, value: Formatters.volume(viewModel.stats.totalBytes), unit: "")
            }

            HStack(spacing: 8) {
                Button {
                    Haptics.light()
                    viewModel.hideExternalIP.toggle()
                } label: {
                    Image(systemName: viewModel.hideExternalIP ? "eye.slash" : "eye")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .frame(width: 24, height: 22, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(viewModel.hideExternalIP ? L10n.showIP : L10n.hideIP)

                Button {
                    copyExternalIP()
                } label: {
                    HStack(spacing: 6) {
                        Text(ipDisplayText)
                            .font(AetherFont.mono(11, weight: ipCopied ? .semibold : .medium))
                            .foregroundStyle(ipCopied ? viewModel.accent : Color.white.opacity(0.56))
                        if !ipCopied, viewModel.externalIP != "—" {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.32))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tapToCopyIP)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.black.opacity(0.75))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        }
    }

    private var ipDisplayText: String {
        if ipCopied {
            return L10n.copiedUpper
        }
        return viewModel.hideExternalIP ? "•••.•••.•••.•••" : viewModel.externalIP
    }

    private func copyExternalIP() {
        let ip = viewModel.externalIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty, ip != "—" else { return }
        UIPasteboard.general.string = ip
        Haptics.light()
        withAnimation(.easeOut(duration: 0.15)) {
            ipCopied = true
        }
        ipCopiedTask?.cancel()
        ipCopiedTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.2)) {
                    ipCopied = false
                }
            }
        }
    }

    private var snoozeBar: some View {
        HStack(spacing: 10) {
            if let remaining = viewModel.snoozeRemaining {
                Text("\(L10n.actionResume) \(Formatters.countdown(remaining))")
                    .font(AetherFont.mono(11, weight: .semibold))
                    .foregroundStyle(AetherColor.amber)
                    .monospacedDigit()
                Text("|")
                    .foregroundStyle(Color.white.opacity(0.24))
                Button(L10n.actionCancelPause) {
                    viewModel.cancelSnooze(reconnectNow: false)
                }
                .foregroundStyle(Color.white.opacity(0.8))
            } else {
                Text(L10n.actionPause)
                    .foregroundStyle(Color.white.opacity(0.55))
                Button(L10n.minutesShort(5).uppercased()) { viewModel.snooze(minutes: 5) }
                Text("·")
                    .foregroundStyle(Color.white.opacity(0.28))
                Button(L10n.minutesShort(15).uppercased()) { viewModel.snooze(minutes: 15) }
            }
        }
        .font(AetherFont.mono(11, weight: .semibold))
        .foregroundStyle(Color.white.opacity(0.86))
        .padding(.horizontal, 14)
        .frame(height: 30)
        .interactiveGlassCapsule(accent: Color.white.opacity(0.22))
    }

    private func metric(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AetherFont.mono(10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.62))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(AetherFont.mono(16, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                if !unit.isEmpty {
                    Text(unit)
                        .font(AetherFont.mono(9, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    DashboardView()
        .environmentObject(AppViewModel(service: MockVPNService()))
}
