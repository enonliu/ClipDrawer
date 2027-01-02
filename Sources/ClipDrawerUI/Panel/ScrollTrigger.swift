import AppKit
import Combine

/// Opens the drawer when the pointer is at the very top of a screen and the user scrolls down.
@MainActor
final class ScrollTrigger {
    private var monitors: [Any] = []
    private let onTrigger: (NSScreen) -> Void
    /// Asking for the screens takes far longer than comparing a point, and this is needed for every step of a scroll.
    private var screens: [(screen: NSScreen, frame: NSRect)] = []
    private var subscription: AnyCancellable?
    var isEnabled = true

    init(onTrigger: @escaping (NSScreen) -> Void) { self.onTrigger = onTrigger }

    func start() {
        subscription = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.findScreens() } }
        findScreens()
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) { monitors.append(local) }
    }

    private func findScreens() { screens = NSScreen.screens.map { ($0, $0.frame) } }

    private func handle(_ event: NSEvent) {
        guard isEnabled, event.momentumPhase.isEmpty,
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
              Self.scrollsDown(deltaY: event.scrollingDeltaY, inverted: event.isDirectionInvertedFromDevice),
              case let pointer = NSEvent.mouseLocation,
              let touched = screens.first(where: { Self.isAtTop(pointer, of: $0.frame) }) else { return }
        onTrigger(touched.screen)
    }

    /// Goes by how the fingers or wheel move, whichever way "natural scrolling" is set.
    static func scrollsDown(deltaY: CGFloat, inverted: Bool) -> Bool {
        inverted ? deltaY > 0 : deltaY < 0
    }

    static func isAtTop(_ point: NSPoint, of frame: NSRect) -> Bool {
        point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.maxY - 2 && point.y <= frame.maxY + 1
    }
}
