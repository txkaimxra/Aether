import Foundation
import Network

enum PingProbe {
    /// Fast TCP dial handshake latency measurement to `host:port` using a fresh short-timeout `NWConnection`.
    /// Cancels immediately if the parent Swift `Task` is cancelled (e.g. on Wi-Fi <-> Cellular switch).
    static func measureTCP(host: String, port: Int, timeout: TimeInterval = 3.0) async -> Int? {
        guard !host.isEmpty, port > 0, port <= 65535,
              let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return nil
        }

        let probe = TCPProbeBox(host: host, port: nwPort)
        return await withTaskCancellationHandler {
            await probe.run(timeout: timeout)
        } onCancel: {
            probe.cancel()
        }
    }

    /// True Ping via HTTP 204 endpoint using a fresh `.ephemeral` session with `waitsForConnectivity = false`.
    static func measureHTTP204(urlString: String, timeout: TimeInterval = 3.0) async -> Int? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? "https://cp.cloudflare.com/generate_204" : trimmed
        guard let url = URL(string: target) else { return nil }

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout + 0.5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil

        let session = URLSession(configuration: config)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let start = CFAbsoluteTimeGetCurrent()
        return await withTaskCancellationHandler {
            defer { session.invalidateAndCancel() }
            do {
                let (_, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    return nil
                }
                let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded())
                return max(1, elapsedMs)
            } catch {
                return nil
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    /// Fetch public external IP address (fresh ephemeral session, never stalls on dead sockets).
    static func fetchExternalIP() async -> String? {
        guard let url = URL(string: "https://api.ipify.org") else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 4.0
        config.timeoutIntervalForResource = 5.0
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil

        let session = URLSession(configuration: config)
        return await withTaskCancellationHandler {
            defer { session.invalidateAndCancel() }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let ip = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !ip.isEmpty, ip.count <= 45 else {
                    return nil
                }
                return ip
            } catch {
                return nil
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }
}

private final class TCPProbeBox {
    private let queue = DispatchQueue(label: "app.aether.ping.tcp.\(UUID().uuidString)", qos: .userInitiated)
    private let connection: NWConnection
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Int?, Never>?
    private var finished = false
    private var cancelledBeforeStart = false
    private let startTime = CFAbsoluteTimeGetCurrent()

    init(host: String, port: NWEndpoint.Port) {
        let parameters = NWParameters.tcp
        parameters.expiredDNSBehavior = .prohibit
        self.connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: parameters)
    }

    func run(timeout: TimeInterval) async -> Int? {
        await withCheckedContinuation { cont in
            lock.lock()
            if cancelledBeforeStart || finished {
                finished = true
                lock.unlock()
                connection.cancel()
                cont.resume(returning: nil)
                return
            }
            continuation = cont
            lock.unlock()

            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - self.startTime) * 1000.0).rounded())
                    self.complete(with: max(1, elapsedMs))
                case .failed, .cancelled:
                    self.complete(with: nil)
                default:
                    break
                }
            }

            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.complete(with: nil)
            }
        }
    }

    func cancel() {
        lock.lock()
        cancelledBeforeStart = true
        lock.unlock()
        complete(with: nil)
    }

    private func complete(with value: Int?) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        lock.unlock()

        connection.stateUpdateHandler = nil
        connection.cancel()
        cont?.resume(returning: value)
    }
}
