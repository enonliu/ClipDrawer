import AppKit
import ClipDrawerCore
import SwiftUI

extension View {
    /// Shows a picture large while the pointer rests on its small version. What is beside it, from `lead` points before it
    /// and `width` points wide, stays free: other rows and buttons are there.
    /// Without a width, all of the scrolling list it is in stays free.
    func peek(_ url: URL?, lead: CGFloat = 0, width: CGFloat? = nil) -> some View { modifier(Peek(url: url, lead: lead, width: width)) }
}

private struct Peek: ViewModifier {
    let url: URL?
    let lead: CGFloat, width: CGFloat?
    @State private var hasPointer = false

    func body(content: Content) -> some View {
        content
            .background {
                // Only there while it is needed, as with tips.
                if hasPointer, let url { PeekAnchor(url: url, lead: lead, width: width).accessibilityHidden(true).transition(.identity) }
            }
            .onHover { hasPointer = $0 }
    }
}

private struct PeekAnchor: NSViewRepresentable {
    let url: URL
    let lead: CGFloat, width: CGFloat?

    func makeNSView(context: Context) -> PeekAnchorView { PeekAnchorView(url: url, lead: lead, width: width) }
    func updateNSView(_ view: PeekAnchorView, context: Context) {}
    static func dismantleNSView(_ view: PeekAnchorView, coordinator: ()) { PicturePeek.shared.hide(from: view) }
}

/// Lies behind a small picture and knows where it is on the screen.
final class PeekAnchorView: NSView {
    let url: URL
    let lead: CGFloat, width: CGFloat?

    init(url: URL, lead: CGFloat, width: CGFloat?) {
        (self.url, self.lead, self.width) = (url, lead, width)
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { PicturePeek.shared.pointerEntered(self) } else { PicturePeek.shared.hide(from: self) }
    }

    /// What the large picture must not cover, on the screen.
    var free: CGRect? {
        guard let window, let place else { return nil }
        if let width { return CGRect(x: place.minX - lead, y: place.minY, width: width, height: place.height) }
        guard let list = enclosingScrollView else { return place }
        let area = window.convertToScreen(list.convert(list.bounds, to: nil))
        return CGRect(x: min(area.minX, place.minX), y: place.minY, width: max(area.maxX, place.maxX) - min(area.minX, place.minX), height: place.height)
    }

    /// Of the small picture, on the screen.
    var place: CGRect? { window.map { $0.convertToScreen(convert(bounds, to: nil)) } }
}

/// The one large picture on screen. Clicks go through it, and its memory goes with it.
@MainActor
final class PicturePeek {
    static let shared = PicturePeek()
    static let delay = 0.4
    nonisolated static let largest = CGSize(width: 900, height: 700)

    private(set) var window: NSPanel?
    private weak var anchor: PeekAnchorView?
    private var pending: DispatchWorkItem?
    private var loading: Task<Void, Never>?
    private var monitor: Any?
    private var watch: Timer?
    private var hiddenAt: TimeInterval = 0

    func pointerEntered(_ view: PeekAnchorView) {
        // Going down a list, the next one comes sooner.
        let isMovingOn = window != nil || ProcessInfo.processInfo.systemUptime - hiddenAt < 0.3
        hide()
        anchor = view
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { event in
            MainActor.assumeIsolated {
                // While a list scrolls, pictures only pass under the pointer.
                if event.type == .scrollWheel { PicturePeek.shared.wait(PicturePeek.delay) } else { PicturePeek.shared.hide() }
            }
            return event
        }
        wait(isMovingOn ? 0.15 : Self.delay)
    }

