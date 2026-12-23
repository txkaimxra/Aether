import SwiftUI

@main
struct AetherApp: App {
    @StateObject private var viewModel = AppViewModel(service: RealVPNService())

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(viewModel)
                .environment(\.locale, viewModel.settings.appLanguage.locale)
                .preferredColorScheme(.dark)
        }
    }
}
