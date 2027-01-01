import AppKit
import ClipDrawerCore
import Combine
import QuartzCore
import SwiftUI

public enum DrawerPage: Int, CaseIterable { case clipboard, focus }

@MainActor
public final class DrawerState: ObservableObject {
    @Published var isOpen = false
    /// Grows by one at every opening, so views can reset a search or refresh the date.
    @Published var openings = 0
    @Published package var page: DrawerPage
    /// Grows with every click on a part of the drawer that does nothing itself.
    @Published private(set) var clicksAside = 0
    /// A to-do being typed. It outlives the views, which are released while the drawer is closed.
    var todoDraft = ""
    /// The group of to-dos that is shown. Without one all of them are.
    @Published package var todoGroup: TodoGroup? = .today
    /// What is picked in the history, to be dragged out together.
    @Published package var picks = Picks()
    public init(open: Bool = false, page: DrawerPage = .clipboard) {
        self.page = page
        isOpen = open
    }

    /// Goes to the page beside this one, if there is one.
    func turn(_ step: Int) {
        if let next = DrawerPage(rawValue: page.rawValue + step) { page = next }
    }

    func clickAside() {
        // Fields handle their clicks themselves, but SwiftUI may count them here too.
        if !DrawerPanel.pressedField { clicksAside += 1 }
    }
}

@MainActor
public final class DrawerController {
    /// Closing is quicker than opening: nobody waits for it.
    static let closing = 0.24
    /// How long the closed drawer stays ready before its views and pictures are released.
    static let keepReady = 10.0

    private var openedAt: TimeInterval = 0
    /// When the click outside that last closed it was made.
    private var closingClick: TimeInterval = 0

    public let state = DrawerState()
    let panel = DrawerPanel()
    /// Only there while the drawer is open or was a moment ago.
    private(set) var host: NSHostingView<RootView?>?
    private var unloading: DispatchWorkItem?
    private var memoryPressure: (any DispatchSourceMemoryPressure)?
    private let model: AppModel
    private var trigger: ScrollTrigger?
    private var notchTrigger: NotchTrigger?
    /// Runs while something is dragged out of the drawer.
    private var dragTimer: Timer?
    private var closedAfterDrag = false
    /// Only while the drawer is open: clicks outside, swipes up, and Escape in another window of ClipDrawer.
    private var monitors: [Any] = []
    private var swipe = UpwardSwipe()
    /// The canvas or the settings, if one of them had the keyboard. It gets it back.
    private weak var windowBefore: NSWindow?
    private var hiding: DispatchWorkItem?
    private var screen: NSScreen?
    private var subscriptions: Set<AnyCancellable> = []

    public init(model: AppModel) {
        self.model = model
        // The drawer slides inside this view, which cuts off what is still above the panel.
        let frame = NSView(frame: panel.contentLayoutRect)
        frame.wantsLayer = true
        frame.layer?.masksToBounds = true
        panel.contentView = frame
        panel.onEscape = { [weak self] in
            guard let self else { return }
            // Hidden behind the other page or an editor, it is not what Escape is meant for.
            if state.picks.isOn, state.page == .clipboard, self.model.textEdit == nil, self.model.annotation == nil { state.picks.end() } else { close() }
        }
        panel.onTurn = { [weak self] step in if self?.model.annotation == nil { self?.state.turn(step) } }
        panel.onKey = { [weak self] event in
            self?.model.annotation?.handle(key: Int(event.keyCode), isFar: event.modifierFlags.contains(.shift), step: 1) ?? false
        }
        panel.onUndo = { [weak self] in
            guard let model = self?.model, model.undoable != nil else { return false }
            model.undo()
            return true
        }
        // The buttons beside a picture change the text being put on it.
        panel.leavesFields = { [weak self] in self?.model.annotation == nil }
        model.closeDrawer = { [weak self] in self?.close() }
        model.dragBegan = { [weak self] in self?.followDrag() }
        model.settings.$theme.sink { [weak self] in self?.panel.appearance = $0.appearance }.store(in: &subscriptions)
    }

    private func load() {
        unloading?.cancel()
        guard host == nil, let frame = panel.contentView else { return }
        let host = NSHostingView<RootView?>(rootView: RootView(model: model, settings: model.settings, drawer: state) { [weak self] in
            self?.layout()
        })
        host.sizingOptions = []
        host.frame = frame.bounds
        host.autoresizingMask = [.width, .height]
        frame.addSubview(host)
        self.host = host
    }

