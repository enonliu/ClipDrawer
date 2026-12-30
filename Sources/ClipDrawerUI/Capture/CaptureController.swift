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
    /// Keys going down and up. Returns false to let one go on.
    var onKeyboard: (NSEvent) -> Bool = { _ in false }

    override init() {
        super.init()
        level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Would otherwise be pushed below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)), onReturn() { return }
        if [.keyDown, .keyUp, .flagsChanged].contains(event.type), onKeyboard(event) { return }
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
        /// The screen as it was when the picture was taken.
        let frame: NSRect
        let scale: CGFloat
    }

    private struct Scrolling {
        let capture: ScrollCapture
        let bar: CapturePanel
        let escape: HotKey?
    }

    var closeDrawer: () -> Void = {}
    private let model: AppModel
    private var hotKey: HotKey?
    private var repeatKey: HotKey?
    /// The canvas for several pictures, while there is one.
    private var board: BoardWindow?
    let notice = Notice()
    private var countdown: Timer?
    /// The last screenshot with marks, to go on with them. The file has no name and is gone when the app is.
    private var earlier: (picture: PixelFile, scale: CGFloat, marks: [Mark])?
    var canReopen: Bool { earlier != nil }
    /// The canvas asked for the picture that is being taken.
    private var isForBoard = false
    private(set) var covers: [Cover] = []
    private var scrolling: Scrolling?
    private(set) var isStarting = false
    /// Kept until the next time, because the chosen service works after the covers are gone.
    private var sharing: Sharing?
    private var subscriptions: Set<AnyCancellable> = []

    init(model: AppModel) { self.model = model }

    func start() {
        model.addToCanvas = { [weak self] in self?.addToBoard($0, scale: nil, item: $1) ?? false }
        let settings = model.settings
        settings.$captureShortcut.combineLatest(settings.$isRecordingShortcut).sink { [weak self] in
            self?.listen(for: $1 ? nil : $0, \.hotKey, \.captureShortcutProblem) { self?.begin() }
        }.store(in: &subscriptions)
        settings.$repeatShortcut.combineLatest(settings.$isRecordingShortcut).sink { [weak self] in
            self?.listen(for: $1 ? nil : $0, \.repeatKey, \.repeatShortcutProblem) { self?.begin(repeating: true) }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }.store(in: &subscriptions)
    }

    private func listen(for shortcut: Shortcut?, _ key: ReferenceWritableKeyPath<CaptureController, HotKey?>,
                        _ problem: ReferenceWritableKeyPath<AppSettings, ShortcutProblem?>, action: @escaping () -> Void) {
        self[keyPath: key]?.cancel()
        self[keyPath: key] = nil
        model.settings[keyPath: problem] = nil
        guard let shortcut else { return }
        self[keyPath: key] = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers, action: action)
        if self[keyPath: key] == nil {
            model.settings[keyPath: problem] = .takenByAnotherApp
        } else if shortcut.isUsedBySystem {
            model.settings[keyPath: problem] = .usedBySystem
        }
    }

    // MARK: Starting and ending

    /// `repeating` starts with the area of the last screenshot.
    func begin(repeating: Bool = false, forBoard: Bool = false) {
        guard covers.isEmpty, !isStarting else { return }
        countdown?.invalidate()
        countdown = nil
        notice.hide()
        // The covers would get no clicks and no keys until the window is answered, and hide it as well.
        if let waiting = NSApp.modalWindow {
            NSSound.beep()
            NSApp.activate(ignoringOtherApps: true)
            waiting.orderFrontRegardless()
            if forBoard { board?.show() }
            return
        }
        CopiedFlash.hide()
        guard ScreenCapture.isAllowed else { askForPermission(); return }
        isStarting = true
        isForBoard = forBoard
        Task {
            defer { isStarting = false }
            do {
                if forBoard {
                    board?.orderOut(nil)
                    // Until the window server has taken it off the screen.
                    try await Task.sleep(for: .milliseconds(120))
                }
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
                if repeating { repeatLastArea() }
            } catch {
                if forBoard { board?.show() }
                explain(L("截图失败", "Couldn’t take the screenshot"), error.localizedDescription)
            }
        }
    }

    /// Leaves time to open a menu, which a shortcut would close.
    func beginLater(after seconds: Int = 3, forBoard: Bool = false) {
        guard covers.isEmpty, !isStarting else { return }
        countdown?.invalidate()
        if forBoard { board?.orderOut(nil) }
        var left = seconds
        func tell() {
            notice.show(.init(symbol: "timer", title: L("\(left) 秒后截图", "Screenshot in \(left)"), detail: L("现在可以打开菜单或移动鼠标", "Open a menu or move the mouse now"),
                              action: (L("取消", "Cancel"), { [weak self] in
                self?.countdown?.invalidate()
                self?.countdown = nil
                if forBoard { self?.board?.show() }
            })))
        }
        tell()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                left -= 1
                if left > 0 { return tell() }
                timer.invalidate()
                guard let self else { return }
                self.notice.hide()
                // Until the message is off the screen.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.begin(forBoard: forBoard) }
            }
        }
        // Also while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        countdown = timer
    }

    private func repeatLastArea() {
        guard let last = model.settings.lastArea,
              let cover = covers.first(where: { ScreenCapture.displayID($0.screen).map(Int.init) == last.display }) else { return }
        cover.session.repeatLastArea()
        cover.panel.makeKey()
    }

    /// Keys mean the screen with the selection, or else the one with the mouse, whichever has the keyboard.
    private var active: CaptureSession? {
        (covers.first { $0.session.selection != nil } ?? covers.first { $0.session.pointer.point != nil } ?? covers.first)?.session
    }

    func show(_ shots: [Shot]) {
        let last = model.settings.lastArea
        for shot in shots {
            let screen = shot.screen
            guard let image = shot.picture.image() else { continue }
            let session = CaptureSession(image: image, picture: shot.picture, bounds: screen.frame.size, windows: shot.windows,
                                         isForBoard: isForBoard)
            let panel = CapturePanel()
            let host = NSHostingView(rootView: CaptureView(session: session))
            host.sizingOptions = []
            let backdrop = PictureView(shot.picture, content: host)
            backdrop.onPointer = { [weak session] in session?.point(at: $0) }
            panel.contentView = backdrop
            panel.setFrame(screen.frame, display: true)
            panel.onEscape = { [weak self] in self?.end() }
            panel.onReturn = { [weak self] in
                guard let session = self?.active, session.selection != nil, session.annotation.typing == nil else { return false }
                self?.perform(.done, session)
                return true
            }
            panel.onKeyboard = { [weak self] in self?.active?.handle($0) ?? false }
            if let last, ScreenCapture.displayID(screen).map(Int.init) == last.display { session.lastArea = last.area }
            session.pointer.showsLoupe = model.settings.showsLoupe
            session.canReopen = canReopen
            session.onLoupe = { [weak self] on in
                self?.model.settings.showsLoupe = on
                for cover in self?.covers ?? [] { cover.session.pointer.showsLoupe = on }
            }
            session.onColor = { [weak self] in self?.model.addText($0) }
            session.onSelect = { [weak self, weak session] in
                for cover in self?.covers ?? [] where cover.session !== session { cover.session.deselect() }
            }
            session.perform = { [weak self, weak session] action in
                if let session { self?.perform(action, session) }
            }
            covers.append(Cover(screen: screen, panel: panel, session: session, backdrop: backdrop, frame: screen.frame, scale: screen.backingScaleFactor))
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

    /// macOS also tells of the Dock taking more or less room, as when the icon of the canvas leaves it.
    /// The pictures still fit then.
    private func screensChanged() {
        let screens = NSScreen.screens
        let fits = covers.allSatisfy { cover in
            screens.contains {
                ScreenCapture.displayID($0) == ScreenCapture.displayID(cover.screen) && $0.frame == cover.frame && $0.backingScaleFactor == cover.scale
            }
        }
        if !fits || (!covers.isEmpty && screens.count != covers.count) { end() }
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
        guard isForBoard else { return }
        isForBoard = false
        board?.show()
    }

    /// Puts a picture on the canvas. Without one on screen it goes on the last one that was closed, unless it `startsNew`.
    @discardableResult
    private func addToBoard(_ png: Data, scale: CGFloat?, marks: [Mark] = [], item: UUID? = nil, startsNew: Bool = false) -> Bool {
        let isNew = self.board == nil, board = self.board ?? openBoard(resuming: !startsNew)
        guard board.board.add(png, scale: scale, marks: marks, item: item) else {
            if isNew { board.close() }
            return false
        }
        board.show()
        FreedMemory.returnSoon()
        return true
    }

    /// The canvas as it was left, or an empty one, on which recent pictures can be put.
    func openCanvas() {
        guard covers.isEmpty else { return }
        (board ?? openBoard()).show()
    }

    /// The part of the screen as it was, and the marks on it, measured from its corner.
    private func parts(_ session: CaptureSession) -> (png: Data, marks: [Mark])? {
        guard let area = session.selectionInPixels, let png = session.annotation.plainPicture(area)?.png else { return nil }
        let whole = CGRect(origin: .zero, size: area.size)
        // Marks elsewhere on the screen are not in the picture either.
        return (png, session.annotation.marks.filter { session.annotation.extent(of: $0).intersects(area) }.map { $0.mapped(from: area, to: whole) })
    }

    /// A picture without marks is in the history as it is.
    private func keepForLater(_ session: CaptureSession) {
        guard !session.annotation.marks.isEmpty, let parts = parts(session), !parts.marks.isEmpty, let file = try? PixelFile(),
              (try? file.handle.write(contentsOf: parts.png)) != nil else { return }
        earlier = (file, session.scale, parts.marks)
    }

    /// Opens the last screenshot with marks on a canvas, where they can still be changed.
    func reopen() {
        guard covers.isEmpty, let earlier, let png = try? earlier.picture.mappedAsWritten() else { return }
        addToBoard(png, scale: earlier.scale, marks: earlier.marks, startsNew: true)
    }

    /// Before the app quits. Returns false to stay.
    func keepsCanvas() -> Bool { board?.keep() ?? true }

    /// The canvas on screen, if there is one.
    var openedBoard: Board? { board?.board }
    /// Without asking, for tests.
    func closeBoard() { board?.close() }

    private func openBoard(resuming: Bool = true) -> BoardWindow {
        let window = BoardWindow(model: model, capture: { [weak self] in self?.begin(forBoard: true) },
                                 save: { [weak self] in
                                     let kind = L("拼图", "Canvas")
                                     if let url = self?.saveInFolder($0, kind) { self?.tellSaved(url); return true }
                                     return Self.saveFile($0, name: Self.fileName(of: kind))
                                 },
                                 closed: { [weak self] in self?.board = nil })
        board = window
        if resuming { window.resume() }
        return window
    }

    // MARK: Toolbar

    private func perform(_ action: CaptureSession.Action, _ session: CaptureSession) {
        guard let cover = covers.first(where: { $0.session === session }) else { return }
        if ![.cancel, .read].contains(action), let area = session.selection, let display = ScreenCapture.displayID(cover.screen) {
            model.settings.lastArea = (Int(display), area)
        }
        switch action {
        case .cancel: end()
        case .later:
            let forBoard = isForBoard
            isForBoard = false
            end()
            beginLater(forBoard: forBoard)
        case .reopen:
            end()
            reopen()
        case .read: read(cover)
        case .scroll: startScrolling(cover)
        case .done, .pin, .combine:
            session.annotation.commitText()
            guard let selection = session.selection else { return }
            let isForBoard = self.isForBoard || action == .combine
            end()
            // After `end` has let go of the views, so that their copies of the screen are gone before this makes another.
            DispatchQueue.main.async { [self] in
                CATransaction.flush()
                if isForBoard, action != .pin {
                    guard let parts = parts(session) else { return explainNoPicture() }
                    // Its marks can still be changed there.
                    let kept = picture(session)
                    if let kept { model.keepScreenshot(kept) }
                    addToBoard(parts.png, scale: session.scale, marks: parts.marks, item: kept.flatMap { _ in model.history.first?.id })
                    return
                }
                guard let payload = picture(session) else { return explainNoPicture() }
                keepForLater(session)
                if action == .done {
                    model.addScreenshot(payload)
                    CopiedFlash.show(Self.onScreen(selection, cover.screen))
                    return
                }
                // On screen it stays as sharp as the original. Copied or saved it has the chosen size.
                let sharp = session.reduction > 1 ? session.annotation.export(crop: session.selectionInPixels)?.png : nil
                guard let shown = sharp ?? payload.png else { return }
                model.keepScreenshot(payload)
                pin(payload, shown, at: Self.onScreen(selection, cover.screen))
                FreedMemory.returnSoon()
            }
        case .save, .share:
            session.annotation.commitText()
            guard let payload = picture(session), let png = payload.png else {
                end()
                explainNoPicture()
                return
            }
            keepForLater(session)
            if action == .share {
                model.keepScreenshot(payload)
                share(png, from: cover)
            } else { save(payload, png) }
        }
    }

    /// Copies the text in the selection. Marks do not count: they may cover it.
    private func read(_ cover: Cover) {
        let session = cover.session
        guard !session.isReading, let area = session.selectionInPixels, let png = session.annotation.plainPicture(area)?.png else { return }
        session.startReading()
        Task {
            let found = await TextReader.read(png, helper: PictureReader.helper)
            // Cancelled meanwhile.
            guard covers.contains(where: { $0.session === session }) else { return }
            guard let text = found?.text, !text.isEmpty else {
                session.endReading(found == nil ? L("识别失败，请再试一次", "That didn’t work. Try again") : L("没有找到文字", "No text found"))
                return
            }
            end()
            model.addText(text)
            notice.show(.init(symbol: "text.viewfinder", title: L("已复制识别的文字", "Text copied"),
                              detail: text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""), on: cover.screen)
        }
    }

    private func picture(_ session: CaptureSession) -> ClipPayload? {
        session.selectionInPixels.flatMap { session.annotation.export(crop: $0, reducedBy: session.reduction) }
    }

    private func explainNoPicture() {
        explain(L("截图失败", "Couldn’t take the screenshot"), L("没能生成图片。", "The image could not be created."))
    }

    /// Hides the covers while the file dialog is open, and brings them back if it is cancelled.
    private func save(_ payload: ClipPayload, _ png: Data) {
        if let url = saveInFolder(png, L("截图", "Screenshot")) {
            end()
            model.keepScreenshot(payload)
            tellSaved(url)
            return
        }
        for cover in covers { cover.panel.orderOut(nil) }
        if Self.saveFile(png) {
            end()
            model.keepScreenshot(payload)
        } else {
            for cover in covers { cover.panel.orderFrontRegardless() }
            covers.first { $0.session.selection != nil }?.panel.makeKey()
        }
    }

    /// Without a question, if a folder has been chosen in Settings and can be written to.
    private func saveInFolder(_ png: Data, _ kind: String) -> URL? {
        guard let path = model.settings.saveFolder else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true), name = Self.fileName(of: kind)
        var file = folder.appendingPathComponent(name), number = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = folder.appendingPathComponent((name as NSString).deletingPathExtension + " \(number).png")
            number += 1
        }
        return (try? png.write(to: file, options: .atomic)).map { file }
    }

    private func tellSaved(_ url: URL) {
        notice.show(.init(symbol: "square.and.arrow.down", title: L("已保存", "Saved"), detail: url.lastPathComponent,
                          action: (L("在访达中显示", "Show in Finder"), { NSWorkspace.shared.activateFileViewerSelecting([url]) })))
    }

    private static func saveFile(_ png: Data, name: String? = nil) -> Bool {
        let previous = NSWorkspace.shared.frontmostApplication
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name ?? fileName()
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

    static func fileName(of kind: String? = nil, _ date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "\(kind ?? L("截图", "Screenshot")) \(format.string(from: date)).png"
    }

    private func pin(_ payload: ClipPayload, _ shown: Data, at frame: NSRect) {
        PinnedImage.show(shown, frame: frame, copy: { [weak model] in model?.addScreenshot(payload) },
                         save: { [weak self] in
            guard let self, let png = payload.png else { return }
            if let url = saveInFolder(png, L("截图", "Screenshot")) { tellSaved(url) } else { _ = Self.saveFile(png) }
        })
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
        let host = NSHostingView(rootView: ScrollCaptureBar(capture: capture, isForBoard: isForBoard) { [weak self] in self?.endScrolling($0) })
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
        let isForBoard = self.isForBoard
        let scale = covers.first.map { $0.session.scale / $0.session.reduction } ?? 1
        Task {
            let payload = await capture.finish()
            // Cancelled with Escape while the picture was being made.
            guard scrolling?.capture === capture else { return }
            end()
            guard let payload, let png = payload.png else { explainNoPicture(); return }
            // Too much work to lose to a cancelled dialog: the picture is also kept in the history.
            if action == .save || isForBoard { model.keepScreenshot(payload) }
            if action == .save {
                if let url = saveInFolder(png, L("截图", "Screenshot")) { return tellSaved(url) }
                if Self.saveFile(png) { return }
            }
            if isForBoard, action == .done { addToBoard(png, scale: scale) } else { model.addScreenshot(payload) }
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
private final class Sharing: NSObject, @preconcurrency NSSharingServicePickerDelegate {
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
