import AppKit
import SwiftUI

@main
struct ResearchWorkbenchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            Button("显示工作台") { DesktopWindowController.show() }
            Divider()
            Button("刷新全部") { Task { await model.refreshAll() } }
            Button("设置") {
                model.selectedSection = .settings
                DesktopWindowController.show()
            }
            Divider()
            Button("退出 Research Workbench") { NSApplication.shared.terminate(nil) }
        } label: {
            Label("Research Workbench", systemImage: "atom")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Always recover into an interactive window after a relaunch, even if the
        // previous session ended while desktop click-through mode was enabled.
        AppModel.shared.isInteractionLocked = false
        AppModel.shared.data.settings.desktopLevel = false
        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if CommandLine.arguments.contains("--open-settings") {
                AppModel.shared.selectedSection = .settings
            }
            DesktopWindowController.show(activate: true)
            DesktopWindowController.apply(model: AppModel.shared, locked: false)
            Task { await AppModel.shared.refreshAll() }
            if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"),
               CommandLine.arguments.indices.contains(flag + 1) {
                let path = CommandLine.arguments[flag + 1]
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    DesktopWindowController.capture(to: path)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let model = AppModel.shared
        model.isInteractionLocked = false
        model.data.settings.desktopLevel = false
        DesktopWindowController.apply(model: model, locked: false)
        DesktopWindowController.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { false }
}

@MainActor
enum DesktopWindowController {
    private static var managedWindow: NSWindow?

    static func apply(model: AppModel, locked: Bool) {
        for window in NSApp.windows where window.title == "Research Workbench" {
            window.isOpaque = false
            window.isRestorable = false
            window.backgroundColor = .clear
            window.hasShadow = !model.data.settings.desktopLevel
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovable = !locked
            window.isMovableByWindowBackground = !locked
            if locked {
                window.styleMask.remove(.resizable)
            } else {
                window.styleMask.insert(.resizable)
            }
            window.collectionBehavior = model.data.settings.desktopLevel
                ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
                : [.managed, .fullScreenPrimary]
            window.level = model.data.settings.desktopLevel
                ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
                : .normal
            // Locking prevents accidental movement while leaving controls responsive.
            // Desktop mode is intentionally restored through the Dock icon, which calls
            // applicationShouldHandleReopen and returns the window to normal editing.
            window.ignoresMouseEvents = false
            window.acceptsMouseMovedEvents = true
            window.standardWindowButton(.closeButton)?.isHidden = model.data.settings.desktopLevel
            window.standardWindowButton(.miniaturizeButton)?.isHidden = model.data.settings.desktopLevel
            window.standardWindowButton(.zoomButton)?.isHidden = model.data.settings.desktopLevel
            if !model.data.settings.desktopLevel { window.makeKeyAndOrderFront(nil) }
        }
    }

    static func show(activate: Bool = true) {
        if activate { NSApp.activate(ignoringOtherApps: true) }
        let window = NSApp.windows.first(where: {
            $0.title == "Research Workbench" && $0.frame.width >= 500 && $0.frame.height >= 400
        }) ?? makeManagedWindow()
        if window.isMiniaturized { window.deminiaturize(nil) }
        if window.frame.width < 500 || window.frame.height < 400 {
            window.setFrame(NSRect(x: 0, y: 0, width: 1_180, height: 760), display: true)
            window.center()
        }
        window.setIsVisible(true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        apply(model: AppModel.shared, locked: AppModel.shared.isInteractionLocked)
    }

    private static func makeManagedWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Research Workbench"
        window.center()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentView = NSHostingView(
            rootView: RootView()
                .environmentObject(AppModel.shared)
                .frame(minWidth: 980, minHeight: 620)
                .background(Color.clear)
        )
        managedWindow = window
        return window
    }

    static func capture(to path: String) {
        guard let window = NSApp.windows.first(where: {
            $0.title == "Research Workbench" && $0.frame.width >= 500 && $0.frame.height >= 400
        }),
              let view = window.contentView else { return }
        let bounds = view.bounds
        guard let representation = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: representation)
        guard let png = representation.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
