import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import SwiftUI

/// The window for a canvas. There is one at a time, and nothing of it stays once it is closed.
final class BoardWindow: NSWindow, NSWindowDelegate {
    let board = Board()
    private let model: AppModel
    private let savePicture: (Data) -> Bool
    private let closed: () -> Void
    /// What took the place of a deleted one that was on screen.
    private var shownInstead: [UUID: UUID] = [:]
    /// ClipDrawer is not in the Dock, so a window behind others could only be found by chance. While there is a canvas, it is.
    private let usualPolicy = NSApp.activationPolicy()

    init(model: AppModel, capture: @escaping () -> Void, save: @escaping (Data) -> Bool, closed: @escaping () -> Void) {
        self.model = model
        savePicture = save
        self.closed = closed
        let room = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        super.init(contentRect: NSRect(x: 0, y: 0, width: min(1100, room.width * 0.8), height: min(740, room.height * 0.8)),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = L("拼图", "Canvas")
        isReleasedWhenClosed = false
        // Rather than a tab of the settings.
        tabbingMode = .disallowed
        titlebarAppearsTransparent = true
        backgroundColor = NSColor(DS.Palette.base)
        contentMinSize = BoardView.smallest
        delegate = self
        let host = NSHostingView(rootView: BoardView(board: board, model: model, actions: .init(
            capture: capture, paste: { [weak self] in self?.paste() }, save: { [weak self] in self?.save() }, finish: { [weak self] in self?.finish() }, open: { [weak self] in self?.open($0) },
            delete: { [weak self] in self?.askToDelete($0) }, restore: { [weak self] in self?.restore($0) })))
        host.sizingOptions = []
        contentView = host
        // To where it is asked for, not away to where it was.
        collectionBehavior.insert(.moveToActiveSpace)
        center()
    }

    /// Keeps the one on screen and shows another, or an empty one.
    func open(_ saved: SavedCanvas?) {
        guard saved?.id != board.id, board.store(in: model.canvases) || mayLose() else { return }
        if !board.open(saved, from: model.canvases) {
            let alert = NSAlert()
            alert.messageText = L("打不开这张拼图", "This canvas can’t be opened")
            alert.runModal()
        }
        FreedMemory.returnSoon()
    }

    /// Asks first, and shows which one it is about.
    func askToDelete(_ id: UUID) {
        // So that its picture and time are those of now.
        if id == board.id { guard !board.pieces.isEmpty, board.store(in: model.canvases) || mayLose() else { return } }
        guard attachedSheet == nil, let saved = model.canvases.canvases.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L("删除这张拼图？", "Delete this canvas?")
        alert.informativeText = BoardWindow.whatGoes(saved, isOnScreen: id == board.id, hasOthers: model.canvases.canvases.count > 1)
        if let picture = NSImage(contentsOf: model.canvases.preview(saved)) {
            let part = min(230 / picture.size.width, 130 / picture.size.height, 1)
            let view = NSImageView(frame: NSRect(x: 0, y: 0, width: (picture.size.width * part).rounded(), height: (picture.size.height * part).rounded()))
            view.imageScaling = .scaleProportionallyUpOrDown
            view.image = picture
            alert.accessoryView = view
        }
        // Not red, which cannot be read where the sheet lies on a colorful canvas, and not with Return, which people press without reading.
        alert.addButton(withTitle: L("删除", "Delete")).keyEquivalent = ""
        alert.addButton(withTitle: L("取消", "Cancel")).keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: self) { [weak self] answer in
            if answer == .alertFirstButtonReturn { DispatchQueue.main.async { self?.delete(id) } }
        }
    }

    static func whatGoes(_ saved: SavedCanvas, isOnScreen: Bool, hasOthers: Bool) -> String {
        let age = DateLabel.ago(saved.editedAt, now: Date())
        var lines = [L("上面有 \(DraftText.count(saved.pieces.count))，\(age)修改。", "It has \(DraftText.count(saved.pieces.count)) and was changed \(age).")]
        if isOnScreen {
            lines.append(hasOthers ? L("它正在右边编辑，删除后右边会打开旁边的草稿。", "You are editing it. Once it is deleted, the draft next to it opens.")
                : L("它正在右边编辑，删除后右边会变成空白拼图。", "You are editing it. Once it is deleted, you get an empty canvas."))
        }
        lines.append(L("删除后 \(CanvasStore.undoTime) 秒内可以撤销。", "You can undo this for \(CanvasStore.undoTime) seconds."))
        return lines.joined(separator: "\n")
    }

    /// If it is on screen, the one next to it in the list takes its place, or an empty one. For a while it can be taken back.
    func delete(_ id: UUID) {
        let isOnScreen = id == board.id, store = model.canvases
        if isOnScreen { guard board.store(in: store) || mayLose() else { return } }
        let next = store.neighbor(of: id)
        guard store.remove(id) else { NSSound.beep(); return }
        guard isOnScreen else { return }
        if next == nil || !board.open(next, from: store) { board.open(nil, from: store) }
        shownInstead[id] = board.id
        FreedMemory.returnSoon()
    }