    private func wait(_ delay: TimeInterval) {
        takeAway()
        let show = DispatchWorkItem { [weak self] in self?.load() }
        pending = show
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: show)
    }

    /// Does nothing when the pointer is already on another picture.
    func hide(from view: PeekAnchorView) {
        if anchor === view { hide() }
    }

    func hide() {
        takeAway()
        anchor = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func takeAway() {
        pending?.cancel()
        pending = nil
        loading?.cancel()
        loading = nil
        watch?.invalidate()
        watch = nil
        guard let window else { return }
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
        hiddenAt = ProcessInfo.processInfo.systemUptime
        FreedMemory.returnSoon()
    }

    private func load() {
        guard let anchor, let place = anchor.place, let parent = anchor.window, parent.isVisible, let screen = parent.screen ?? .main,
              // Rows also move under a pointer that rests.
              place.contains(NSEvent.mouseLocation) else { return }
        show(anchor.url, beside: anchor.free ?? place, small: place, on: screen, above: parent)
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { PicturePeek.shared.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    /// The pointer is not always reported as gone, for example when the drawer closes.
    private func check() {
        guard let anchor, let place = anchor.place, anchor.window?.isVisible == true, place.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) else {
            return hide()
        }
    }

    func show(_ url: URL, beside: CGRect, small: CGRect, on screen: NSScreen, above parent: NSWindow) {
        let room = Self.room(beside: beside, small: small, screen: screen.frame), density = screen.backingScaleFactor
        loading = Task { [weak self, weak parent] in
            guard let found = await Thumbnails.shared.large(url, in: room.size, density: density), !Task.isCancelled, let self, let parent else { return }
            self.present(found.image, size: found.size, isPart: found.isPart, frame: Self.frame(found.size, in: room, beside: beside), from: small, above: parent)
        }
    }

    private func present(_ image: CGImage, size: CGSize, isPart: Bool, frame: CGRect, from small: CGRect, above parent: NSWindow) {
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = NSWindow.Level(parent.level.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.appearance = parent.effectiveAppearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.hasShadow = true
        let view = LargePicture(image, note: isPart ? L("图片很长，只显示开头", "Only the beginning of a long picture") : nil)
        window.contentView = view
        self.window = window
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            return
        }
        // Out of the small one.
        let start = CGRect(x: frame.minX + (small.midX - frame.midX) * 0.06 + frame.width * 0.03, y: frame.minY + (small.midY - frame.midY) * 0.06 + frame.height * 0.03,
                           width: frame.width * 0.94, height: frame.height * 0.94)
        window.setFrame(start, display: true)
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrame(frame, display: true)
        }
    }

    // MARK: Where and how large

    /// Right or left of the list where that leaves enough, or else under or over the row, beside the small pictures.
    static func room(beside: CGRect, small: CGRect, screen: CGRect) -> CGRect {
        let gap: CGFloat = 12, all = screen.insetBy(dx: gap, dy: gap)
        let right = CGRect(x: beside.maxX + gap, y: all.minY, width: max(all.maxX - beside.maxX - gap, 0), height: all.height)
        let left = CGRect(x: all.minX, y: all.minY, width: max(beside.minX - gap - all.minX, 0), height: all.height)
        if let side = [right, left].first(where: { $0.width >= 480 }) { return side }
        // At the right end of a wide list it moves back to the left until it has enough.
        let x = max(min(small.maxX + gap, all.maxX - 600), all.minX), width = all.maxX - x
        let under = CGRect(x: x, y: all.minY, width: width, height: max(beside.minY - gap - all.minY, 0))
        let over = CGRect(x: x, y: beside.maxY + gap, width: width, height: max(all.maxY - beside.maxY - gap, 0))
        return under.height >= over.height ? under : over
    }

    /// Next to the list, level with the row as far as the screen allows.
    static func frame(_ size: CGSize, in room: CGRect, beside: CGRect) -> CGRect {
        let x = room.midX < beside.minX ? room.maxX - size.width : room.minX
        let y = min(max(beside.midY - size.height / 2, room.minY), room.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width.rounded(), height: size.height.rounded())
    }

    /// In points. A small picture is enlarged, but no more than four times. Of a very long one only the beginning is shown,
    /// because all of it would be too narrow to tell anything.
    nonisolated static func fit(_ pixels: CGSize, in room: CGSize) -> (size: CGSize, zoom: CGFloat, isPart: Bool) {
        let most = CGSize(width: min(room.width, largest.width), height: min(room.height, largest.height))
        let whole = min(most.width / pixels.width, most.height / pixels.height)
        let zoom = min(whole, max(1, min(4, 280 / max(pixels.width, pixels.height))))
        let readable = min(420, most.width) / pixels.width, shallow = min(200, most.height) / pixels.height
        if pixels.height > 2.5 * pixels.width, zoom < min(readable, 1) {
            let zoom = min(readable, 1)
            return (CGSize(width: pixels.width * zoom, height: min(pixels.height * zoom, most.height)), zoom, true)
        }
        if pixels.width > 6 * pixels.height, zoom < min(shallow, 1) {
            let zoom = min(shallow, 1)
            return (CGSize(width: min(pixels.width * zoom, most.width), height: pixels.height * zoom), zoom, true)
        }
        return (CGSize(width: pixels.width * zoom, height: pixels.height * zoom), zoom, false)
    }
}

private final class LargePicture: NSView {
    init(_ image: CGImage, note: String?) {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contents = image
        layer?.contentsGravity = .resize
        layer?.cornerRadius = DS.Radius.row
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.gray.withAlphaComponent(0.4).cgColor
        // Behind transparent pictures.
        layer?.backgroundColor = NSColor(DS.Palette.panel).cgColor
        guard let note else { return }
        let label = NSHostingView(rootView: Text(note).font(DS.Typeface.caption).foregroundStyle(.white).fixedSize()
            .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.xs).background(.black.opacity(0.75), in: Capsule()))
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: centerXAnchor), label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -DS.Space.m)])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
