import SwiftUI
import AppKit

// MARK: - 入口

@main
struct BlipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        AppDelegate.shared = appDelegate
    }

    /// 自绘雷达 glyph (template 模式, 深浅色菜单栏自动反色)
    static func menuBarImage() -> NSImage {
        let path = API.projectDir().appendingPathComponent("assets/menubar_black.png").path
        if let img = NSImage(contentsOfFile: path) {
            img.isTemplate = true
            img.size = NSSize(width: 18, height: 18)
            return img
        }
        let fallback = NSImage(systemSymbolName:
            "antenna.radiowaves.left.and.right",
            accessibilityDescription: "Blip")!
        return fallback
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
        } label: {
            Image(nsImage: Self.menuBarImage())
        }
        .menuBarExtraStyle(.menu)
    }
}

// MARK: - 状态栏菜单

struct MenuContentView: View {
    @ObservedObject var state = AppState.shared

    var body: some View {
        Button("打开主窗口") { AppDelegate.shared.showWindow() }
            .keyboardShortcut("o")
        Button(state.checking ? "检查中…" : "立即检查更新") {
            Task { await state.checkAll() }
        }
        .keyboardShortcut("r")
        .disabled(state.checking || !state.connected)
        Divider()
        Text("有更新: \(state.updateCount)")
        Divider()
        Button("退出 Blip") { AppDelegate.shared.quit() }
            .keyboardShortcut("q")
    }
}

// MARK: - AppDelegate: 窗口与 Dock 策略管理

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    let state = AppState.shared
    var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)   // 常驻状态栏, 不占 Dock
        Task {
            await state.bootstrap()
            // 非代理模式(双击启动)时自动开窗口
            if !CommandLine.arguments.contains("--agent") {
                await MainActor.run { self.showWindow() }
            }
        }
    }

    // Dock 图标点击 (仅窗口打开期间 Dock 有图标)
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    func makeWindowIfNeeded() {
        guard window == nil else { return }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        win.title = "Blip"
        win.minSize = NSSize(width: 980, height: 620)
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: .darkAqua)   // 深色卡片风固定深色
        win.backgroundColor = NSColor(hex: "#0e1116")
        win.titlebarAppearsTransparent = true             // 顶栏融入内容区
        win.contentView = NSHostingView(rootView:
            MainWindowView()
                .environmentObject(state)
                .frame(minWidth: 980, minHeight: 620))
        win.center()
        win.setFrameAutosaveName("BlipMain")
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: win, queue: .main
        ) { _ in
            NSApp.setActivationPolicy(.accessory)   // 关窗口 -> 只剩状态栏
        }
        window = win
    }

    func showWindow() {
        makeWindowIfNeeded()
        NSApp.setActivationPolicy(.regular)     // 窗口打开 -> Dock 有图标
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func quit() {
        NSApp.setActivationPolicy(.accessory)
        NSApp.terminate(nil)
    }
}
