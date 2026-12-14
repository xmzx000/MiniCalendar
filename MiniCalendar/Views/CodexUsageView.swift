import SwiftUI

struct CodexUsageView: View {
    @ThemeColors private var palette
    let snapshot: CodexUsageSnapshot
    let isRefreshing: Bool
    let statusText: String
    var onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .semibold))
                Text("Codex")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let updated = snapshot.updatedAt {
                    Text(updated, style: .time)
                        .font(.system(size: 9))
                        .foregroundColor(palette.secondary)
                }
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .opacity(isRefreshing ? 0.4 : 1)
                .help("刷新 Codex 使用量")
                .accessibilityLabel("刷新 Codex 使用量")
            }
            .foregroundColor(palette.foreground)

            HStack(alignment: .top, spacing: 14) {
                if snapshot.windows.isEmpty {
                    metric(title: "额度剩余", value: "—")
                } else {
                    ForEach(Array(snapshot.windows.enumerated()), id: \.offset) { _, window in
                        VStack(alignment: .leading, spacing: 5) {
                            metric(title: window.title, value: "\(Int(window.remainingPercent))%")
                            GeometryReader { geometry in
                                Capsule().fill(palette.secondary.opacity(0.12))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(window.remainingPercent <= 10 ? palette.warning : palette.progress)
                                            .frame(width: geometry.size.width * window.remainingPercent / 100)
                                    }
                            }
                            .frame(height: 3)
                        }
                        .help(resetDescription(window))
                    }
                }

                Rectangle().fill(palette.separator).frame(width: 1, height: 37)
                metric(
                    title: snapshot.usesLocalEstimate ? "今日 Token · 本机估算" : "今日 Token",
                    value: currentTokens.map(formatTokens) ?? "—"
                )
                .help(tokenDescription)
            }

            Text(isRefreshing ? "正在更新…" : statusText)
                .font(.system(size: 9))
                .foregroundColor(palette.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.border, lineWidth: 0.5)))
    }

    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 9)).foregroundColor(palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(palette.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tokenDescription: String {
        let exact = currentTokens.map { NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal) } ?? "暂不可用"
        if snapshot.usesLocalEstimate {
            return "\(exact) Token。本机日志按系统时区汇总，仅估算本机 Codex 任务；不包含其他设备或未写入日志的消耗。"
        }
        return "\(exact) Token。来自 Codex 官方每日统计，按服务端日期口径，可能延迟；不等同于剩余额度百分比。"
    }

    private var currentTokens: Int64? {
        AppCalendar.gregorian.isDateInToday(snapshot.tokenDate) ? snapshot.todayTokens : nil
    }

    private func resetDescription(_ window: CodexRateWindow) -> String {
        guard let timestamp = window.resetsAt else { return "Codex 主额度；不是模型上下文剩余容量。" }
        let resetDate = AppDateFormatting.dateTimeString(from: Date(timeIntervalSince1970: timestamp))
        return "预计重置：\(resetDate)。显示 Codex 主额度，不含独立模型额度。"
    }

    private func formatTokens(_ tokens: Int64) -> String {
        if tokens >= 1_000_000 { return String(format: "%.2fM", Double(tokens) / 1_000_000) }
        if tokens >= 1_000 { return String(format: "%.1fK", Double(tokens) / 1_000) }
        return String(tokens)
    }
}

private enum TokenUsageProvider: String {
    case codex
    case claude

    var title: String { self == .codex ? "Codex" : "Claude Code" }
    var symbol: String { self == .codex ? "terminal" : "sparkles" }
}

/// Keeps the calendar compact: if both tools are installed, the provider buttons switch
/// the contents inside one card instead of stacking two full cards vertically.
struct TokenUsageView: View {
    @ThemeColors private var palette
    @ObservedObject var codex: CodexUsageService
    @ObservedObject var claude: ClaudeCodeUsageService
    @State private var selected: TokenUsageProvider