    func restore(_ id: UUID? = nil) {
        guard let saved = model.canvases.restore(id) else { NSSound.beep(); return }
        // Back on screen, unless work on something else has begun by now.
        if shownInstead.removeValue(forKey: saved.id) == board.id, !board.hasChanges { open(saved) }
    }

    /// Goes on with the last one, unless that was finished.
    func resume() {
        if let last = model.canvases.unfinished { board.open(last, from: model.canvases) }
    }

    /// When it could not be kept. Returns false to stay.
    func mayLose() -> Bool {
        let alert = NSAlert()
        alert.messageText = L("没能自动保存这张拼图", "This canvas could not be saved")
        alert.informativeText = L("可能是磁盘空间不够。继续的话，这张拼图会丢失。", "The disk may be full. If you go on, this canvas is lost.")
        alert.addButton(withTitle: L("继续编辑", "Keep Editing"))
        alert.addButton(withTitle: L("丢弃", "Discard"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if isMiniaturized { deminiaturize(nil) }
        // The polite way may be refused while another app is in front, and the window would open behind that one.
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        (editor as? NSTextView)?.keepTypingVerbatim()
        return editor
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, (firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return super.sendEvent(event) }
        let key = Int(event.keyCode), flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if key == kVK_Escape {
            if !InlineEditing.cancel(onCanvas: true) { _ = board.letGo() }
            return
        }
        if board.annotation.typing == nil, flags.isSubset(of: .shift) {
            if [kVK_Return, kVK_ANSI_KeypadEnter].contains(key) { finish(); return }
            if board.handle(key: key, isFar: flags.contains(.shift)) { return }
        }
        super.sendEvent(event)
    }

    /// ClipDrawer has no menus, so these have to be here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Deleting a canvas is undone like everything else, as long as nothing was done on this one.
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers == "z",
           !board.canUndo, board.annotation.typing == nil, attachedSheet == nil, !model.canvases.removed.isEmpty {
            restore()
            return true
        }
        if super.performKeyEquivalent(with: event) { return true }
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return performEditing(event)
    }

    private func paste() {
        if model.copiedPicture().map({ board.add($0) }) != true { NSSound.beep() }
    }

    private func picture() -> ClipPayload? {
        guard !board.pieces.isEmpty else { return nil }
        let payload = board.export()
        if payload == nil {
            let alert = NSAlert()
            alert.messageText = L("没能生成图片", "The image could not be created")
            alert.runModal()
        }
        return payload
    }

    private func save() {
        guard let png = picture()?.png else { return }
        if savePicture(png) { board.isKept() }
        makeKeyAndOrderFront(nil)
        FreedMemory.returnSoon()
    }

    private func finish() {
        guard let payload = picture() else { return }
        model.addScreenshot(payload)
        board.isKept()
        // It is in the history now, so failing to keep the canvas too loses little.
        _ = board.store(in: model.canvases)
        let middle = NSRect(x: frame.midX - 130, y: frame.midY - 60, width: 260, height: 120)
        close()
        CopiedFlash.show(middle)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard board.hasChanges, !board.pieces.isEmpty, !model.settings.hidesCanvasNote else { return keep() }
        let alert = NSAlert()
        alert.messageText = L("关闭这张拼图？", "Close this canvas?")
        let picture = L("点剪贴板列表里任意图片右侧的“放进拼图”按钮", "click Add to Canvas at the right of any picture in the clipboard list")
        alert.informativeText = L("它会自动保存在拼图窗口左边的“草稿”里，不会自动删除。下次想继续，", "It is saved under Drafts, at the left of the canvas window, and never deleted by itself. To go on with it, ")
            + (model.settings.showsMenuBarIcon ? L("可以右键点菜单栏图标，选“拼图”；或者\(picture)。", "right-click the menu bar icon and choose Canvas, or \(picture).")
                : L("\(picture)。", "\(picture)."))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("不再提示", "Don’t show this again")
        alert.addButton(withTitle: L("关闭", "Close"))
        alert.addButton(withTitle: L("继续编辑", "Keep Editing")).keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: self) { [weak self] answer in
            guard let self else { return }
            if alert.suppressionButton?.state == .on { model.settings.hidesCanvasNote = true }
            // After the sheet is gone, as another may follow.
            if answer == .alertFirstButtonReturn { DispatchQueue.main.async { if self.keep() { self.close() } } }
        }
        return false
    }

    /// Returns false to stay open.
    func keep() -> Bool {
        guard board.store(in: model.canvases) || mayLose() else { return false }
        if board.pieces.isEmpty { model.canvases.setAside() }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        // Later, because this may be called from one of its buttons.
        DispatchQueue.main.async { [self] in
            contentView = nil
            closed()
            model.canvases.forget()
            NSApp.setActivationPolicy(usualPolicy)
            PicturePeek.shared.hide()
            Task { await Thumbnails.shared.clear() }
            FreedMemory.returnSoon()
        }
    }
}
