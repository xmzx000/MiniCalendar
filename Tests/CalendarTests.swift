import Foundation

@main
struct CalendarTests {
    static func main() {
        let previousTZ = ProcessInfo.processInfo.environment["TZ"]
        defer {
            if let previousTZ = previousTZ { setenv("TZ", previousTZ, 1) }
            else { unsetenv("TZ") }
            NSTimeZone.resetSystemTimeZone()
        }
        useTimeZone("Asia/Shanghai")

        // The test runner also launches with a Buddhist system-calendar preference.
        if CommandLine.arguments.contains("--buddhist") {
            precondition(Calendar.current.identifier == .buddhist, "Non-Gregorian test environment must be active")
        }
        let september = instant("2026-08-31T16:30:00Z")
        precondition(september.year == 2026 && september.month == 9 && september.day == 1)
        precondition(september.weekday == 3)
        precondition(september.dateString == "2026-09-01" && september.monthYearString == "2026-09")
        precondition(Date.from(string: "2026-09-01") == instant("2026-08-31T16:00:00Z"))
        for invalid in ["2026-02-29", "2026-13-01", "2026-9-1", "2026-09-01junk"] {
            precondition(Date.from(string: invalid) == nil, "Invalid date must be rejected: \(invalid)")
        }
        precondition(day("2000-02-28").addingDays(1).dateString == "2000-02-29")
        precondition(day("2100-02-28").addingDays(1).dateString == "2100-03-01")
        precondition(day("2024-02-20").endOfMonth.dateString == "2024-02-29")
        precondition(day("2026-12-31").addingDays(1).dateString == "2027-01-01")
        precondition(day("2026-12-31").startOfMonth.addingMonths(1).dateString == "2027-01-01")
        precondition(day("2026-01-31").startOfMonth.addingMonths(1).addingMonths(1).dateString == "2026-03-01")
        precondition(day("2021-01-01").weekOfYear == 53)
        precondition(day("2021-01-04").weekOfYear == 1)
        precondition(day("2024-12-30").weekOfYear == 1)

        // Reuse already-warmed formatters after changing the process timezone.
        let chineseResetTime = AppDateFormatting.dateTimeString(from: september)
        useTimeZone("America/Los_Angeles")
        precondition(september.year == 2026 && september.month == 8 && september.day == 31)
        precondition(september.dateString == "2026-08-31" && september.monthYearString == "2026-08")
        precondition(Date.from(string: "2026-09-01") == instant("2026-09-01T07:00:00Z"))
        precondition(AppDateFormatting.dateTimeString(from: september) != chineseResetTime)
        let spring = day("2026-03-08")
        let autumn = day("2026-11-01")
        precondition(spring.addingDays(1).dateString == "2026-03-09")
        precondition(spring.addingDays(1).timeIntervalSince(spring) == 23 * 3600)
        precondition(autumn.addingDays(1).dateString == "2026-11-02")
        precondition(autumn.addingDays(1).timeIntervalSince(autumn) == 25 * 3600)

        for zone in ["Asia/Shanghai", "America/Los_Angeles"] {
            useTimeZone(zone)
            for year in 2024...2027 {
                for month in 1...12 {
                    let date = day(String(format: "%04d-%02d-15", year, month))
                    for start in WeekStart.allCases { checkGrid(date: date, start: start) }
                }
            }
        }
        useTimeZone("Asia/Shanghai")
        let sunday = CalendarService.shared.generateMonth(for: day("2026-03-01"), weekStart: .sunday)
        let monday = CalendarService.shared.generateMonth(for: day("2026-03-01"), weekStart: .monday)
        precondition(sunday.weeks[0][0].date.dateString == "2026-03-01")
        precondition(monday.weeks[0][0].date.dateString == "2026-02-23")
        precondition(sunday.weekStart.weekdaySymbols == ["日", "一", "二", "三", "四", "五", "六"])
        precondition(monday.weekStart.weekdaySymbols == ["一", "二", "三", "四", "五", "六", "日"])

        // Services must still agree with Gregorian civil dates after cache reuse.
        precondition(HolidayService.shared.isHoliday(date: day("2026-10-01")))
        precondition(HolidayService.shared.holidays(for: 2026).contains { $0.startDate?.dateString == "2026-10-01" && $0.name == "国庆节" })
        precondition(LunarCalendarService.shared.getFestivalName(for: day("2026-02-17")) == "春节")
        precondition(SolarTermService.shared.getSolarTerm(for: day("2026-04-05")) == "清明")

        // UI and background consumers may access the shared formatter concurrently.
        DispatchQueue.concurrentPerform(iterations: 500) { _ in
            precondition(september.dateString == "2026-09-01")
            precondition(Date.from(string: "2026-09-01") == instant("2026-08-31T16:00:00Z"))
        }
        print("PASS: Gregorian dates (system: \(Calendar.current.identifier)), strict formatting, leap years, year boundaries, ISO weeks, timezone changes, DST, 192 grids across two timezones, concurrent formatter reuse")
        HuangLiTests.run()
        HolidayTests.run()
    }

    static func checkGrid(date: Date, start: WeekStart) {
        let result = CalendarService.shared.generateMonth(for: date, weekStart: start)
        let days = result.weeks.flatMap { $0 }
        precondition(result.weeks.count == 6 && result.weeks.allSatisfy { $0.count == 7 })
        precondition(days.first!.date.weekday == start.rawValue)
        precondition(Set(days.map { $0.date.dateString }).count == 42)
        let current = days.filter(\.isCurrentMonth)
        let expectedDays = AppCalendar.gregorian.range(of: .day, in: .month, for: date)!.count
        precondition(current.map(\.day) == Array(1...expectedDays))
        for (index, item) in days.enumerated() {
            precondition(item.date.weekday == (start.rawValue - 1 + index) % 7 + 1)
            precondition(item.isWeekend == [1, 7].contains(item.date.weekday))
            precondition(item.isToday == AppCalendar.gregorian.isDateInToday(item.date))
            if index > 0 {
                precondition(AppCalendar.gregorian.dateComponents([.day], from: days[index - 1].date, to: item.date).day == 1)
            }
        }
    }

    static func day(_ value: String) -> Date { Date.from(string: value)! }
    static func instant(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    // Only the test process changes; never modifies macOS timezone preferences.
    static func useTimeZone(_ identifier: String) {
        setenv("TZ", identifier, 1)
        NSTimeZone.resetSystemTimeZone()
    }
}
