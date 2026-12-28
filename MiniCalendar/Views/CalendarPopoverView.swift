import Combine
import SwiftUI

struct CalendarPopoverView: View {
    @State private var currentMonth = Date()
    @State private var selectedDate = Date()  // V1.0.1: 选中的日期
    @State private var clockDate = Date()
    @State private var displayedTimeZone = TimeZone.current
    @State private var headerFocusRequest = 0
    @State private var footerFocusRequest = 0
    @State private var holidayDataRevision = 0
    @AppStorage(AppAppearance.defaultsKey) private var appearance = AppAppearance.system.rawValue
    @AppStorage(CalendarTheme.defaultsKey) private var themeValue = CalendarTheme.defaultTheme.rawValue
    @AppStorage(WeekStart.defaultsKey) private var weekStartValue = WeekStart.sunday.rawValue
    @AppStorage(TokenUsagePreference.defaultsKey) private var showTokenUsage = false
    @ObservedObject var usage: CodexUsageService = .shared
    @ObservedObject var claudeUsage: ClaudeCodeUsageService = .shared
    @ObservedObject var antigravity: AntigravityUsageService
    var refreshUsage = true
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var popover: NSPopover?  // V1.0.1: popover 引用，用于关闭

    private let calendarService = CalendarService.shared

    @MainActor init(usage: CodexUsageService? = nil, claudeUsage: ClaudeCodeUsageService? = nil,
         antigravity: AntigravityUsageService? = nil, refreshUsage: Bool = true,
         popover: NSPopover? = nil, initialDate: Date? = nil) {
        let date = initialDate ?? Date()
        _currentMonth = State(initialValue: date)
        _selectedDate = State(initialValue: date)
        self.usage = usage ?? .shared
        self.claudeUsage = claudeUsage ?? .shared
        self.antigravity = antigravity ?? .shared
        self.refreshUsage = refreshUsage
        self.popover = popover
    }

    var body: some View {
        let month = calendarService.generateMonth(
            for: currentMonth, weekStart: WeekStart(rawValue: weekStartValue) ?? .sunday
        )

        VStack(spacing: 0) {
            // 顶部年月和切换按钮
            CalendarHeaderView(
                currentMonth: $currentMonth,
                keyboardFocusRequest: headerFocusRequest,
                onJumpToToday: {
                    // V1.0.1: 今天按钮回调
                    currentMonth = Date()
                    selectedDate = Date()
                },
                onJumpToFestival: { festivalDate in
                    // V1.0.2: 节假日跳转回调
                    currentMonth = festivalDate
                    selectedDate = festivalDate
                }
            )
            .padding(.top, 8)

            ThemeDivider()
                .padding(.horizontal, 16)

            // 日历网格
            CalendarGridView(
                month: month,
                selectedDate: $selectedDate
            )
            .padding(.vertical, 14)
            .id(currentMonth.monthYearString + clockDate.dateString)

            if showTokenUsage && (usage.isInstalled || claudeUsage.isInstalled || antigravity.isInstalled) {
                TokenUsageView(codex: usage, claude: claudeUsage, antigravity: antigravity)
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
            }

            ThemeDivider()
                .padding(.horizontal, 16)

            // V1.0.1: 底部黄历信息（不再依赖 selectedDay）
            CalendarFooterView(
                keyboardFocusRequest: footerFocusRequest,
                selectedDate: selectedDate
            )
            .id(selectedDate.dateString)  // V1.0.2: 使用日期标识优化重绘
            .padding(.bottom, 4)
        }
        .frame(width: 390)
        .fixedSize(horizontal: false, vertical: true)
        .background(GlassPanelBackground())
        .modifier(PopoverContentSizeObserver(
            popover: popover,
            revision: "\(month.year)-\(selectedDate.dateString)-\(holidayDataRevision)-\(showTokenUsage)-\(usage.isInstalled)-\(claudeUsage.isInstalled)-\(usage.snapshot.windows.count)-\(usage.statusText)-\(claudeUsage.statusText)-\(antigravity.isInstalled)-\(antigravity.statusText)"
        ))
        .background(PopoverFocusAnchor { backwards in
            if backwards { footerFocusRequest += 1 }
            else { headerFocusRequest += 1 }
        })
        .environment(\.calendarTheme, CalendarTheme(rawValue: themeValue) ?? CalendarTheme.defaultTheme)
        .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .system).colorScheme)
        .task { if refreshUsage && showTokenUsage { await refreshAllUsage() } }
        .onChange(of: showTokenUsage) { enabled in
            if enabled && refreshUsage { Task { await refreshAllUsage() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            refreshClock()
        }
        .onReceive(NotificationCenter.default.publisher(for: HolidayService.dataDidChange)) { _ in
            holidayDataRevision += 1
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            refreshClock()
        }
        .onReceive(clock) { date in
            refreshClock(now: date)
            if refreshUsage, showTokenUsage, popover?.isShown == true {
                Task { await refreshAllUsage() }
            }
        }
    }

    private func refreshAllUsage() async {
        async let codex: Void = usage.refresh()
        async let claude: Void = claudeUsage.refresh()
        async let google: Void = antigravity.refresh()
        _ = await (codex, claude, google)
    }

    private func refreshClock(now: Date = Date()) {
        let calendar = AppCalendar.gregorian
        var previousCalendar = calendar
        previousCalendar.timeZone = displayedTimeZone
        let wasToday = previousCalendar.isDate(selectedDate, inSameDayAs: clockDate)
        if displayedTimeZone != calendar.timeZone {
            // 浏览历史日期时保留所选年月日；停留在今天时跟随新时区的今天。
            currentMonth = calendar.date(from: previousCalendar.dateComponents([.year, .month, .day], from: currentMonth)) ?? now
            selectedDate = calendar.date(from: previousCalendar.dateComponents([.year, .month, .day], from: selectedDate)) ?? now
            if wasToday { selectedDate = now; currentMonth = now }
            displayedTimeZone = calendar.timeZone
            clockDate = now
        } else if !calendar.isDate(clockDate, inSameDayAs: now) {
            if wasToday { selectedDate = now; currentMonth = now }
            clockDate = now
        }
    }
}

