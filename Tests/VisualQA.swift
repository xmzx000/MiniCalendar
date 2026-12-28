import AppKit
import SwiftUI
@testable import MiniCalendar

@main
struct VisualQA {
    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            let defaults = UserDefaults.standard
            let savedProvider = defaults.object(forKey: "usage.selectedProvider")
            let savedAppearance = defaults.object(forKey: AppAppearance.defaultsKey)
            let savedTheme = defaults.object(forKey: CalendarTheme.defaultsKey)
            let savedTokenUsage = defaults.object(forKey: TokenUsagePreference.defaultsKey)
            defer {
                defaults.set(savedProvider, forKey: "usage.selectedProvider")
                if let savedAppearance = savedAppearance { defaults.set(savedAppearance, forKey: AppAppearance.defaultsKey) }
                else { defaults.removeObject(forKey: AppAppearance.defaultsKey) }
                if let savedTheme = savedTheme { defaults.set(savedTheme, forKey: CalendarTheme.defaultsKey) }
                else { defaults.removeObject(forKey: CalendarTheme.defaultsKey) }
                if let savedTokenUsage = savedTokenUsage { defaults.set(savedTokenUsage, forKey: TokenUsagePreference.defaultsKey) }
                else { defaults.removeObject(forKey: TokenUsagePreference.defaultsKey) }
            }
            let delegate = AppDelegate()
            delegate.popover = NSPopover()
            defaults.removeObject(forKey: CalendarTheme.defaultsKey)
            precondition(CalendarTheme.saved == .paper, "A fresh install must default to paper")
            defaults.set("unknown-future-theme", forKey: CalendarTheme.defaultsKey)
            precondition(CalendarTheme.saved == .paper)
            defaults.removeObject(forKey: TokenUsagePreference.defaultsKey)
            precondition(!TokenUsagePreference.isEnabled, "Token usage must default to off")
            let menu = delegate.makeContextMenu()
            precondition(menu.items.contains { $0.title == "检查应用更新…" })
            precondition(menu.items.contains { $0.title == "自动检查应用更新" && $0.state == .on })
            precondition(menu.items.contains { $0.title.hasPrefix("当前版本 ") && !$0.isEnabled })
            let usageToggle = delegate.makeContextMenu().items.first { $0.title == "显示 Token 用量" }!
            precondition(usageToggle.state == .off)
            precondition(NSApp.sendAction(usageToggle.action!, to: usageToggle.target, from: usageToggle))
            precondition(TokenUsagePreference.isEnabled)
            precondition(delegate.makeContextMenu().items.first { $0.title == "显示 Token 用量" }!.state == .on)
            for appearance in AppAppearance.allCases {
                let item = NSMenuItem()
                item.representedObject = appearance.rawValue
                delegate.changeAppearance(item)
                precondition(AppAppearance.saved == appearance)
                precondition(NSApp.appearance?.name == appearance.nsAppearance?.name)
                precondition(delegate.popover.appearance?.name == appearance.nsAppearance?.name)
                let menu = delegate.makeContextMenu()
                let options = menu.items.first?.submenu?.items ?? []
                precondition(options.map(\.title) == ["跟随系统", "浅色", "深色"])
                precondition(options.filter { $0.state == .on }.map(\.title) == [appearance.title])
                for theme in CalendarTheme.allCases {
                    let selectedWeekStart = WeekStart.saved
                    let themeItem = NSMenuItem()
                    themeItem.representedObject = theme.rawValue
                    delegate.changeTheme(themeItem)
                    precondition(CalendarTheme.saved == theme)
                    precondition(AppAppearance.saved == appearance, "Theme must not override appearance")
                    precondition(WeekStart.saved == selectedWeekStart, "Theme must not override calendar settings")
                    let themes = delegate.makeContextMenu().items.first { $0.title == "主题风格" }!.submenu!.items
                    precondition(themes.map(\.title) == ["磨砂玻璃", "纸感", "极简纯色", "石墨"])
                    precondition(themes.filter { $0.state == .on }.map(\.title) == [theme.title])
                    // Rendering the status item must work in each palette as well.
                    precondition(delegate.createDynamicCalendarIcon().size == NSSize(width: 22, height: 22))
                }
            }
            print("PASS: \(AppAppearance.allCases.count * CalendarTheme.allCases.count) appearance/theme combinations, persistence, fallback, checkmarks, setting independence and icons")
            let live = CodexUsageService()
            if CommandLine.arguments.contains("--live") {
                await live.refresh(force: true)
                print("Live integration: installed=\(live.isInstalled), windows=\(live.snapshot.windows.count), todayAvailable=\(live.snapshot.todayTokens != nil), localEstimate=\(live.snapshot.usesLocalEstimate)")
            }
            let fixture = CodexUsageSnapshot(
                windows: [CodexRateWindow(usedPercent: 26, windowDurationMins: 10080, resetsAt: nil)],
                todayTokens: 284_630, usesLocalEstimate: true, updatedAt: Date()
            )
            let twoWindows = CodexUsageSnapshot(
                windows: [CodexRateWindow(usedPercent: 25, windowDurationMins: 300, resetsAt: nil),
                          CodexRateWindow(usedPercent: 92, windowDurationMins: 10080, resetsAt: nil)],
                todayTokens: 28_463_010, updatedAt: Date()
            )
            let claudeFixture = ClaudeCodeUsageSnapshot(todayTokens: 163_402, updatedAt: Date())
            let cases: [(String, CodexUsageService, ClaudeCodeUsageService)] = [
                ("usage", CommandLine.arguments.contains("--live") ? live : CodexUsageService(snapshot: fixture, isInstalled: true, statusText: "今日为本机估算 · 官方日统计尚未更新"), ClaudeCodeUsageService(isInstalled: false)),
                ("no-provider", CodexUsageService(isInstalled: false), ClaudeCodeUsageService(isInstalled: false)),
                ("two-windows", CodexUsageService(snapshot: twoWindows, isInstalled: true, statusText: "官方统计 · 可能延迟"), ClaudeCodeUsageService(isInstalled: false)),
                ("unavailable", CodexUsageService(isInstalled: true, statusText: "额度暂不可用 · 请检查 Codex 登录或网络"), ClaudeCodeUsageService(isInstalled: false)),
                ("claude", CodexUsageService(isInstalled: false), ClaudeCodeUsageService(snapshot: claudeFixture, isInstalled: true, statusText: "额度请在 Claude Code /usage 查看 · 今日为本机估算")),
                ("both", CodexUsageService(snapshot: fixture, isInstalled: true, statusText: "官方统计 · 可能延迟"), ClaudeCodeUsageService(snapshot: claudeFixture, isInstalled: true, statusText: "额度请在 Claude Code /usage 查看 · 今日为本机估算"))
            ]
            let gravity = AntigravityUsageService(isInstalled: true, quotas: [
                AntigravityQuota(model: "Gemini Neon", remaining: 0.77, reset: Date().addingTimeInterval(7200)),
                AntigravityQuota(model: "Claude Opus", remaining: 0.08, reset: nil)
            ])
            let hidden = AntigravityUsageService(isInstalled: false)
            do {
                let suite = UUID().uuidString
                let settings = UserDefaults(suiteName: suite)!
                defer { settings.removePersistentDomain(forName: suite) }
                let source = CodexUsageService(snapshot: twoWindows, isInstalled: true)
                let other = ClaudeCodeUsageService(snapshot: claudeFixture, isInstalled: true,
                    statusText: "额度请在 Claude Code /usage 查看 · 今日为本机估算")
                let card = TokenUsageView(codex: source, claude: other, antigravity: gravity)
                    .frame(width: 350).fixedSize(horizontal: false, vertical: true)
                    .defaultAppStorage(settings)
                let host = NSHostingView(rootView: card)
                let testWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 120),
                                          styleMask: [.borderless], backing: .buffered, defer: false)
                testWindow.contentView = host
                for (provider, model) in [("Codex", ""), ("Claude Code", ""), ("Antigravity", "Gemini Neon"),
                                          ("Antigravity", "Claude Opus"), ("Codex", "")] {
                    settings.set(provider, forKey: "usage.selectedProvider")
                    settings.set(model, forKey: "usage.antigravityModel")
                    try await Task.sleep(nanoseconds: 150_000_000)
                    host.layoutSubtreeIfNeeded()
                    print("Card \(provider) \(model): \(host.fittingSize)")
                    precondition(host.fittingSize == NSSize(width: 350, height: 108))
                }
                let directory = URL(fileURLWithPath: "/private/tmp/MiniCalendar-theme-previews")
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for theme in CalendarTheme.allCases {
                  UserDefaults.standard.set(theme.rawValue, forKey: CalendarTheme.defaultsKey)
                  for style in [AppAppearance.light, .dark] {
                    UserDefaults.standard.set(style.rawValue, forKey: AppAppearance.defaultsKey)
                    NSApp.appearance = style.nsAppearance
                    let extra = [("antigravity", cases[1].1, cases[1].2), ("all", cases[5].1, cases[5].2)]
                    var panelHeight: CGFloat?
                    for (name, usage, claude) in cases + extra {
                        let showGravity = name == "antigravity" || name == "all"
                        defaults.set(showGravity ? "Antigravity" : "Codex", forKey: "usage.selectedProvider")
                        let controller = NSHostingController(rootView: CalendarPopoverView(usage: usage, claudeUsage: claude, antigravity: showGravity ? gravity : hidden, refreshUsage: false, popover: nil))
                        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 800),
                                              styleMask: [.borderless], backing: .buffered, defer: false)
                        window.appearance = style.nsAppearance
                        window.contentViewController = controller
                        controller.view.layoutSubtreeIfNeeded()
                        let size = controller.view.fittingSize
                        window.setContentSize(size)
                        controller.view.frame = NSRect(origin: .zero, size: size)
                        controller.view.layoutSubtreeIfNeeded()
                        // Allow SwiftUI layout and material layers to settle without opening the user's calendar.
                        try await Task.sleep(nanoseconds: 150_000_000)
                        let view = controller.view
                        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { fatalError("No bitmap") }
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("No PNG") }
                        try png.write(to: directory.appendingPathComponent("\(theme.rawValue)-\(style.rawValue)-\(name).png"))
                        print("Rendered \(theme.rawValue)-\(style.rawValue)-\(name): \(size)")
                        precondition(size.width == 390 && size.height < 720, "Panel must fit a compact display")
                        if name != "no-provider" {
                            if let panelHeight { precondition(panelHeight == size.height, "Usage state moved the footer") }
                            panelHeight = size.height
                        }
                    }
                  }
                }
            } catch { print("Visual QA failed: \(error)"); exit(1) }
            NSApp.terminate(nil)
        }
        app.run()
    }
}
