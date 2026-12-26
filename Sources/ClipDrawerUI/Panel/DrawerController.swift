import AppKit
import Combine
import QuartzCore
import SwiftUI

func debugLog(_ format: String, _ arguments: CVarArg...) {
    let line = String(format: format, arguments: arguments) + "\n"
    let file = fopen("/tmp/clipdebug", "a"); fputs(line, file); fclose(file)
}

@MainActor
public final class DrawerState: ObservableObject {
    @Published var isOpen = false
    /// Grows by one at every opening, so views can reset a search or refresh the date.
    @Published var openings = 0
    public init(open: Bool = false) { isOpen = open }
}

@MainActor
public final class DrawerController {
    static let animation = 0.22

    private var openedAt: TimeInterval = 0
    /// When a click outside last closed it.
    private var closedByClickAt: TimeInterval = 0

    public let state = DrawerState()
    let panel = DrawerPanel()
    private let host: NSView
    private let model: AppModel
    private var trigger: ScrollTrigger?
    private var outsideClicks: Any?
    private var hiding: DispatchWorkItem?
    private var screen: NSScreen?
    private var subscriptions: Set<AnyCancellable> = []

    public init(model: AppModel) {
        self.model = model
        var resized: () -> Void = {}
        let host = NSHostingView(rootView: RootView(model: model, settings: model.settings, drawer: state) { resized() })
        host.sizingOptions = []
        self.host = host
        // The drawer slides inside this view, which cuts off what is still above the panel.
        let frame = NSView(frame: panel.contentLayoutRect)
        frame.wantsLayer = true
        frame.layer?.masksToBounds = true
        host.frame = frame.bounds
        host.autoresizingMask = [.width, .height]
        frame.addSubview(host)
        panel.contentView = frame
        resized = { [weak self] in self?.layout() }
        panel.onEscape = { [weak self] in self?.close() }
        model.closeDrawer = { [weak self] in self?.close() }
        model.settings.$theme.sink { [weak self] in self?.panel.appearance = $0.appearance }.store(in: &subscriptions)
    }

    public func start() {
        let trigger = ScrollTrigger { [weak self] screen in self?.open(on: screen) }
        trigger.start()
        self.trigger = trigger
        model.settings.$opensByScrolling.sink { [weak trigger] in trigger?.isEnabled = $0 }.store(in: &subscriptions)
        // The screen it is on may be gone or have a new size.
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.close() } }.store(in: &subscriptions)
    }

    public func toggle() {
        if state.isOpen { close(); return }
        let now = ProcessInfo.processInfo.systemUptime
        debugLog("DEBUG toggle now=%f closed=%f event=%@", now, closedByClickAt, NSApp.currentEvent.map { "\($0)" } ?? "nil")
        // The same click on the menu bar icon may already have closed it as a click outside. The two arrive
        // right after each other; the time in the event cannot tell, because the icon's action can come
        // while the current event is still an earlier one.
        if now - closedByClickAt < 0.15 { return }
        openUnderPointer()
    }

    public func openUnderPointer() {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? .main { open(on: screen) }
    }

    public func open(on screen: NSScreen) {
        guard !state.isOpen else { return }
        hiding?.cancel()
        self.screen = screen
        openedAt = ProcessInfo.processInfo.systemUptime
        layout()
        model.reload()
        model.promoteDueTodos()
        panel.acceptsKeyboard = true
        panel.makeKeyAndOrderFront(nil)
        state.openings += 1
        state.isOpen = true
        slide(opening: true)
        if outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                let clickedAt = event.timestamp
                MainActor.assumeIsolated {
                    // The click on the menu bar icon that opened the drawer can also arrive here, afterwards.
                    guard let self else { return }
                    debugLog("DEBUG outside at=%f opened=%f", clickedAt, self.openedAt)
                    guard clickedAt > self.openedAt else { return }
                    self.closedByClickAt = ProcessInfo.processInfo.systemUptime
                    self.close()
                }
            }
        }
    }

    public func close() {
        guard state.isOpen else { return }
        model.drawerWillClose()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        state.isOpen = false
        // Taking the panel off screen returns the keyboard to the user's app at once, so ⌘V
        // works right away; it comes back without the keyboard to finish the animation.
        panel.acceptsKeyboard = false
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        slide(opening: false)
        panel.ignoresMouseEvents = true
        let hide = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hiding = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.animation, execute: hide)
    }

    /// Core Animation only draws the movement: the drawer already stands in its final place. Moving it with
    /// a SwiftUI animation sometimes never started in a window just put on screen, and left it open but empty.
    private func slide(opening: Bool) {
        guard let layer = host.layer else { return }
        layer.removeAnimation(forKey: "slide")
        let hidden = panel.frame.height
        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = opening ? hidden : 0
        slide.toValue = opening ? 0 : hidden
        slide.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Self.animation
        slide.timingFunction = CAMediaTimingFunction(name: opening ? .easeOut : .easeIn)
        // Once closed it stays out of sight until the panel is taken off screen.
        slide.fillMode = .forwards
        slide.isRemovedOnCompletion = opening
        layer.add(slide, forKey: "slide")
    }

    private func layout() {
        guard let screen else { return }
        panel.ignoresMouseEvents = false
        panel.setFrame(Self.frame(screen: screen.frame, menuBar: Self.menuBarHeight(screen),
                                  height: model.settings.panelHeight), display: true)
    }

    static func menuBarHeight(_ screen: NSScreen) -> CGFloat {
        // In full screen the menu bar is hidden and visibleFrame reaches the top.
        max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, NSStatusBar.system.thickness)
    }

    static func frame(screen: NSRect, menuBar: CGFloat, height: Double) -> NSRect {
        let available = screen.height - menuBar
        let height = min(max(CGFloat(height), minHeight), available - 40)
        return NSRect(x: screen.minX, y: screen.maxY - menuBar - height, width: screen.width, height: height)
    }

    static let minHeight: CGFloat = 260
}
