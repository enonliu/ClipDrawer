import AppKit
import SwiftUI

extension View {
    /// Names a control in a small bubble while the pointer rests on it. Tooltips made with `help` do not
    /// show in the drawer, because ClipDrawer is not the active app while it is open.
    func tip(_ text: String) -> some View { modifier(Tip(text: text)) }
}

private struct Tip: ViewModifier {
    let text: String
    @State private var hasPointer = false
    @Environment(\.showsHover) private var showsHover

    func body(content: Content) -> some View {
        content
            .background {
                // Only there while it is needed: long lists have a button in every row.
                if hasPointer || showsHover {
                    TipAnchor(text: text, hasPointer: hasPointer).accessibilityHidden(true).transition(.identity)
                }
            }
            .onHover { hasPointer = $0 }
    }
}

private struct TipAnchor: NSViewRepresentable {
    let text: String
    let hasPointer: Bool

    func makeNSView(context: Context) -> TipAnchorView { TipAnchorView() }

    func updateNSView(_ view: TipAnchorView, context: Context) {
        view.text = text
        view.hasPointer = hasPointer
    }
}

/// Lies behind a control and knows where it is on the screen.
final class TipAnchorView: NSView {
    var text = ""
    var hasPointer = false { didSet { if hasPointer != oldValue { update() } } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// A row's buttons can disappear without the pointer being reported as gone.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        update()
    }

    private func update() {
        if hasPointer && window != nil { TipBubble.shared.pointerEntered(self) } else { TipBubble.shared.hide(from: self) }
    }
}

/// The one bubble on screen. It has a window of its own, so that columns and the drawer's edge do not cut it off.
@MainActor
final class TipBubble {
    static let shared = TipBubble()
    static let delay = 0.45

    private(set) var window: NSPanel?
    private weak var anchor: TipAnchorView?
    private var pending: DispatchWorkItem?
    private var monitor: Any?
    private var hiddenAt: TimeInterval = 0

    func pointerEntered(_ view: TipAnchorView) {
        // Going along a row of buttons, the next name comes at once.
        let isMovingOn = window != nil || ProcessInfo.processInfo.systemUptime - hiddenAt < 0.3
        hide()
        anchor = view
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { event in
            MainActor.assumeIsolated { TipBubble.shared.hide() }
            return event
        }
        let show = DispatchWorkItem { [weak self] in self?.show() }
        pending = show
        DispatchQueue.main.asyncAfter(deadline: .now() + (isMovingOn ? 0.05 : Self.delay), execute: show)
    }

    /// Does nothing when the pointer is already on another control.
    func hide(from view: TipAnchorView) {
        if anchor === view { hide() }
    }

    func hide() {
        pending?.cancel()
        pending = nil
        anchor = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard let window else { return }
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
        hiddenAt = ProcessInfo.processInfo.systemUptime
    }

    private func show() {
        guard let anchor, let parent = anchor.window, parent.isVisible, let screen = parent.screen ?? .main else { return }
        let content = NSHostingView(rootView: TipLabel(text: anchor.text))
        let place = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let frame = Self.frame(size: content.fittingSize, anchor: place, screen: screen.frame)
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Panels otherwise stay hidden while another app is active, which is always the case here.
        window.hidesOnDeactivate = false
        window.level = NSWindow.Level(parent.level.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.appearance = anchor.effectiveAppearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.contentView = content
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
        self.window = window
    }

    /// Centered below the control, or above it at the bottom of the screen.
    static func frame(size: CGSize, anchor: CGRect, screen: CGRect) -> CGRect {
        let gap: CGFloat = 5, margin: CGFloat = 4
        var y = anchor.minY - gap - size.height
        if y < screen.minY + margin { y = anchor.maxY + gap }
        let x = max(screen.minX + margin, min(anchor.midX - size.width / 2, screen.maxX - margin - size.width))
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width.rounded(.up), height: size.height.rounded(.up))
    }
}

private struct TipLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(DS.Palette.toastText)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(DS.Palette.toast, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Shows a tip without a pointer, for the interface snapshots. The view needs `showsHover`.
public enum TipPreview {
    @MainActor
    public static func show(_ text: String, in window: NSWindow) {
        if let anchor = window.contentView.flatMap({ find(text, in: $0) }) { TipBubble.shared.pointerEntered(anchor) }
    }

    @MainActor
    private static func find(_ text: String, in view: NSView) -> TipAnchorView? {
        if let anchor = view as? TipAnchorView, anchor.text == text { return anchor }
        for child in view.subviews {
            if let anchor = find(text, in: child) { return anchor }
        }
        return nil
    }

    /// Where the tip is, measured from the bottom left of the main screen. Nil when there is none.
    @MainActor public static var frame: NSRect? { TipBubble.shared.window?.frame }

    @MainActor public static func hide() { TipBubble.shared.hide() }
}
