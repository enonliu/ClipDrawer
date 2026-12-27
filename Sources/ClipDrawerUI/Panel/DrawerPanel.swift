import AppKit

/// While a value is edited in place, Escape cancels that edit and leaves the drawer open.
@MainActor
enum InlineEditing {
    private static var current: (id: UUID, cancel: () -> Void)?

    static func begin(_ id: UUID, cancel: @escaping () -> Void) { current = (id, cancel) }

    /// `id` keeps a field that closes late from ending the edit of the next one.
    static func end(_ id: UUID) { if current?.id == id { current = nil } }

    static func cancel() -> Bool {
        guard let edit = current else { return false }
        current = nil
        edit.cancel()
        return true
    }
}

/// Takes the keyboard without making ClipDrawer the active app, so after the drawer closes
/// ⌘V goes to the app the user was in.
class DrawerPanel: NSPanel {
    var onEscape: () -> Void = {}

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        // ClipDrawer is never the active app while the drawer is open.
        allowsToolTipsWhenApplicationIsInactive = true
    }

    var acceptsKeyboard = true
    override var canBecomeKey: Bool { acceptsKeyboard }

    /// Text fields share one hidden text view, which has substitutions of its own.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        (editor as? NSTextView)?.keepTypingVerbatim()
        return editor
    }

    override func sendEvent(_ event: NSEvent) {
        // Escape first belongs to an input method that is composing text.
        if event.type == .keyDown, event.keyCode == 53,
           (firstResponder as? NSTextInputClient)?.hasMarkedText() != true {
            if !InlineEditing.cancel() { onEscape() }
            return
        }
        super.sendEvent(event)
    }

    /// The menu bar shows another app's menus, so the editing shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        let action: Selector?
        switch (flags, key) {
        case (.command, "c"): action = #selector(NSText.copy(_:))
        case (.command, "v"): action = #selector(NSText.paste(_:))
        case (.command, "x"): action = #selector(NSText.cut(_:))
        case (.command, "a"): action = #selector(NSText.selectAll(_:))
        case (.command, "z"): action = Selector(("undo:"))
        case ([.command, .shift], "z"): action = Selector(("redo:"))
        default: action = nil
        }
        guard let action else { return false }
        return NSApp.sendAction(action, to: nil, from: self)
    }
}