    /// The app spends nearly all its time closed, so then it keeps only its data.
    func unload() {
        guard !state.isOpen, let host else { return }
        // The app that gets what was dragged may still be asking for it.
        guard dragTimer == nil else { unloadLater(); return }
        hiding?.cancel()
        panel.orderOut(nil)
        // AppKit may hold on to the view itself for a while, so it is emptied first.
        host.rootView = nil
        host.removeFromSuperview()
        self.host = nil
        model.drawerWasUnloaded()
        // The window has buffers of its own size too. `layout` gives it back its size.
        panel.setFrame(NSRect(x: 0, y: 0, width: 1, height: 1), display: false)
        FreedMemory.returnSoon()
        // The small pictures make opening it again soon instant. After a while nobody is coming back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
            guard self?.host == nil else { return }
            Task { await Thumbnails.shared.clear() }
        }
    }

    private func unloadLater() {
        unloading?.cancel()
        let unload = DispatchWorkItem { [weak self] in self?.unload() }
        unloading = unload
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.keepReady, execute: unload)
    }

    public func start() {
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.unload() }
            Task { await Thumbnails.shared.clear() }
        }
        pressure.activate()
        memoryPressure = pressure
        let trigger = ScrollTrigger { [weak self] screen in self?.open(on: screen) }
        trigger.start()
        self.trigger = trigger
        model.settings.$opensByScrolling.sink { [weak trigger] in trigger?.isEnabled = $0 }.store(in: &subscriptions)
        let notch = NotchTrigger { [weak self] screen in self?.open(on: screen) }
        notch.start()
        notchTrigger = notch
        model.settings.$opensAtNotch.sink { [weak notch] in notch?.isEnabled = $0 }.store(in: &subscriptions)
        // The screen it is on may be gone or have a new size.
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.close() } }.store(in: &subscriptions)
    }

    public func toggle() {
        if state.isOpen { close(); return }
        // The same click on the menu bar icon may already have closed it as a click outside.
        if let event = NSApp.currentEvent, abs(event.timestamp - closingClick) < 0.1 { return }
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
        load()
        layout()
        model.reload()
        model.promoteDueTodos()
        windowBefore = NSApp.isActive ? NSApp.keyWindow.flatMap { $0 === panel ? nil : $0 } : nil
        panel.alphaValue = 1
        panel.acceptsKeyboard = true
        panel.makeKeyAndOrderFront(nil)
        // After a drag that no app took, what was picked is still there for another try.
        if !closedAfterDrag { state.picks.end() }
        closedAfterDrag = false
        state.openings += 1
        state.isOpen = true
        slide(opening: true)
        watch()
    }

    private func watch() {
        guard monitors.isEmpty else { return }
        swipe.reset()
        // In other apps.
        let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let clickedAt = event.timestamp
            MainActor.assumeIsolated {
                // The click on the menu bar icon that opened the drawer can also arrive here, afterwards.
                guard let self, clickedAt > self.openedAt else { return }
                self.closingClick = clickedAt
                self.close()
            }
        }
        // The pointer may be over the menu bar.
        let scrolls = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { _ = self?.scrolled(event, at: NSEvent.mouseLocation) }
        }
        // In ClipDrawer itself, whose clicks and keys do not count as another app's.
        let own = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
        monitors = [clicks, scrolls, own].compactMap { $0 }
    }

    /// Whether an event for one of ClipDrawer's windows is used up by closing the drawer.
    func takes(_ event: NSEvent) -> Bool {
        guard state.isOpen else { return false }
        if event.type == .scrollWheel { return scrolled(event, at: NSEvent.mouseLocation) }
        // Not the popovers, menus and questions that belong to the drawer.
        guard let window = event.window, window !== panel, window is PinPanel || window.styleMask.contains(.titled),
              NSApp.modalWindow == nil, window.sheetParent == nil, window.attachedSheet == nil else { return false }
        switch event.type {
        case .keyDown where event.keyCode != 53: return false
        // It only closes the drawer. On the canvas it could otherwise leave a mark.
        default: close(); return true
        }
    }

    /// Closes after a swipe up over the menu bar, or over a part of the drawer that has nothing to scroll.
    private func scrolled(_ event: NSEvent, at point: NSPoint) -> Bool {
        guard state.isOpen, event.momentumPhase.isEmpty, model.annotation == nil, let screen, NSMouseInRect(point, screen.frame, false) else { return false }
        let isAbove = point.y >= panel.frame.maxY
        guard isAbove || event.window === panel && !panel.scrollsUpAndDown(at: event.locationInWindow) else { swipe.reset(); return false }
        let up = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        guard swipe.take(up: up, sideways: event.scrollingDeltaX, began: event.phase == .began, isWheel: event.phase.isEmpty),
              // The wheel may spring back after the turn that opened it.
              event.timestamp - openedAt > 0.3 else { return false }
        close()
        return true
    }

    public func close() {
        guard state.isOpen else { return }
        TipBubble.shared.hide()
        PicturePeek.shared.hide()
        model.drawerWillClose()
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        state.isOpen = false
        // Taking the panel off screen returns the keyboard to the user's app at once, so ⌘V
        // works right away; it comes back without the keyboard to finish the animation.
        panel.acceptsKeyboard = false
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        if NSApp.isActive, let window = windowBefore, window.isVisible, !window.isKeyWindow { window.makeKey() }
        windowBefore = nil
        slide(opening: false)
        panel.ignoresMouseEvents = true
        let hide = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hiding = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.closing, execute: hide)
        unloadLater()
    }

    // MARK: Dragging out

    private func followDrag() {
        dragTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dragMoved(to: NSEvent.mouseLocation, isPressed: NSEvent.pressedMouseButtons & 1 != 0)
            }
        }
        // Also while AppKit is busy with the drag.
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    /// Once the pointer leaves the drawer with something, the drawer gets out of the way of what it covers.
    /// It closes only after the drop, because the drag comes from its window.
    func dragMoved(to point: NSPoint, isPressed: Bool) {
        if !isPressed {
            dragTimer?.invalidate()
            dragTimer = nil
            if panel.alphaValue == 0 {
                closedAfterDrag = true
                close()
            }
        } else if state.isOpen, let screen, point.y < panel.frame.minY || !NSMouseInRect(point, screen.frame, false) {
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
        }
    }

    /// Core Animation only draws the movement: the drawer already stands in its final place. Moving it with
    /// a SwiftUI animation sometimes never started in a window just put on screen, and left it open but empty.
    private func slide(opening: Bool) {
        guard let layer = host?.layer else { return }
        layer.removeAnimation(forKey: "slide")
        let hidden = panel.frame.height, curve = DS.Motion.curve
        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = opening ? hidden : 0
        slide.toValue = opening ? 0 : hidden
        slide.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : opening ? DS.Motion.drop : Self.closing
        slide.timingFunction = opening ? CAMediaTimingFunction(controlPoints: Float(curve.x1), Float(curve.y1), Float(curve.x2), Float(curve.y2)) : CAMediaTimingFunction(name: .easeIn)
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
