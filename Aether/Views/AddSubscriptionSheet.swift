import SwiftUI
import UIKit

struct AddSubscriptionSheet: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isSingleKey = false
    @State private var link = ""
    @State private var userAgent = ""
    @State private var name = ""

    private var presets: [(label: String, value: String)] {
        [
            (L10n.presetDefault, ""),
            ("Happ", "Happ/1.0"),
            ("v2rayNG", "v2rayNG/1.8.0"),
            ("Hiddify", "HiddifyNext/2.0"),
            ("Clash", "clash-meta")
        ]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker(L10n.typeLabel, selection: $isSingleKey) {
                            Text(L10n.subscriptionURLTab).tag(false)
                            Text(L10n.singleKeyTab).tag(true)
                        }
                        .pickerStyle(.segmented)

                        field(
                            title: isSingleKey ? L10n.keyFieldTitle : L10n.subscriptionURLTab,
                            text: $link,
                            placeholder: isSingleKey ? "vless:// / vmess:// / trojan:// / ss:// / hy2://" : "https://..."
                        )

                        if !isSingleKey {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(L10n.customUserAgentTitle)
                                    .font(AetherFont.body(13, weight: .medium))
                                    .foregroundStyle(AetherColor.textSecondary)
                                TextField(L10n.userAgentPlaceholder, text: $userAgent)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(14)
                                    .liquidGlass(cornerRadius: 14)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(presets, id: \.value) { preset in
                                            Button(preset.label) {
                                                Haptics.selection()
                                                userAgent = preset.value
                                            }
                                            .font(AetherFont.body(12, weight: .medium))
                                            .foregroundStyle(userAgent == preset.value ? Color.black : Color.white.opacity(0.86))
                                            .padding(.horizontal, 11)
                                            .frame(height: 32)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .background(
                                                userAgent == preset.value ? Color.white : Color.white.opacity(0.08),
                                                in: Capsule()
                                            )
                                            .accessibilityLabel(preset.label)
                                        }
                                    }
                                    .padding(.trailing, 8)
                                }
                            }
                        }

                        if !isSingleKey {
                            field(title: L10n.nameFieldTitle, text: $name, placeholder: L10n.mainSubPlaceholder)
                        }

                        if let banner = viewModel.bannerMessage {
                            Text(banner)
                                .font(AetherFont.mono(11, weight: .medium))
                                .foregroundStyle(AetherColor.danger)
                        }

                        Button {
                            viewModel.addSubscription(
                                name: name,
                                value: link,
                                userAgent: userAgent,
                                isSingleKey: isSingleKey
                            )
                        } label: {
                            Group {
                                if viewModel.isAddingSubscription {
                                    ProgressView().tint(.black)
                                } else {
                                    Text(L10n.addAction)
                                        .font(AetherFont.body(16, weight: .semibold))
                                }
                            }
                            .foregroundStyle(canSubmit ? Color.black : Color.white.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                canSubmit ? Color.white : Color.white.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit || viewModel.isAddingSubscription)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(L10n.addSubscriptionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var canSubmit: Bool {
        !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func field(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(AetherFont.body(13, weight: .medium))
                .foregroundStyle(AetherColor.textSecondary)
            HStack {
                TextField(placeholder, text: text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    if let pasted = UIPasteboard.general.string {
                        text.wrappedValue = pasted
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .foregroundStyle(AetherColor.textSecondary)
                }
            }
            .padding(14)
            .liquidGlass(cornerRadius: 14)
        }
    }
}

#Preview {
    AddSubscriptionSheet()
        .environmentObject(AppViewModel(service: MockVPNService()))
}
