import Foundation

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case russian = "ru"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .russian: return "Русский"
        case .english: return "English"
        }
    }

    var locale: Locale {
        Locale(identifier: rawValue)
    }
}

enum L10n {
    static var current: AppLanguage {
        let raw = AppGroup.defaults.string(forKey: "appLanguage") ?? AppLanguage.russian.rawValue
        return AppLanguage(rawValue: raw) ?? .russian
    }

    static var isRussian: Bool { current == .russian }
    static var locale: Locale { current.locale }

    private static func t(_ ru: String, _ en: String) -> String {
        isRussian ? ru : en
    }

    // MARK: - Connection States & Dashboard
    static var stateDisconnected: String { t("Отключено", "Disconnected") }
    static var stateConnecting: String { t("Подключение...", "Connecting...") }
    static var stateConnected: String { t("Защищено", "Protected") }
    static var stateDisconnecting: String { t("Отключение...", "Disconnecting...") }
    static var stateError: String { t("Ошибка", "Error") }

    static var telemetryOffline: String { t("ОФЛАЙН", "OFFLINE") }
    static var telemetryConnecting: String { t("ПОДКЛЮЧЕНИЕ", "LINKING") }
    static var telemetryActive: String { t("АКТИВЕН", "ACTIVE") }
    static var telemetryClosing: String { t("ОТКЛЮЧЕНИЕ", "CLOSING") }
    static var telemetryError: String { t("ОШИБКА", "ERROR") }

    static var actionConnect: String { t("ПОДКЛЮЧИТЬ", "CONNECT") }
    static var actionDisconnect: String { t("ОТКЛЮЧИТЬ", "DISCONNECT") }
    static var actionCancelConnect: String { t("ОТМЕНИТЬ", "CANCEL") }
    static var actionConnecting: String { t("ПОДКЛЮЧЕНИЕ", "LINKING") }
    static var actionDisconnecting: String { t("ОТКЛЮЧЕНИЕ", "CLOSING") }
    static var actionPause: String { t("ПАУЗА", "PAUSE") }
    static var actionResume: String { t("ВОЗОБН.", "RESUME") }
    static var actionCancelPause: String { t("ОТМЕНА", "CANCEL") }

    static var noNodeSelected: String { t("НЕТ УЗЛА", "NO LINK") }
    static var selectServerHint: String { t("ВЫБРАТЬ", "SELECT") }
    static var metricDown: String { t("ВХОД", "DOWN") }
    static var metricUp: String { t("ИСХ", "UP") }
    static var metricTotal: String { t("ВСЕГО", "TOTAL") }
    static var unitMs: String { t("мс", "ms") }
    static var unitMBps: String { t("МБ/с", "MB/s") }
    static var unitMB: String { t("МБ", "MB") }
    static var unitGB: String { t("ГБ", "GB") }
    static var unitKB: String { t("КБ", "KB") }
    static var jitterSuffix: String { t("джиттер", "jitter") }
    static var lossSuffix: String { t("потерь", "loss") }
    static var showIP: String { t("Показать IP", "Show IP") }
    static var hideIP: String { t("Скрыть IP", "Hide IP") }
    static var copiedUpper: String { t("СКОПИРОВАНО", "COPIED") }
    static var uriCopied: String { t("URI скопирован", "URI copied") }
    static var tapToCopyIP: String { t("Скопировать IP", "Copy IP") }

    // MARK: - Bottom Tabs
    static var tabHome: String { t("Главная", "Home") }
    static var tabServers: String { t("Серверы", "Servers") }
    static var tabSettings: String { t("Настройки", "Settings") }
    static var livePingChart: String { t("График пинга в реальном времени", "Live ping chart") }
    static var never: String { t("Никогда", "Never") }
    static var justNow: String { t("Только что", "Just now") }

    // MARK: - ASCII Scene Chips & Names
    static func sceneChip(_ scene: ASCIIScene) -> String {
        switch scene {
        case .globe: return "GLOBE"
        case .topo: return "TOPO"
        case .warp: return "WARP"
        case .torus: return "TORUS"
        case .wave: return "WAVE"
        case .custom: return "CUSTOM"
        case .off: return t("ВЫКЛ", "OFF")
        }
    }

    static func sceneTitle(_ scene: ASCIIScene) -> String {
        switch scene {
        case .globe: return t("3D-сфера (GLOBE)", "3D Cyber-Sphere (GLOBE)")
        case .topo: return t("Топография (TOPO)", "Topographic Map (TOPO)")
        case .warp: return t("Поток (WARP)", "Warp Tunnel (WARP)")
        case .torus: return t("Тор (TORUS)", "Torus (TORUS)")
        case .wave: return t("Волна (WAVE)", "Wave (WAVE)")
        case .custom: return t("Своё фото (CUSTOM)", "Custom Image (CUSTOM)")
        case .off: return t("Выкл", "Off")
        }
    }

    static func styleTitle(_ style: ASCIIRenderStyle) -> String {
        switch style {
        case .filled: return t("Заливка", "Filled")
        case .outline: return t("Контур", "Outline")
        }
    }

