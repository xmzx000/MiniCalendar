import Foundation

enum WeekStart: Int, CaseIterable {
    case sunday = 1
    case monday = 2

    static let defaultsKey = "calendarWeekStart"
    static var saved: WeekStart {
        WeekStart(rawValue: UserDefaults.standard.integer(forKey: defaultsKey)) ?? .sunday
    }

    var title: String { self == .sunday ? "周日" : "周一" }
    var weekdaySymbols: [String] {
        let symbols = ["日", "一", "二", "三", "四", "五", "六"]
        let offset = rawValue - 1
        return Array(symbols[offset...] + symbols[..<offset])
    }
}

/// 公历不随系统历法改变；每次操作读取系统当前时区，支持运行期间切换时区。
enum AppCalendar {
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = .current
        calendar.firstWeekday = 1
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    /// ISO 周数独立于月历的列顺序：周一开始，首周至少四天。
    static var isoWeekCalendar: Calendar {
        var calendar = gregorian
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }
}

/// 不对外暴露可变 formatter；时区/地区更新和格式化操作共用锁，供后台统计安全复用。
private final class CachedDateFormatter {
    private let formatter = DateFormatter()
    private let lock = NSLock()
    private let localized: Bool

    init(format: String? = nil) {
        localized = format == nil
        formatter.locale = localized ? .current : Locale(identifier: "en_US_POSIX")
        formatter.calendar = AppCalendar.gregorian
        formatter.timeZone = .current
        formatter.isLenient = false
        if let format = format {
            formatter.dateFormat = format
        } else {
            formatter.dateStyle = .short
            formatter.timeStyle = .short
        }
    }

    private func updateEnvironment() {
        if localized, formatter.locale != Locale.current {
            formatter.locale = .current
            formatter.calendar = AppCalendar.gregorian
        }
        let timeZone = TimeZone.current
        if formatter.timeZone != timeZone { formatter.timeZone = timeZone }
    }

    func string(from date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        updateEnvironment()
        return formatter.string(from: date)
    }

    func date(from string: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        updateEnvironment()
        guard let date = formatter.date(from: string),
              formatter.string(from: date) == string else { return nil }
        return date
    }
}

enum AppDateFormatting {
    private static let day = CachedDateFormatter(format: "yyyy-MM-dd")
    private static let month = CachedDateFormatter(format: "yyyy-MM")
    private static let dateTime = CachedDateFormatter()

    static func dayString(from date: Date) -> String { day.string(from: date) }
    static func monthString(from date: Date) -> String { month.string(from: date) }
    static func dateTimeString(from date: Date) -> String { dateTime.string(from: date) }
    static func date(from string: String) -> Date? { day.date(from: string) }
}

extension Date {
    /// 获取日期的年份
    var year: Int {
        AppCalendar.gregorian.component(.year, from: self)
    }

    /// 获取日期的月份 (1-12)
    var month: Int {
        AppCalendar.gregorian.component(.month, from: self)
    }

    /// 获取日期的日 (1-31)
    var day: Int {
        AppCalendar.gregorian.component(.day, from: self)
    }

    /// 获取日期是星期几 (1=周日, 2=周一, ..., 7=周六)
    var weekday: Int {
        AppCalendar.gregorian.component(.weekday, from: self)
    }

    /// 获取日期是第几周 (ISO 8601)
    var weekOfYear: Int {
        AppCalendar.isoWeekCalendar.component(.weekOfYear, from: self)
    }

    /// 判断是否是今天
    var isToday: Bool {
        AppCalendar.gregorian.isDateInToday(self)
    }

    /// 获取该月的第一天
    var startOfMonth: Date {
        AppCalendar.gregorian.dateInterval(of: .month, for: self)!.start
    }

    /// 获取该月的最后一天
    var endOfMonth: Date {
        var components = DateComponents()
        components.month = 1
        components.day = -1
        return AppCalendar.gregorian.date(byAdding: components, to: startOfMonth)!
    }

    /// 添加月份
    func addingMonths(_ months: Int) -> Date {
        AppCalendar.gregorian.date(byAdding: .month, value: months, to: self)!
    }

    /// 添加天数
    func addingDays(_ days: Int) -> Date {
        AppCalendar.gregorian.date(byAdding: .day, value: days, to: self)!
    }

    /// 格式化为 yyyy-MM-dd
    var dateString: String {
        AppDateFormatting.dayString(from: self)
    }

    /// V1.0.2: 格式化为 yyyy-MM（用于月份标识）
    var monthYearString: String {
        AppDateFormatting.monthString(from: self)
    }

    /// 从 yyyy-MM-dd 字符串创建日期
    static func from(string: String) -> Date? {
        AppDateFormatting.date(from: string)
    }
}
