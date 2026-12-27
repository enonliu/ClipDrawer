import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import Combine
import ScreenCaptureKit
import SwiftUI

/// Covers a screen while a screenshot is made, above the menu bar and the Dock but below menus.
final class CapturePanel: DrawerPanel {
    /// Returns false to let the key go on, for example to a text field.
    var onReturn: () -> Bool = { false }

    override init() {
        super.init()
        level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Would otherwise be pushed below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)), onReturn() { return }
        super.sendEvent(event)
    }
}

/// Runs a screenshot from the shortcut to the finished picture.
@MainActor
final class CaptureController {
    /// A screen at one moment.
    struct Shot {
        let screen: NSScreen
        let picture: ScreenPicture
        /// Front to back, in points from the screen's top left corner.
        let windows: [CGRect]
    }

    struct Cover {
        let screen: NSScreen
        let panel: CapturePanel
        let session: CaptureSession
        let backdrop: PictureView
    }

    private struct Scrolling {
        let capture: ScrollCapture
        let bar: CapturePanel
        let escape: HotKey?
    }

    var closeDrawer: () -> Void = {}
    private let model: AppModel
    private var hotKey: HotKey?
    private(set) var covers: [Cover] = []
    private var scrolling: Scrolling?
    private var isStarting = false
    /// Kept until the next time, because the chosen service works after the covers are gone.
    private var sharing: Sharing?
    private var subscriptions: Set<AnyCancellable> = []

    init(model: AppModel) { self.model = model }

