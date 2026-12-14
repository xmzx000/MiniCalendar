import SwiftUI

struct CalendarHeaderView: View {
    @ThemeColors private var palette
    @Binding var currentMonth: Date
    var keyboardFocusRequest = 0
    @FocusState private var isHolidayFocused: Bool
    var onJumpToToday: (() -> Void)?  // V1.0.1: 今天按钮回调
    var onJumpToFestival: ((Date) -> Void)?  // V1.0.2: 节假日跳转回调

    private let holidayService = HolidayService.shared

    var body: some View {
        VStack(spacing: 0) {
            navigationRow
            if holidayService.schedule(for: currentMonth.year) == nil {
                Text(holidayService.coverageText(for: currentMonth.year))
                    .font(.system(size: 10))
                    .foregroundColor(palette.secondary)
                    .padding(.bottom, 10)
                    .help("仅显示日期、星期和节日；未收录年份不推测放假或补班安排。")
            }
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 0) {
            // 左侧：节假日下拉菜单 + 箭头
            HStack(spacing: 8) {
                // V1.0.2: 节假日下拉菜单
                Menu {
                    if let schedule = holidayService.schedule(for: currentMonth.year) {
                        Text("\(String(currentMonth.year)) 年假期")
                        ForEach(holidayService.holidays(for: currentMonth.year), id: \.start) { holiday in
                            Button(holiday.name) {
                                if let date = holiday.startDate { onJumpToFestival?(date) }
                            }
                        }
                        Divider()
                        Menu("数据来源") {
                            Text("中国大陆统一放假安排")
                            Link("查看官方通知", destination: schedule.source.url)
                            Text("公告：\(schedule.source.publishedOn)")
                            Text("数据：\(schedule.version) · 核验：\(schedule.updatedOn)")
                        }
                    } else {
                        Text(holidayService.coverageText(for: currentMonth.year))
                        Text("节日正常显示，不预测休／班")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("假期")
                            .font(.system(size: 13))
                            .foregroundColor(palette.accent)
                            .frame(width: 39, alignment: .center)  // 居中对齐
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10))
                            .foregroundColor(palette.accent)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6).fill(palette.surface)
                    )
                }
                .buttonStyle(PlainButtonStyle())
                .focused($isHolidayFocused)
                .help(holidayService.coverageText(for: currentMonth.year))

                Button(action: previousMonth) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14))
                        .foregroundColor(palette.foreground)
                        .frame(width: 44, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }

            Spacer()

            // V1.0.1: 年月居中显示，去掉逗号，增加间距
            HStack(spacing: 4) {
                Text(String(currentMonth.year))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(palette.foreground)

                Text("/")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(palette.foreground.opacity(0.5))

                Text(String(currentMonth.month))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(palette.foreground)
            }

            Spacer()

            // 右侧：箭头 + 今天按钮
            HStack(spacing: 8) {
                Button(action: nextMonth) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14))
                        .foregroundColor(palette.foreground)
                        .frame(width: 44, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())

                // 回到今天，宽度与假期按钮一致。
                Button(action: {
                    onJumpToToday?()
                }) {
                    Text("今天")
                        .font(.system(size: 13))
                        .foregroundColor(palette.accent)
                        .frame(width: 59)  // 与假期按钮总宽度一致 (39 + 4 + 10 + 6)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6).fill(palette.surface)
                        )
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .onChange(of: keyboardFocusRequest) { _ in isHolidayFocused = true }
    }

    private func previousMonth() {
        currentMonth = currentMonth.startOfMonth.addingMonths(-1)
    }

    private func nextMonth() {
        currentMonth = currentMonth.startOfMonth.addingMonths(1)
    }

}
