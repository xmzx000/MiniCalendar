import AppKit

struct AntigravityQuota: Equatable {
    let model: String
    let remaining: Double
    let reset: Date?

    var percentage: String {
        if remaining > 0 && remaining < 0.01 { return "<1%" }
        return "\(Int((remaining * 100).rounded(.down)))%"
    }

    static func parse(_ data: Data) throws -> [Self] {
        typealias Object = [String: Any]
        let root = try JSONSerialization.jsonObject(with: data) as? Object
        guard let status = root?["userStatus"] as? Object,
              let config = status["cascadeModelConfigData"] as? Object,
              let models = config["clientModelConfigs"] as? [Object] else { return [] }
        let iso = ISO8601DateFormatter()
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var groups = [String: [Self]]()
        var order = [String]()
        for item in models {
            guard let label = item["label"] as? String, !label.isEmpty,
                  let quota = item["quotaInfo"] as? Object,
                  let fraction = quota["remainingFraction"] as? NSNumber,
                  CFGetTypeID(fraction) != CFBooleanGetTypeID(),
                  (0...1).contains(fraction.doubleValue) else { continue }
            let reset = (quota["resetTime"] as? String).flatMap { iso.date(from: $0) ?? precise.date(from: $0) }
            let group = label.replacingOccurrences(of: #" \((Low|Medium|High|XHigh)\)$"#,
                                                   with: "", options: .regularExpression)
            let row = Self(model: label, remaining: fraction.doubleValue, reset: reset)
            if groups[group] == nil { order.append(group) }
            if groups[group]?.contains(row) != true { groups[group, default: []].append(row) }
        }
        return order.flatMap { name -> [Self] in
            guard let rows = groups[name], let first = rows.first else { return [] }
            if rows.count > 1 && rows.allSatisfy({ $0.remaining == first.remaining && $0.reset == first.reset }) {
                return [Self(model: name, remaining: first.remaining, reset: first.reset)]
            }
            return rows
        }
    }
}

// Only contact a running desktop hub. Never launch an agent or follow a redirect
// carrying the hub's local CSRF header.
private final class HubSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum AntigravityReader {
    struct Hub: Decodable {
        let pid: Int32
        let httpPort: Int
        let csrfToken: String

        func request() -> URLRequest? {
            guard (1024...65535).contains(httpPort), !csrfToken.isEmpty,
                  !csrfToken.contains(where: { $0.isNewline }),
                  let url = URL(string: "http://127.0.0.1:\(httpPort)/exa.language_server_pb.LanguageServerService/GetUserStatus") else { return nil }
            var request = URLRequest(url: url, timeoutInterval: 4)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
            request.setValue(csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
            return request
        }
    }

    static func read(app: URL) async throws -> [AntigravityQuota] {
        let fm = FileManager.default
        let directory = fm.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/daemon")
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let server = app.appendingPathComponent("Contents/Resources/bin/language_server").resolvingSymlinksInPath()
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration: config, delegate: HubSessionDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var failure: Error = URLError(.cannotFindHost)
        let hubs = files.filter { $0.lastPathComponent.hasPrefix("hub_") && $0.pathExtension == "json" }
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        for url in hubs.sorted(by: { modified($0) > modified($1) }) {
            try Task.checkCancellation()
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  attrs[.ownerAccountID] as? UInt32 == getuid(),
                  (attrs[.size] as? Int ?? Int.max) <= 16384,
                  let data = try? Data(contentsOf: url),
                  let hub = try? JSONDecoder().decode(Hub.self, from: data), hub.pid > 0 else { continue }
            var buffer = [CChar](repeating: 0, count: 4096)
            let length = Int32(buffer.count)
            guard proc_pidpath(hub.pid, &buffer, UInt32(length)) > 0,
                  URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path == server.path,
                  let request = hub.request() else { continue }
            do {
                let (body, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return try AntigravityQuota.parse(body)
            } catch { failure = error }
        }
        throw failure
    }
}

@MainActor
final class AntigravityUsageService: ObservableObject {
    static let shared = AntigravityUsageService()
    @Published private(set) var isInstalled: Bool
    @Published private(set) var isRefreshing = false
    @Published private(set) var quotas: [AntigravityQuota]
    @Published private(set) var updatedAt: Date?
    @Published private(set) var statusText = "等待更新"
    private var lastAttempt: Date?

    init(isInstalled: Bool? = nil, quotas: [AntigravityQuota] = []) {
        self.isInstalled = isInstalled ?? (Self.installedApp() != nil)
        self.quotas = quotas
        if !quotas.isEmpty { statusText = "模型额度剩余 · 点击模型名称切换" }
    }

    static func installedApp() -> URL? {
        let id = "com.google.antigravity"
        let paths = [NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                     URL(fileURLWithPath: "/Applications/Antigravity.app"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Antigravity.app")]
        return paths.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.path) && Bundle(url: $0)?.bundleIdentifier == id
        }
    }

    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        guard let app = Self.installedApp() else {
            isInstalled = false
            quotas = []
            updatedAt = nil
            lastAttempt = nil
            return
        }
        isInstalled = true
        if !force, let lastAttempt, Date().timeIntervalSince(lastAttempt) < (quotas.isEmpty ? 10 : 60) { return }
        isRefreshing = true
        lastAttempt = Date()
        defer { isRefreshing = false }
        do {
            let result = try await AntigravityReader.read(app: app)
            try Task.checkCancellation()
            quotas = result
            updatedAt = result.isEmpty ? nil : Date()
            statusText = result.isEmpty ? "暂无额度数据 · 请检查 Antigravity 登录状态" : "模型额度剩余 · 点击模型名称切换"
        } catch {
            if Task.isCancelled { lastAttempt = nil; return }
            quotas = []
            updatedAt = nil
            statusText = (error as? URLError)?.code == .cannotFindHost
                ? "请打开 Antigravity 桌面版后刷新" : "额度暂不可用 · 请检查登录状态或稍后刷新"
        }
    }
}
