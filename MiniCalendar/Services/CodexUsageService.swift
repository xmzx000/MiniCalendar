import AppKit
import SwiftUI

@MainActor
final class CodexUsageService: ObservableObject {
    static let shared = CodexUsageService()

    @Published private(set) var isInstalled = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var snapshot = CodexUsageSnapshot()
    @Published private(set) var statusText = "等待更新"
    private var lastAttempt: Date?

    init(snapshot: CodexUsageSnapshot = CodexUsageSnapshot(), isInstalled: Bool? = nil,
         statusText: String = "等待更新") {
        self.snapshot = snapshot
        self.isInstalled = isInstalled ?? (Self.installedApp() != nil)
        self.statusText = statusText
    }

    func refresh(force: Bool = false) async {
        let app = Self.installedApp()
        isInstalled = app != nil
        guard let app = app else {
            snapshot = CodexUsageSnapshot()
            lastAttempt = nil
            return
        }
        guard !isRefreshing else { return }
        if !force, let lastAttempt = lastAttempt, Date().timeIntervalSince(lastAttempt) < 60,
           AppCalendar.gregorian.isDateInToday(lastAttempt) { return }
        lastAttempt = Date()
        isRefreshing = true
        statusText = "正在更新…"
        defer { isRefreshing = false }

        var updated = CodexUsageSnapshot()
        let executable = CodexExecutableLocator.executable(in: app)
        if let executable = executable {
            let client = CodexRPCClient(executable: executable)
            defer { client.stop() }
            do {
                try await client.start()
                async let rates = try? client.request("account/rateLimits/read")
                async let tokens = try? client.request("account/usage/read")
                let (rateData, tokenData) = await (rates, tokens)
                if let data = rateData,
                   let response = try? JSONDecoder().decode(CodexRateResponse.self, from: data) {
                    updated.windows = [response.codex?.primary, response.codex?.secondary].compactMap { $0 }
                }
                if let data = tokenData,
                   let response = try? JSONDecoder().decode(CodexTokenResponse.self, from: data) {
                    updated.todayTokens = response.tokens(for: Date())
                }
            } catch {
                // Keep missing data explicit. Never replace an unavailable quota with 0% or 100%.
            }
        }
        if updated.todayTokens == nil {
            let local = await Task.detached(priority: .utility) {
                LocalCodexTokenReader().tokensToday()
            }.value
            updated.todayTokens = local
            updated.usesLocalEstimate = local != nil
        }
        updated.quotaUnavailable = updated.windows.isEmpty
        updated.updatedAt = Date()
        updated.tokenDate = Date()
        snapshot = updated
        if executable == nil {
            statusText = "未找到 Codex 用量组件 · 请更新日历或 Codex"
        } else if updated.quotaUnavailable {
            statusText = "额度暂不可用 · 请检查 Codex 登录或网络"
        } else if updated.todayTokens == nil {
            statusText = "今日 Token 尚未返回"
        } else if updated.usesLocalEstimate {
            statusText = "今日为本机估算 · 官方日统计尚未更新"
        } else {
            statusText = "官方统计 · 可能延迟"
        }
    }

    static func installedApp() -> URL? {
        let workspace = NSWorkspace.shared
        for identifier in ["com.openai.codex", "com.openai.chat"] {
            if let url = workspace.urlForApplication(withBundleIdentifier: identifier),
               FileManager.default.fileExists(atPath: url.path) {
                // Classic ChatGPT without Codex is not a supported usage source.
                if identifier == "com.openai.codex" ||
                    CodexExecutableLocator.executable(in: url) != nil {
                    return url
                }
            }
        }
        for directory in [URL(fileURLWithPath: "/Applications"),
                          FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")] {
            for name in ["Codex.app", "ChatGPT.app"] {
                let app = directory.appendingPathComponent(name)
                if let identifier = Bundle(url: app)?.bundleIdentifier,
                   identifier == "com.openai.codex" ||
                    (identifier == "com.openai.chat" && CodexExecutableLocator.executable(in: app) != nil) {
                    return app
                }
            }
        }
        return nil
    }
}

@MainActor
final class ClaudeCodeUsageService: ObservableObject {
    static let shared = ClaudeCodeUsageService()

    @Published private(set) var isInstalled = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var snapshot = ClaudeCodeUsageSnapshot()
    @Published private(set) var statusText = "等待更新"
    private var lastAttempt: Date?

    init(snapshot: ClaudeCodeUsageSnapshot = ClaudeCodeUsageSnapshot(), isInstalled: Bool? = nil,
         statusText: String = "等待更新") {
        self.snapshot = snapshot
        self.isInstalled = isInstalled ?? (Self.installedExecutable() != nil)
        self.statusText = statusText
    }

    func refresh(force: Bool = false) async {
        isInstalled = Self.installedExecutable() != nil
        guard isInstalled else {
            snapshot = ClaudeCodeUsageSnapshot()
            lastAttempt = nil
            return
        }
        guard !isRefreshing else { return }
        if !force, let lastAttempt = lastAttempt, Date().timeIntervalSince(lastAttempt) < 60,
           AppCalendar.gregorian.isDateInToday(lastAttempt) { return }
        lastAttempt = Date()
        isRefreshing = true
        statusText = "正在更新…"
        defer { isRefreshing = false }

        let local = await Task.detached(priority: .utility) {
            LocalClaudeCodeTokenReader().tokensToday()
        }.value
        snapshot = ClaudeCodeUsageSnapshot(todayTokens: local, updatedAt: Date(), tokenDate: Date())
        statusText = local == nil
            ? "额度请在 Claude Code /usage 查看 · 今日暂无本机记录"
            : "额度请在 Claude Code /usage 查看 · 今日为本机估算"
    }

    static func installedExecutable(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        var paths = [
            home.appendingPathComponent(".local/bin/claude"),
            home.appendingPathComponent(".claude/local/claude"),
            home.appendingPathComponent(".npm-global/bin/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude")
        ]
        if let path = environment["PATH"] {
            paths.append(contentsOf: path.split(separator: ":").map {
                URL(fileURLWithPath: String($0)).appendingPathComponent("claude")
            })
        }
        return paths.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
