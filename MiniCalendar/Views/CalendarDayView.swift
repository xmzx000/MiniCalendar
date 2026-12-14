import SwiftUI

struct CalendarDayView: View {
    @ThemeColors private var palette
    let day: CalendarDay
    var isSelected: Bool = false  // V1.0.1: 选中状态

    var body: some View {
        ZStack(alignment: .center) {
            // 主体内容
            VStack(spacing: 2) {
                // 日期数字
                Text("\(day.day)")
                    .font(.system(size: 15, weight: day.isToday ? .semibold : .regular))
                    .foregroundColor(dateTextColor)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 6)

                // V1.0.1: 日期下方小字（节日/节气/农历）
                if let display = day.festivalOrTerm {
                    Text(display)
                        .font(.system(size: 9))
                        .foregroundColor(palette.secondary)
                        .lineLimit(1)
                        .padding(.bottom, 4)
                } else {
                    Text(" ")
                        .font(.system(size: 9))
                        .padding(.bottom, 4)
                }
            }
            .frame(width: 44, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 8)  // V1.0.2: 与选中框圆角一致
                    .fill(day.isHoliday ? palette.holiday : Color.clear)
            )
            .overlay(
                // V1.0.1: 选中框（圆角正方形）
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.accent, lineWidth: 2)
                    .padding(1)
                    .opacity(isSelected ? 1 : 0)
            )

            // 今日遇上休/班时分居两侧，不再遮掉当天的放假或补班标记。
            if day.isToday {
                Badge(text: "今", color: palette.todayBadge)
                    .offset(x: day.isHoliday || day.isMakeupWorkday ? -17 : 17, y: -21)
                    .zIndex(1)
            }
            if day.isHoliday {
                Badge(text: "休", color: palette.restBadge)
                    .offset(x: 17, y: -21)
                    .zIndex(1)
            } else if day.isMakeupWorkday {
                Badge(text: "班", color: palette.workBadge)
                    .offset(x: 17, y: -21)
                    .zIndex(1)
            }
        }
        .frame(width: 44, height: 44)
        .opacity(day.isCurrentMonth ? 1.0 : 0.42)
        .help(holidayHelp)
    }

    private var holidayHelp: String {
        switch day.holidayStatus {
        case .holiday: return "\(day.date.dateString) · 放假（中国大陆统一安排）"
        case .makeupWorkday: return "\(day.date.dateString) · 调休上班（中国大陆统一安排）"
        case .unknown: return "\(day.date.dateString) · 该年放假安排暂未收录；周末颜色仅表示星期"
        case .ordinary: return "\(day.date.dateString) · 无特殊放假或补班安排"
        }
    }

    // V1.0.1: 日期文字颜色逻辑
    private var dateTextColor: Color {
        if day.isToday || isSelected {
            return palette.accent
        } else if day.isWeekend && !day.isHoliday && !day.isMakeupWorkday {
            return palette.weekend
        } else {
            return palette.foreground
        }
    }
}

// V1.0.1: Badge 组件（今/休/班标记）
struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 8, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(color)
            )
    }
}
