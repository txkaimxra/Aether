import PhotosUI
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                List {
                    Section(L10n.subscriptionsSection) {
                        ForEach(viewModel.subscriptions) { subscription in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(subscription.name)
                                        .font(AetherFont.body(16, weight: .semibold))
                                    Text("\(L10n.serverCount(viewModel.serverCount(for: subscription))) · \(Formatters.relative(subscription.lastUpdated))")
                                        .font(AetherFont.body(12))
                                        .foregroundStyle(AetherColor.textSecondary)
                                }
                                Spacer()
                                if !subscription.url.isEmpty {
                                    Button {
                                        viewModel.refresh(subscription)
                                    } label: {
                                        if viewModel.refreshingIDs.contains(subscription.id) {
                                            ProgressView().tint(.white)
                                        } else {
                                            Image(systemName: "arrow.clockwise")
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .listRowBackground(Color.white.opacity(0.04))
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    viewModel.deleteSubscription(subscription)
                                } label: {
                                    Label(L10n.delete, systemImage: "trash")
                                }
                            }
                        }
                        Button(L10n.addSubscriptionKeyButton) {
                            viewModel.showAddSubscription = true
                        }
                        .listRowBackground(Color.white.opacity(0.04))
                    }

                    Section {
                        NavigationLink(L10n.connectionAndStability) { ConnectionSettingsView() }
                        NavigationLink(L10n.routingAndBypass) { RoutingSettingsView() }
                        NavigationLink(L10n.quickControlsAndUI) { QuickControlsSettingsView() }
                    }
                    .listRowBackground(Color.white.opacity(0.04))
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(L10n.settingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $viewModel.showAddSubscription) {
                AddSubscriptionSheet()
                    .environmentObject(viewModel)
            }
        }
    }
}

struct ConnectionSettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        Form {
            Toggle(L10n.autoFallback, isOn: $viewModel.settings.autoFallback)
            if viewModel.settings.autoFallback {
                Picker(L10n.packetLossThreshold, selection: $viewModel.settings.packetLossThreshold) {
                    Text("5%").tag(5)
                    Text("10%").tag(10)
                    Text("15%").tag(15)
                    Text("20%").tag(20)
                }
                Picker(L10n.pingSpikeTimeout, selection: $viewModel.settings.pingSpikeTimeout) {
                    Text(L10n.secondsShort(5)).tag(5)
                    Text(L10n.secondsShort(10)).tag(10)
                    Text(L10n.secondsShort(15)).tag(15)
                }
            }

