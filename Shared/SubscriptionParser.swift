import Foundation

enum SubscriptionParserError: Error, LocalizedError {
    case emptyPayload
    case invalidURI(String)
    case unsupportedScheme(String)

    var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Subscription returned no supported servers"
        case .invalidURI(let detail):
            return "Invalid URI: \(detail)"
        case .unsupportedScheme(let scheme):
            return "Unsupported protocol: \(scheme)"
        }
    }
}

enum SubscriptionParser {
    static let supportedSchemes = ["vless://", "vmess://", "trojan://", "ss://", "hysteria2://", "hy2://"]

    static func looksLikeRawURI(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return supportedSchemes.contains(where: { lower.hasPrefix($0) })
    }

    static func parsePayload(_ payload: String, subscriptionId: UUID? = nil) throws -> [ServerNode] {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SubscriptionParserError.emptyPayload }

        let decodedText: String
        if containsSupportedScheme(trimmed) {
            decodedText = trimmed
        } else if let decoded = decodeBase64String(trimmed), containsSupportedScheme(decoded) {
            decodedText = decoded
        } else {
            decodedText = trimmed
        }

        let lines = decodedText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var nodes: [ServerNode] = []
        nodes.reserveCapacity(lines.count)
        for line in lines {
            if let node = try? parseSingleURI(line, subscriptionId: subscriptionId) {
                nodes.append(node)
            }
        }

