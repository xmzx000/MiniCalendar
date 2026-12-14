import AppKit
import SwiftUI
@testable import MiniCalendar

@main
struct HolidayNotificationVisualQA {
    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            let suite = "MiniCalendar-notification-ui-" + UUID().uuidString
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let center = PreviewNotificationCenter()
            let now = ISO8601DateFormatter().date(from: "2026-09-01T00:00:00Z")!
            let service = HolidayNotificationService(center: center, defaults: defaults, now: { now })
            let delegate = AppDelegate()
            delegate.holidayNotifications = service
            let updateCache = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("MiniCalendar-update-ui-" + UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: updateCache) }
            delegate.holidayDataUpdates = HolidayDataUpdateService(
                defaults: defaults, endpoints: [], cacheRoot: updateCache
            )
            let contextMenu = delegate.makeContextMenu()
            let reminderIndex = contextMenu.items.firstIndex { $0.title == "节假日提醒" }!
            let dataIndex = contextMenu.items.firstIndex { $0.title == "放假与调休数据" }!
            precondition(reminderIndex < dataIndex, "The user-facing reminder menu must precede data maintenance")
            let dataMenu = contextMenu.items.first { $0.title == "放假与调休数据" }!.submenu!
            precondition(dataMenu.items.contains { $0.title == "检查数据更新…" && $0.isEnabled })
            precondition(dataMenu.items.contains { $0.title == "尚未检查数据更新" && !$0.isEnabled })
            precondition(dataMenu.items.contains { $0.title == "已收录：2026 年、2027 年" && !$0.isEnabled })
            let off = contextMenu.items.first { $0.title == "节假日提醒" }!.submenu!
            precondition(off.items.first!.state == .off)
            precondition(!notificationToolsMenu(off).items.first { $0.title.hasPrefix("发送测试通知") }!.isEnabled)
            precondition(notificationToolsMenu(off).items.contains { $0.title == "重新安排提醒" })
            precondition(!notificationToolsMenu(off).items.contains { $0.title.contains("数据更新") })
            precondition(off.items.first { $0.title == "播放通知声音" }!.state == .off)
            let enable = off.items.first!
            precondition(NSApp.sendAction(enable.action!, to: enable.target, from: enable))
            try? await Task.sleep(nanoseconds: 100_000_000)
            await service.waitForRefresh()
            precondition(service.preferences.isEnabled && center.pending.count == 16)
            let enabled = delegate.makeHolidayNotificationMenu().submenu!
            precondition(enabled.items.first!.state == .on)
            precondition(notificationToolsMenu(enabled).items.first { $0.title.hasPrefix("发送测试通知") }!.isEnabled)
            let hour = enabled.items.first { $0.title.hasPrefix("提醒时间") }!.submenu!.items.first { $0.tag == 9 }!
            precondition(NSApp.sendAction(hour.action!, to: hour.target, from: hour))
            await service.waitForRefresh()
            precondition(service.preferences.hour == 9 && HolidayReminderPreferences(defaults: defaults).hour == 9)
            let types = delegate.makeHolidayNotificationMenu().submenu!
            let makeup = types.items.first { $0.title == "调休补班前一天提醒" }!
            precondition(NSApp.sendAction(makeup.action!, to: makeup.target, from: makeup))
            await service.waitForRefresh()
            precondition(!service.preferences.makeupWorkdays && center.pending.count == 9)
            let test = notificationToolsMenu(delegate.makeHolidayNotificationMenu().submenu!).items.first { $0.title.hasPrefix("发送测试通知") }!
            precondition(NSApp.sendAction(test.action!, to: test.target, from: test))
            try? await Task.sleep(nanoseconds: 100_000_000)
            precondition(center.pending[HolidayReminder.testIdentifier] != nil)
            center.permission = .denied
            service.refresh(); await service.waitForRefresh()
            let denied = delegate.makeHolidayNotificationMenu().submenu!
            precondition(denied.items.contains { $0.title == "系统通知权限未开启" })
            precondition(denied.items.contains { $0.title == "打开系统通知设置…" && $0.isEnabled })
            precondition(!notificationToolsMenu(denied).items.first { $0.title.hasPrefix("发送测试通知") }!.isEnabled)
            print("PASS: actual reminder menu actions, persistence, types, time, test notification and denied state")

            let date = Date.from(string: "2026-10-10")!
            var selected: Date?
            service.onOpenDate = { selected = $0 }
            service.openReminder(identifier: HolidayReminder.identifierPrefix + "makeup.2026-10-10", dateKey: "2026-10-10")
            precondition(selected == date)
            do {
                for style in [AppAppearance.light, .dark] {
                    NSApp.appearance = style.nsAppearance
                    let controller = NSHostingController(rootView: CalendarPopoverView(
                        usage: CodexUsageService(isInstalled: false),
                        claudeUsage: ClaudeCodeUsageService(isInstalled: false),
                        refreshUsage: false, initialDate: selected
                    ).preferredColorScheme(style.colorScheme))
                    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 700),
                                          styleMask: [.borderless], backing: .buffered, defer: false)
                    window.appearance = style.nsAppearance
                    window.contentViewController = controller
                    controller.view.layoutSubtreeIfNeeded()
                    let size = controller.view.fittingSize
                    window.setContentSize(size)
                    controller.view.frame = NSRect(origin: .zero, size: size)
                    controller.view.layoutSubtreeIfNeeded()
                    try await Task.sleep(nanoseconds: 100_000_000)
                    let view = controller.view
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let output = URL(fileURLWithPath: "/private/tmp/MiniCalendar-notification-previews")
                    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("notification-date-\(style.rawValue).png"))
                    precondition(size.width == 390 && size.height < 720)
                    print("Rendered notification date (\(style.rawValue)): \(size)")
                }
            } catch { print(error); exit(1) }
            print("PASS: notification routing and calendar initialized at the makeup workday")
            NSApp.terminate(nil)
        }
        app.run()
    }

    @MainActor private static func notificationToolsMenu(_ menu: NSMenu) -> NSMenu {
        menu.items.first { $0.title == "通知测试与设置" }!.submenu!
    }
}

@MainActor
private final class PreviewNotificationCenter: HolidayNotificationCenterClient {
    var permission: HolidayNotificationAuthorization = .authorized
    var pending: [String: String] = [:]
    func authorization() async -> HolidayNotificationAuthorization { permission }
    func requestAuthorization() async throws -> Bool { true }
    func pendingSignatures() async -> [String: String] { pending }
    func add(_ reminder: HolidayReminder) async throws { pending[reminder.identifier] = reminder.signature }
    func removePending(_ identifiers: [String]) { for id in identifiers { pending.removeValue(forKey: id) } }
    func removeDeliveredReminders() async {}
}
