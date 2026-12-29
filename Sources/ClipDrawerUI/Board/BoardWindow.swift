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
            capture: capture, paste: { [weak self] in self?.paste() }, save: { [weak self] in self?.save() }, finish: { [weak self] in self?.finish() })))
        host.sizingOptions = []
        contentView = host
        // To where it is asked for, not away to where it was.
        collectionBehavior.insert(.moveToActiveSpace)
        center()
    }

    /// Something that was neither copied nor saved.
    var isUnsaved: Bool { board.hasChanges && !board.pieces.isEmpty }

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
            if !InlineEditing.cancel() { _ = board.letGo() }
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
        close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isUnsaved else { return true }
        let alert = NSAlert()
        alert.messageText = L("关闭这张拼图？", "Close this canvas?")
        alert.informativeText = L("它还没有复制或保存，关闭后就找不回来了。", "It has not been copied or saved, and cannot be brought back.")
        alert.addButton(withTitle: L("继续编辑", "Keep Editing"))
        alert.addButton(withTitle: L("关闭", "Close"))
        alert.beginSheetModal(for: self) { [weak self] in if $0 == .alertSecondButtonReturn { self?.close() } }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        // Later, because this may be called from one of its buttons.
        DispatchQueue.main.async { [self] in
            contentView = nil
            closed()
            NSApp.setActivationPolicy(usualPolicy)
            Task { await Thumbnails.shared.clear() }
            FreedMemory.returnSoon()
        }
    }
}
