import AppKit
import ClipDrawerCore
import Combine
import ServiceManagement
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var model: AppModel!
    private var drawer: DrawerController!
    private var capture: CaptureController!
    private var statusItem: NSStatusItem?
    /// Follows the icon being dragged out of the menu bar.
    private var iconVisibility: AnyCancellable?
    private let notice = Notice()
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
            alert.messageText = L("ClipDrawer 无法打开它的数据文件夹", "ClipDrawer can’t open its data folder")
            alert.runInFront()
            NSApp.terminate(nil)
            return
        }
        drawer = DrawerController(model: model)
        model.textsWaitToBePasted = { [weak self] in self?.notice.show(.textCopied) }
        model.openSettings = { [weak self] in self?.showSettings() }
        capture = CaptureController(model: model)
        capture.closeDrawer = { [weak self] in self?.drawer.close() }
        capture.start()
        let settings = model.settings
        settings.$showsMenuBarIcon.sink { [weak self] in self?.showStatusItem($0) }.store(in: &subscriptions)
        // While the timer runs, the menu bar shows the time left. The published values arrive before they are set.
        model.focus.$timer.combineLatest(model.focus.time.$seconds)
            .sink { [weak self] timer, seconds in self?.showTime(timer.isRunning ? seconds : nil) }.store(in: &subscriptions)
        model.focus.phaseEnded = { [weak self] in self?.remind($0) }
        // What it offers has been done in another way.
        model.focus.$timer.removeDuplicates { $0.phase == $1.phase && $0.isRunning == $1.isRunning }
            .sink { [weak self] _ in self?.notice.hide() }.store(in: &subscriptions)
        settings.$theme.sink { NSApp.appearance = $0.appearance }.store(in: &subscriptions)

        // Sent before the setting changes.
        settings.$language.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.nameSettingsWindow() }.store(in: &subscriptions)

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
        // With a canvas there is an icon in the Dock, which leads to it.
        if capture?.openedBoard != nil { capture.openCanvas(); return false }
        showSettings()
        return false
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        capture?.keepsCanvas() == false ? .terminateCancel : .terminateNow
    }

    public func applicationWillTerminate(_ notification: Notification) { model?.drawerWillClose() }

    private func showStatusItem(_ visible: Bool) {
        if !visible {
            iconVisibility = nil
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        } else if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = MenuBarIcon.make()
            item.button?.target = self
            item.button?.action = #selector(statusItemClicked)
            // Not when the right button goes down: the menu takes the event of it coming up, and the icon goes on waiting
            // for that. Until the next click on it, the app then handles only the mouse, and no shortcut.
            item.button?.sendAction(on: [.leftMouseDown, .rightMouseUp])
            statusItem = item
            // With ⌘ held, macOS lets people drag it out, and remembers that. The setting follows, and is what counts.
            // macOS tells no app when it is switched off under System Settings > Menu Bar.
            item.behavior = .removalAllowed
            item.isVisible = true
            iconVisibility = item.publisher(for: \.isVisible).dropFirst().receive(on: DispatchQueue.main)
                .sink { [weak self] in if !$0 { self?.iconWasRemoved() } }
            let focus = model.focus
            showTime(focus.timer.isRunning ? focus.secondsLeft : nil)
        }
    }

    private func iconWasRemoved() {
        guard statusItem != nil else { return }
        model.settings.showsMenuBarIcon = false
        notice.show(.iconRemoved)
    }

    /// Says that a phase is over, by sound and on screen, as either can be missed.
    private func remind(_ ended: FocusTimer.Phase) {
        NSSound(named: "Glass")?.play()
        // The timer itself is in view.
        if drawer.state.isOpen, drawer.state.page == .focus { return }
        let todo = model.todos.first { $0.id == model.focus.todo && $0.doneAt == nil }
        notice.show(.ended(ended, focus: model.focus, todo: todo?.title))
    }

    private func showTime(_ seconds: Int?) {
        guard let statusItem, let button = statusItem.button else { return }
        let title = seconds.map { FocusModel.clock($0) } ?? ""
        guard button.title != title else { return }
        button.font = .monospacedDigitSystemFont(ofSize: 0, weight: .regular)
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.title = title
        statusItem.length = title.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
    }

    @objc private func statusItemClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { drawer.toggle(); return }
        drawer.close()
        let menu = NSMenu()
        menu.addItem(withTitle: L("打开面板", "Open Drawer"), action: #selector(openDrawer), keyEquivalent: "").target = self
        let shot = menu.addItem(withTitle: L("截图", "Take Screenshot"), action: #selector(takeScreenshot), keyEquivalent: "")
        shot.target = self
        if let shortcut = model.settings.captureShortcut, shortcut.key.count == 1 {
            shot.keyEquivalent = shortcut.key.lowercased()
            shot.keyEquivalentModifierMask = shortcut.flags
        }
        menu.addItem(withTitle: L("3 秒后截图", "Take Screenshot in 3 Seconds"), action: #selector(takeScreenshotLater), keyEquivalent: "").target = self
        menu.addItem(withTitle: capture.openedBoard == nil ? L("拼图", "Canvas") : L("回到拼图", "Back to the Canvas"), action: #selector(openCanvas), keyEquivalent: "").target = self
        if capture.canReopen {
            menu.addItem(withTitle: L("继续修改上一张截图", "Edit the Last Screenshot"), action: #selector(reopenScreenshot), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: L("设置…", "Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        if updater != nil {
            menu.addItem(withTitle: L("检查更新…", "Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("退出 ClipDrawer", "Quit ClipDrawer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        if let button = statusItem?.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    @objc private func takeScreenshot() { capture.begin() }

    @objc private func takeScreenshotLater() { capture.beginLater() }

    @objc private func openCanvas() { capture.openCanvas() }

    @objc private func reopenScreenshot() { capture.reopen() }

    @objc private func checkForUpdates() { updater?.check() }

    @objc private func openDrawer() { drawer.openUnderPointer() }

    public func windowWillClose(_ notification: Notification) {
        // Rarely needed again, so it is not kept.
        if notification.object as? NSWindow === settingsWindow { settingsWindow = nil }
    }

    private func nameSettingsWindow() { settingsWindow?.title = L("ClipDrawer 设置", "ClipDrawer Settings") }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, updater: updater)))
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        nameSettingsWindow()
        settingsWindow?.showInFront()
    }
}
