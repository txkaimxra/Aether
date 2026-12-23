import SwiftUI
import UIKit

struct ServersTabView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            List {
                if !viewModel.favoriteServers.isEmpty {
                    Section {
                        ForEach(viewModel.favoriteServers) { node in
                            serverRow(node, isFavorite: true)
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(viewModel.accent)
                            Text(L10n.favoritesSection)
                        }
                    }
                }

                ForEach(viewModel.nonFavoriteGroupedServers, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.nodes) { node in
                            serverRow(node, isFavorite: false)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listStyle(.insetGrouped)
            .background(Color.black.ignoresSafeArea())
            .overlay {
                if viewModel.servers.isEmpty {
                    emptyState
                }
            }
            .overlay(alignment: .top) {
                if let toast = viewModel.serversToastMessage {
                    Text(toast)
                        .font(AetherFont.mono(11, weight: .semibold))
                        .foregroundStyle(viewModel.accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .interactiveGlassCapsule(accent: viewModel.accent.opacity(0.45))
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.serversToastMessage)
            .navigationTitle(L10n.serversTitle)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $viewModel.searchQuery,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: L10n.searchServersPlaceholder
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.pingAll()
                    } label: {
                        if viewModel.isPingingAll {
                            ProgressView().tint(.white)
                        } else {
                            Text(L10n.pingAll)
                                .font(AetherFont.mono(12, weight: .semibold))
                        }
                    }
                    .disabled(viewModel.isPingingAll || viewModel.servers.isEmpty)
                }
            }
            .sheet(isPresented: $viewModel.showAddSubscription) {
                AddSubscriptionSheet()
                    .environmentObject(viewModel)
            }
            .task {
                // Periodic real-time ping refresh while viewing the Servers tab
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    guard !Task.isCancelled else { break }
                    await viewModel.refreshVisiblePingsQuietly()
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "network.slash")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.white.opacity(0.35))
            Text(L10n.emptyServersTitle)
                .font(AetherFont.body(17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.88))
            Text(L10n.emptyServersSubtitle)
                .font(AetherFont.body(13))
                .foregroundStyle(AetherColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                viewModel.showAddSubscription = true
            } label: {
                Text(L10n.addSubscriptionCTA)
                    .font(AetherFont.body(14, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private func serverRow(_ node: ServerNode, isFavorite: Bool) -> some View {
        Button {
            viewModel.select(node)
        } label: {
            HStack(spacing: 12) {
                Text(node.countryCode)
                    .font(AetherFont.mono(11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Circle().strokeBorder(
                            isFavorite ? viewModel.accent.opacity(0.55) : Color.white.opacity(0.16),
                            lineWidth: 0.75
                        )
                    }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(viewModel.accent)
                        }
                        Text(node.name)
                            .font(AetherFont.body(16, weight: .medium))
                            .foregroundStyle(AetherColor.textPrimary)
                            .lineLimit(1)
                    }
                    Text(node.protocolType)
                        .font(AetherFont.body(11, weight: .semibold))
                        .foregroundStyle(AetherColor.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.06), in: Capsule())
                }
                Spacer()
                if viewModel.pingingIDs.contains(node.id) {
                    ProgressView().tint(.white)
                } else {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(AetherColor.ping(node.pingMs))
                            .frame(width: 6, height: 6)
                        Text(Formatters.ping(node.pingMs))
                            .font(AetherFont.mono(13, weight: .medium))
                            .foregroundStyle(AetherColor.textSecondary)
                    }
                }
                if node.id == viewModel.selectedServerID {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(viewModel.accent)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.white.opacity(0.03))
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                viewModel.toggleFavorite(node)
            } label: {
                Label(
                    isFavorite ? L10n.unpinFavorite : L10n.pinFavorite,
                    systemImage: isFavorite ? "star.slash" : "star.fill"
                )
            }
            .tint(isFavorite ? .gray : viewModel.accent)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                viewModel.copyURI(for: node)
            } label: {
                Label(L10n.copyURIAction, systemImage: "doc.on.doc")
            }
            .tint(.white.opacity(0.28))

            Button {
                viewModel.pingSingle(node)
            } label: {
                Label(L10n.pingSingleAction, systemImage: "waveform.path.ecg")
            }
            .tint(viewModel.accent)
        }
        .contextMenu {
            Button {
                viewModel.toggleFavorite(node)
            } label: {
                Label(isFavorite ? L10n.unpinFavorite : L10n.pinFavorite, systemImage: isFavorite ? "star.slash" : "star")
            }
            Button {
                viewModel.pingSingle(node)
            } label: {
                Label(L10n.pingSingleAction, systemImage: "waveform.path.ecg")
            }
            Button {
                viewModel.copyURI(for: node)
            } label: {
                Label(L10n.copyURIAction, systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                viewModel.delete(node)
            } label: {
                Label(L10n.delete, systemImage: "trash")
            }
        }
    }
}

#Preview {
    ServersTabView()
        .environmentObject(AppViewModel(service: MockVPNService()))
}