#Preview {
    CalendarPopoverView(popover: nil)
}

/// macOS 12 的 NSPopover 不会总是跟随 SwiftUI 内容高度变化。
/// 内容变化后读取原生视图的理想尺寸，避免使用已被旧弹窗尺寸裁切的 GeometryReader 高度。
struct PopoverContentSizeObserver: ViewModifier {
    var popover: NSPopover?
    var revision: String

    func body(content: Content) -> some View {
        content
            .onAppear { updateSize() }
            .onChange(of: revision) { _ in updateSize() }
    }

    private func updateSize() {
        DispatchQueue.main.async {
            guard let popover = popover, let view = popover.contentViewController?.view else { return }
            view.layoutSubtreeIfNeeded()
            let size = view.fittingSize
            guard size.width > 0, size.height > 0, popover.contentSize != size else { return }
            popover.contentSize = size
        }
    }
}

/// 在弹窗显示前提供真实的初始响应视图，避免 AppKit 自动选择第一个按钮。
/// 它不绘制焦点框、不拦截鼠标，也不占用 Tab 导航中的一个额外位置。
struct PopoverFocusAnchor: NSViewRepresentable {
    var onKeyboardNavigation: ((Bool) -> Void)? = nil

    func makeNSView(context: Context) -> FocusView {
        let view = FocusView()
        view.onKeyboardNavigation = onKeyboardNavigation
        return view
    }
    func updateNSView(_ nsView: FocusView, context: Context) {
        nsView.onKeyboardNavigation = onKeyboardNavigation
    }

    final class FocusView: NSView {
        var onKeyboardNavigation: ((Bool) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusRingType = .none
            guard let window = window else { return }
            window.initialFirstResponder = self
            window.makeFirstResponder(self)
        }

        override func keyDown(with event: NSEvent) {
            guard event.keyCode == 48, let window = window else {
                super.keyDown(with: event)
                return
            }
            let backwards = event.modifierFlags.contains(.shift)
            if let onKeyboardNavigation = onKeyboardNavigation {
                // 纯 SwiftUI 控件通过 FocusState 进入自身的焦点系统。
                onKeyboardNavigation(backwards)
                return
            }
            // SwiftUI 将 representable 放在独立的 key-view 分组中。
            // 仅第一次 Tab 进入可见控件，之后仍使用控件自身的系统导航顺序。
            guard let content = window.contentView else { return }
            let controls = keyboardControls(in: content)
            let target = backwards ? controls.last : controls.first
            if let target = target {
                window.makeFirstResponder(target)
            }
        }

        private func keyboardControls(in view: NSView) -> [NSView] {
            guard !view.isHiddenOrHasHiddenAncestor else { return [] }
            if view !== self, view.canBecomeKeyView { return [view] }
            return view.subviews.flatMap { keyboardControls(in: $0) }
        }
    }
}
