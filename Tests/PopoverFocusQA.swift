// Native interaction regression: observe focus throughout animations, not just after didShow.
// Uses fixtures and in-process events; does not read Codex usage or change saved preferences.
import AppKit
import SwiftUI
@testable import MiniCalendar

final class FocusQAState: ObservableObject {
    @Published var isPresented = false
    @Published var colorScheme = ColorScheme.light
    @Published var month = Date()
}
struct FocusQAHost: View {
    @ObservedObject var state: FocusQAState
    var body: some View {
        VStack {
            CalendarHeaderView(currentMonth: $state.month)
            Button("查看完整宜忌") { state.isPresented = true }
                .padding(30)
                .popover(isPresented: $state.isPresented, arrowEdge: .bottom) {
                    HuangLiDetailsView(selectedDate: Date(), info: HuangLiService.shared.getHuangLiInfo(for: Date()))
                        .preferredColorScheme(state.colorScheme)
                }
        }.frame(width: 390).background(PopoverFocusAnchor())
    }
}
@main
struct PopoverFocusQA {
    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let state = FocusQAState()
        let controller = NSHostingController(rootView: FocusQAHost(state: state))
        let hostWindow = NSWindow(contentRect: NSRect(x: 500, y: 600, width: 120, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        hostWindow.isReleasedWhenClosed = false
        let anchor = NSButton(title: "日历预览", target: nil, action: nil)
        hostWindow.contentView = anchor
        hostWindow.makeKeyAndOrderFront(nil)
        let parent = NSPopover()
        parent.behavior = .applicationDefined
        parent.contentViewController = controller
        parent.contentSize = controller.view.fittingSize
        var window: NSWindow?
        var parentShown = false
        var shownPopover: NSPopover?
        var finishedClosing = true
        var openingPopover: NSPopover?
        var phase = "idle"
        var unexpectedFocus = Set<String>()
        var sampledFrames = 0
        let willObserver = NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: .main) { note in
            if let popup = note.object as? NSPopover, popup !== parent { openingPopover = popup }
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 240, repeats: true) { _ in
            guard phase != "idle" && phase != "keyboard" else { return }
            for panel in [window, openingPopover?.contentViewController?.view.window].compactMap({ $0 }) {
                sampledFrames += 1
                if let focus = panel.firstResponder, focus !== panel, !(focus is PopoverFocusAnchor.FocusView) {
                    unexpectedFocus.insert("\(phase): \(type(of: focus))")
                }
            }
        }
        let showObserver = NotificationCenter.default.addObserver(forName: NSPopover.didShowNotification, object: nil, queue: .main) { note in
            if let popup = note.object as? NSPopover {
                if popup === parent { parentShown = true } else { shownPopover = popup }
            }
        }
        let closeObserver = NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: nil, queue: .main) { _ in
            finishedClosing = true
        }
        Task { @MainActor in
            app.activate(ignoringOtherApps: true)
            try? await Task.sleep(nanoseconds: 300_000_000)
            parent.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            window = controller.view.window
            window?.makeKey()
            for _ in 0..<70 {
                if parentShown { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            precondition(parentShown, "Parent popover must finish showing")
            for mode in [ColorScheme.light, .dark] {
                state.colorScheme = mode
                for opening in 1...2 {
                    shownPopover = nil
                    finishedClosing = false
                    phase = "opening"
                    state.isPresented = true
                    for _ in 0..<70 {
                        if shownPopover != nil { break }
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                    guard let popover = shownPopover, let view = popover.contentViewController?.view, let panel = view.window else { fatalError("Popover did not finish showing") }
                    print("\(mode) opening \(opening): responder=\(String(describing: panel.firstResponder))")
                    precondition(panel.firstResponder is PopoverFocusAnchor.FocusView, "Source link must not receive initial focus")
                    if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/private/tmp/calendar-detail-focus-\(mode).png"))
                    }
                    phase = "keyboard"
                    let tab = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: opening == 1 ? [] : [.shift], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
                    panel.sendEvent(tab)
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    print("Keyboard navigation: \(String(describing: panel.firstResponder))")
                    precondition(panel.firstResponder !== panel && !(panel.firstResponder is PopoverFocusAnchor.FocusView), "Keyboard navigation must remain available")
                    panel.makeFirstResponder(panel.initialFirstResponder)
                    phase = "closing"
                    guard let parentWindow = window else { fatalError("Missing parent") }
                    let point = controller.view.convert(NSPoint(x: 3, y: 3), to: nil)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        let click = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: parentWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                        app.postEvent(click, atStart: false)
                    }
                    for _ in 0..<70 {
                        if finishedClosing { break }
                        try? await Task.sleep(nanoseconds: 100_000_000)
                    }
                    print("Blank-click dismissal:", finishedClosing)
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    precondition(window?.firstResponder is PopoverFocusAnchor.FocusView, "Parent must restore neutral focus")
                    precondition(finishedClosing && !state.isPresented, "SwiftUI dismissal must still work")
                }
            }
            timer.invalidate()
            print("sampledFrames=\(sampledFrames), unexpected=\(unexpectedFocus)")
            precondition(unexpectedFocus.isEmpty, "Controls must not receive focus during animation")
            NotificationCenter.default.removeObserver(willObserver)
            print("PASS: nested popover animation, blank-click dismissal, restored parent focus, repeated presentation, Tab and Shift+Tab in light/dark")
            NotificationCenter.default.removeObserver(showObserver)
            NotificationCenter.default.removeObserver(closeObserver)
            parent.performClose(nil)
            hostWindow.close()
            app.terminate(nil)
        }
        app.run()
    }
}
