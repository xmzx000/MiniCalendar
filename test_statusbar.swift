import Cocoa
import SwiftUI

class TestAppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("=== 测试版本启动 ===")

        // 创建状态栏项
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        guard let statusItem = statusItem, let button = statusItem.button else {
            print("❌ 无法创建状态栏项")
            return
        }

        // 设置图标
        if let image = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil) {
            button.image = image
            print("✅ 图标已设置")
        }

        // 设置点击事件
        button.target = self
        button.action = #selector(handleClick)
        print("✅ 点击事件已绑定")

        // 创建 popover
        popover.contentViewController = NSHostingController(rootView: Text("测试面板").frame(width: 200, height: 100))
        popover.behavior = .transient
        print("✅ Popover 已创建")
        print("=== 初始化完成，请点击图标 ===")
    }

    @objc func handleClick() {
        print("🎯 点击事件触发！")

        guard let button = statusItem?.button else {
            print("❌ 无法获取按钮")
            return
        }

        if popover.isShown {
            print("关闭 popover")
            popover.performClose(nil)
        } else {
            print("显示 popover")
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            print("popover.isShown = \(popover.isShown)")
        }
    }
}

// 使用纯 AppKit 启动
let app = NSApplication.shared
let delegate = TestAppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
