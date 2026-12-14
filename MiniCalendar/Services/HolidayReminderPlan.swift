import Foundation

struct HolidayReminderPreferences: Equatable {
    static let prefix = "holidayReminders."
    static let hours = [9, 18, 20]
    var isEnabled = false
    var holidays = true
    var makeupWorkdays = true
    var hour = 20
    var sound = false

    init() {}
    init(defaults: UserDefaults) {
        isEnabled = defaults.bool(forKey: Self.prefix + "enabled")
        holidays = defaults.object(forKey: Self.prefix + "holidays") as? Bool ?? true
        makeupWorkdays = defaults.object(forKey: Self.prefix + "makeupWorkdays") as? Bool ?? true
        let savedHour = defaults.object(forKey: Self.prefix + "hour") as? Int ?? 20
        hour = Self.hours.contains(savedHour) ? savedHour : 20
        sound = defaults.bool(forKey: Self.prefix + "sound")
    }

    var timeTitle: String { String(format: "%02d:00", hour) }

    func save(to defaults: UserDefaults) {
        defaults.set(isEnabled, forKey: Self.prefix + "enabled")
        defaults.set(holidays, forKey: Self.prefix + "holidays")
        defaults.set(makeupWorkdays, forKey: Self.prefix + "makeupWorkdays")
        defaults.set(hour, forKey: Self.prefix + "hour")
        defaults.set(sound, forKey: Self.prefix + "sound")
    }
}

struct HolidayReminder: Codable, Equatable {
    static let identifierPrefix = "minicalendar.holiday-reminder.v1."
    static let testIdentifier = identifierPrefix + "test"
    let identifier: String
    let title: String
    let body: String
    let targetDate: String
    let fireDate: Date
    let timeZoneIdentifier: String
    let sound: Bool

    var signature: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self).base64EncodedString()) ?? ""
    }
}

enum HolidayReminderPlan {
    /// 每段假期只提醒开始日；补班逐日提醒。过去的提醒不补发，不生成重复年度通知。
    static func make(service: HolidayService, preferences: HolidayReminderPreferences,
                     now: Date, timeZone: TimeZone = .current) -> [HolidayReminder] {
        guard preferences.isEnabled else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = timeZone
        let hour = HolidayReminderPreferences.hours.contains(preferences.hour) ? preferences.hour : 20
        func date(_ key: String) -> Date? {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        }
        var reminders: [HolidayReminder] = []
        func append(kind: String, target: String, title: String, body: String) {
            guard let day = date(target), let previousDay = calendar.date(byAdding: .day, value: -1, to: day),
                  let fireDate = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: previousDay),
                  fireDate > now else { return }
            reminders.append(HolidayReminder(identifier: HolidayReminder.identifierPrefix + kind + "." + target,
                title: title, body: body, targetDate: target, fireDate: fireDate,
                timeZoneIdentifier: timeZone.identifier, sound: preferences.sound))
        }
        for year in service.supportedYears {
            for holiday in service.holidays(for: year) {
                if preferences.holidays {
                    append(kind: "holiday", target: holiday.start, title: "明天开始\(holiday.name)假期",
                           body: "放假时间：\(holiday.start) 至 \(holiday.end)。点击查看日历；具体排班以单位通知为准。")
                }
                if preferences.makeupWorkdays {
                    for day in holiday.makeupWorkdays {
                        append(kind: "makeup", target: day, title: "明天调休上班",
                               body: "\(day) 为\(holiday.name)调休补班日，记得安排好作息。点击查看日历。")
                    }
                }
            }
        }
        // 保持系统待发送队列有限；运行时每天更新，重启也不会重复添加相同请求。
        return Array(reminders.sorted {
            $0.fireDate == $1.fireDate ? $0.identifier < $1.identifier : $0.fireDate < $1.fireDate
        }.prefix(60))
    }
}
