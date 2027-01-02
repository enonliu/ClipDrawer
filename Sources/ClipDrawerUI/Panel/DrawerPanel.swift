import AppKit

/// While a value is edited in place or a list is searched, Escape ends that and leaves the drawer open.
@MainActor
enum InlineEditing {
    /// The last one to begin is the first one to end.
    private static var open: [(id: UUID, isOnCanvas: Bool, cancel: () -> Void)] = []

    static func begin(_ id: UUID, cancel: @escaping () -> Void) {
        end(id)
        open.append((id, NSApp.keyWindow is BoardWindow, cancel))
    }

    /// `id` keeps a field that closes late from ending the edit of the next one.
    static func end(_ id: UUID) { open.removeAll { $0.id == id } }

    /// Escape in the drawer leaves a text on the canvas alone, and the other way round.
    static func cancel(onCanvas: Bool = false) -> Bool {
        guard let index = open.lastIndex(where: { $0.isOnCanvas == onCanvas }) else { return false }
        let edit = open.remove(at: index)
        edit.cancel()
        return true
    }
}

extension NSPanel {
    /// Only what is drawn in it shows, over every app and on every space, without taking the focus.
    convenience init(floating frame: NSRect, level: NSWindow.Level) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        // Panels otherwise stay hidden while another app is active, which is always the case here.
        hidesOnDeactivate = false
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }
}

/// Tells a swipe sideways from scrolling up and down, and counts it once.
struct SidewaysSwipe {
    static let distance: CGFloat = 50

    private var moved = CGSize.zero
    private var hasTurned = false
    private var lastWheel: TimeInterval = 0

    /// Whether this belongs to a swipe that has turned the page already, up to its last bit of momentum.
    func isOver(_ event: NSEvent) -> Bool { hasTurned && event.phase != .began && !(event.phase == [] && event.momentumPhase == []) }

    /// Nil leaves the event to the lists, 0 swallows it, and anything else turns the page.
    mutating func take(_ event: NSEvent) -> Int? {
        take(x: event.scrollingDeltaX, y: event.scrollingDeltaY, began: event.phase == .began,
             isWheel: event.phase == [] && event.momentumPhase == [], isMomentum: event.momentumPhase != [], at: event.timestamp)
    }

    mutating func take(x: CGFloat, y: CGFloat, began: Bool, isWheel: Bool, isMomentum: Bool, at time: TimeInterval) -> Int? {
        if isWheel {
            // A wheel that tilts, or one turned with ⇧ held. It sends single steps without an end.
            guard abs(x) > abs(y) else { return nil }
            defer { lastWheel = time }
            return time - lastWheel > 0.4 ? (x < 0 ? 1 : -1) : 0
        }
        if began { (moved, hasTurned) = (.zero, false) }
        if hasTurned { return 0 }
        guard !isMomentum else { return nil }
        moved.width += x
        moved.height += y
        guard abs(moved.width) > Self.distance, abs(moved.width) > 2 * abs(moved.height) else { return nil }
        hasTurned = true
        return moved.width < 0 ? 1 : -1
    }
}

/// Tells a swipe up, which closes the drawer, from scrolling a list.
struct UpwardSwipe {
    static let distance: CGFloat = 40

    private var moved: CGFloat = 0

    mutating func reset() { moved = 0 }

    /// `up` is how far the fingers moved up, whichever way "natural scrolling" is set. Returns true once it is far enough.
    mutating func take(up: CGFloat, sideways: CGFloat, began: Bool, isWheel: Bool) -> Bool {
        if began { moved = 0 }
        guard abs(up) > abs(sideways) else { return false }
        if up <= 0 { moved = 0; return false }
        // A wheel turns in single steps.
        if isWheel { return true }
        moved += up
        guard moved >= Self.distance else { return false }
        moved = 0
        return true
    }
}

/// Takes the keyboard without making ClipDrawer the active app, so after the drawer closes
/// ⌘V goes to the app the user was in.
class DrawerPanel: NSPanel {
    var onEscape: () -> Void = {}
    /// An arrow key or a swipe sideways: 1 for the page on the right, -1 for the one on the left.
    var onTurn: (Int) -> Void = { _ in }
    /// Keys for what is being edited, while nothing is typed. Returns false to let a key go on.
    var onKey: (NSEvent) -> Bool = { _ in false }
    /// ⌘Z when there is no typing to take back. Returns false when there is nothing to undo.
    var onUndo: () -> Bool = { false }
    /// Whether a click elsewhere takes the keyboard away from a text field.
    var leavesFields: () -> Bool = { true }
    private var swipe = SidewaysSwipe()
    /// Whether the mouse was last pressed on something to type in.
    private(set) static var pressedField = false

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
        switch event.type {
        case .keyDown:
            if !isTyping, event.modifierFlags.isDisjoint(with: [.command, .option, .control]), onKey(event) { return }
            if let step = [UInt16(123): -1, 124: 1][event.keyCode], !isTyping,
               event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty {
                onTurn(step)
                return
            }
        case .scrollWheel:
            if swipe.isOver(event) || !scrollsSideways(at: event.locationInWindow), let step = swipe.take(event) {
                if step != 0 { onTurn(step) }
                return
            }
        case .leftMouseDown:
            Self.pressedField = isField(at: event.locationInWindow)
            let field = (firstResponder as? NSText).flatMap { $0.isFieldEditor ? $0 : nil }
            super.sendEvent(event)
            // A click on a plain part of the drawer would otherwise leave the cursor blinking in the field.
            if let field, !Self.pressedField, firstResponder === field, leavesFields() { makeFirstResponder(nil) }
            return
        default: break
        }
        super.sendEvent(event)
    }

    /// The arrows belong to the text, unless there is none.
    private var isTyping: Bool {
        guard let text = firstResponder as? NSText else { return false }
        return !text.isFieldEditor || !text.string.isEmpty || (text as? NSTextView)?.hasMarkedText() == true
    }

    /// What was hit, and everything around it.
    private func views(at point: NSPoint) -> [NSView] {
        guard let contentView, let hit = contentView.hitTest(contentView.superview?.convert(point, from: nil) ?? point) else { return [] }
        return Array(sequence(first: hit, next: \.superview))
    }

    private func isField(at point: NSPoint) -> Bool { views(at: point).contains { $0 is NSTextField || $0 is NSText } }

    /// Whether a list there has more to show than fits.
    func scrollsUpAndDown(at point: NSPoint) -> Bool {
        views(at: point).contains { view in
            guard let scroll = view as? NSScrollView, let content = scroll.documentView else { return false }
            return content.frame.height > scroll.contentView.bounds.height + 1
        }
    }

    private func scrollsSideways(at point: NSPoint) -> Bool {
        views(at: point).contains { view in
            guard let scroll = view as? NSScrollView, let content = scroll.documentView else { return false }
            return content.frame.width > scroll.contentView.bounds.width + 1
        }
    }

    /// The menu bar shows another app's menus, so the editing shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        super.performKeyEquivalent(with: event) || undoes(event) || performEditing(event)
    }

    private func undoes(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
              event.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        if let text = firstResponder as? NSTextView, text.hasMarkedText() || text.undoManager?.canUndo == true { return false }
        return onUndo()
    }
}

extension NSWindow {
    /// ⌘C and the like, for windows that have no menu to do it.
    func performEditing(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        let action: Selector?
        switch (flags, key) {
        case (.command, "c"): action = #selector(NSText.copy(_:))
        case (.command, "v"): action = #selector(NSText.paste(_:))
        case ([.command, .shift], "v"), ([.command, .shift, .option], "v"): action = #selector(NSTextView.pasteAsPlainText(_:))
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
