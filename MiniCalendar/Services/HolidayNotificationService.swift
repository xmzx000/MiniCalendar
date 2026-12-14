import Foundation
import UserNotifications

enum HolidayNotificationAuthorization: Equatable {
    case notDetermined, denied, authorized
}

@MainActor
protocol HolidayNotificationCenterClient: AnyObject {
    func authorization() async -> HolidayNotificationAuthorization
    func requestAuthorization() async throws -> Bool
    func pendingSignatures() async -> [String: String]
    func add(_ reminder: HolidayReminder) async throws
    func removePending(_ identifiers: [String])
    func removeDeliveredReminders() async
}

/// 系统适配器只在真正使用时创建通知中心，普通日历测试不需要通知权限或有效应用包。
@MainActor
final class SystemHolidayNotificationCenter: HolidayNotificationCenterClient {
    private var center: UNUserNotificationCenter { .current() }

    func setDelegate(_ delegate: UNUserNotificationCenterDelegate) { center.delegate = delegate }

    func authorization() async -> HolidayNotificationAuthorization {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .authorized
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func pendingSignatures() async -> [String: String] {
        let requests = await center.pendingNotificationRequests()
        return Dictionary(uniqueKeysWithValues: requests.map {
            ($0.identifier, $0.content.userInfo["signature"] as? String ?? "")
        })
    }

    static func request(for reminder: HolidayReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = reminder.sound ? .default : nil
        content.threadIdentifier = "minicalendar.holidays"
        content.userInfo = ["date": reminder.targetDate, "signature": reminder.signature]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: reminder.timeZoneIdentifier) ?? .current
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger)
    }

    func add(_ reminder: HolidayReminder) async throws { try await center.add(Self.request(for: reminder)) }
    func removePending(_ identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }
    func removeDeliveredReminders() async {
        let identifiers = await center.deliveredNotifications().map(\.request.identifier)
            .filter { $0.hasPrefix(HolidayReminder.identifierPrefix) }
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

@MainActor
final class HolidayNotificationService: NSObject, UNUserNotificationCenterDelegate {
    private let center: HolidayNotificationCenterClient
    private let defaults: UserDefaults
    private let holidays: HolidayService
    private let now: () -> Date
    private(set) var preferences: HolidayReminderPreferences
    private(set) var authorization: HolidayNotificationAuthorization = .notDetermined
    private(set) var statusText = "提醒已关闭"
    private(set) var nextReminder: HolidayReminder?
    private(set) var isRequestingPermission = false
    private(set) var testMessage: String?
    var onOpenDate: ((Date) -> Void)?
    private var revision = 0
    private var permissionAttempt = 0
    private var needsRefresh = false
    private var refreshTask: Task<Void, Never>?
    private var lastClockKey = ""

    init(center: HolidayNotificationCenterClient, defaults: UserDefaults = .standard,
         holidays: HolidayService = .shared, now: @escaping () -> Date = Date.init) {
        self.center = center
        self.defaults = defaults
        self.holidays = holidays
        self.now = now
        self.preferences = HolidayReminderPreferences(defaults: defaults)
        super.init()
    }

    var coverageText: String {
        let years = holidays.supportedYears.map(String.init).joined(separator: "、")
        return years.isEmpty ? "暂无已核验放假数据" : "已收录：\(years)；其他年份不提醒"
    }

    /// 必须在应用启动完成前安装 delegate；此处不弹权限提示。
    func prepareForLaunch() {
        (center as? SystemHolidayNotificationCenter)?.setDelegate(self)
    }

    func clockDidChange(force: Bool = false) {
        let date = now()
        let key = date.dateString + TimeZone.current.identifier + String(TimeZone.current.secondsFromGMT(for: date))
        if force || key != lastClockKey { lastClockKey = key; refresh() }
    }

    func updatePreferences(_ change: (inout HolidayReminderPreferences) -> Void) {
        change(&preferences)
        if !HolidayReminderPreferences.hours.contains(preferences.hour) { preferences.hour = 20 }
        preferences.save(to: defaults)
        revision += 1
        refresh()
    }

    func setEnabled(_ enabled: Bool) async {
        permissionAttempt += 1
        let attempt = permissionAttempt
        if !enabled {
            updatePreferences { $0.isEnabled = false }
            return
        }
        isRequestingPermission = true
        defer { isRequestingPermission = false }
        authorization = await center.authorization()
        do {
            if authorization == .notDetermined {
                let granted = try await center.requestAuthorization()
                authorization = granted ? .authorized : .denied
            }
            guard attempt == permissionAttempt else { return }
            guard authorization == .authorized else {
                statusText = "系统未允许通知，请在系统设置中开启"
                return
            }
            updatePreferences { $0.isEnabled = true }
        } catch {
            guard attempt == permissionAttempt else { return }
            statusText = "无法申请通知权限，请稍后重试"
            NSLog("Holiday notification authorization failed: %@", String(describing: error))
        }
    }

    /// 串行对比系统队列；设置变化会再跑一轮，避免旧异步请求在关闭后重新留下提醒。
    func refresh() {
        needsRefresh = true
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            guard let self = self else { return }
            while self.needsRefresh {
                self.needsRefresh = false
                await self.reconcile()
            }
            self.refreshTask = nil
        }
    }

    func waitForRefresh() async { await refreshTask?.value }

    private func reconcile() async {
        let version = revision
        let settings = preferences
        authorization = await center.authorization()
        let pending = await center.pendingSignatures()
        guard version == revision else { return }
        let owned = pending.keys.filter { $0.hasPrefix(HolidayReminder.identifierPrefix) }
        guard settings.isEnabled, authorization == .authorized else {
            center.removePending(owned)
            await center.removeDeliveredReminders()
            guard version == revision else { return }
            nextReminder = nil
            statusText = settings.isEnabled ? "系统未允许通知，请在系统设置中开启" : "提醒已关闭"
            return
        }
        let plan = HolidayReminderPlan.make(service: holidays, preferences: settings, now: now())
        let desired = Set(plan.map(\.identifier))
        center.removePending(owned.filter { !desired.contains($0) && $0 != HolidayReminder.testIdentifier })
        var scheduled: [HolidayReminder] = []
        var failures = 0
        for reminder in plan {
            guard version == revision else { return }
            if pending[reminder.identifier] == reminder.signature {
                scheduled.append(reminder)
                continue
            }
            do {
                // 同 ID 替换旧时间或文案，绝不重复追加。
                try await center.add(reminder)
                scheduled.append(reminder)
            } catch {
                failures += 1
                // 替换失败时撤销旧时间，不能继续发送已经被用户修改的提醒。
                center.removePending([reminder.identifier])
                NSLog("Holiday notification scheduling failed (%@): %@", reminder.identifier, String(describing: error))
            }
        }
        guard version == revision else { return }
        nextReminder = scheduled.first
        if failures > 0 { statusText = "部分提醒未能安排，请稍后重试" }
        else if plan.isEmpty { statusText = "已开启，当前没有待发送提醒" }
        else { statusText = "已安排 \(scheduled.count) 条提醒" }
    }

    func sendTestNotification() async {
        testMessage = nil
        let version = revision
        guard preferences.isEnabled, await center.authorization() == .authorized else {
            testMessage = "请先开启提醒并允许系统通知"
            return
        }
        let date = now()
        let reminder = HolidayReminder(identifier: HolidayReminder.testIdentifier,
            title: "节假日提醒测试", body: "这是一条测试通知。正式提醒将在放假或补班前一天 \(preferences.timeTitle) 发送。",
            targetDate: date.dateString, fireDate: date.addingTimeInterval(3),
            timeZoneIdentifier: TimeZone.current.identifier, sound: preferences.sound)
        do {
            try await center.add(reminder)
            if revision != version || !preferences.isEnabled {
                center.removePending([reminder.identifier])
            } else {
                testMessage = "测试通知已提交，约 3 秒后提醒"
            }
        } catch {
            testMessage = "测试通知发送失败，请检查系统通知设置"
            NSLog("Holiday test notification failed: %@", String(describing: error))
        }
    }

    func openReminder(identifier: String, dateKey: String?) {
        guard identifier.hasPrefix(HolidayReminder.identifierPrefix),
              let key = dateKey, let date = Date.from(string: key) else { return }
        onOpenDate?(date)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let own = notification.request.identifier.hasPrefix(HolidayReminder.identifierPrefix)
        Task { @MainActor in
            guard own, self.preferences.isEnabled else { completionHandler([]); return }
            completionHandler(self.preferences.sound ? [.banner, .list, .sound] : [.banner, .list])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                           withCompletionHandler completionHandler: @escaping () -> Void) {
        let identifier = response.notification.request.identifier
        let dateKey = response.notification.request.content.userInfo["date"] as? String
        let open = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        Task { @MainActor in
            if open { self.openReminder(identifier: identifier, dateKey: dateKey) }
            completionHandler()
        }
    }
}
