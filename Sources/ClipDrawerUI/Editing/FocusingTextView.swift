import AppKit

/// Takes the keyboard whenever it is shown. Asking right after creating the view is too early:
/// it may not be in the window yet, and what the user types next would be lost.
final class FocusingTextView: NSTextView {
    /// Gets the key pressed together with ⌘, and says whether it was one of its own.
    var formatShortcut: (String) -> Bool = { _ in false }
    /// Reads formatted text for pasting; when it returns nil the plain text is used. Without it AppKit decides.
    var formatted: ((NSPasteboard) -> NSAttributedString?)?

    static func inScrollView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        let view = FocusingTextView(usingTextLayoutManager: true)
        view.drawsBackground = false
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

    /// Pasted and dropped text.
    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let formatted, pasteboard.availableType(from: [.fileURL]) == nil,
              pasteboard.availableType(from: [.string]) != nil else { return super.readSelection(from: pasteboard, type: type) }
        guard let content = formatted(pasteboard) else { return super.readSelection(from: pasteboard, type: .string) }
        breakUndoCoalescing()
        insertText(content, replacementRange: rangeForUserTextChange)
        breakUndoCoalescing()
        return true
    }

    /// Copied text gets the fonts it is saved with and readable list markers.
    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let range = selectedRange()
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
