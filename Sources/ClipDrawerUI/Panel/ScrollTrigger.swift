import AppKit

/// Opens the drawer when the pointer is at the very top of a screen and the user scrolls down.
@MainActor
final class ScrollTrigger {
    private var monitors: [Any] = []
    private let onTrigger: (NSScreen) -> Void
    var isEnabled = true

    init(onTrigger: @escaping (NSScreen) -> Void) { self.onTrigger = onTrigger }

    func start() {
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) { monitors.append(local) }
    }

    private func handle(_ event: NSEvent) {
        guard isEnabled, event.momentumPhase.isEmpty,
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
              Self.scrollsDown(deltaY: event.scrollingDeltaY, inverted: event.isDirectionInvertedFromDevice),
              let screen = Self.screenTouchedAtTop(by: NSEvent.mouseLocation, in: NSScreen.screens) else { return }
        onTrigger(screen)
    }

    /// Goes by how the fingers or wheel move, whichever way "natural scrolling" is set.
    static func scrollsDown(deltaY: CGFloat, inverted: Bool) -> Bool {
        inverted ? deltaY > 0 : deltaY < 0
    }

    static func isAtTop(_ point: NSPoint, of frame: NSRect) -> Bool {
        point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.maxY - 2 && point.y <= frame.maxY + 1
    }

    static func screenTouchedAtTop(by point: NSPoint, in screens: [NSScreen]) -> NSScreen? {
        screens.first { isAtTop(point, of: $0.frame) }
    }
}
