import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { viewModel.selectedTab },
            set: { viewModel.selectTab($0) }
        )
    }

    var body: some View {
        Group {
            if #available(iOS 18.0, *) {
                TabView(selection: tabSelection) {
                    Tab(L10n.tabHome, systemImage: "shield.fill", value: AppTab.home) {
                        DashboardView()
                    }
                    Tab(L10n.tabServers, systemImage: "globe", value: AppTab.servers) {
                        ServersTabView()
                    }
                    Tab(L10n.tabSettings, systemImage: "slider.horizontal.3", value: AppTab.settings) {
                        SettingsView()
                    }
                }
            } else {
                TabView(selection: tabSelection) {
                    DashboardView()
                        .tabItem {
                            Label(L10n.tabHome, systemImage: "shield.fill")
                        }
                        .tag(AppTab.home)

                    ServersTabView()
                        .tabItem {
                            Label(L10n.tabServers, systemImage: "globe")
                        }
                        .tag(AppTab.servers)

                    SettingsView()
                        .tabItem {
                            Label(L10n.tabSettings, systemImage: "slider.horizontal.3")
                        }
                        .tag(AppTab.settings)
                }
            }
        }
        .tint(viewModel.accent)
    }
}

#Preview {
    MainTabView()
        .environmentObject(AppViewModel(service: MockVPNService()))
}