    static func densityTitle(_ density: ASCIIDensity) -> String {
        switch density {
        case .low: return t("Низкая", "Low")
        case .medium: return t("Средняя", "Medium")
        case .high: return t("Высокая", "High")
        }
    }

    static func routingModeTitle(_ mode: RoutingMode) -> String {
        switch mode {
        case .global: return t("Глобальный", "Global")
        case .bypassLAN: return t("Обход LAN", "Bypass LAN")
        case .smart: return t("Умный", "Smart")
        }
    }

    static func accentThemeTitle(_ theme: AccentTheme) -> String {
        switch theme {
        case .emerald: return t("Изумруд", "Emerald")
        case .iceBlue: return t("Ледяной синий", "Ice Blue")
        case .softViolet: return t("Мягкий фиолетовый", "Soft Violet")
        }
    }

    // MARK: - Server List
    static var serversTitle: String { t("Серверы", "Servers") }
    static var favoritesSection: String { t("Избранное", "Favorites") }
    static var pinFavorite: String { t("В избранное", "Pin") }
    static var unpinFavorite: String { t("Открепить", "Unpin") }
    static var pingSingleAction: String { t("Пинг", "Ping") }
    static var copyURIAction: String { t("Копировать URI", "Copy URI") }
    static var close: String { t("Закрыть", "Close") }
    static var pingAll: String { t("Пинг всех", "Ping All") }
    static var searchServersPlaceholder: String { t("Страна, имя, подписка", "Country, name, subscription") }
    static var delete: String { t("Удалить", "Delete") }
    static var copy: String { t("Копировать", "Copy") }
    static var serverURITitle: String { t("URI сервера", "Server URI") }
    static var manualKeysGroup: String { t("Ручные ключи", "Manual Keys") }
    static var emptyServersTitle: String { t("Нет серверов", "No Servers") }
    static var emptyServersSubtitle: String { t("Добавьте подписку или ключ в настройках", "Add a subscription or key in Settings") }
    static var addSubscriptionCTA: String { t("Добавить подписку", "Add Subscription") }

    // MARK: - Settings
    static var settingsTitle: String { t("Настройки", "Settings") }
    static var done: String { t("Готово", "Done") }
    static var subscriptionsSection: String { t("Подписки", "Subscriptions") }
    static var addSubscriptionKeyButton: String { t("+ Добавить подписку / ключ", "+ Add Subscription / Key") }
    static var connectionAndStability: String { t("Подключение и стабильность", "Connection & Stability") }
    static var routingAndBypass: String { t("Маршрутизация и обход", "Routing & Bypass") }
    static var quickControlsAndUI: String { t("Быстрые действия и интерфейс", "Quick Controls & UI") }
    static var connectionInspector: String { t("Инспектор соединений", "Connection Inspector") }

    static func serverCount(_ count: Int) -> String {
        if !isRussian {
            return count == 1 ? "1 server" : "\(count) servers"
        }
        let mod100 = count % 100
        let mod10 = count % 10
        if mod100 >= 11 && mod100 <= 19 {
            return "\(count) серверов"
        }
        switch mod10 {
        case 1: return "\(count) сервер"
        case 2, 3, 4: return "\(count) сервера"
        default: return "\(count) серверов"
        }
    }

    // Connection & Stability
    static var autoFallback: String { t("Автопереключение", "Auto-Fallback") }
    static var packetLossThreshold: String { t("Порог потерь пакетов", "Packet Loss Threshold") }
    static var pingSpikeTimeout: String { t("Таймаут скачка пинга", "Ping Spike Timeout") }
    static var truePingTitle: String { "True Ping (HTTP 204)" }
    static var checkURLPlaceholder: String { t("URL проверки", "Check URL") }
    static var killSwitch: String { "Kill Switch" }
    static var onDemandTitle: String { t("On-Demand (Wi-Fi / Сотовая)", "On-Demand (Wi-Fi / Cellular)") }
    static var autoConnectCellular: String { t("Автоподключение в сотовой сети", "Auto-connect on Cellular") }
    static var autoConnectUntrustedWiFi: String { t("Автоподключение в ненадёжном Wi-Fi", "Auto-connect on Untrusted Wi-Fi") }
    static var preferredCellularNode: String { t("Узел для сотовой сети", "Preferred Cellular Node") }
    static var automatic: String { t("Автоматически", "Automatic") }
    static func secondsShort(_ value: Int) -> String { isRussian ? "\(value)с" : "\(value)s" }
    static func minutesShort(_ value: Int) -> String { isRussian ? "\(value)м" : "\(value)m" }

    // Routing & Bypass
    static var routingMode: String { t("Режим маршрутизации", "Routing Mode") }
    static var bypassLAN: String { t("Обход локальной сети (LAN)", "Bypass Local Network (LAN)") }
    static var directBanks: String { t("Напрямую: Банки и маркетплейсы", "Direct: Banks & Marketplaces") }
    static var proxyMedia: String { t("Прокси: YouTube / Discord", "Proxy: YouTube / Discord") }
    static var blockAds: String { t("Блокировка рекламы и трекеров", "Block Ads & Trackers") }