    init(codex: CodexUsageService, claude: ClaudeCodeUsageService) {
        self.codex = codex
        self.claude = claude
        _selected = State(initialValue: codex.isInstalled ? .codex : .claude)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text("Token 用量")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.foreground)
                providerSelector
                Spacer(minLength: 2)
                if let updatedAt = updatedAt {
                    Text(updatedAt, style: .time)
                        .font(.system(size: 9))
                        .foregroundColor(palette.secondary)
                }
                Button(action: refreshSelectedProvider) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .opacity(isRefreshing ? 0.4 : 1)
                .help("刷新 \(selected.title) 使用量")
                .accessibilityLabel("刷新 \(selected.title) 使用量")
            }

            if selected == .codex { codexMetrics } else { claudeMetrics }

            Text(isRefreshing ? "正在更新…" : statusText)
                .font(.system(size: 9))
                .foregroundColor(palette.secondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.border, lineWidth: 0.5)))
        .onChange(of: installationSignature) { _ in normalizeSelection() }
    }

    @ViewBuilder private var providerSelector: some View {
        if codex.isInstalled && claude.isInstalled {
            HStack(spacing: 2) {
                providerButton(.codex)
                providerButton(.claude)
            }
            .padding(2)
            .background(Capsule().fill(palette.secondary.opacity(0.10)))
        } else {
            HStack(spacing: 4) {
                Image(systemName: selected.symbol).font(.system(size: 9, weight: .semibold))
                Text(selected.title).font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(palette.secondary)
        }
    }

    private func providerButton(_ provider: TokenUsageProvider) -> some View {
        Button {
            selected = provider
        } label: {
            Text(provider.title)
                .font(.system(size: 9, weight: selected == provider ? .semibold : .regular))
                .foregroundColor(selected == provider ? palette.foreground : palette.secondary)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(Capsule().fill(selected == provider ? palette.surface : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看 \(provider.title) 使用量")
    }

    private var codexMetrics: some View {
        HStack(alignment: .top, spacing: 14) {
            if codex.snapshot.windows.isEmpty {
                metric(title: "额度剩余", value: "—")
                    .help("Codex 主额度暂不可用；不是模型上下文剩余容量。")
            } else {
                ForEach(Array(codex.snapshot.windows.enumerated()), id: \.offset) { _, window in
                    VStack(alignment: .leading, spacing: 5) {
                        metric(title: window.title, value: "\(Int(window.remainingPercent))%")
                        GeometryReader { geometry in
                            Capsule().fill(palette.secondary.opacity(0.12))
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(window.remainingPercent <= 10 ? palette.warning : palette.progress)
                                        .frame(width: geometry.size.width * window.remainingPercent / 100)
                                }
                        }
                        .frame(height: 3)
                    }
                    .help(codexResetDescription(window))
                }
            }
            separator
            metric(title: codex.snapshot.usesLocalEstimate ? "今日 Token · 本机估算" : "今日 Token",
                   value: validCodexTokens.map(formatTokens) ?? "—")
                .help(codexTokenDescription)
        }
    }

    private var claudeMetrics: some View {
        HStack(alignment: .top, spacing: 14) {
            metric(title: "计划额度剩余", value: "—")
                .help("Claude Code 没有提供可供本应用静默调用的公开额度接口。请在 Claude Code 中运行 /usage 查看当前计划额度。")
            separator
            metric(title: "今日 Token · 本机估算", value: validClaudeTokens.map(formatTokens) ?? "—")
                .help(claudeTokenDescription)
        }
    }

    private var separator: some View {
        Rectangle().fill(palette.separator).frame(width: 1, height: 37)
    }

    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9))
                .foregroundColor(palette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(palette.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var installationSignature: String {
        "\(codex.isInstalled)-\(claude.isInstalled)"
    }

    private var updatedAt: Date? {
        selected == .codex ? codex.snapshot.updatedAt : claude.snapshot.updatedAt
    }

    private var isRefreshing: Bool {
        selected == .codex ? codex.isRefreshing : claude.isRefreshing
    }

    private var statusText: String {
        selected == .codex ? codex.statusText : claude.statusText
    }

    private var validCodexTokens: Int64? {
        AppCalendar.gregorian.isDateInToday(codex.snapshot.tokenDate) ? codex.snapshot.todayTokens : nil
    }

    private var validClaudeTokens: Int64? {
        AppCalendar.gregorian.isDateInToday(claude.snapshot.tokenDate) ? claude.snapshot.todayTokens : nil
    }

    private var codexTokenDescription: String {
        let exact = localized(validCodexTokens)
        if codex.snapshot.usesLocalEstimate {
            return "\(exact) Token。本机日志按系统时区汇总，仅估算本机 Codex 任务；不包含其他设备或未写入日志的消耗。"
        }
        return "\(exact) Token。来自 Codex 官方每日统计，按服务端日期口径，可能延迟；不等同于剩余额度百分比。"
    }

    private var claudeTokenDescription: String {
        "\(localized(validClaudeTokens)) Token。按系统时区汇总本机 Claude Code 日志中的输入、输出和缓存 Token；不包含其他设备，记录可能延迟。不解析或保存对话正文，也不读取登录凭据。"
    }

    private func codexResetDescription(_ window: CodexRateWindow) -> String {
        guard let timestamp = window.resetsAt else { return "Codex 主额度；不是模型上下文剩余容量。" }
        return "预计重置：\(AppDateFormatting.dateTimeString(from: Date(timeIntervalSince1970: timestamp)))。显示 Codex 主额度，不含独立模型额度。"
    }

    private func localized(_ tokens: Int64?) -> String {
        tokens.map { NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal) } ?? "暂不可用"
    }

    private func formatTokens(_ tokens: Int64) -> String {
        if tokens >= 1_000_000 { return String(format: "%.2fM", Double(tokens) / 1_000_000) }
        if tokens >= 1_000 { return String(format: "%.1fK", Double(tokens) / 1_000) }
        return String(tokens)
    }

    private func normalizeSelection() {
        if selected == .codex, !codex.isInstalled, claude.isInstalled { selected = .claude }
        if selected == .claude, !claude.isInstalled, codex.isInstalled { selected = .codex }
    }

    private func refreshSelectedProvider() {
        Task {
            if selected == .codex { await codex.refresh(force: true) }
            else { await claude.refresh(force: true) }
        }
    }
}
