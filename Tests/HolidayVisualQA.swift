import AppKit
import SwiftUI
@testable import MiniCalendar

@main
struct HolidayVisualQA {
    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                precondition(HolidayService.shared.supportedYears == [2026, 2027], "UI must load bundled holiday resources")
                for theme in CalendarTheme.allCases {
                    for style in [AppAppearance.light, .dark] {
                        NSApp.appearance = style.nsAppearance
                        for date in ["2026-02-15", "2026-09-20", "2026-10-01", "2028-01-01"] {
                            var jumpedTo: Date?
                            let content = HolidayPanel(date: Date.from(string: date)!, onJump: { jumpedTo = $0; print("Jumped to \($0.dateString)") })
                                .environment(\.calendarTheme, theme)
                                .preferredColorScheme(style.colorScheme)
                            let window = try await render(content, name: "\(theme.rawValue)-\(style.rawValue)-\(date)", style: style)
                            if theme == .glass && style == .light {
                                let year = Int(date.prefix(4))!
                                try await exerciseMenu(in: window, year: year)
                                precondition(year == 2026 ? jumpedTo?.dateString == "2026-02-15" : jumpedTo == nil, "Holiday jump: \(String(describing: jumpedTo?.dateString))")
                            }
                        }
                        // 今和休/班同时存在，视觉检查两侧徽标不会互相覆盖。
                        let content = HStack(spacing: 24) {
                            todayCell(status: .holiday)
                            todayCell(status: .makeupWorkday)
                            todayCell(status: .ordinary)
                        }.padding(30).frame(width: 250).background(GlassPanelBackground())
                            .environment(\.calendarTheme, theme).preferredColorScheme(style.colorScheme)
                        _ = try await render(content, name: "\(theme.rawValue)-\(style.rawValue)-today-badges", style: style)
                    }
                }
                try await checkPopoverYearChange()
                try await checkPopoverDateSelection()
                print("PASS: 32 panels / 8 today-badge cases; real menu contents, official source, holiday jump and unknown year")
            } catch { print("Holiday visual QA failed: \(error)"); exit(1) }
            NSApp.terminate(nil)
        }
        app.run()
    }

    @MainActor static func todayCell(status: HolidayDayStatus) -> some View {
        CalendarDayView(day: CalendarDay(date: Date.from(string: "2026-10-01")!, day: 1,
            isCurrentMonth: true, isToday: true, holidayStatus: status, isWeekend: false,
            lunarText: "廿一", festivalOrTerm: "国庆节"), isSelected: true)
    }

    @MainActor static func checkPopoverYearChange() async throws {
        let anchor = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 100, height: 30),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        anchor.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        anchor.makeKeyAndOrderFront(nil)
        let popover = NSPopover()
        let controller = NSHostingController(rootView: HolidayPanel(date: Date.from(string: "2027-12-15")!, popover: popover))
        popover.animates = false
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        popover.show(relativeTo: anchor.contentView!.bounds, of: anchor.contentView!, preferredEdge: .maxY)
        defer { popover.close(); anchor.orderOut(nil) }
        try await Task.sleep(nanoseconds: 150_000_000)
        let initial = popover.contentSize.height
        for x in [286.0, 119.0] { // 下一月到 2028，再返回 2027。
            let view = controller.view
            let window = view.window!
            let point = NSPoint(x: x, y: view.isFlipped ? 29 : view.bounds.height - 29)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
            let expected = controller.view.fittingSize.height
            print("Popover year change: initial=\(initial), content=\(expected), popover=\(popover.contentSize.height)")
            precondition(abs(popover.contentSize.height - expected) < 1, "Year notice must not clip the popover")
            precondition(x == 286 ? expected > initial : abs(expected - initial) < 1, "Year navigation must update coverage notice")
        }
        print("PASS: actual popover expands for unknown year and shrinks when returning")
    }

    @MainActor static func exerciseMenu(in window: NSWindow, year: Int) async throws {
        var inspected = false
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { note in
            guard let menu = note.object as? NSMenu else { return }
            let titles = menu.items.map(\.title)
            print("Holiday menu \(year): \(titles)")
            if year == 2026 {
                precondition(titles.contains("春节") && titles.contains("清明节"))
                let source = menu.items.first { $0.title == "数据来源" }!.submenu!
                precondition(source.items.contains { $0.title == "查看官方通知" })
            } else {
                precondition(titles.contains { $0.contains("2028") && $0.contains("暂未收录") })
                precondition(!titles.contains("春节"))
            }
            inspected = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if let index = titles.firstIndex(of: "春节") {
                    menu.performActionForItem(at: index)
                }
                menu.cancelTracking()
            }
        }
        defer { NotificationCenter.default.removeObserver(observer); window.orderOut(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        try await Task.sleep(nanoseconds: 150_000_000)
        let view = window.contentView!
        let point = NSPoint(x: 50, y: view.isFlipped ? 29 : view.bounds.height - 29)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if inspected { break }
            let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            window.sendEvent(event)
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        // SwiftUI 的菜单动作可能在跟踪循环退出后的下一轮主循环提交。
        try await Task.sleep(nanoseconds: 350_000_000)
        precondition(inspected, "Clicking the holiday button must open an inspectable menu")
    }

    // 使用正式日历视图点击同月日期，避免只验证测试面板的高度变化。
    @MainActor static func checkPopoverDateSelection() async throws {
        let anchor = NSWindow(contentRect: NSRect(x: 400, y: 400, width: 100, height: 30),
                              styleMask: [.titled], backing: .buffered, defer: false)
        anchor.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
        anchor.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        let initialDate = Date.from(string: "2026-10-15")!
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        let controller = NSHostingController(rootView: CalendarPopoverView(
            usage: CodexUsageService(isInstalled: false),
            claudeUsage: ClaudeCodeUsageService(isInstalled: false), refreshUsage: false,
            popover: popover, initialDate: initialDate
        ))
        popover.animates = false
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        popover.show(relativeTo: anchor.contentView!.bounds, of: anchor.contentView!, preferredEdge: .maxY)
        defer { popover.close(); anchor.orderOut(nil) }
        try await Task.sleep(nanoseconds: 150_000_000)
        let initial = popover.contentSize.height
        let days = CalendarService.shared.generateMonth(for: initialDate, weekStart: WeekStart.saved).weeks.flatMap { $0 }
        for date in ["2026-10-01", "2026-10-10", "2026-10-15"] {
            let index = days.firstIndex { $0.date.dateString == date }!
            let view = controller.view
            let window = view.window!
            let top = CGFloat(130 + (index / 7) * 52)
            let point = NSPoint(x: CGFloat(45 + (index % 7) * 50), y: view.isFlipped ? top : view.bounds.height - top)
            window.makeKey()
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                NSApp.postEvent(event, atStart: false)
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
            let expected = controller.view.fittingSize.height
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/private/tmp/MiniCalendar-holiday-previews/selection-\(date).png"))
            print("Popover date selection: \(date), initial=\(initial), content=\(expected), popover=\(popover.contentSize.height)")
            precondition(abs(popover.contentSize.height - expected) < 1, "Date details must not clip the popover")
            precondition(date == "2026-10-15" ? abs(expected - initial) < 1 : expected > initial,
                         "Holiday and makeup dates must show details; ordinary dates must release the space")
        }
        print("PASS: actual calendar expands for holiday/makeup details and shrinks for ordinary dates")
    }

    @MainActor static func render<V: View>(_ content: V, name: String, style: AppAppearance) async throws -> NSWindow {
        let controller = NSHostingController(rootView: content)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 700),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = style.nsAppearance
        window.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        let size = controller.view.fittingSize
        window.setContentSize(size)
        controller.view.frame = NSRect(origin: .zero, size: size)
        controller.view.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        let view = controller.view
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let directory = URL(fileURLWithPath: "/private/tmp/MiniCalendar-holiday-previews")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("\(name).png"))
        precondition(size.width <= 390 && size.height < 650)
        print("Rendered \(name): \(size)")
        return window
    }
}

private struct HolidayPanel: View {
    @State var date: Date
    var onJump: ((Date) -> Void)?
    var popover: NSPopover?
    var body: some View {
        VStack(spacing: 0) {
            CalendarHeaderView(currentMonth: $date, onJumpToFestival: { date = $0; onJump?($0) })
            ThemeDivider().padding(.horizontal, 16)
            CalendarGridView(month: CalendarService.shared.generateMonth(for: date), selectedDate: $date)
                .padding(.vertical, 14)
            ThemeDivider().padding(.horizontal, 16)
            CalendarFooterView(selectedDate: date)
        }.frame(width: 390).fixedSize(horizontal: false, vertical: true).background(GlassPanelBackground())
            .modifier(PopoverContentSizeObserver(popover: popover, revision: "\(date.year)"))
    }
}
