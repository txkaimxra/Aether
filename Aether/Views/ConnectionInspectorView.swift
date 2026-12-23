import SwiftUI

struct ConnectionInspectorView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var filter: InspectorFilter = .all
    @State private var query = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Color.white.opacity(0.3))
                    Text(L10n.inspectorEmpty)
                        .font(AetherFont.mono(12, weight: .medium))
                        .foregroundStyle(AetherColor.textSecondary)
                }
            } else {
                List {
                    ForEach(filtered) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(entry.domain)
                                    .font(AetherFont.mono(13, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.92))
                                    .lineLimit(1)
                                Spacer()
                                Text(entry.mark.rawValue)
                                    .font(AetherFont.mono(10, weight: .semibold))
                                    .foregroundStyle(entry.mark == .proxy ? viewModel.accent : Color.white.opacity(0.55))
                            }
                            HStack {
                                Text(entry.protocolName)
                                Spacer()
                                Text(Formatters.bytesCompact(entry.bytes))
                                Text(timeText(entry.timestamp))
                            }
                            .font(AetherFont.mono(11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.5))
                        }
                        .listRowBackground(Color.white.opacity(0.03))
                        .swipeActions(edge: .trailing) {
                            Button(L10n.inspectorForceDirect) {
                                viewModel.forceRoute(domain: entry.domain, mark: .direct)
                            }
                            .tint(.gray)
                            Button(L10n.inspectorForceProxy) {
                                viewModel.forceRoute(domain: entry.domain, mark: .proxy)
                            }
                            .tint(viewModel.accent)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(L10n.connectionInspector)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: L10n.inspectorDomainPrompt)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Filter", selection: $filter) {
                    ForEach(InspectorFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.inspectorClear) {
                    viewModel.clearConnectionLogs()
                }
                .disabled(viewModel.connectionLogs.isEmpty)
            }
        }
    }

    private var filtered: [ConnectionLogEntry] {
        viewModel.connectionLogs.filter { entry in
            let mark = viewModel.settings.forcedMark(for: entry.domain) ?? entry.mark
            let matchesFilter = filter == .all || mark.rawValue.lowercased() == filter.rawValue.lowercased()
            let matchesQuery = query.isEmpty || entry.domain.localizedCaseInsensitiveContains(query)
            return matchesFilter && matchesQuery
        }
        .map { entry in
            var copy = entry
            if let forced = viewModel.settings.forcedMark(for: entry.domain) {
                copy.mark = forced
            }
            return copy
        }
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

private enum InspectorFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case proxy = "Proxy"
    case direct = "Direct"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L10n.inspectorFilterAll
        case .proxy: return "PROXY"
        case .direct: return "DIRECT"
        }
    }
}
