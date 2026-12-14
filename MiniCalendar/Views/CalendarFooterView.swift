import SwiftUI

struct CalendarFooterView: View {
    @ThemeColors private var palette
    @Environment(\.calendarTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsHuangLiDetails = false
    var keyboardFocusRequest = 0
    @FocusState private var isDetailsFocused: Bool
    let selectedDate: Date

    var body: some View {
        let huangLi = HuangLiService.shared.getHuangLiInfo(for: selectedDate)

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(formatDate(selectedDate))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(palette.foreground)

                let lunarText = LunarCalendarService.shared.getLunarText(for: selectedDate)
                Text("农历 \(lunarText) · 第\(selectedDate.weekOfYear)周")
                    .font(.system(size: 11))
                    .foregroundColor(palette.secondary)
                    .help("周数按 ISO 8601 计算：周一开始，首周至少四天；不随月历列顺序改变。")

                if let summary = holidaySummary {
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundColor(palette.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("中国大陆统一放假、调休安排；各单位具体安排以单位通知为准。")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ThemeDivider().padding(.horizontal, -8)

            VStack(alignment: .leading, spacing: 6) {
                summaryRow("宜", text: huangLi?.yiText ?? "暂无数据", color: palette.weekend)
                summaryRow("忌", text: huangLi?.jiText ?? "暂无数据", color: palette.foreground)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text("传统黄历 · 仅供民俗参考")
                    .font(.system(size: 10))
                    .foregroundColor(palette.secondary)
                Spacer(minLength: 0)
                Button("查看完整宜忌") { showsHuangLiDetails = true }
                    .focused($isDetailsFocused)
                    .accessibilityIdentifier("huangli-details")
                    .font(.system(size: 10))
                    .foregroundColor(palette.accent)
                    .buttonStyle(PlainButtonStyle())
                    .popover(isPresented: $showsHuangLiDetails, arrowEdge: .bottom) {
                        HuangLiDetailsView(selectedDate: selectedDate, info: huangLi)
                            .environment(\.calendarTheme, theme)
                            .preferredColorScheme(colorScheme)
                    }
            }
            .help(HuangLiService.sourceDescription)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .onChange(of: keyboardFocusRequest) { _ in isDetailsFocused = true }
    }

    private func summaryRow(_ label: String, text: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .foregroundColor(color)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, alignment: .leading)
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(palette.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(text)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return "\(date.year)年\(date.month)月\(date.day)日 \(weekdays[date.weekday - 1])"
    }

    private var holidaySummary: String? {
        let service = HolidayService.shared
        if service.isMakeupWorkday(date: selectedDate) { return "调休上班" }
        return service.holiday(containing: selectedDate)?.summaryText
    }
}

/// 详情独立滚动，完整保留来源内容，不撑高菜单栏主面板。
struct HuangLiDetailsView: View {
    @ThemeColors private var palette
    let selectedDate: Date
    let info: HuangLiInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("传统黄历")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(palette.foreground)
            Text(selectedDate.dateString)
                .font(.system(size: 12))
                .foregroundColor(palette.secondary)
            ThemeDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let info = info {
                        detailRow("宜", text: info.yiText, color: palette.weekend)
                        detailRow("忌", text: info.jiText, color: palette.foreground)
                    } else {
                        Text("暂无数据")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(palette.foreground)
                        Text("当前提供 1900–2100 年的每日宜忌。超出范围或查询失败时不显示推测内容。")
                            .font(.system(size: 12))
                            .foregroundColor(palette.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .frame(height: 220)

            ThemeDivider()
            Link("来源：\(HuangLiService.sourceName)", destination: HuangLiService.sourceURL)
                .font(.system(size: 11))
                .foregroundColor(palette.accent)
            Text("按所选公历日期查询 · 离线计算\n采用 Tyme 每日宜忌规则，仅供民俗参考；不同版本可能存在差异。无列出事项表示来源未列出，不代表数据缺失。")
                .font(.system(size: 10))
                .foregroundColor(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 340)
        .background(palette.background)
        .background(PopoverFocusAnchor())
    }

    private func detailRow(_ label: String, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(palette.foreground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
