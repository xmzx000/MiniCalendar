import Foundation

struct CalendarDay: Identifiable {
    let id = UUID()
    let date: Date
    let day: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    let holidayStatus: HolidayDayStatus
    var isHoliday: Bool { holidayStatus == .holiday }
    var isMakeupWorkday: Bool { holidayStatus == .makeupWorkday }
    let isWeekend: Bool              // V1.0.1: 是否周末
    let lunarText: String?
    let festivalOrTerm: String?      // V1.0.1: 节日/节气名称（优先级显示）
    // 只在读取时查询，不为每次月历重绘预先计算 42 天的黄历。
    var huangLi: HuangLiInfo? { HuangLiService.shared.getHuangLiInfo(for: date) }
}

struct HuangLiInfo: Equatable {
    let yi: [String]      // 宜事项
    let ji: [String]      // 忌事项

    var yiText: String { yi.isEmpty ? "无列出事项" : yi.joined(separator: "、") }
    var jiText: String { ji.isEmpty ? "无列出事项" : ji.joined(separator: "、") }
}
