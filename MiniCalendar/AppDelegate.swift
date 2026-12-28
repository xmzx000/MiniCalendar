import Cocoa
import SwiftUI
import ServiceManagement

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var eventMonitor: Any?
    private var dateTimer: Timer?
    lazy var holidayNotifications = HolidayNotificationService(center: SystemHolidayNotificationCenter())
    lazy var holidayDataUpdates = HolidayDataUpdateService()
    private var updates: AppUpdateService?
    private var pendingNotificationDate: Date?
    private var hasStartedNotifications = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        hasStartedNotifications = true
        holidayNotifications.onOpenDate = { [weak self] date in
            guard let self = self else { return }
            if self.statusItem == nil { self.pendingNotificationDate = date }
            else { self.presentCalendar(on: date) }
        }
        holidayNotifications.prepareForLaunch()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 设置为 accessory 模式，隐藏 Dock 图标
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = AppAppearance.saved.nsAppearance

        updates = AppUpdateService()
        updates?.start()

        // 创建 Popover
        popover = NSPopover()
        popover.contentSize = NSSize(width: 390, height: 560)
        popover.appearance = AppAppearance.saved.nsAppearance
        popover.behavior = .applicationDefined
        popover.contentViewController = NSHostingController(rootView: CalendarPopoverView(popover: nil))

        // 创建状态栏项
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            // V1.0.1: 使用动态绘制的日历图标
            button.image = createDynamicCalendarIcon()
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusBarButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])  // 支持左右键
        }

        // 设置右键菜单（注意：不是直接赋值，而是动态显示）
        // statusItem.menu 默认为 nil，左键显示日历

        // 全局事件监听器 - 用于点击外部关闭 popover
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.dismissCalendar()
        }

        // V1.0.2: 监听系统外观变化，更新状态栏图标
        DistributedNotificationCenter.default.addObserver(
            self,
            selector: #selector(updateStatusBarIcon),
            name: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )

        // Refresh across midnight, including after the computer wakes.
        dateTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateStatusBarIcon() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateStatusBarIcon),
            name: NSWorkspace.didWakeNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateStatusBarIcon),
            name: .NSSystemTimeZoneDidChange, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refreshHolidayNotifications),
            name: NSWorkspace.didWakeNotification, object: nil
        )
        holidayNotifications.clockDidChange(force: true)
        holidayDataUpdates.onDataChanged = { [weak self] in self?.holidayNotifications.refresh() }
        holidayDataUpdates.checkIfNeeded()
        if let date = pendingNotificationDate {
            pendingNotificationDate = nil
            presentCalendar(on: date)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if hasStartedNotifications {
            holidayNotifications.clockDidChange(force: true)
            holidayDataUpdates.checkIfNeeded()
        }
    }

    @objc func refreshHolidayNotifications() { holidayNotifications.clockDidChange(force: true) }
    @objc func checkHolidayDataUpdates() {
        guard !holidayDataUpdates.isChecking else { return }
        holidayDataUpdates.checkNow()
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let changed = await self.holidayDataUpdates.waitForCheck()
            let alert = NSAlert()
            alert.messageText = self.holidayDataUpdates.statusText
            if changed {
                alert.informativeText = "新数据已通过签名和内容校验，并已立即生效。"
            } else if self.holidayDataUpdates.statusText == "放假与调休数据已是最新" {
                alert.informativeText = "检查已完成，当前没有可用的新版本。"
            } else {
                alert.informativeText = "没有应用新数据，应用会继续使用已有的安全数据。"
            }
            alert.addButton(withTitle: "知道了")
            alert.runModal()
        }
    }

    @objc func statusBarButtonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            dismissCalendar()
            showContextMenu()
        } else {
            // 左键 - 显示日历
            togglePopover()
        }
    }

    func togglePopover() {
        if popover.isShown {
            dismissCalendar()
        } else {
            presentCalendar()
        }
    }

    func presentCalendar(on date: Date? = nil) {
        guard let button = statusItem?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        let controller = NSHostingController(rootView: CalendarPopoverView(popover: popover, initialDate: date))
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        controller.view.window?.makeKey()
    }

    func dismissCalendar() {
        popover?.performClose(nil)
    }

    // V1.0.1: 显示右键菜单
    func showContextMenu() {
        holidayNotifications.refresh()
        let menu = makeContextMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.appearance = AppAppearance.saved.nsAppearance

        let appearanceItem = NSMenuItem(title: "显示模式", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "显示模式")
        appearanceMenu.appearance = AppAppearance.saved.nsAppearance
        for appearance in AppAppearance.allCases {
            let item = NSMenuItem(title: appearance.title, action: #selector(changeAppearance(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = appearance.rawValue
            item.state = AppAppearance.saved == appearance ? .on : .off
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)

        let themeItem = NSMenuItem(title: "主题风格", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu(title: "主题风格")
        themeMenu.appearance = AppAppearance.saved.nsAppearance
        for theme in CalendarTheme.allCases {
            let item = NSMenuItem(title: theme.title, action: #selector(changeTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            item.image = NSImage(systemSymbolName: theme.symbol, accessibilityDescription: theme.title)
            item.state = CalendarTheme.saved == theme ? .on : .off
            themeMenu.addItem(item)
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)

        let weekStartItem = NSMenuItem(title: "每周起始日", action: nil, keyEquivalent: "")
        let weekStartMenu = NSMenu(title: "每周起始日")
        weekStartMenu.appearance = AppAppearance.saved.nsAppearance
        for weekStart in WeekStart.allCases {
            let item = NSMenuItem(title: weekStart.title, action: #selector(changeWeekStart(_:)), keyEquivalent: "")
            item.target = self
            item.tag = weekStart.rawValue
            item.state = WeekStart.saved == weekStart ? .on : .off
            weekStartMenu.addItem(item)
        }
        weekStartItem.submenu = weekStartMenu
        menu.addItem(weekStartItem)

        menu.addItem(.separator())
        menu.addItem(makeHolidayNotificationMenu())
        menu.addItem(makeHolidayDataMenu())

        let tokenUsageItem = NSMenuItem(title: "显示 Token 用量", action: #selector(toggleTokenUsage), keyEquivalent: "")
        tokenUsageItem.target = self
        tokenUsageItem.state = TokenUsagePreference.isEnabled ? .on : .off
        menu.addItem(tokenUsageItem)
        menu.addItem(.separator())

        // 开机启动
        let startupItem = NSMenuItem(title: "开机启动", action: #selector(toggleStartup), keyEquivalent: "")
        startupItem.target = self
        startupItem.state = isStartupEnabled() ? .on : .off
        menu.addItem(startupItem)

        // 分割线
        menu.addItem(NSMenuItem.separator())

        let check = NSMenuItem(title: "检查应用更新…", action: #selector(checkForAppUpdates), keyEquivalent: "")
        check.target = self
        menu.addItem(check)
        let automatic = NSMenuItem(title: "自动检查应用更新", action: #selector(toggleAutomaticUpdates), keyEquivalent: "")
        automatic.target = self
        automatic.state = (updates?.updater.automaticallyChecksForUpdates ?? true) ? .on : .off
        menu.addItem(automatic)

        // 版本号（不可点击，动态读取）
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let versionItem = NSMenuItem(title: updates?.versionTitle ?? "当前版本 \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        // 退出
        let quitItem = NSMenuItem(title: "退出应用", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func checkForAppUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        updates?.checkNow()
    }

    @objc private func toggleAutomaticUpdates() {
        updates?.updater.automaticallyChecksForUpdates.toggle()
    }

    func menuDidClose(_ menu: NSMenu) {
        // Defer until AppKit finishes dispatching the selected menu action.
        DispatchQueue.main.async { [weak self] in self?.statusItem.menu = nil }
    }

    @objc func changeAppearance(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let appearance = AppAppearance(rawValue: rawValue) else { return }
        UserDefaults.standard.set(appearance.rawValue, forKey: AppAppearance.defaultsKey)
        NSApp.appearance = appearance.nsAppearance
        popover.appearance = appearance.nsAppearance
        updateStatusBarIcon()
    }

    @objc func changeWeekStart(_ sender: NSMenuItem) {
        guard let weekStart = WeekStart(rawValue: sender.tag) else { return }
        UserDefaults.standard.set(weekStart.rawValue, forKey: WeekStart.defaultsKey)
    }

    @objc func changeTheme(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let theme = CalendarTheme(rawValue: value) else { return }
        UserDefaults.standard.set(theme.rawValue, forKey: CalendarTheme.defaultsKey)
        updateStatusBarIcon()
    }

    @objc func toggleTokenUsage() {
        UserDefaults.standard.set(!TokenUsagePreference.isEnabled, forKey: TokenUsagePreference.defaultsKey)
    }

    func applicationWillTerminate(_ notification: Notification) {
        dateTimer?.invalidate()
        if let eventMonitor = eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        DistributedNotificationCenter.default.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // V1.0.1: 切换开机启动
    @objc func toggleStartup() {
        if #available(macOS 13.0, *) {
            // macOS 13+ 使用 SMAppService
            let service = SMAppService.mainApp
            let isEnabled = service.status == .enabled

            do {
                if isEnabled {
                    try service.unregister()
                } else {
                    try service.register()
                }
            } catch {
                print("开机启动设置失败: \(error)")
            }
        } else {
            // macOS 12 使用传统方法
            let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.example.MiniCalendar"
            let isEnabled = isStartupEnabled()
            SMLoginItemSetEnabled(bundleIdentifier as CFString, !isEnabled)
        }
    }

    // V1.0.1: 检查是否已启用开机启动
    func isStartupEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        } else {
            // macOS 12 无法直接查询，默认返回 false
            return false
        }
    }

    // V1.0.1: 退出应用
    @objc func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // V1.0.2: 更新状态栏图标（响应外观变化）
    @objc func updateStatusBarIcon() {
        statusItem?.button?.image = createDynamicCalendarIcon()
        if hasStartedNotifications { holidayNotifications.clockDidChange() }
    }

    // V1.0.1: 创建动态日历图标（简易日历样式）
    func createDynamicCalendarIcon() -> NSImage {
        let size = NSSize(width: 22, height: 22)
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let theme = CalendarTheme.saved
        let palette = theme.palette(isDark: isDark)
        let image = NSImage(size: size, flipped: false) { rect in

            // 绘制圆角矩形背景
            let bgColor = theme == .glass
                ? (isDark ? NSColor(hex: "1C1C1E") : NSColor(hex: "F2F2F2"))
                : NSColor(palette.background)
            bgColor.setFill()
            let bgPath = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
            bgPath.fill()

            // 绘制边框
            let borderColor = NSColor(palette.foreground)
            borderColor.withAlphaComponent(0.15).setStroke()
            bgPath.lineWidth = 0.5
            bgPath.stroke()

            // 绘制顶部装饰条（日历头部）
            let headerColor = theme == .glass ? NSColor(hex: "F06E1E") : NSColor(palette.accent)
            headerColor.setFill()
            let headerRect = NSRect(x: 2, y: rect.height - 6, width: rect.width - 4, height: 3)
            let headerPath = NSBezierPath(roundedRect: headerRect, xRadius: 1.5, yRadius: 1.5)
            headerPath.fill()

            // 绘制日期数字
            let day = AppCalendar.gregorian.component(.day, from: Date())
            let text = "\(day)"
            let textColor = NSColor(palette.foreground)

            let fontSize: CGFloat = day < 10 ? 12 : 10  // 单位数大一点
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: textColor
            ]

            let textSize = text.size(withAttributes: attributes)
            let textRect = CGRect(
                x: (rect.width - textSize.width) / 2,
                y: (rect.height - textSize.height) / 2 - 1,
                width: textSize.width,
                height: textSize.height
            )
            text.draw(in: textRect, withAttributes: attributes)

            return true
        }
        image.isTemplate = false
        return image
    }
}
