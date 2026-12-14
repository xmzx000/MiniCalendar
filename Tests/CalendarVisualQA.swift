import AppKit
import SwiftUI
@testable import MiniCalendar

@main
struct CalendarVisualQA {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            let defaults = UserDefaults.standard
            let savedWeekStart = defaults.object(forKey: WeekStart.defaultsKey)
            let savedAppearance = defaults.object(forKey: AppAppearance.defaultsKey)
            let delegate = AppDelegate()
            delegate.popover = NSPopover()
            let output = URL(fileURLWithPath: "/private/tmp/MiniCalendar-date-previews")
            do {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                defaults.removeObject(forKey: WeekStart.defaultsKey)
                precondition(WeekStart.saved == .sunday)
                defaults.set(9, forKey: WeekStart.defaultsKey)
                precondition(WeekStart.saved == .sunday, "Invalid saved preference falls back safely")
                for start in WeekStart.allCases {
                    let options = delegate.makeContextMenu().items.first { $0.title == "每周起始日" }!.submenu!
                    precondition(options.items.map(\.title) == ["周日", "周一"])
                    let item = options.items.first { $0.tag == start.rawValue }!
                    precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
                    precondition(WeekStart.saved == start)
                    let selected = delegate.makeContextMenu().items.first { $0.title == "每周起始日" }!.submenu!
                    precondition(selected.items.filter { $0.state == .on }.map(\.tag) == [start.rawValue])
                    let model = CalendarService.shared.generateMonth(for: Date())
                    precondition(model.weeks[0][0].date.weekday == start.rawValue)
                    for appearance in [AppAppearance.light, .dark] {
                        defaults.set(appearance.rawValue, forKey: AppAppearance.defaultsKey)
                        NSApp.appearance = appearance.nsAppearance
                        let controller = NSHostingController(rootView: CalendarPopoverView(
                            usage: CodexUsageService(isInstalled: false),
                            claudeUsage: ClaudeCodeUsageService(isInstalled: false),
                            refreshUsage: false, popover: nil
                        ))
                        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 700),
                                              styleMask: [.borderless], backing: .buffered, defer: false)
                        window.appearance = appearance.nsAppearance
                        window.contentViewController = controller
                        controller.view.layoutSubtreeIfNeeded()
                        let size = controller.view.fittingSize
                        window.setContentSize(size)
                        controller.view.frame = NSRect(origin: .zero, size: size)
                        controller.view.layoutSubtreeIfNeeded()
                        try await Task.sleep(nanoseconds: 150_000_000)
                        let view = controller.view
                        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        let png = bitmap.representation(using: .png, properties: [:])!
                        try png.write(to: output.appendingPathComponent("\(appearance.rawValue)-week\(start.rawValue).png"))
                        precondition(size.width == 390 && size.height < 720)
                        print("Rendered \(appearance.rawValue), week starts \(start.title): \(size)")
                    }
                }
                print("PASS: default/invalid preferences, menu action, saved selection, checkmarks and both week layouts")
            } catch { print("Calendar visual QA failed: \(error)"); exit(1) }
            if let value = savedWeekStart { defaults.set(value, forKey: WeekStart.defaultsKey) }
            else { defaults.removeObject(forKey: WeekStart.defaultsKey) }
            if let value = savedAppearance { defaults.set(value, forKey: AppAppearance.defaultsKey) }
            else { defaults.removeObject(forKey: AppAppearance.defaultsKey) }
            NSApp.terminate(nil)
        }
        app.run()
    }
}
