import Foundation

enum SingBoxConfigBuilder {
    static let bankAndMarketplaceDomains: [String] = [
        "sberbank.ru", "online.sberbank.ru", "sber.ru", "sberbank.com",
        "tinkoff.ru", "tbank.ru", "t-bank.ru",
        "vtb.ru", "online.vtb.ru",
        "alfabank.ru", "alfa.me",
        "gazprombank.ru", "raiffeisen.ru", "sovcombank.ru",
        "psbank.ru", "open.ru", "rshb.ru", "rosbank.ru", "mtsbank.ru", "pochtabank.ru",
        "yoomoney.ru", "nspk.ru", "mirpayonline.ru",
        "ozon.ru", "ozonusercontent.com",
        "wildberries.ru", "wb.ru", "wbstatic.net", "wbbasket.ru",
        "market.yandex.ru", "yandex.ru", "ya.ru", "yandex.net", "yastatic.net",
        "megamarket.ru", "avito.ru", "dns-shop.ru", "mvideo.ru", "citilink.ru", "lamoda.ru",
        "gosuslugi.ru", "esia.gosuslugi.ru", "nalog.ru", "nalog.gov.ru", "mos.ru",
        "vk.com", "vk.ru", "userapi.com", "ok.ru", "mail.ru",
        "rzd.ru", "aeroflot.ru", "s7.ru", "2gis.ru", "kinopoisk.ru",
        "mts.ru", "beeline.ru", "megafon.ru", "tele2.ru", "t2.ru", "rt.ru"
    ]

    static let proxyMediaDomains: [String] = [
        "youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "ggpht.com",
        "youtubei.googleapis.com", "yt3.ggpht.com", "youtube-nocookie.com",
        "discord.com", "discord.gg", "discordapp.com", "discordapp.net",
        "discord.media", "discordcdn.com", "discordstatus.com",
        "instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net",
        "x.com", "twitter.com", "twimg.com", "t.co",
        "openai.com", "chatgpt.com", "oaistatic.com", "oaiusercontent.com",
        "claude.ai", "anthropic.com",
        "spotify.com", "scdn.co", "netflix.com", "nflxvideo.net",
        "twitch.tv", "jtvnw.net", "medium.com", "linkedin.com", "rutracker.org"
    ]