        guard !nodes.isEmpty else {
            throw SubscriptionParserError.emptyPayload
        }
        return nodes
    }

    static func parseSingleURI(_ raw: String, subscriptionId: UUID? = nil) throws -> ServerNode {
        let uri = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = uri.lowercased()

        if lower.hasPrefix("vless://") {
            return try parseVLESSNode(uri, subscriptionId: subscriptionId)
        } else if lower.hasPrefix("vmess://") {
            return try parseVMessNode(uri, subscriptionId: subscriptionId)
        } else if lower.hasPrefix("trojan://") {
            return try parseTrojanNode(uri, subscriptionId: subscriptionId)
        } else if lower.hasPrefix("ss://") {
            return try parseShadowsocksNode(uri, subscriptionId: subscriptionId)
        } else if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") {
            return try parseHysteria2Node(uri, subscriptionId: subscriptionId)
        } else {
            throw SubscriptionParserError.unsupportedScheme(uri.components(separatedBy: "://").first ?? "unknown")
        }
    }

    static func buildSingBoxOutbound(from rawURI: String, tag: String = "proxy") throws -> [String: Any] {
        let uri = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = uri.lowercased()

        if lower.hasPrefix("vless://") {
            return try buildVLESSOutbound(uri, tag: tag)
        } else if lower.hasPrefix("vmess://") {
            return try buildVMessOutbound(uri, tag: tag)
        } else if lower.hasPrefix("trojan://") {
            return try buildTrojanOutbound(uri, tag: tag)
        } else if lower.hasPrefix("ss://") {
            return try buildShadowsocksOutbound(uri, tag: tag)
        } else if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") {
            return try buildHysteria2Outbound(uri, tag: tag)
        } else {
            throw SubscriptionParserError.unsupportedScheme(uri)
        }
    }

    // MARK: - VLESS

    private static func parseVLESSNode(_ uri: String, subscriptionId: UUID?) throws -> ServerNode {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty else {
            throw SubscriptionParserError.invalidURI("vless")
        }
        let port = components.port ?? 443
        let params = queryDictionary(from: components)
        let security = (params["security"] ?? "none").lowercased()
        let netType = (params["type"] ?? "tcp").lowercased()

        var badgeParts = ["VLESS"]
        if security == "reality" {
            badgeParts.append("Reality")
        } else if netType == "ws" {
            badgeParts.append("WS")
        } else if netType == "grpc" {
            badgeParts.append("gRPC")
        } else if netType == "httpupgrade" {
            badgeParts.append("HTTPUpgrade")
        } else if security == "tls" {
            badgeParts.append("TLS")
        }

        let name = decodedFragment(from: components) ?? host
        let geo = inferCountry(from: name)
        return ServerNode(
            name: name,
            countryCode: geo.code,
            flag: geo.flag,
            protocolType: badgeParts.joined(separator: " • "),
            address: host,
            port: port,
            rawURI: uri,
            subscriptionId: subscriptionId,
            pingMs: nil
        )
    }

    private static func buildVLESSOutbound(_ uri: String, tag: String) throws -> [String: Any] {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty,
              let uuid = components.user, !uuid.isEmpty else {
            throw SubscriptionParserError.invalidURI("vless")
        }
        let port = components.port ?? 443
        let params = queryDictionary(from: components)

        var outbound: [String: Any] = [
            "type": "vless",
            "tag": tag,
            "server": host,
            "server_port": port,
            "uuid": uuid,
            "packet_encoding": "xudp"
        ]

        if let flow = params["flow"], !flow.isEmpty {
            outbound["flow"] = flow
        }

        if let tls = buildTLSConfig(params: params, defaultServerName: host, defaultEnabled: false) {
            outbound["tls"] = tls
        }

        if let transport = buildTransportConfig(params: params, defaultHost: host) {
            outbound["transport"] = transport
        }

        return outbound
    }

    // MARK: - VMess

    private static func parseVMessNode(_ uri: String, subscriptionId: UUID?) throws -> ServerNode {
        let stripped = String(uri.dropFirst("vmess://".count))
        if let json = decodeVMessJSON(stripped) {
            let host = stringValue(json["add"]) ?? ""
            guard !host.isEmpty else { throw SubscriptionParserError.invalidURI("vmess") }
            let port = intValue(json["port"]) ?? 443
            let remark = stringValue(json["ps"]).flatMap { $0.isEmpty ? nil : $0 } ?? host
            let net = (stringValue(json["net"]) ?? "tcp").lowercased()
            let tls = (stringValue(json["tls"]) ?? "").lowercased()

            var badgeParts = ["VMess"]
            if net == "ws" { badgeParts.append("WS") }
            else if net == "grpc" { badgeParts.append("gRPC") }
            else if tls == "tls" { badgeParts.append("TLS") }

            let geo = inferCountry(from: remark)
            return ServerNode(
                name: remark,
                countryCode: geo.code,
                flag: geo.flag,
                protocolType: badgeParts.joined(separator: " • "),
                address: host,
                port: port,
                rawURI: uri,
                subscriptionId: subscriptionId,
                pingMs: nil
            )
        }

        // Fallback URL-style VMess
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty else {
            throw SubscriptionParserError.invalidURI("vmess")
        }
        let name = decodedFragment(from: components) ?? host
        let geo = inferCountry(from: name)
        return ServerNode(
            name: name,
            countryCode: geo.code,
            flag: geo.flag,
            protocolType: "VMess",
            address: host,
            port: components.port ?? 443,
            rawURI: uri,
            subscriptionId: subscriptionId,
            pingMs: nil
        )
    }

    private static func buildVMessOutbound(_ uri: String, tag: String) throws -> [String: Any] {
        let stripped = String(uri.dropFirst("vmess://".count))
        if let json = decodeVMessJSON(stripped) {
            guard let host = stringValue(json["add"]), !host.isEmpty,
                  let uuid = stringValue(json["id"]), !uuid.isEmpty else {
                throw SubscriptionParserError.invalidURI("vmess")
            }
            let port = intValue(json["port"]) ?? 443
            let alterId = intValue(json["aid"]) ?? 0
            let security = stringValue(json["scy"]).flatMap { $0.isEmpty ? nil : $0 } ?? "auto"

            var outbound: [String: Any] = [
                "type": "vmess",
                "tag": tag,
                "server": host,
                "server_port": port,
                "uuid": uuid,
                "security": security,
                "alter_id": alterId
            ]

            let tlsFlag = (stringValue(json["tls"]) ?? "").lowercased()
            if tlsFlag == "tls" {
                let sni = stringValue(json["sni"]).flatMap { $0.isEmpty ? nil : $0 }
                    ?? stringValue(json["host"]).flatMap { $0.isEmpty ? nil : $0 }
                    ?? host
                var tls: [String: Any] = [
                    "enabled": true,
                    "server_name": sni
                ]
                if let alpn = stringValue(json["alpn"]), !alpn.isEmpty {
                    tls["alpn"] = alpn.split(separator: ",").map(String.init)
                }
                if let fp = stringValue(json["fp"]), !fp.isEmpty {
                    tls["utls"] = ["enabled": true, "fingerprint": fp]
                }
                if let insecure = stringValue(json["allowInsecure"]), insecure == "1" || insecure.lowercased() == "true" {
                    tls["insecure"] = true
                }
                outbound["tls"] = tls
            }

            let net = (stringValue(json["net"]) ?? "tcp").lowercased()
            let path = stringValue(json["path"]) ?? "/"
            let reqHost = stringValue(json["host"]) ?? ""
            var transportParams: [String: String] = ["type": net, "path": path]
            if !reqHost.isEmpty { transportParams["host"] = reqHost }
            if net == "grpc" { transportParams["serviceName"] = path }
            if let transport = buildTransportConfig(params: transportParams, defaultHost: host) {
                outbound["transport"] = transport
            }

            return outbound
        }

        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty,
              let uuid = components.user, !uuid.isEmpty else {
            throw SubscriptionParserError.invalidURI("vmess")
        }
        let params = queryDictionary(from: components)
        var outbound: [String: Any] = [
            "type": "vmess",
            "tag": tag,
            "server": host,
            "server_port": components.port ?? 443,
            "uuid": uuid,
            "security": params["encryption"] ?? "auto",
            "alter_id": 0
        ]
        if let tls = buildTLSConfig(params: params, defaultServerName: host, defaultEnabled: false) {
            outbound["tls"] = tls
        }
        if let transport = buildTransportConfig(params: params, defaultHost: host) {
            outbound["transport"] = transport
        }
        return outbound
    }

    // MARK: - Trojan

    private static func parseTrojanNode(_ uri: String, subscriptionId: UUID?) throws -> ServerNode {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty else {
            throw SubscriptionParserError.invalidURI("trojan")
        }
        let params = queryDictionary(from: components)
        let security = (params["security"] ?? "tls").lowercased()
        let netType = (params["type"] ?? "tcp").lowercased()

        var badgeParts = ["Trojan"]
        if security == "reality" { badgeParts.append("Reality") }
        else if netType == "ws" { badgeParts.append("WS") }
        else if netType == "grpc" { badgeParts.append("gRPC") }

        let name = decodedFragment(from: components) ?? host
        let geo = inferCountry(from: name)
        return ServerNode(
            name: name,
            countryCode: geo.code,
            flag: geo.flag,
            protocolType: badgeParts.joined(separator: " • "),
            address: host,
            port: components.port ?? 443,
            rawURI: uri,
            subscriptionId: subscriptionId,
            pingMs: nil
        )
    }

    private static func buildTrojanOutbound(_ uri: String, tag: String) throws -> [String: Any] {
        guard let components = URLComponents(string: uri),
              let host = components.host, !host.isEmpty,
              let password = components.user?.removingPercentEncoding, !password.isEmpty else {
            throw SubscriptionParserError.invalidURI("trojan")
        }
        let params = queryDictionary(from: components)
        var outbound: [String: Any] = [
            "type": "trojan",
            "tag": tag,
            "server": host,
            "server_port": components.port ?? 443,
            "password": password
        ]
        if let tls = buildTLSConfig(params: params, defaultServerName: host, defaultEnabled: true) {
            outbound["tls"] = tls
        }
        if let transport = buildTransportConfig(params: params, defaultHost: host) {
            outbound["transport"] = transport
        }
        return outbound
    }

    // MARK: - Shadowsocks (ss://)

    private struct ShadowsocksFields {
        let method: String
        let password: String
        let host: String
        let port: Int
        let name: String
    }

    private static func parseShadowsocksFields(_ uri: String) throws -> ShadowsocksFields {
        let body = String(uri.dropFirst("ss://".count))
        let hashParts = body.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let mainPart = String(hashParts[0])
        let fragment = hashParts.count > 1 ? String(hashParts[1]).removingPercentEncoding : nil

        let querySplit = mainPart.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let authorityPart = String(querySplit[0])

        let method: String
        let password: String
        let host: String
        let port: Int

        if authorityPart.contains("@") {
            let atParts = authorityPart.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            let userInfoRaw = String(atParts[0])
            let hostPortRaw = String(atParts[1])

            let userInfo: String
            if userInfoRaw.contains(":") {
                userInfo = userInfoRaw.removingPercentEncoding ?? userInfoRaw
            } else if let decoded = decodeBase64String(userInfoRaw) {
                userInfo = decoded
            } else {
                throw SubscriptionParserError.invalidURI("ss userinfo")
            }

            let creds = userInfo.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard creds.count == 2 else { throw SubscriptionParserError.invalidURI("ss credentials") }
            method = String(creds[0])
            password = String(creds[1])

            let parsedHostPort = try parseHostPort(hostPortRaw)
            host = parsedHostPort.host
            port = parsedHostPort.port
        } else if let decoded = decodeBase64String(authorityPart), decoded.contains("@") {
            let atParts = decoded.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            let creds = String(atParts[0]).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard creds.count == 2 else { throw SubscriptionParserError.invalidURI("ss legacy credentials") }
            method = String(creds[0])
            password = String(creds[1])

            let parsedHostPort = try parseHostPort(String(atParts[1]))
            host = parsedHostPort.host
            port = parsedHostPort.port
        } else {
            throw SubscriptionParserError.invalidURI("ss")
        }

        let name = (fragment?.isEmpty == false ? fragment : nil) ?? host
        return ShadowsocksFields(method: method, password: password, host: host, port: port, name: name)
    }

    private static func parseShadowsocksNode(_ uri: String, subscriptionId: UUID?) throws -> ServerNode {
        let fields = try parseShadowsocksFields(uri)
        let geo = inferCountry(from: fields.name)
        return ServerNode(
            name: fields.name,
            countryCode: geo.code,
            flag: geo.flag,
            protocolType: "Shadowsocks",
            address: fields.host,
            port: fields.port,
            rawURI: uri,
            subscriptionId: subscriptionId,
            pingMs: nil
        )
    }

    private static func buildShadowsocksOutbound(_ uri: String, tag: String) throws -> [String: Any] {
        let fields = try parseShadowsocksFields(uri)
        return [
            "type": "shadowsocks",
            "tag": tag,
            "server": fields.host,
            "server_port": fields.port,
            "method": fields.method,
            "password": fields.password
        ]
    }

    // MARK: - Hysteria2

    private static func parseHysteria2Node(_ uri: String, subscriptionId: UUID?) throws -> ServerNode {
        let normalized = uri.lowercased().hasPrefix("hy2://")
            ? "hysteria2://" + uri.dropFirst("hy2://".count)
            : uri
        guard let components = URLComponents(string: normalized),
              let host = components.host, !host.isEmpty else {
            throw SubscriptionParserError.invalidURI("hysteria2")
        }
        let name = decodedFragment(from: components) ?? host
        let geo = inferCountry(from: name)
        return ServerNode(
            name: name,
            countryCode: geo.code,
            flag: geo.flag,
            protocolType: "Hysteria2",
            address: host,
            port: components.port ?? 443,
            rawURI: uri,
            subscriptionId: subscriptionId,
            pingMs: nil
        )
    }

    private static func buildHysteria2Outbound(_ uri: String, tag: String) throws -> [String: Any] {
        let normalized = uri.lowercased().hasPrefix("hy2://")
            ? "hysteria2://" + uri.dropFirst("hy2://".count)
            : uri
        guard let components = URLComponents(string: normalized),
              let host = components.host, !host.isEmpty else {
            throw SubscriptionParserError.invalidURI("hysteria2")
        }
        let params = queryDictionary(from: components)
        let password = components.user?.removingPercentEncoding ?? params["auth"] ?? ""
        let sni = params["sni"] ?? host
        let insecure = params["insecure"] == "1" || params["insecure"]?.lowercased() == "true"

        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni,
            "insecure": insecure
        ]
        if let alpn = params["alpn"], !alpn.isEmpty {
            tls["alpn"] = alpn.split(separator: ",").map(String.init)
        }

        var outbound: [String: Any] = [
            "type": "hysteria2",
            "tag": tag,
            "server": host,
            "server_port": components.port ?? 443,
            "password": password,
            "tls": tls
        ]

        if let obfs = params["obfs"], !obfs.isEmpty, obfs.lowercased() != "none" {
            var obfsObj: [String: Any] = ["type": obfs]
            if let obfsPassword = params["obfs-password"], !obfsPassword.isEmpty {
                obfsObj["password"] = obfsPassword
            }
            outbound["obfs"] = obfsObj
        }
        if let up = params["upmbps"].flatMap(Int.init), up > 0 {
            outbound["up_mbps"] = up
        }
        if let down = params["downmbps"].flatMap(Int.init), down > 0 {
            outbound["down_mbps"] = down
        }

        return outbound
    }

    // MARK: - TLS & Transport Builders

    private static func buildTLSConfig(
        params: [String: String],
        defaultServerName: String,
        defaultEnabled: Bool
    ) -> [String: Any]? {
        let security = (params["security"] ?? (defaultEnabled ? "tls" : "none")).lowercased()
        guard security == "tls" || security == "reality" else { return nil }

        let sni = params["sni"].flatMap { $0.isEmpty ? nil : $0 }
            ?? params["peer"].flatMap { $0.isEmpty ? nil : $0 }
            ?? defaultServerName

        var tls: [String: Any] = [
            "enabled": true,
            "server_name": sni
        ]

        let insecureFlag = (params["allowInsecure"] ?? params["insecure"] ?? "").lowercased()
        if insecureFlag == "1" || insecureFlag == "true" {
            tls["insecure"] = true
        }

        if let alpn = params["alpn"], !alpn.isEmpty {
            tls["alpn"] = alpn.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        let fp = params["fp"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (security == "reality" ? "chrome" : nil)
        if let fp {
            tls["utls"] = [
                "enabled": true,
                "fingerprint": fp
            ]
        }

        if security == "reality" {
            var reality: [String: Any] = [
                "enabled": true,
                "public_key": params["pbk"] ?? ""
            ]
            if let sid = params["sid"], !sid.isEmpty {
                reality["short_id"] = sid
            }
            tls["reality"] = reality
        }

        return tls
    }

    private static func buildTransportConfig(params: [String: String], defaultHost: String) -> [String: Any]? {
        let type = (params["type"] ?? "tcp").lowercased()
        switch type {
        case "ws":
            var ws: [String: Any] = [
                "type": "ws",
                "path": params["path"].flatMap { $0.isEmpty ? nil : $0 } ?? "/"
            ]
            let host = params["host"].flatMap { $0.isEmpty ? nil : $0 } ?? defaultHost
            if !host.isEmpty {
                ws["headers"] = ["Host": host]
            }
            return ws
        case "grpc":
            let serviceName = params["serviceName"] ?? params["path"] ?? ""
            return [
                "type": "grpc",
                "service_name": serviceName
            ]
        case "http", "h2":
            var http: [String: Any] = [
                "type": "http",
                "path": params["path"].flatMap { $0.isEmpty ? nil : $0 } ?? "/"
            ]
            if let host = params["host"], !host.isEmpty {
                http["host"] = host.split(separator: ",").map(String.init)
            }
            return http
        case "httpupgrade":
            var upgrade: [String: Any] = [
                "type": "httpupgrade",
                "path": params["path"].flatMap { $0.isEmpty ? nil : $0 } ?? "/"
            ]
            if let host = params["host"], !host.isEmpty {
                upgrade["host"] = host
            }
            return upgrade
        default:
            return nil
        }
    }

    // MARK: - Helpers

    private static func containsSupportedScheme(_ text: String) -> Bool {
        let lower = text.lowercased()
        return supportedSchemes.contains(where: { lower.contains($0) })
    }

    static func decodeBase64String(_ input: String) -> String? {
        var cleaned = input
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let remainder = cleaned.count % 4
        if remainder > 0 {
            cleaned.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeVMessJSON(_ payload: String) -> [String: Any]? {
        guard let decoded = decodeBase64String(payload),
              let data = decoded.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func queryDictionary(from components: URLComponents) -> [String: String] {
        var result: [String: String] = [:]
        for item in components.queryItems ?? [] {
            result[item.name] = item.value?.removingPercentEncoding ?? item.value ?? ""
        }
        return result
    }

    private static func decodedFragment(from components: URLComponents) -> String? {
        guard let fragment = components.fragment, !fragment.isEmpty else { return nil }
        let decoded = fragment.removingPercentEncoding ?? fragment
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseHostPort(_ raw: String) throws -> (host: String, port: Int) {
        if raw.hasPrefix("["), let closeIdx = raw.firstIndex(of: "]") {
            let host = String(raw[raw.index(after: raw.startIndex)..<closeIdx])
            let remainder = raw[raw.index(after: closeIdx)...]
            let portStr = remainder.hasPrefix(":") ? String(remainder.dropFirst()) : ""
            guard let port = Int(portStr) else { throw SubscriptionParserError.invalidURI("ipv6 port") }
            return (host, port)
        }
        guard let colon = raw.lastIndex(of: ":") else {
            throw SubscriptionParserError.invalidURI("host:port")
        }
        let host = String(raw[..<colon])
        let portStr = String(raw[raw.index(after: colon)...])
        guard !host.isEmpty, let port = Int(portStr) else {
            throw SubscriptionParserError.invalidURI("host:port")
        }
        return (host, port)
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let str = raw as? String { return str }
        if let num = raw as? NSNumber { return num.stringValue }
        return nil
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let num = raw as? Int { return num }
        if let num = raw as? NSNumber { return num.intValue }
        if let str = raw as? String { return Int(str) }
        return nil
    }

    private static func inferCountry(from name: String) -> (code: String, flag: String) {
        // 1. Check Unicode Regional Indicator flag emojis (e.g. 🇳🇱)
        let scalars = Array(name.unicodeScalars)
        if scalars.count >= 2 {
            for index in 0..<(scalars.count - 1) {
                let first = scalars[index].value
                let second = scalars[index + 1].value
                if (0x1F1E6...0x1F1FF).contains(first), (0x1F1E6...0x1F1FF).contains(second) {
                    let c1 = Character(UnicodeScalar(first - 0x1F1E6 + 65)!)
                    let c2 = Character(UnicodeScalar(second - 0x1F1E6 + 65)!)
                    let code = "\(c1)\(c2)"
                    let flag = String(String.UnicodeScalarView([scalars[index], scalars[index + 1]]))
                    return (code, flag)
                }
            }
        }

        // 2. Keyword & ISO code heuristics
        let lower = name.lowercased()
        let mappings: [(keywords: [String], code: String, flag: String)] = [
            (["netherlands", "amsterdam", "нидерланд", "амстердам"], "NL", "🇳🇱"),
            (["germany", "frankfurt", "berlin", "герман", "франкфурт"], "DE", "🇩🇪"),
            (["finland", "helsinki", "финлянд", "хельсинки"], "FI", "🇫🇮"),
            (["united kingdom", "london", "britain", "великобритан", "лондон"], "GB", "🇬🇧"),
            (["france", "paris", "франц", "париж"], "FR", "🇫🇷"),
            (["united states", "america", "new york", "los angeles", "dallas", "miami", "seattle", "сша"], "US", "🇺🇸"),
            (["japan", "tokyo", "osaka", "япон", "токио"], "JP", "🇯🇵"),
            (["singapore", "сингапур"], "SG", "🇸🇬"),
            (["poland", "warsaw", "польш", "варшав"], "PL", "🇵🇱"),
            (["switzerland", "zurich", "швейцар", "цюрих"], "CH", "🇨🇭"),
            (["sweden", "stockholm", "швец", "стокгольм"], "SE", "🇸🇪"),
            (["turkey", "istanbul", "турц", "стамбул"], "TR", "🇹🇷"),
            (["russia", "moscow", "росс", "москв"], "RU", "🇷🇺"),
            (["canada", "toronto", "канад"], "CA", "🇨🇦"),
            (["hong kong", "гонконг"], "HK", "🇭🇰"),
            (["korea", "seoul", "коре", "сеул"], "KR", "🇰🇷"),
            (["australia", "sydney", "австрал"], "AU", "🇦🇺"),
            (["uae", "dubai", "оаэ", "дубай"], "AE", "🇦🇪"),
            (["kazakhstan", "almaty", "казахстан"], "KZ", "🇰🇿"),
            (["latvia", "riga", "латв", "рига"], "LV", "🇱🇻"),
            (["estonia", "tallinn", "эстон", "таллин"], "EE", "🇪🇪"),
            (["czech", "prague", "чех", "праг"], "CZ", "🇨🇿"),
            (["austria", "vienna", "австр", "вена"], "AT", "🇦🇹"),
            (["italy", "milan", "итал", "милан"], "IT", "🇮🇹"),
            (["spain", "madrid", "испан", "мадрид"], "ES", "🇪🇸")
        ]

        for entry in mappings {
            if entry.keywords.contains(where: { lower.contains($0) }) {
                return (entry.code, entry.flag)
            }
        }

        let tokens = name.uppercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        let isoFlags: [String: String] = [
            "NL": "🇳🇱", "DE": "🇩🇪", "FI": "🇫🇮", "GB": "🇬🇧", "UK": "🇬🇧",
            "FR": "🇫🇷", "US": "🇺🇸", "JP": "🇯🇵", "SG": "🇸🇬", "PL": "🇵🇱",
            "CH": "🇨🇭", "SE": "🇸🇪", "TR": "🇹🇷", "RU": "🇷🇺", "CA": "🇨🇦",
            "HK": "🇭🇰", "KR": "🇰🇷", "AU": "🇦🇺", "AE": "🇦🇪", "KZ": "🇰🇿",
            "LV": "🇱🇻", "EE": "🇪🇪", "CZ": "🇨🇿", "AT": "🇦🇹", "IT": "🇮🇹",
            "ES": "🇪🇸", "NO": "🇳🇴", "IE": "🇮🇪", "RO": "🇷🇴", "BG": "🇧🇬"
        ]
        for token in tokens {
            if let flag = isoFlags[token] {
                return (token == "UK" ? "GB" : token, flag)
            }
        }

        return ("GL", "🌐")
    }
}
