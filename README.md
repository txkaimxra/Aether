# Aether

iOS SwiftUI VPN client powered by `sing-box` (`Libbox.xcframework` 1.11.11) and `NEPacketTunnelProvider`, with AMOLED + Liquid Glass UI, live ping telemetry, subscriptions, smart routing, and full Russian/English localization.

## Targets
- **Aether** (`app.sapodilla733.ruby4928`): Main SwiftUI application using `RealVPNService` (`NETunnelProviderManager`, App Groups, `sendProviderMessage`).
- **PacketTunnel** (`app.sapodilla733.ruby4928.PacketTunnel`): iOS `NetworkExtension` (`NEPacketTunnelProvider`) embedding `Libbox.xcframework` via Swift Package Manager.
- **Shared**: App Groups storage (`group.cbd506bf63b4b5f6.1`), IPC models, multi-protocol URI parser (`vless://`, `vmess://`, `trojan://`, `ss://`, `hysteria2://`), and `SingBoxConfigBuilder`.

## Build

```bash
xcodegen generate
open Aether.xcodeproj
```

Select a physical iOS 17+ device (Network Extensions require an iOS device) or run the GitHub Actions workflow `.github/workflows/ios-build.yml`.