            Toggle(L10n.truePingTitle, isOn: $viewModel.settings.truePingEnabled)
                .onChange(of: viewModel.settings.truePingEnabled) { _, _ in
                    viewModel.applyTruePingChange()
                }
            if viewModel.settings.truePingEnabled {
                TextField(L10n.checkURLPlaceholder, text: $viewModel.settings.truePingURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(AetherFont.mono(12))
                    .onSubmit { viewModel.applyTruePingChange() }
            }

            Toggle(L10n.killSwitch, isOn: $viewModel.settings.killSwitch)
                .onChange(of: viewModel.settings.killSwitch) { _, _ in
                    viewModel.applyVPNSettingsChange()
                }

            Toggle(L10n.onDemandTitle, isOn: $viewModel.settings.onDemandEnabled)
                .onChange(of: viewModel.settings.onDemandEnabled) { _, _ in
                    viewModel.applyVPNSettingsChange()
                }
            if viewModel.settings.onDemandEnabled {
                Toggle(L10n.autoConnectCellular, isOn: $viewModel.settings.autoConnectCellular)
                    .onChange(of: viewModel.settings.autoConnectCellular) { _, _ in
                        viewModel.applyVPNSettingsChange()
                    }
                Toggle(L10n.autoConnectUntrustedWiFi, isOn: $viewModel.settings.autoConnectUntrustedWiFi)
                    .onChange(of: viewModel.settings.autoConnectUntrustedWiFi) { _, _ in
                        viewModel.applyVPNSettingsChange()
                    }
                Picker(L10n.preferredCellularNode, selection: $viewModel.settings.preferredCellularNode) {
                    Text(L10n.automatic).tag("")
                    ForEach(viewModel.servers) { server in
                        Text(server.name).tag(server.id.uuidString)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L10n.connectionAndStability)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RoutingSettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        Form {
            Picker(L10n.routingMode, selection: routingBinding) {
                ForEach(RoutingMode.allCases) { mode in
                    Text(L10n.routingModeTitle(mode)).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle(L10n.bypassLAN, isOn: $viewModel.settings.bypassLAN)
                .onChange(of: viewModel.settings.bypassLAN) { _, _ in
                    viewModel.applyRoutingChange()
                }
            Toggle(L10n.directBanks, isOn: $viewModel.settings.directBanks)
                .onChange(of: viewModel.settings.directBanks) { _, _ in
                    viewModel.applyRoutingChange()
                }
            Toggle(L10n.proxyMedia, isOn: $viewModel.settings.proxyMedia)
                .onChange(of: viewModel.settings.proxyMedia) { _, _ in
                    viewModel.applyRoutingChange()
                }
            Toggle(L10n.blockAds, isOn: $viewModel.settings.blockAds)
                .onChange(of: viewModel.settings.blockAds) { _, _ in
                    viewModel.applyRoutingChange()
                }

            NavigationLink(L10n.connectionInspector) {
                ConnectionInspectorView()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L10n.routingAndBypass)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var routingBinding: Binding<RoutingMode> {
        Binding(
            get: { viewModel.settings.routingMode },
            set: {
                viewModel.settings.routingMode = $0
                viewModel.applyRoutingChange()
            }
        )
    }
}

struct QuickControlsSettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        Form {
            Picker(L10n.languageTitle, selection: languageBinding) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.segmented)

            Toggle(L10n.pauseTimerTitle, isOn: $viewModel.settings.snoozeEnabled)
            Toggle(L10n.liveActivityTitle, isOn: $viewModel.settings.liveActivityEnabled)

            Picker(L10n.asciiSceneLabel, selection: sceneBinding) {
                ForEach(ASCIIScene.allCases) { scene in
                    Text(L10n.sceneTitle(scene)).tag(scene)
                }
            }
            Picker(L10n.asciiStyleLabel, selection: styleBinding) {
                ForEach(ASCIIRenderStyle.allCases) { style in
                    Text(L10n.styleTitle(style)).tag(style)
                }
            }
            .pickerStyle(.segmented)

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Text(L10n.importImageToASCII)
            }
            .onChange(of: pickerItem) { _, item in
                Task {
                    guard let item, let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else { return }
                    viewModel.importASCII(from: image)
                }
            }

            if viewModel.settings.asciiScene == .custom, !viewModel.hasUserCustomArt {
                Text(L10n.customSceneEmptyPrompt)
                    .font(AetherFont.mono(11, weight: .regular))
                    .foregroundStyle(AetherColor.textSecondary)
            }

            if viewModel.hasUserCustomArt {
                Button(L10n.resetCustomArt, role: .destructive) {
                    viewModel.resetCustomArt()
                }
            }

            VStack(alignment: .leading) {
                Text(L10n.asciiOpacity(viewModel.settings.asciiOpacity))
                    .font(AetherFont.mono(12))
                Slider(value: $viewModel.settings.asciiOpacity, in: 0.05...0.60)
            }
            Picker(L10n.asciiDensityLabel, selection: densityBinding) {
                ForEach(ASCIIDensity.allCases) { density in
                    Text(L10n.densityTitle(density)).tag(density)
                }
            }
            .pickerStyle(.segmented)

            Picker(L10n.accentThemeLabel, selection: accentBinding) {
                ForEach(AccentTheme.allCases) { theme in
                    Text(L10n.accentThemeTitle(theme)).tag(theme)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L10n.quickControlsAndUI)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { viewModel.settings.appLanguage },
            set: {
                Haptics.light()
                viewModel.settings.appLanguage = $0
            }
        )
    }

    private var sceneBinding: Binding<ASCIIScene> {
        Binding(get: { viewModel.settings.asciiScene }, set: {
            viewModel.settings.asciiScene = $0
            viewModel.settings.asciiBackgroundEnabled = $0 != .off
        })
    }

    private var styleBinding: Binding<ASCIIRenderStyle> {
        Binding(get: { viewModel.settings.asciiStyle }, set: {
            viewModel.settings.asciiStyle = $0
            viewModel.rebuildCustomArt()
        })
    }

    private var densityBinding: Binding<ASCIIDensity> {
        Binding(get: { viewModel.settings.asciiDensity }, set: {
            viewModel.settings.asciiDensity = $0
            viewModel.rebuildCustomArt()
        })
    }

    private var accentBinding: Binding<AccentTheme> {
        Binding(get: { viewModel.settings.accentTheme }, set: { viewModel.settings.accentTheme = $0 })
    }
}