    func start() {
        let settings = model.settings
        settings.$captureShortcut.combineLatest(settings.$isRecordingShortcut)
            .sink { [weak self] in self?.listen(for: $1 ? nil : $0) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.end() } }.store(in: &subscriptions)
    }

    private func listen(for shortcut: Shortcut?) {
        hotKey?.cancel()
        hotKey = nil
        model.settings.captureShortcutProblem = nil
        guard let shortcut else { return }
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in self?.begin() }
        if hotKey == nil {
            model.settings.captureShortcutProblem = .takenByAnotherApp
        } else if shortcut.isUsedBySystem {
            model.settings.captureShortcutProblem = .usedBySystem
        }
    }

    // MARK: Starting and ending

    func begin() {
        guard covers.isEmpty, !isStarting else { return }
        guard ScreenCapture.isAllowed else { askForPermission(); return }
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                var shots: [Shot] = []
                for screen in NSScreen.screens where content.displays.contains(where: { $0.displayID == ScreenCapture.displayID(screen) }) {
                    // Right before its picture, so that the two agree.
                    let windows = ScreenWindows.selectable(ScreenWindows.current(),
                                                           on: CGDisplayBounds(ScreenCapture.displayID(screen) ?? CGMainDisplayID()))
                    shots.append(Shot(screen: screen, picture: try await ScreenCapture.picture(of: screen, in: content), windows: windows))
                }
                // After the pictures, so that the drawer itself can be in them.
                closeDrawer()
                show(shots)
            } catch {
                explain(L("截图失败", "Couldn’t take the screenshot"), error.localizedDescription)
            }
        }
    }

    func show(_ shots: [Shot]) {
        for shot in shots {
            let screen = shot.screen
            guard let image = shot.picture.image() else { continue }
            let session = CaptureSession(image: image, picture: shot.picture, bounds: screen.frame.size, windows: shot.windows)
            let panel = CapturePanel()
            let host = NSHostingView(rootView: CaptureView(session: session))
            host.sizingOptions = []
            let backdrop = PictureView(shot.picture, content: host)
            backdrop.onPointer = { [weak session] in session?.point(at: $0) }
            panel.contentView = backdrop
            panel.setFrame(screen.frame, display: true)
            panel.onEscape = { [weak self] in self?.end() }
            panel.onReturn = { [weak self, weak session] in
                guard let session, session.selection != nil, session.annotation.typing == nil else { return false }
                self?.perform(.done, session)
                return true
            }
            session.onSelect = { [weak self, weak session] in
                for cover in self?.covers ?? [] where cover.session !== session { cover.session.deselect() }
            }
            session.perform = { [weak self, weak session] action in
                if let session { self?.perform(action, session) }
            }
            covers.append(Cover(screen: screen, panel: panel, session: session, backdrop: backdrop))
            panel.orderFrontRegardless()
        }
        let mouse = NSEvent.mouseLocation
        guard let cover = covers.first(where: { NSMouseInRect(mouse, $0.screen.frame, false) }) else {
            covers.first?.panel.makeKey()
            return
        }
        cover.panel.makeKey()
        // Before the mouse moves for the first time.
        cover.session.point(at: CGPoint(x: mouse.x - cover.screen.frame.minX, y: cover.screen.frame.maxY - mouse.y))
    }

    private func end() {
        stopScrolling()
        for cover in covers {
            cover.panel.orderOut(nil)
            // The frozen picture of the screen, up to 60 MB, goes with the views.
            // Later, because this may be called from one of its buttons.
            DispatchQueue.main.async {
                cover.backdrop.picture = nil
                cover.panel.contentView = nil
            }
        }
        covers = []
        FreedMemory.returnSoon()
    }

    // MARK: Toolbar

    private func perform(_ action: CaptureSession.Action, _ session: CaptureSession) {
        guard let cover = covers.first(where: { $0.session === session }) else { return }
        switch action {
        case .cancel: end()
        case .scroll: startScrolling(cover)
        case .done, .pin:
            session.annotation.commitText()
            guard let selection = session.selection else { return }
            end()
            // After `end` has let go of the views, so that their copies of the screen are gone before this makes another.
            DispatchQueue.main.async { [self] in
                CATransaction.flush()
                guard let payload = picture(session) else { return explainNoPicture() }
                if action == .done { model.addScreenshot(payload); return }
                // On screen it stays as sharp as the original. Copied or saved it has the chosen size.
                let sharp = session.reduction > 1 ? session.annotation.export(crop: session.selectionInPixels)?.png : nil
                guard let shown = sharp ?? payload.png else { return }
                pin(payload, shown, at: Self.onScreen(selection, cover.screen))
                FreedMemory.returnSoon()
            }
        case .save, .share:
            session.annotation.commitText()
            guard let png = picture(session)?.png else {
                end()
                explainNoPicture()
                return
            }
            if action == .share { share(png, from: cover) } else { save(png) }
        }
    }

    private func picture(_ session: CaptureSession) -> ClipPayload? {
        session.selectionInPixels.flatMap { session.annotation.export(crop: $0, reducedBy: session.reduction) }
    }

    private func explainNoPicture() {
        explain(L("截图失败", "Couldn’t take the screenshot"), L("没能生成图片。", "The image could not be created."))
    }

    /// Hides the covers while the file dialog is open, and brings them back if it is cancelled.
    private func save(_ png: Data) {
        for cover in covers { cover.panel.orderOut(nil) }
        if Self.saveFile(png) {
            end()
        } else {
            for cover in covers { cover.panel.orderFrontRegardless() }
            covers.first { $0.session.selection != nil }?.panel.makeKey()
        }
    }

    private static func saveFile(_ png: Data) -> Bool {
        let previous = NSWorkspace.shared.frontmostApplication
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = fileName()
        if let folder = TestBuild.folder { panel.directoryURL = folder }
        NSApp.activate()
        defer { if previous != .current { previous?.activate() } }
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try png.write(to: url, options: .atomic)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    static func fileName(_ date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return L("截图 \(format.string(from: date)).png", "Screenshot \(format.string(from: date)).png")
    }

    private func pin(_ payload: ClipPayload, _ shown: Data, at frame: NSRect) {
        PinnedImage.show(shown, frame: frame, copy: { [weak model] in model?.addScreenshot(payload) },
                         save: { if let png = payload.png { _ = Self.saveFile(png) } })
    }

    private func share(_ png: Data, from cover: Cover) {
        let view = cover.backdrop.content
        do {
            let sharing = try Sharing(png) { [weak self] in self?.end() }
            self.sharing = sharing
            let mouse = view.convert(cover.panel.mouseLocationOutsideOfEventStream, from: nil)
            sharing.show(at: NSRect(x: mouse.x - 1, y: mouse.y - 1, width: 2, height: 2), of: view)
        } catch {
            end()
            explain(L("分享失败", "Couldn’t share"), error.localizedDescription)
        }
    }

    // MARK: Scrolling

    private func startScrolling(_ cover: Cover) {
        guard scrolling == nil, let selection = cover.session.selection else { return }
        let screen = cover.screen, scale = screen.backingScaleFactor
        let capture = ScrollCapture(scale: scale, reduction: cover.session.reduction)
        let bar = CapturePanel()
        bar.acceptsKeyboard = false
        let host = NSHostingView(rootView: ScrollCaptureBar(capture: capture) { [weak self] in self?.endScrolling($0) })
        host.sizingOptions = []
        bar.contentView = host
        let origin = Selection.toolbarOrigin(for: selection, size: ScrollCaptureBar.size, in: screen.frame.size)
        bar.setFrame(Self.onScreen(CGRect(origin: origin, size: ScrollCaptureBar.size).insetBy(dx: -14, dy: -14), screen), display: true)

        // The page below becomes live: it gets the scrolling, the clicks and the keyboard.
        releasePictures()
        for cover in covers {
            cover.panel.ignoresMouseEvents = true
            cover.panel.acceptsKeyboard = false
            cover.panel.orderOut(nil)
            cover.panel.orderFrontRegardless()
        }
        bar.orderFrontRegardless()
        scrolling = Scrolling(capture: capture, bar: bar,
                              escape: HotKey(keyCode: UInt16(kVK_Escape), modifiers: 0) { [weak self] in self?.end() })
        var filter: SCContentFilter?
        capture.start {
            if filter == nil { filter = try await ScreenCapture.filterWithoutOurWindows(for: screen) }
            return try await ScreenCapture.picture(filter!, of: selection, scale: scale)
        }
    }

    /// The covers stay, but only dim what is live below them.
    func releasePictures() {
        for cover in covers {
            cover.session.startScrolling()
            cover.backdrop.picture = nil
        }
        FreedMemory.returnSoon()
    }

    private func endScrolling(_ action: CaptureSession.Action) {
        guard let capture = scrolling?.capture else { return }
        guard action != .cancel else { end(); return }
        Task {
            let payload = await capture.finish()
            // Cancelled with Escape while the picture was being made.
            guard scrolling?.capture === capture else { return }
            end()
            guard let payload, let png = payload.png else { explainNoPicture(); return }
            // Too much work to lose to a cancelled dialog: the picture is also kept in the history.
            if action == .save, Self.saveFile(png) { return }
            model.addScreenshot(payload)
        }
    }

    private func stopScrolling() {
        scrolling?.capture.stop()
        scrolling?.escape?.cancel()
        scrolling?.bar.orderOut(nil)
        scrolling = nil
    }

    // MARK: Helpers

    /// From points below the top left corner of a screen to AppKit's coordinates.
    static func onScreen(_ rect: CGRect, _ screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    private func askForPermission() {
        // The first time macOS shows its own question.
        let asked = "askedForScreenCapture"
        guard UserDefaults.standard.bool(forKey: asked) else {
            UserDefaults.standard.set(true, forKey: asked)
            CGRequestScreenCaptureAccess()
            return
        }
        let alert = NSAlert()
        alert.messageText = L("截图需要“屏幕录制”权限", "Screenshots need permission to record the screen")
        alert.informativeText = L("请在“系统设置 > 隐私与安全性 > 录屏与系统录音”里打开 ClipDrawer，然后重新打开 ClipDrawer。\n\n如果开关已经是打开的，说明 ClipDrawer 更新过：请选中它，点“−”移除，再重新添加。", "Turn on ClipDrawer in System Settings > Privacy & Security > Screen & System Audio Recording, then reopen ClipDrawer.\n\nIf it is already on, ClipDrawer has been updated: select it, click “−” to remove it, and add it again.")
        alert.addButton(withTitle: L("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L("取消", "Cancel"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { ScreenCapture.openSystemSettings() }
    }

    private func explain(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}

/// The system's share menu for one picture.
@MainActor
private final class Sharing: NSObject, NSSharingServicePickerDelegate {
    private let picker: NSSharingServicePicker
    private let onChoose: () -> Void

    init(_ png: Data, onChoose: @escaping () -> Void) throws {
        // Shared as a file, so it arrives with a name. The previous one is no longer needed.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipDrawer-Share", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(CaptureController.fileName())
        try png.write(to: file)
        picker = NSSharingServicePicker(items: [file])
        self.onChoose = onChoose
        super.init()
        picker.delegate = self
    }

    func show(at rect: NSRect, of view: NSView) { picker.show(relativeTo: rect, of: view, preferredEdge: .minY) }

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        // nil when the menu was dismissed: the screenshot goes on.
        guard service != nil else { return }
        // The service opens a window of its own, which the covers would hide.
        NSApp.activate()
        DispatchQueue.main.async { [self] in onChoose() }
    }
}
