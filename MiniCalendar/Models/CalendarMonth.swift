import Foundation

struct CalendarMonth {
    let year: Int
    let month: Int
    let weeks: [[CalendarDay]]  // 6行×7列
    let weekStart: WeekStart
}
