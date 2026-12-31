import AppKit
import Combine

/// Opens the drawer when the pointer rests on the camera housing: the notch of a MacBook, or its Dynamic Island.
/// Apple's island reacts to clicks, not to the pointer resting on it, so a click there is left to it.
@MainActor
final class NotchTrigger {
    struct Area {
        let rect: NSRect
        let screen: NSScreen
    }

    /// Long enough to pass over it on the way to a menu, or to aim at the island and click.
    static let rest = 0.4

    private let onTrigger: (NSScreen) -> Void
    private let areas: @MainActor () -> [Area]
    /// Asking for the screens takes far longer than comparing a point, and this is needed whenever the pointer moves.
    private lazy var known = areas()
    private let pointer: () -> NSPoint
    private var monitors: [Any] = []
    private var pending: DispatchWorkItem?
    /// Already opened or clicked: the pointer has to leave before it counts again.
    private var isDone = false
    private var subscription: AnyCancellable?
    var isEnabled = true { didSet { update() } }

    init(areas: @escaping @MainActor () -> [Area] = NotchTrigger.current, pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
         onTrigger: @escaping (NSScreen) -> Void) {
        self.areas = areas
        self.pointer = pointer
        self.onTrigger = onTrigger
    }

    func start() {
        subscription = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        update()
    }

    /// Follows the pointer only on a Mac that has such an area.
    private func update() {
        pending?.cancel()
        pending = nil
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        known = areas()
        guard subscription != nil, isEnabled, !known.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            let clicked = event.type != .mouseMoved
            MainActor.assumeIsolated { self?.pointerChanged(clicked: clicked) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            let clicked = event.type != .mouseMoved
            MainActor.assumeIsolated { self?.pointerChanged(clicked: clicked) }
            return event
        }) { monitors.append(local) }
    }

    func pointerChanged(clicked: Bool = false) {
        guard touched() != nil else {
            pending?.cancel()
            pending = nil
            isDone = false
            return
        }
        if clicked {
            pending?.cancel()
            pending = nil
            isDone = true
        }
        guard !isDone, pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pending = nil
                guard let area = self.touched() else { return }
                self.isDone = true
                // Something is being dragged across.
                if NSEvent.pressedMouseButtons == 0 { self.onTrigger(area.screen) }
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: work)
    }

    private func touched() -> Area? {
        let point = pointer()
        // The topmost position lies on the edge of the rectangle, which `contains` leaves out.
        return known.first { $0.rect.insetBy(dx: 0, dy: -1).contains(point) }
    }

    static var isAvailable: Bool { !current().isEmpty }

    static func current() -> [Area] {
        NSScreen.screens.compactMap { screen in
            housing(top: screen.safeAreaInsets.top, frame: screen.frame, left: screen.auxiliaryTopLeftArea,
                    right: screen.auxiliaryTopRightArea).map { Area(rect: $0, screen: screen) }
        }
    }

    /// macOS gives the free areas on both sides; the housing is what lies between them.
    static func housing(top: CGFloat, frame: NSRect, left: NSRect?, right: NSRect?) -> NSRect? {
        guard top > 0, let left, let right, right.minX > left.maxX else { return nil }
        return NSRect(x: left.maxX, y: frame.maxY - top, width: right.minX - left.maxX, height: top)
    }
}
