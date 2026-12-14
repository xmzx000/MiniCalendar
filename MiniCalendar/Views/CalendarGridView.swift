import SwiftUI

struct CalendarGridView: View {
    @ThemeColors private var palette
    let month: CalendarMonth
    @Binding var selectedDate: Date  // V1.0.1: 选中的日期

    private let columns = Array(repeating: GridItem(.fixed(44), spacing: 6), count: 7)

    var body: some View {
        VStack(spacing: 12) {  // 增加垂直间距
            // 星期标题行
            HStack(spacing: 6) {
                ForEach(month.weekStart.weekdaySymbols, id: \.self) { day in
                    Text(day)
                        .font(.system(size: 12))
                        .foregroundColor(palette.secondary)
                        .frame(width: 44)
                }
            }

            // 日历网格
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(month.weeks.flatMap { $0 }) { day in
                    CalendarDayView(
                        day: day,
                        isSelected: AppCalendar.gregorian.isDate(day.date, inSameDayAs: selectedDate)
                    )
                    .contentShape(Rectangle())  // V1.0.2: 优化点击区域
                    .onTapGesture {
                        // V1.0.2: 直接更新状态，不使用动画避免闪烁
                        selectedDate = day.date
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }
}
