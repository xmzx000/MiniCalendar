import Foundation

class LunarCalendarService {
    static let shared = LunarCalendarService()

    private init() {}

    private var chineseCalendar: Calendar {
        var cal = Calendar(identifier: .chinese)
        cal.locale = Locale(identifier: "zh_CN")
        cal.timeZone = .current
        return cal
    }

    private let lunarMonthNames = ["正", "二", "三", "四", "五", "六", "七", "八", "九", "十", "冬", "腊"]
    private let lunarDayNames = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    private func lunarComponents(for date: Date) -> (month: Int, day: Int, isLeap: Bool) {
        if #available(macOS 14, *) {
            let comps = chineseCalendar.dateComponents([.month, .day, .isLeapMonth], from: date)
            return (comps.month ?? 1, comps.day ?? 1, comps.isLeapMonth ?? false)
        } else {
            let comps = chineseCalendar.dateComponents([.month, .day], from: date)
            return (comps.month ?? 1, comps.day ?? 1, false)
        }
    }

    /// 获取农历节日名称，如果不是特殊节日则返回 nil
    func getFestivalName(for date: Date) -> String? {
        let (month, day, isLeap) = lunarComponents(for: date)
        guard !isLeap else { return nil }

        switch (month, day) {
        // 一月
        case (1, 1):  return "春节"
        case (1, 15): return "元宵节"
        // 二月
        case (2, 2):  return "龙抬头"
        // 三月
        case (3, 3):  return "上巳节"
        // 五月
        case (5, 5):  return "端午节"
        // 七月
        case (7, 7):  return "七夕节"
        case (7, 15): return "中元节"
        // 八月
        case (8, 15): return "中秋节"
        // 九月
        case (9, 9):  return "重阳节"
        // 十月
        case (10, 1): return "寒衣节"
        // 腊月
        case (12, 8):  return "腊八节"
        case (12, 23): return "小年"
        default: break
        }

        // 除夕：腊月最后一天（次日为正月初一）
        if month == 12 {
            if let nextDay = AppCalendar.gregorian.date(byAdding: .day, value: 1, to: date) {
                let nextComps = chineseCalendar.dateComponents([.month, .day], from: nextDay)
                if nextComps.month == 1 && nextComps.day == 1 {
                    return "除夕"
                }
            }
        }

        return nil
    }

    /// 获取农历"日"部分文字（如"初一"、"十五"），用于日期格子显示
    func getLunarDayText(for date: Date) -> String {
        let (_, day, _) = lunarComponents(for: date)
        return lunarDayNames[min(day - 1, 29)]
    }

    /// 获取完整农历文本（如"三月初一"），用于底部详情栏
    func getLunarText(for date: Date) -> String {
        let (month, day, isLeap) = lunarComponents(for: date)

        if let festival = getFestivalName(for: date) {
            return festival
        }

        let dayName = lunarDayNames[min(day - 1, 29)]
        let monthName = lunarMonthNames[min(month - 1, 11)]
        let leapPrefix = isLeap ? "闰" : ""
        return "\(leapPrefix)\(monthName)月\(dayName)"
    }
}