    static let adAndTrackerDomains: [String] = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "adservice.google.com", "pagead2.googlesyndication.com",
        "an.yandex.ru", "mc.yandex.ru", "adfox.ru", "bs.yandex.ru",
        "ads.vk.com", "top-fwz1.mail.ru", "ad.mail.ru", "r.mradx.net",
        "ads.facebook.com", "analytics.tiktok.com", "app-measurement.com",
        "adjust.com", "appsflyer.com", "branch.io", "amplitude.com",
        "mixpanel.com", "taboola.com", "outbrain.com", "criteo.com",
        "pubmatic.com", "adnxs.com", "rubiconproject.com", "scorecardresearch.com"
    ]

    static let lanSuffixes: [String] = [
        "local", "lan", "arpa", "home.arpa", "localhost", "internal"
    ]

    static func buildJSON(for node: ServerNode, settings: TunnelSettingsSnapshot) throws -> String {
        let proxyOutbound = try SubscriptionParser.buildSingBoxOutbound(from: node.rawURI, tag: "proxy")
        let directOutbound: [String: Any] = [
            "type": "direct",
            "tag": "direct"
        ]

        var routeRules: [[String: Any]] = [
            ["action": "sniff"],
            ["protocol": "dns", "action": "hijack-dns"]
        ]

        var dnsRules: [[String: Any]] = [
            ["outbound": "any", "server": "dns-local"]
        ]

        // 1. Highest priority: User overrides from Connection Inspector
        if !settings.forceDirectDomains.isEmpty {
            routeRules.append([
                "domain_suffix": settings.forceDirectDomains,
                "outbound": "direct"
            ])
            dnsRules.append([
                "domain_suffix": settings.forceDirectDomains,
                "server": "dns-direct"
            ])
        }

        if !settings.forceProxyDomains.isEmpty {
            routeRules.append([
                "domain_suffix": settings.forceProxyDomains,
                "outbound": "proxy"
            ])
            dnsRules.append([
                "domain_suffix": settings.forceProxyDomains,
                "server": "dns-remote"
            ])
        }

        // 2. Block Ads & Trackers
        if settings.blockAds {
            routeRules.append([
                "domain_suffix": adAndTrackerDomains,
                "action": "reject"
            ])
            dnsRules.append([
                "domain_suffix": adAndTrackerDomains,
                "server": "dns-block",
                "disable_cache": true
            ])
        }

        // 3. Bypass LAN
        let shouldBypassLAN = settings.bypassLAN || settings.routingMode == .bypassLAN || settings.routingMode == .smart
        if shouldBypassLAN {
            routeRules.append([
                "ip_is_private": true,
                "outbound": "direct"
            ])
            routeRules.append([
                "domain_suffix": lanSuffixes,
                "outbound": "direct"
            ])
            dnsRules.append([
                "domain_suffix": lanSuffixes,
                "server": "dns-local"
            ])
        }

        // 4. Proxy: YouTube / Discord & media
        if settings.proxyMedia {
            routeRules.append([
                "domain_suffix": proxyMediaDomains,
                "outbound": "proxy"
            ])
            dnsRules.append([
                "domain_suffix": proxyMediaDomains,
                "server": "dns-remote"
            ])
        }

        // 5. Direct: Banks & Marketplaces (+ .ru domains in Smart mode)
        if settings.routingMode != .global {
            if settings.directBanks {
                routeRules.append([
                    "domain_suffix": bankAndMarketplaceDomains,
                    "outbound": "direct"
                ])
                dnsRules.append([
                    "domain_suffix": bankAndMarketplaceDomains,
                    "server": "dns-direct"
                ])
            }
            if settings.routingMode == .smart {
                routeRules.append([
                    "domain_suffix": ["ru", "su", "xn--p1ai"],
                    "outbound": "direct"
                ])
                dnsRules.append([
                    "domain_suffix": ["ru", "su", "xn--p1ai"],
                    "server": "dns-direct"
                ])
            }
        }

        let dnsConfig: [String: Any] = [
            "servers": [
                [
                    "tag": "dns-remote",
                    "address": "https://1.1.1.1/dns-query",
                    "address_resolver": "dns-local",
                    "detour": "proxy"
                ],
                [
                    "tag": "dns-direct",
                    "address": "77.88.8.8",
                    "detour": "direct"
                ],
                [
                    "tag": "dns-local",
                    "address": "local",
                    "detour": "direct"
                ],
                [
                    "tag": "dns-block",
                    "address": "rcode://success"
                ]
            ],
            "rules": dnsRules,
            "final": "dns-remote",
            "strategy": "ipv4_only"
        ]

        let tunInbound: [String: Any] = [
            "type": "tun",
            "tag": "tun-in",
            "address": ["172.19.0.1/30"],
            "mtu": 1400,
            "auto_route": true,
            "strict_route": settings.killSwitch,
            "stack": "gvisor"
        ]

        let routeConfig: [String: Any] = [
            "rules": routeRules,
            "final": "proxy",
            "auto_detect_interface": true
        ]

        let experimentalConfig: [String: Any] = [
            "clash_api": [
                "external_controller": "127.0.0.1:\(AppGroup.clashAPIPort)",
                "secret": AppGroup.clashAPISecret,
                "default_mode": "rule"
            ]
        ]

        let rootConfig: [String: Any] = [
            "log": [
                "disabled": false,
                "level": "info",
                "timestamp": true
            ],
            "dns": dnsConfig,
            "inbounds": [tunInbound],
            "outbounds": [proxyOutbound, directOutbound],
            "route": routeConfig,
            "experimental": experimentalConfig
        ]

        let data = try JSONSerialization.data(withJSONObject: rootConfig, options: [.prettyPrinted, .sortedKeys])
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw SubscriptionParserError.invalidURI("config serialization")
        }
        return jsonString
    }
}
