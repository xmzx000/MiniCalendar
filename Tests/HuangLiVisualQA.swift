import AppKit
import SwiftUI
@testable import MiniCalendar

@main
struct HuangLiVisualQA {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for theme in CalendarTheme.allCases {
                    for style in [AppAppearance.light, .dark] {
                        NSApp.appearance = style.nsAppearance
                        for (name, date) in [
                            ("complete", Date.from(string: "2024-06-26")!),
                            ("empty-list", Date.from(string: "2026-01-06")!),
                            ("unavailable", Date.from(string: "1899-12-31")!)
                        ] {
                            let view = HuangLiDetailsView(selectedDate: date, info: HuangLiService.shared.getHuangLiInfo(for: date))
                                .environment(\.calendarTheme, theme).preferredColorScheme(style.colorScheme)
                            _ = try await render(view, name: "\(theme.rawValue)-\(style.rawValue)-\(name)", style: style)
                        }
                    }
                }
                // Exercise the actual SwiftUI button in process, without Accessibility permission.
                let footer = CalendarFooterView(selectedDate: Date.from(string: "2024-06-26")!)
                    .frame(width: 390).environment(\.calendarTheme, .paper).preferredColorScheme(.light)
                let window = try await render(footer, name: "footer", style: .light)
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(nanoseconds: 150_000_000)
                let before = Set(NSApp.windows.map { ObjectIdentifier($0) })
                let view = window.contentView!
                // The footer has a fixed 390pt width; click the visible bottom-right action.
                let point = NSPoint(x: 335, y: view.isFlipped ? view.bounds.height - 22 : 22)
                let location = view.convert(point, to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                    window.sendEvent(event)
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                try await Task.sleep(nanoseconds: 250_000_000)
                let presented = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible }
                precondition(!presented.isEmpty, "Details button must present a popover")
                for presentedWindow in presented { presentedWindow.orderOut(nil) }
                window.orderOut(nil)
                print("PASS: complete/empty/unavailable details in all 8 theme appearances; actual details button presents popover")
            } catch {
                print("HuangLi visual QA failed: \(error)")
                exit(1)
            }
            NSApp.terminate(nil)
        }
        app.run()
    }

    @MainActor static func render<V: View>(_ content: V, name: String, style: AppAppearance) async throws -> NSWindow {
        let controller = NSHostingController(rootView: content)
        let window = NSWindow(contentRect: NSRect(x: 50, y: 100, width: 390, height: 700),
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
        let directory = URL(fileURLWithPath: "/private/tmp/MiniCalendar-huangli-previews")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("\(name).png"))
        precondition(size.width <= 390 && size.height < 600, "Details must remain compact")
        print("Rendered \(name): \(size)")
        return window
    }

}