    // Quick Controls & UI
    static var languageTitle: String { t("Язык", "Language") }
    static var pauseTimerTitle: String { t("Таймер паузы (Snooze)", "Pause Timer (Snooze)") }
    static var liveActivityTitle: String { "Live Activity (Dynamic Island)" }
    static var asciiSceneLabel: String { t("ASCII-сцена", "ASCII Scene") }
    static var asciiStyleLabel: String { t("ASCII-стиль", "ASCII Style") }
    static var importImageToASCII: String { t("Импорт изображения в ASCII", "Import Image to ASCII") }
    static var customSceneEmptyPrompt: String {
        t("Изображение ещё не выбрано — импортируйте фото из галереи (пока на главной отображается GLOBE).", "No image imported yet — pick a photo below (Dashboard temporarily falls back to GLOBE).")
    }
    static var resetCustomArt: String { t("Сбросить ASCII-фон", "Reset Custom ASCII Art") }
    static func asciiOpacity(_ value: Double) -> String {
        t("Прозрачность ASCII \(String(format: "%.2f", value))", "ASCII Opacity \(String(format: "%.2f", value))")
    }
    static var asciiDensityLabel: String { t("Плотность ASCII", "ASCII Density") }
    static var accentThemeLabel: String { t("Акцентная тема", "Accent Theme") }

    // Add Subscription
    static var addSubscriptionTitle: String { t("Добавить подписку", "Add Subscription") }
    static var cancel: String { t("Отмена", "Cancel") }
    static var typeLabel: String { t("Тип", "Type") }
    static var subscriptionURLTab: String { t("URL подписки", "Subscription URL") }
    static var singleKeyTab: String { t("Один ключ URI", "Single Key URI") }
    static var keyFieldTitle: String { t("Ключ (URI)", "Key (URI)") }
    static var customUserAgentTitle: String { "Custom User-Agent" }
    static var userAgentPlaceholder: String { t("Happ/1.0 или оставьте пустым", "Happ/1.0 or leave empty") }
    static var presetDefault: String { t("По умолчанию", "Default") }
    static var nameFieldTitle: String { t("Название", "Name") }
    static var defaultSubName: String { t("Новая подписка", "New Subscription") }
    static var mainSubPlaceholder: String { t("Основная подписка", "Main Sub") }
    static var addAction: String { t("Добавить", "Add") }

    // Connection Inspector
    static var inspectorDomainPrompt: String { t("Домен", "Domain") }
    static var inspectorFilterAll: String { t("Все", "All") }
    static var inspectorForceDirect: String { t("Напрямую", "Direct") }
    static var inspectorForceProxy: String { t("Прокси", "Proxy") }
    static var inspectorEmpty: String { t("Нет записанных соединений", "No recorded connections yet") }
    static var inspectorClear: String { t("Очистить", "Clear") }

    // Status & Auto-Fallback Banners
    static func autoFallbackSwitched(to nodeName: String) -> String {
        t("Автопереключение на \(nodeName)", "Auto-switched to \(nodeName)")
    }
    static var autoFallbackNoAlternative: String {
        t("Автопереключение: нет доступных резервных узлов", "Auto-fallback: no healthy backup nodes available")
    }
    static var noServerToConnect: String {
        t("Сначала добавьте сервер или подписку", "Add a server or subscription first")
    }

    // Errors
    static var errorEmptyPayload: String {
        t("Подписка не содержит поддерживаемых серверов", "Subscription returned no supported servers")
    }
    static var errorInvalidURL: String {
        t("Некорректная ссылка подписки", "Invalid subscription URL")
    }
    static var errorInvalidURI: String {
        t("Не удалось разобрать ключ (поддерживаются VLESS, VMess, Trojan, SS, Hysteria2)", "Could not parse URI (supported: VLESS, VMess, Trojan, SS, Hysteria2)")
    }
    static func errorHTTPStatus(_ code: Int) -> String {
        t("Сервер подписки вернул ошибку HTTP \(code)", "Subscription server returned HTTP \(code)")
    }
    static var errorNetworkUnavailable: String {
        t("Ошибка сети: проверьте подключение к интернету", "Network error: check your internet connection")
    }
    static var errorVPNPermissionDenied: String {
        t("Разрешите создание VPN-профиля в системном диалоге iOS", "Please allow VPN configuration in the iOS prompt")
    }
    static var errorTunnelStartFailed: String {
        t("Не удалось запустить VPN-туннель", "Failed to start VPN tunnel")
    }
    static var errorConnectionTimeout: String {
        t("Таймаут подключения — сеть изменилась или сервер недоступен", "Connection timed out — network changed or server unreachable")
    }
    static var errorConfigBuildFailed: String {
        t("Не удалось сформировать конфигурацию для выбранного узла", "Failed to generate sing-box config for selected node")
    }
    static var errorSimulatorUnsupported: String {
        t("Network Extension недоступен в симуляторе iOS — запустите на реальном iPhone", "Network Extension is unavailable in iOS Simulator — run on a physical iPhone")
    }
}
