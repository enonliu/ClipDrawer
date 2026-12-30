import AppKit
import ClipDrawerCore
import SwiftUI

extension View {
    /// Shows a picture larger on a card right next to the pointer, while that rests on its small version.
    /// The small one only gets a quiet edge meanwhile.
    func peek(_ url: URL?, radius: CGFloat? = nil) -> some View { modifier(Peek(url: url, radius: radius)) }
}

private struct Peek: ViewModifier {
    let url: URL?
    let radius: CGFloat?
    @State private var hasPointer = false

    func body(content: Content) -> some View {
        content
            .background {
                // Only there while it is needed, as with tips.
                if hasPointer, let url { PeekAnchor(url: url).accessibilityHidden(true).transition(.identity) }
            }
            .overlay {
                if let radius {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(DS.Palette.faintText, lineWidth: 1.5)
                        .opacity(hasPointer ? 1 : 0).animation(DS.Motion.hover, value: hasPointer).allowsHitTesting(false)
                }
            }
            .onHover { hasPointer = $0 }
    }
}

private struct PeekAnchor: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PeekAnchorView { PeekAnchorView(url: url) }
    func updateNSView(_ view: PeekAnchorView, context: Context) {}
    static func dismantleNSView(_ view: PeekAnchorView, coordinator: ()) { PicturePeek.shared.hide(from: view) }
}

/// Lies behind a small picture and knows where it is on the screen.
final class PeekAnchorView: NSView {
    let url: URL

    init(url: URL) {
        self.url = url
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func mouseMoved(with event: NSEvent) { PicturePeek.shared.follow(self) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { PicturePeek.shared.pointerEntered(self) } else { PicturePeek.shared.hide(from: self) }
    }

    /// Of the small picture, on the screen.
    var place: CGRect? { window.map { $0.convertToScreen(convert(bounds, to: nil)) } }
}

/// The one large picture on screen. Clicks go through it, and its memory goes with it.
@MainActor
final class PicturePeek {
    static let shared = PicturePeek()
    static let delay = 0.3
    /// Between the pointer and the large picture.
    nonisolated static let distance: CGFloat = 20
    /// Of the picture. With the edge of the card around it that makes 320 by 240.
    nonisolated static let largest = CGSize(width: 308, height: 228)
    nonisolated static let edge: CGFloat = 6

    private(set) var window: NSPanel?
    private weak var anchor: PeekAnchorView?
    private var pending: DispatchWorkItem?
    private var loading: Task<Void, Never>?
    private var monitor: Any?
    private var watch: Timer?
    /// Where the large picture may be, as long as the pointer is on this small one.
    private var room = CGRect.zero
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
        wait(isMovingOn ? 0.12 : Self.delay)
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
        show(anchor.url, small: place, on: screen, above: parent)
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

    func show(_ url: URL, small: CGRect, on screen: NSScreen, above parent: NSWindow) {
        let room = Self.room(small: small, screen: screen.frame), density = screen.backingScaleFactor
        self.room = room
        loading = Task { [weak self, weak parent] in
            let inner = CGSize(width: room.width - 2 * Self.edge, height: room.height - 2 * Self.edge)
            guard let found = await Thumbnails.shared.large(url, in: inner, density: density), !Task.isCancelled, let self, let parent else { return }
            self.present(found.image, isPart: found.isPart, frame: Self.frame(CGSize(width: found.size.width + 2 * Self.edge, height: found.size.height + 2 * Self.edge), in: room, pointer: NSEvent.mouseLocation), above: parent)
        }
    }

    /// It keeps its distance while the pointer moves on the small picture.
    func follow(_ view: PeekAnchorView) {
        guard anchor === view, let window else { return }
        window.setFrameOrigin(Self.frame(window.frame.size, in: room, pointer: NSEvent.mouseLocation).origin)
    }

    private func present(_ image: CGImage, isPart: Bool, frame: CGRect, above parent: NSWindow) {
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
        let view = PictureCard(image, note: isPart ? L("图片很长，只显示开头", "Only the beginning of a long picture") : nil)
        window.contentView = view
        self.window = window
        window.setFrame(frame, display: true)
        window.alphaValue = 0
        window.orderFrontRegardless()
        view.grow(fromLeft: frame.midX > NSEvent.mouseLocation.x)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            window.animator().alphaValue = 1
        }
    }

    // MARK: Where and how large

    /// Right of the pointer wherever it is on the small picture, or left of it at the right end of the screen.
    nonisolated static func room(small: CGRect, screen: CGRect) -> CGRect {
        let all = screen.insetBy(dx: 12, dy: 12)
        let right = CGRect(x: small.minX, y: all.minY, width: max(all.maxX - small.minX, 0), height: all.height)
        let left = CGRect(x: all.minX, y: all.minY, width: max(small.maxX - all.minX, 0), height: all.height)
        // As much as is left when the pointer is at the far edge.
        let taken = small.width + distance
        return right.width - taken >= min(320, left.width - taken) ? right.divided(atDistance: taken, from: .minXEdge).remainder
            : left.divided(atDistance: taken, from: .maxXEdge).remainder
    }

    /// Level with the pointer as far as the screen allows.
    nonisolated static func frame(_ size: CGSize, in room: CGRect, pointer: CGPoint) -> CGRect {
        let x = pointer.x < room.minX ? pointer.x + distance : pointer.x - distance - size.width
        let y = min(max(pointer.y - size.height / 2, room.minY), room.maxY - size.height)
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

private final class PictureCard: NSView {
    init(_ image: CGImage, note: String?) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(DS.Palette.popover).cgColor
        layer?.cornerRadius = DS.Radius.tile
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.gray.withAlphaComponent(0.3).cgColor
        let picture = LargePicture(image, note: note)
        picture.translatesAutoresizingMaskIntoConstraints = false
        addSubview(picture)
        let edge = PicturePeek.edge
        NSLayoutConstraint.activate([picture.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edge), picture.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edge),
                                     picture.topAnchor.constraint(equalTo: topAnchor, constant: edge), picture.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -edge)])
    }

    /// Opens from the side of the pointer.
    func grow(fromLeft: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer else { return }
        let anchor = CGPoint(x: fromLeft ? 0 : bounds.width, y: bounds.height / 2), scale: CGFloat = 0.96
        // Around that point, wherever AppKit keeps the anchor of the layer.
        let pivot = CGPoint(x: anchor.x - bounds.width * layer.anchorPoint.x, y: anchor.y - bounds.height * layer.anchorPoint.y)
        let small = CATransform3DConcat(CATransform3DMakeScale(scale, scale, 1), CATransform3DMakeTranslation(pivot.x * (1 - scale), pivot.y * (1 - scale), 0))
        let growth = CABasicAnimation(keyPath: "transform")
        growth.fromValue = NSValue(caTransform3D: small)
        growth.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        growth.duration = 0.24
        growth.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
        layer.add(growth, forKey: "grow")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

private final class LargePicture: NSView {
    init(_ image: CGImage, note: String?) {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contents = image
        layer?.contentsGravity = .resize
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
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
