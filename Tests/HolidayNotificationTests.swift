import Foundation
import UserNotifications

@main
struct HolidayNotificationTests {
    @MainActor static func main() async {
        setbuf(stdout, nil)
        let previousTZ = ProcessInfo.processInfo.environment["TZ"]
        defer {
            if let value = previousTZ { setenv("TZ", value, 1) } else { unsetenv("TZ") }
            NSTimeZone.resetSystemTimeZone()
        }
        useZone("Asia/Shanghai")
        if CommandLine.arguments.contains("--buddhist") {
            precondition(Calendar.current.identifier == .buddhist)
        }
        checkPlan()
        await checkScheduling()
        await checkRaces()
        print("PASS: holiday notification planning, permissions, idempotence, cancel/replace races, timezones/DST, Gregorian triggers, failures, owned-request isolation and click routing")
    }

    static func instant(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    static func useZone(_ identifier: String) { setenv("TZ", identifier, 1); NSTimeZone.resetSystemTimeZone() }

    @MainActor static func checkPlan() {
        let service = HolidayService.shared
        var settings = HolidayReminderPreferences()
        let beginning = instant("2025-12-30T00:00:00Z")
        precondition(!settings.isEnabled && settings.hour == 20 && !settings.sound)
        precondition(HolidayReminderPlan.make(service: service, preferences: settings, now: beginning).isEmpty)
        settings.isEnabled = true
        let full = HolidayReminderPlan.make(service: service, preferences: settings, now: beginning)
        precondition(full.count == 13 && Set(full.map(\.identifier)).count == 13)
        precondition(full.filter { $0.identifier.contains(".holiday.") }.count == 7)
        precondition(full.filter { $0.identifier.contains(".makeup.") }.count == 6)
        precondition(full.first!.targetDate == "2026-01-01")
        precondition(full.first!.fireDate == instant("2025-12-31T12:00:00Z"))
        precondition(full.first!.body.contains("2026-01-03"))
        let now = instant("2026-09-01T00:00:00Z")
        let upcoming = HolidayReminderPlan.make(service: service, preferences: settings, now: now)
        precondition(upcoming.map(\.targetDate) == ["2026-09-20", "2026-09-25", "2026-10-01", "2026-10-10"])
        precondition(upcoming[0].fireDate == instant("2026-09-19T12:00:00Z"))
        precondition(upcoming[0].title == "明天调休上班")
        precondition(upcoming[1].title == "明天开始中秋节假期")
        let losAngeles = HolidayReminderPlan.make(service: service, preferences: settings, now: now,
                                                 timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        precondition(losAngeles[0].fireDate == instant("2026-09-20T03:00:00Z"))
        precondition(losAngeles[0].identifier == upcoming[0].identifier)
        precondition(losAngeles[0].signature != upcoming[0].signature)
        for reminder in upcoming {
            let request = SystemHolidayNotificationCenter.request(for: reminder)
            precondition(request.identifier == reminder.identifier && request.content.sound == nil)
            precondition(request.content.userInfo["date"] as? String == reminder.targetDate)
            let trigger = request.trigger as! UNCalendarNotificationTrigger
            precondition(!trigger.repeats && trigger.dateComponents.calendar?.identifier == .gregorian)
            precondition(trigger.dateComponents.calendar!.date(from: trigger.dateComponents) == reminder.fireDate)
            if reminder.fireDate > Date() { precondition(trigger.nextTriggerDate() == reminder.fireDate) }
        }
        settings.holidays = false
        precondition(HolidayReminderPlan.make(service: service, preferences: settings, now: beginning).count == 6)
        settings.makeupWorkdays = false
        precondition(HolidayReminderPlan.make(service: service, preferences: settings, now: beginning).isEmpty)
        settings.holidays = true
        settings.makeupWorkdays = true
        settings.hour = 9
        let morning = HolidayReminderPlan.make(service: service, preferences: settings, now: now)
        precondition(morning[0].fireDate == instant("2026-09-19T01:00:00Z"))
        precondition(HolidayReminderPlan.make(service: service, preferences: settings,
                                              now: instant("2027-01-01T00:00:00Z")).isEmpty)
        precondition(HolidayReminderPlan.make(service: service, preferences: settings,
                                              now: morning[0].fireDate).count == 3, "Never replay a due reminder")

        // Synthetic official-data-shaped fixture isolates DST arithmetic; never used by the app.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = try! Data(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("HolidayData/2026.json"))
        var fixture = try! JSONSerialization.jsonObject(with: raw) as! [String: Any]
        fixture["holidays"] = [["name": "测试", "start": "2026-03-09", "end": "2026-03-09", "makeupWorkdays": ["2026-11-02"]]]
        try! JSONSerialization.data(withJSONObject: fixture).write(to: folder.appendingPathComponent("2026.json"))
        settings.hour = 20
        let dst = HolidayReminderPlan.make(service: HolidayService(resourceDirectory: folder), preferences: settings,
            now: beginning, timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        precondition(dst.map(\.fireDate) == [instant("2026-03-09T03:00:00Z"), instant("2026-11-02T04:00:00Z")])
    }

    @MainActor static func checkScheduling() async {
        let suite = "MiniCalendar-notification-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()
        var now = instant("2026-09-01T00:00:00Z")
        let service = HolidayNotificationService(center: center, defaults: defaults, now: { now })
        service.refresh(); await service.waitForRefresh()
        precondition(center.authorizationRequests == 0 && center.pending.isEmpty, "Launch must never request permission")
        center.permission = .denied
        await service.setEnabled(true)
        precondition(!service.preferences.isEnabled && center.authorizationRequests == 0)
        center.permission = .notDetermined
        center.grant = false
        await service.setEnabled(true)
        precondition(!service.preferences.isEnabled && service.statusText.contains("系统未允许"))
        center.permission = .notDetermined
        center.grant = true
        center.pending["unrelated.notification"] = "keep"
        await service.setEnabled(true); await service.waitForRefresh()
        precondition(center.pending.count == 5 && service.nextReminder?.targetDate == "2026-09-20")
        let initialAdds = center.additions.count
        service.refresh(); service.refresh(); await service.waitForRefresh()
        precondition(center.additions.count == initialAdds, "Repeated refresh must not duplicate requests")
        let restarted = HolidayNotificationService(center: center, defaults: defaults, now: { now })
        restarted.refresh(); await restarted.waitForRefresh()
        precondition(center.additions.count == initialAdds, "Restart must not duplicate requests")
        service.updatePreferences { $0.hour = 18 }; await service.waitForRefresh()
        precondition(center.additions.count == initialAdds + 4 && center.pending.count == 5)
        precondition(service.nextReminder?.fireDate == instant("2026-09-19T10:00:00Z"))
        useZone("America/Los_Angeles")
        service.clockDidChange(force: true); await service.waitForRefresh()
        precondition(service.nextReminder?.fireDate == instant("2026-09-20T01:00:00Z"))
        useZone("Asia/Shanghai")
        service.clockDidChange(force: true); await service.waitForRefresh()
        precondition(service.nextReminder?.fireDate == instant("2026-09-19T10:00:00Z"))
        service.updatePreferences { $0.holidays = false }; await service.waitForRefresh()
        precondition(center.pending.count == 3)
        service.updatePreferences { $0.holidays = true; $0.sound = true }; await service.waitForRefresh()
        precondition(center.pending.count == 5)
        let soundRequest = SystemHolidayNotificationCenter.request(for: service.nextReminder!)
        precondition(soundRequest.content.sound != nil)
        let due = service.nextReminder!
        center.pending.removeValue(forKey: due.identifier)
        now = due.fireDate.addingTimeInterval(1)
        service.refresh(); await service.waitForRefresh()
        precondition(center.pending[due.identifier] == nil && center.pending.count == 4)
        await service.sendTestNotification()
        precondition(center.pending[HolidayReminder.testIdentifier] != nil && service.testMessage!.contains("已提交"))
        service.refresh(); await service.waitForRefresh()
        precondition(center.pending[HolidayReminder.testIdentifier] != nil, "Routine refresh must preserve explicit test")

        var opened: Date?
        service.onOpenDate = { opened = $0 }
        service.openReminder(identifier: "unrelated.notification", dateKey: "2026-10-01")
        service.openReminder(identifier: due.identifier, dateKey: "2026-02-30")
        precondition(opened == nil)
        service.openReminder(identifier: due.identifier, dateKey: "2026-10-01")
        precondition(opened?.dateString == "2026-10-01")
        await service.setEnabled(false); await service.waitForRefresh()
        precondition(center.pending == ["unrelated.notification": "keep"] && service.nextReminder == nil)
        precondition(center.deliveredRemovals > 0)
        await service.sendTestNotification()
        precondition(center.pending.count == 1)

        now = instant("2026-09-01T00:00:00Z")
        center.failedIdentifier = due.identifier
        await service.setEnabled(true); await service.waitForRefresh()
        precondition(service.statusText.contains("未能安排") && service.nextReminder?.targetDate == "2026-09-25")
        center.failedIdentifier = nil
        service.refresh(); await service.waitForRefresh()
        precondition(center.pending.count == 5)
        center.failedIdentifier = due.identifier
        service.updatePreferences { $0.hour = 9 }; await service.waitForRefresh()
        precondition(center.pending[due.identifier] == nil, "Failed replacement must remove obsolete time")
        center.failedIdentifier = nil
        center.permission = .denied
        service.refresh(); await service.waitForRefresh()
        precondition(center.pending.count == 1 && service.statusText.contains("系统未允许"))
        defaults.set(25, forKey: HolidayReminderPreferences.prefix + "hour")
        precondition(HolidayReminderPreferences(defaults: defaults).hour == 20)

    }

    @MainActor static func checkRaces() async {
        let suite = "MiniCalendar-notification-races-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()
        center.permission = .authorized
        let service = HolidayNotificationService(center: center, defaults: defaults, now: { instant("2026-09-01T00:00:00Z") })
        center.suspendNextAdd = true
        await service.setEnabled(true)
        while center.addContinuation == nil { await Task.yield() }
        await service.setEnabled(false)
        center.addContinuation?.resume(); center.addContinuation = nil
        await service.waitForRefresh()
        precondition(center.pending.isEmpty, "Late async add must be removed after disable")

        center.permission = .notDetermined
        center.suspendAuthorization = true
        let request = Task { await service.setEnabled(true) }
        while center.authorizationContinuation == nil { await Task.yield() }
        await service.setEnabled(false)
        center.authorizationContinuation?.resume(); center.authorizationContinuation = nil
        await request.value; await service.waitForRefresh()
        precondition(!service.preferences.isEnabled && center.pending.isEmpty, "Late permission response must not undo disable")
    }
}

@MainActor
final class FakeNotificationCenter: HolidayNotificationCenterClient {
    var permission: HolidayNotificationAuthorization = .notDetermined
    var grant = true
    var authorizationRequests = 0
    var pending: [String: String] = [:]
    var additions: [HolidayReminder] = []
    var deliveredRemovals = 0
    var failedIdentifier: String?
    var suspendNextAdd = false
    var addContinuation: CheckedContinuation<Void, Never>?
    var suspendAuthorization = false
    var authorizationContinuation: CheckedContinuation<Void, Never>?
    func authorization() async -> HolidayNotificationAuthorization { permission }
    func requestAuthorization() async throws -> Bool {
        authorizationRequests += 1
        if suspendAuthorization {
            suspendAuthorization = false
            await withCheckedContinuation { authorizationContinuation = $0 }
        }
        permission = grant ? .authorized : .denied
        return grant
    }
    func pendingSignatures() async -> [String: String] { pending }
    func add(_ reminder: HolidayReminder) async throws {
        if reminder.identifier == failedIdentifier { throw NSError(domain: "Test", code: 1) }
        if suspendNextAdd {
            suspendNextAdd = false
            await withCheckedContinuation { addContinuation = $0 }
        }
        additions.append(reminder)
        pending[reminder.identifier] = reminder.signature
    }
    func removePending(_ identifiers: [String]) { for id in identifiers { pending.removeValue(forKey: id) } }
    func removeDeliveredReminders() async { deliveredRemovals += 1 }
}
