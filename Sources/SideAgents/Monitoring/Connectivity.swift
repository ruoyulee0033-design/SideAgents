import AppKit
import Network

enum NetworkTarget: CaseIterable, Sendable {
    case codex, gemini, antigravity, internet

    init(bundleID: String) {
        switch bundleID {
        case "com.openai.codex": self = .codex
        case "com.google.GeminiMacOS": self = .gemini
        case "com.google.antigravity": self = .antigravity
        default: self = .internet
        }
    }

    var endpoints: [String] {
        switch self {
        case .codex: return ["https://chatgpt.com/"]
        case .gemini: return ["https://gemini.google.com/"]
        case .antigravity: return ["https://daily-cloudcode-pa.googleapis.com/"]
        case .internet: return ["https://captive.apple.com/hotspot-detect.html", "https://www.apple.com.cn/"]
        }
    }

    func accepts(_ code: Int) -> Bool {
        if self == .internet { return (200...299).contains(code) }
        // Unauthenticated HEAD can legitimately return a redirect, 401, 403, 404 or 405.
        return (200...499).contains(code) && code != 407 && code != 408
    }
}

struct ReachabilityState: Equatable {
    private(set) var unavailable = false
    private(set) var failures = 0
    private(set) var checked = false
    mutating func record(_ ok: Bool) {
        checked = true
        failures = ok ? 0 : min(failures + 1, 2)
        unavailable = failures >= 2
    }
    func message(for target: NetworkTarget) -> String {
        if unavailable { return target == .internet ? L(.offline) : L(.unreachable) }
        if !checked { return L(.checking) }
        if failures == 1 { return L(.retry) }
        return target == .internet ? L(.online) : L(.reachable)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class NetworkProbe: Sendable {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 1
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }
    func test(_ target: NetworkTarget) async -> Bool {
        for address in target.endpoints {
            guard !Task.isCancelled, let url = URL(string: address) else { return false }
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            do {
                let (_, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, target.accepts(http.statusCode) { return true }
            } catch { if Task.isCancelled { return false } }
        }
        return false
    }
}

@MainActor
final class ConnectionMonitor {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "SideAgents.network.path", qos: .utility)
    private let probe = NetworkProbe()
    private var targets = Set<NetworkTarget>()
    private var states = [NetworkTarget: ReachabilityState]()
    private var checks = [NetworkTarget: Task<Void, Never>]()
    private var paused = false
    private(set) var disconnected = false
    var onChange: (() -> Void)?

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let lost = path.status == .unsatisfied
            Task { @MainActor [weak self] in self?.pathChanged(lost) }
        }
        monitor.start(queue: queue)
    }
    func stop() {
        monitor.cancel()
        cancelChecks()
    }
    func updateRunning(_ ids: Set<String>) {
        let wanted = Set(ids.map(NetworkTarget.init(bundleID:)))
        guard wanted != targets else { return }
        for item in targets.subtracting(wanted) {
            checks.removeValue(forKey: item)?.cancel()
            states[item] = nil
        }
        targets = wanted
        schedule()
    }
    func suspend() {
        paused = true
        cancelChecks()
    }
    func resume() {
        paused = false
        pathChanged(monitor.currentPath.status == .unsatisfied)
    }
    func retry() {
        cancelChecks()
        schedule()
    }
    func pathChanged(_ lost: Bool) {
        cancelChecks()
        disconnected = lost
        if !lost {
            for target in targets where states[target]?.unavailable != true { states[target] = nil }
        }
        schedule()
        if !paused { onChange?() }
    }
    func offline(_ target: NetworkTarget) -> Bool {
        disconnected || states[target]?.unavailable == true
    }
    func message(_ target: NetworkTarget) -> String {
        disconnected ? L(.offline) : (states[target] ?? ReachabilityState()).message(for: target)
    }
    private func cancelChecks() {
        for check in checks.values { check.cancel() }
        checks.removeAll()
    }
    func record(_ ok: Bool, for target: NetworkTarget) {
        let previous = states[target]
        states[target, default: ReachabilityState()].record(ok)
        if previous != states[target] { onChange?() }
    }
    private func schedule() {
        guard !paused && !disconnected else { return }
        for target in targets where checks[target] == nil {
            let probe = self.probe
            checks[target] = Task { [weak self] in
                while !Task.isCancelled {
                    let ok = await probe.test(target)
                    guard !Task.isCancelled, let self else { return }
                    self.record(ok, for: target)
                    let seconds: UInt64 = ok ? 60 : (self.offline(target) ? 10 : 3)
                    do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
                }
            }
        }
    }
}

final class RunningMark: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func update(running: Bool, front: Bool, offline: Bool, middle: CGFloat) {
        isHidden = !running
        guard running else { return }
        let height: CGFloat = front ? 16 : 4
        let box = NSRect(x: 3, y: middle - height / 2, width: 4, height: height)
        if frame != box { frame = box }
        wantsLayer = true
        layer?.cornerRadius = 2
        let fill: NSColor = offline ? .systemRed : (front ? .systemCyan : .white.withAlphaComponent(0.88))
        layer?.backgroundColor = fill.cgColor
    }
}
