import AppKit

extension AppDelegate {
    func makeHolidayDataMenu() -> NSMenuItem {
        let root = NSMenuItem(title: "放假与调休数据", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "放假与调休数据")
        menu.autoenablesItems = false
        menu.appearance = AppAppearance.saved.nsAppearance

        let updateTitle = holidayDataUpdates.isChecking ? "正在检查数据…" : "检查数据更新…"
        let update = NSMenuItem(title: updateTitle, action: #selector(checkHolidayDataUpdates), keyEquivalent: "")
        update.target = self
        update.isEnabled = !holidayDataUpdates.isChecking
        menu.addItem(update)

        let status = NSMenuItem(title: holidayDataUpdates.statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        let coverage = NSMenuItem(title: holidayDataUpdates.coverageText, action: nil, keyEquivalent: "")
        coverage.isEnabled = false
        menu.addItem(coverage)
        root.submenu = menu
        return root
    }

    func makeHolidayNotificationMenu() -> NSMenuItem {
        let root = NSMenuItem(title: "节假日提醒", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "节假日提醒")
        menu.autoenablesItems = false
        menu.appearance = AppAppearance.saved.nsAppearance
        let preferences = holidayNotifications.preferences

        func item(_ title: String, action: Selector, checked: Bool? = nil, in destination: NSMenu? = nil) -> NSMenuItem {
            let value = NSMenuItem(title: title, action: action, keyEquivalent: "")
            value.target = self
            if let checked = checked { value.state = checked ? .on : .off }
            (destination ?? menu).addItem(value)
            return value
        }
        func note(_ title: String, in destination: NSMenu? = nil) {
            let value = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            value.isEnabled = false
            (destination ?? menu).addItem(value)
        }

        let enable = item("启用节假日提醒", action: #selector(toggleHolidayReminders), checked: preferences.isEnabled)
        enable.isEnabled = !holidayNotifications.isRequestingPermission
        if holidayNotifications.isRequestingPermission {
            note("正在申请系统通知权限…")
        } else if holidayNotifications.authorization == .denied {
            note("系统通知权限未开启")
        } else {
            note(holidayNotifications.statusText)
        }
        // 需要处理权限问题时直接展示入口，平时收进“通知测试与设置”。
        if holidayNotifications.authorization == .denied {
            _ = item("打开系统通知设置…", action: #selector(openSystemNotificationSettings))
        }
        menu.addItem(.separator())
        _ = item("放假前一天提醒", action: #selector(toggleHolidayStartReminder), checked: preferences.holidays)
        _ = item("调休补班前一天提醒", action: #selector(toggleMakeupReminder), checked: preferences.makeupWorkdays)
        let time = NSMenuItem(title: "提醒时间：\(preferences.timeTitle)", action: nil, keyEquivalent: "")
        let hours = NSMenu(title: "提醒时间")
        for hour in HolidayReminderPreferences.hours {
            let value = NSMenuItem(title: String(format: "%02d:00", hour), action: #selector(changeHolidayReminderHour(_:)), keyEquivalent: "")
            value.target = self
            value.tag = hour
            value.state = preferences.hour == hour ? .on : .off
            hours.addItem(value)
        }
        time.submenu = hours
        menu.addItem(time)
        _ = item("播放通知声音", action: #selector(toggleHolidayReminderSound), checked: preferences.sound)
        menu.addItem(.separator())
        let more = NSMenuItem(title: "通知测试与设置", action: nil, keyEquivalent: "")
        let details = NSMenu(title: "通知测试与设置")
        details.autoenablesItems = false
        let test = item("发送测试通知（3 秒后）", action: #selector(sendHolidayTestNotification), in: details)
        test.isEnabled = preferences.isEnabled && holidayNotifications.authorization == .authorized
        if let message = holidayNotifications.testMessage { note(message, in: details) }
        _ = item("重新安排提醒", action: #selector(refreshHolidayNotifications), in: details)
        if holidayNotifications.authorization != .denied {
            _ = item("打开系统通知设置…", action: #selector(openSystemNotificationSettings), in: details)
        }
        details.addItem(.separator())
        if let next = holidayNotifications.nextReminder {
            note("下一条：\(next.fireDate.dateString) \(preferences.timeTitle) · \(next.title)", in: details)
        }
        note(holidayNotifications.coverageText, in: details)
        note("横幅、声音和送达时间受系统通知及专注模式影响", in: details)
        more.submenu = details
        menu.addItem(more)
        root.submenu = menu
        return root
    }

    @objc func toggleHolidayReminders() {
        let enabled = !holidayNotifications.preferences.isEnabled
        Task { @MainActor in
            await holidayNotifications.setEnabled(enabled)
            if enabled && !holidayNotifications.preferences.isEnabled {
                let alert = NSAlert()
                alert.messageText = "需要允许日历通知"
                alert.informativeText = holidayNotifications.statusText + "。在系统通知设置中找到 MiniCalendar，打开“允许通知”。"
                alert.addButton(withTitle: "打开通知设置")
                alert.addButton(withTitle: "稍后")
                if alert.runModal() == .alertFirstButtonReturn { openSystemNotificationSettings() }
            }
        }
    }

    @objc func toggleHolidayStartReminder() { holidayNotifications.updatePreferences { $0.holidays.toggle() } }
    @objc func toggleMakeupReminder() { holidayNotifications.updatePreferences { $0.makeupWorkdays.toggle() } }
    @objc func toggleHolidayReminderSound() { holidayNotifications.updatePreferences { $0.sound.toggle() } }
    @objc func changeHolidayReminderHour(_ sender: NSMenuItem) {
        guard HolidayReminderPreferences.hours.contains(sender.tag) else { return }
        holidayNotifications.updatePreferences { $0.hour = sender.tag }
    }

    @objc func sendHolidayTestNotification() {
        Task { @MainActor in
            await holidayNotifications.sendTestNotification()
            guard holidayNotifications.testMessage?.contains("已提交") != true else { return }
            let alert = NSAlert()
            alert.messageText = holidayNotifications.testMessage ?? "测试通知"
            alert.informativeText = "如果没有看到横幅，请检查系统通知设置与专注模式。点击正式通知会打开对应日期。"
            alert.addButton(withTitle: "知道了")
            alert.runModal()
        }
    }

    @objc func openSystemNotificationSettings() {
        if !NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!) {
            let name: String
            if #available(macOS 13.0, *) { name = "System Settings" } else { name = "System Preferences" }
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/\(name).app"))
        }
    }
}
