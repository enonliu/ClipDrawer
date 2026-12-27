import AppKit
import Combine
import ServiceManagement
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var model: AppModel!
    private var drawer: DrawerController!
    private var capture: CaptureController!
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []
    private let updater: Updater?

    /// Without an updater, nothing about updates is shown.
    public init(updater: Updater? = nil) { self.updater = updater }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        VerbatimTyping.registerForApp()
        let support = TestBuild.folder
            ?? URL.applicationSupportDirectory.appendingPathComponent("ClipDrawer", isDirectory: true)
        do {
            model = try AppModel(settings: AppSettings(), supportDirectory: support)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "ClipDrawer 无法打开它的数据文件夹"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        drawer = DrawerController(model: model)
        model.openSettings = { [weak self] in self?.showSettings() }
        capture = CaptureController(model: model)
        capture.closeDrawer = { [weak self] in self?.drawer.close() }
        capture.start()
        let settings = model.settings
        settings.$showsMenuBarIcon.sink { [weak self] in self?.showStatusItem($0) }.store(in: &subscriptions)
        settings.$theme.sink { NSApp.appearance = $0.appearance }.store(in: &subscriptions)

        let firstLaunch = settings.dataFolderPath == nil
        FolderChooser.askAtFirstLaunch(model: model)
        model.start()
        drawer.start()
        if firstLaunch {
            // Fails when not run from Applications; the switch in Settings shows the real state.
            if TestBuild.folder == nil { try? SMAppService.mainApp.register() }
            drawer.toggle()
        }
    }

    /// Opening the app again is the way in when the menu bar icon is hidden.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) { model?.drawerWillClose() }

    private func showStatusItem(_ visible: Bool) {
        if !visible {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        } else if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = MenuBarIcon.make()
            item.button?.target = self
            item.button?.action = #selector(statusItemClicked)
            item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
            statusItem = item
        }
    }

    @objc private func statusItemClicked() {
        guard NSApp.currentEvent?.type == .rightMouseDown else { drawer.toggle(); return }
        drawer.close()
        let menu = NSMenu()
        menu.addItem(withTitle: "打开面板", action: #selector(openDrawer), keyEquivalent: "").target = self
        let shot = menu.addItem(withTitle: "截图", action: #selector(takeScreenshot), keyEquivalent: "")
        shot.target = self
        if let shortcut = model.settings.captureShortcut, shortcut.key.count == 1 {
            shot.keyEquivalent = shortcut.key.lowercased()
            shot.keyEquivalentModifierMask = shortcut.flags
        }
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: "").target = self
        if updater != nil {
            menu.addItem(withTitle: "检查更新…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 ClipDrawer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        if let button = statusItem?.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    @objc private func takeScreenshot() { capture.begin() }

    @objc private func checkForUpdates() { updater?.check() }

    @objc private func openDrawer() { drawer.openUnderPointer() }

    public func windowWillClose(_ notification: Notification) {
        // Rarely needed again, so it is not kept.
        if notification.object as? NSWindow === settingsWindow { settingsWindow = nil }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, updater: updater)))
            window.title = "ClipDrawer 设置"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
