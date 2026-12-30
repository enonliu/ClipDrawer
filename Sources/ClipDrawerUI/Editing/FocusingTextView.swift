import AppKit

/// Takes the keyboard whenever it is shown. Asking right after creating the view is too early:
/// it may not be in the window yet, and what the user types next would be lost.
final class FocusingTextView: NSTextView {
    /// Gets the key pressed together with ⌘, and says whether it was one of its own.
    var formatShortcut: (String) -> Bool = { _ in false }
    /// Reads formatted text for pasting; when it returns nil the plain text is used. Without it AppKit decides.
    var formatted: ((NSPasteboard) -> NSAttributedString?)?
    /// Boxes at the start of lines can be ticked.
    var hasChecklists = false
    /// The layout manager does not hold on to it.
    private let blocks = NoteBlocks()

    static func inScrollView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        let view = FocusingTextView(usingTextLayoutManager: true)
        view.drawsBackground = false
        // The markers of lists are in the text. Otherwise AppKit adds its own and leaves out the end of the line.
        if #available(macOS 26, *) {
            (view.textLayoutManager?.textContentManager as? NSTextContentStorage)?.includesTextListMarkers = true
        }
        view.textLayoutManager?.delegate = view.blocks
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.keepTypingVerbatim()
        scroll.documentView = view
        return scroll
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(), formatShortcut(key) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        if hasChecklists, continueChecklist() { return }
        guard hasChecklists, let block = NoteText.block(typingAttributes) else { return super.insertNewline(sender) }
        // On an empty line Return ends code and quotes, like it ends a list.
        let line = lineAtInsertion
        if line.isEmpty { return makePlain() }
        super.insertNewline(sender)
        // What follows a heading is ordinary text.
        if block.isHeading, line.isAtEnd { makePlain() }
    }

    override func deleteBackward(_ sender: Any?) {
        if hasChecklists, deleteBox() { return }
        super.deleteBackward(sender)
    }

    override func mouseDown(with event: NSEvent) {
        if hasChecklists, event.clickCount == 1, let box = box(at: convert(event.locationInWindow, from: nil)) {
            toggleCheck(at: box)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        if hasChecklists, box(at: convert(event.locationInWindow, from: nil)) != nil { return NSCursor.pointingHand.set() }
        super.mouseMoved(with: event)
    }

    /// Pasted and dropped text.
    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let formatted, pasteboard.availableType(from: [.fileURL]) == nil,
              pasteboard.availableType(from: [.string]) != nil else { return super.readSelection(from: pasteboard, type: type) }
        // Within code everything is code.
        guard NoteText.block(typingAttributes) != .code, let content = formatted(pasteboard) else {
            return super.readSelection(from: pasteboard, type: .string)
        }
        breakUndoCoalescing()
        insertText(onLinesOfItsOwn(content), replacementRange: rangeForUserTextChange)
        breakUndoCoalescing()
        return true
    }

    /// The way back to what was copied, for example Markdown to be kept as it is written.
    override func pasteAsPlainText(_ sender: Any?) {
        guard formatted != nil else { return super.pasteAsPlainText(sender) }
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        breakUndoCoalescing()
        insertText(text, replacementRange: rangeForUserTextChange)
        breakUndoCoalescing()
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.writablePasteboardTypes + (hasChecklists ? [NoteText.Copied.type] : [])
    }

    /// Copied text gets the fonts it is saved with and readable list markers.
    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let range = selectedRange()
        if type == NoteText.Copied.type {
            guard range.length > 0, let storage = textStorage else { return false }
            let (text, format) = NoteText.read(storage.attributedSubstring(from: range)).stored()
            return (try? JSONEncoder().encode(NoteText.Copied(text: text, format: format))).map { pasteboard.setData($0, forType: type) } ?? false
        }
        guard isRichText, type == .string || type == .rtf, range.length > 0, let storage = textStorage else {
            return super.writeSelection(to: pasteboard, type: type)
        }
        let content = RichText.content(of: RichText.stored(storage.attributedSubstring(from: range)))
        if type == .string { return pasteboard.setString(content.text, forType: .string) }
        return content.rtf.map { pasteboard.setData($0, forType: .rtf) } ?? false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // After SwiftUI has finished placing its own focus.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }
}
