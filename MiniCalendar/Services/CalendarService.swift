import Foundation

class CalendarService {
    static let shared = CalendarService()

    private let holidayService = HolidayService.shared
    private let lunarService = LunarCalendarService.shared
    private let solarTermService = SolarTermService.shared

    private init() {}

    /// 生成指定月份的日历数据
    func generateMonth(for date: Date, weekStart: WeekStart = .saved) -> CalendarMonth {
        let year = date.year
        let month = date.month

        // 获取该月第一天
        let firstDayOfMonth = date.startOfMonth

        // 获取该月第一天是星期几（1=周日, 2=周一, ..., 7=周六）
        let firstWeekday = firstDayOfMonth.weekday

        // 按用户选定的起始日补齐前一个月的日期。
        let prevMonthDays = (firstWeekday - weekStart.rawValue + 7) % 7

        // 生成日历数据（6行×7列）
        var weeks: [[CalendarDay]] = []
        var currentWeek: [CalendarDay] = []

        // 计算起始日期（可能是上个月的日期）
        let startDate = firstDayOfMonth.addingDays(-prevMonthDays)

        let today = Date()

        // 生成 6 周共 42 天的数据
        for dayOffset in 0..<42 {
            let currentDate = startDate.addingDays(dayOffset)
            let currentDay = currentDate.day
            let currentMonth = currentDate.month

            // V1.0.1: 获取优先级显示文本（节日 > 节气 > 农历）
            let festivalOrTerm = getFestivalOrTermText(for: currentDate)

            // V1.0.1: 判断是否周末
            let weekday = currentDate.weekday  // 1=周日, 7=周六
            let isWeekend = (weekday == 1 || weekday == 7)

            let calendarDay = CalendarDay(
                date: currentDate,
                day: currentDay,
                isCurrentMonth: currentMonth == month && currentDate.year == year,
                isToday: AppCalendar.gregorian.isDate(currentDate, inSameDayAs: today),
                holidayStatus: holidayService.status(for: currentDate),
                isWeekend: isWeekend,                                     // V1.0.1
                lunarText: lunarService.getLunarText(for: currentDate),
                festivalOrTerm: festivalOrTerm
            )

            currentWeek.append(calendarDay)

            // 每 7 天为一周
            if currentWeek.count == 7 {
                weeks.append(currentWeek)
                currentWeek = []
            }
        }

        return CalendarMonth(year: year, month: month, weeks: weeks, weekStart: weekStart)
    }

    /// V1.0.1: 获取优先级显示文本（节日 > 节气 > 农历日）
    private func getFestivalOrTermText(for date: Date) -> String? {
        // 节日本身的日期独立于放假安排；未来年份也能正常显示节日。
        switch (date.month, date.day) {
        case (1, 1): return "元旦"
        case (5, 1): return "劳动节"
        case (10, 1): return "国庆节"
        default: break
        }

        // 优先级 2: 农历节日（春节、端午等）
        if let lunarFestival = lunarService.getFestivalName(for: date) {
            return lunarFestival
        }

        // 优先级 3: 二十四节气
        if let solarTerm = solarTermService.getSolarTerm(for: date) {
            return solarTerm == "清明" ? "清明节" : solarTerm
        }

        // 优先级 4: 仅显示农历日，不显示月（如"初一"、"十五"）
        return lunarService.getLunarDayText(for: date)
    }

}
