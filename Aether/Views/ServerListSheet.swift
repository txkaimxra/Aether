import SwiftUI

/// Compatibility wrapper forwarding to `ServersTabView`.
struct ServerListSheet: View {
    var body: some View {
        ServersTabView()
    }
}

#Preview {
    ServerListSheet()
        .environmentObject(AppViewModel(service: MockVPNService()))
}
