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
    case codex = "Codex"
    case claude = "Claude Code"
    case antigravity = "Antigravity"

    var title: String { rawValue }
    var symbol: String {
        switch self {
        case .codex: return "terminal"
        case .claude: return "sparkles"
        case .antigravity: return "triangle"
        }
    }
}

struct TokenUsageView: View {
    @ThemeColors private var palette
    @ObservedObject var codex: CodexUsageService
    @ObservedObject var claude: ClaudeCodeUsageService
    @ObservedObject var antigravity: AntigravityUsageService
    @AppStorage("usage.selectedProvider") private var preferred = TokenUsageProvider.codex.rawValue
    @AppStorage("usage.antigravityModel") private var preferredModel = ""

    private var providers: [TokenUsageProvider] {
        var result: [TokenUsageProvider] = []
        if codex.isInstalled { result.append(.codex) }
        if claude.isInstalled { result.append(.claude) }
        if antigravity.isInstalled { result.append(.antigravity) }
        return result
    }

    private var selected: TokenUsageProvider {
        providers.first { $0.rawValue == preferred } ?? providers.first ?? .codex
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(providers.count == 3 ? "用量" : "Token 用量")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.foreground)
                providerSelector
                Spacer(minLength: 2)
                if let updatedAt = updatedAt {
                    Text(updatedAt, style: .time)
                        .font(.system(size: 9))
                        .foregroundColor(palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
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
            .frame(height: 22)

            // Reserve the space used by Codex's progress bars for every provider.
            Group {
                switch selected {
                case .codex: codexMetrics
                case .claude: claudeMetrics
                case .antigravity: antigravityMetrics
                }
            }
            .frame(height: 47, alignment: .top)

            let message = isRefreshing ? "正在更新…" : statusText
            Text(message)
                .font(.system(size: 9))
                .foregroundColor(palette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(height: 11)
                .help(message)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.surface)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.border, lineWidth: 0.5)))
    }

    @ViewBuilder private var providerSelector: some View {
        if providers.count > 1 {
            HStack(spacing: 2) {
                ForEach(providers, id: \.self) { providerButton($0) }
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
            preferred = provider.rawValue
        } label: {
            Text(provider.title)
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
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

    private var antigravityMetrics: some View {
        let quotas = antigravity.quotas
        let current = quotas.first { $0.model == preferredModel } ?? quotas.first
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                if let current {
                    Menu {
                        ForEach(quotas, id: \.model) { quota in
                            Button {
                                preferredModel = quota.model
                            } label: {
                                let text = "\(quota.model)  ·  \(quota.percentage)"
                                if current.model == quota.model {
                                    Label(text, systemImage: "checkmark")
                                } else { Text(text) }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(current.model).lineLimit(1).minimumScaleFactor(0.8)
                            Image(systemName: "chevron.down").font(.system(size: 8))
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(palette.foreground)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("查看各模型的剩余额度")
                } else {
                    Text("模型额度剩余").font(.system(size: 9)).foregroundColor(palette.secondary)
                }
                HStack(spacing: 8) {
                    Text(current?.percentage ?? "—")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundColor(palette.foreground)
                    if let current {
                        GeometryReader { geometry in
                            Capsule().fill(palette.secondary.opacity(0.12))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(current.remaining <= 0.1 ? palette.warning : palette.progress)
                                        .frame(width: geometry.size.width * current.remaining)
                                }
                        }.frame(height: 4)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            separator
            VStack(alignment: .leading, spacing: 5) {
                Text("预计重置").font(.system(size: 9)).foregroundColor(palette.secondary)
                if let reset = current?.reset {
                    Text(reset, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .help(AppDateFormatting.dateTimeString(from: reset))
                } else { Text("—") }
            }
            .foregroundColor(palette.foreground)
            .frame(width: 130, alignment: .leading)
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

    private var updatedAt: Date? {
        switch selected {
        case .codex: return codex.snapshot.updatedAt
        case .claude: return claude.snapshot.updatedAt
        case .antigravity: return antigravity.updatedAt
        }
    }

    private var isRefreshing: Bool {
        switch selected {
        case .codex: return codex.isRefreshing
        case .claude: return claude.isRefreshing
        case .antigravity: return antigravity.isRefreshing
        }
    }

    private var statusText: String {
        switch selected {
        case .codex: return codex.statusText
        case .claude: return claude.statusText
        case .antigravity: return antigravity.statusText
        }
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

    private func refreshSelectedProvider() {
        Task {
            switch selected {
            case .codex: await codex.refresh(force: true)
            case .claude: await claude.refresh(force: true)
            case .antigravity: await antigravity.refresh(force: true)
            }
        }
    }
}
