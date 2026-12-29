import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import SwiftUI

/// The part of a screen chosen for a screenshot, in points from the screen's top left corner.
enum Selection {
    enum Grip: CaseIterable {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

        /// Where it sits on the frame, from 0 to 1.
        var unit: CGPoint {
            switch self {
            case .topLeft: return CGPoint(x: 0, y: 0)
            case .top: return CGPoint(x: 0.5, y: 0)
            case .topRight: return CGPoint(x: 1, y: 0)
            case .left: return CGPoint(x: 0, y: 0.5)
            case .right: return CGPoint(x: 1, y: 0.5)
            case .bottomLeft: return CGPoint(x: 0, y: 1)
            case .bottom: return CGPoint(x: 0.5, y: 1)
            case .bottomRight: return CGPoint(x: 1, y: 1)
            }
        }

        var position: FrameResizePosition {
            switch self {
            case .topLeft: return .topLeading
            case .top: return .top
            case .topRight: return .topTrailing
            case .left: return .leading
            case .right: return .trailing
            case .bottomLeft: return .bottomLeading
            case .bottom: return .bottom
            case .bottomRight: return .bottomTrailing
            }
        }

        func point(in rect: CGRect) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * unit.x, y: rect.minY + rect.height * unit.y)
        }
    }

    static let reach: CGFloat = 7

    /// The corner or edge near a point. The whole edge can be dragged, not only its middle.
    static func grip(at point: CGPoint, of rect: CGRect) -> Grip? {
        guard rect.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        // On a small selection the nearer side wins.
        let left = abs(point.x - rect.minX), right = abs(point.x - rect.maxX)
        let top = abs(point.y - rect.minY), bottom = abs(point.y - rect.maxY)
        let x: CGFloat = min(left, right) > reach ? 0.5 : left < right ? 0 : 1
        let y: CGFloat = min(top, bottom) > reach ? 0.5 : top < bottom ? 0 : 1
        return Grip.allCases.first { $0.unit == CGPoint(x: x, y: y) }
    }

    /// Dragging an edge past the opposite one turns the selection over.
    static func resized(_ rect: CGRect, _ grip: Grip, to point: CGPoint, in bounds: CGSize) -> CGRect {
        let point = clamped(point, in: bounds)
        var from = CGPoint(x: rect.minX, y: rect.minY), to = CGPoint(x: rect.maxX, y: rect.maxY)
        if grip.unit.x == 0 { from.x = point.x } else if grip.unit.x == 1 { to.x = point.x }
        if grip.unit.y == 0 { from.y = point.y } else if grip.unit.y == 1 { to.y = point.y }
        return between(from, to)
    }

    static func moved(_ rect: CGRect, by offset: CGSize, in bounds: CGSize) -> CGRect {
        CGRect(x: min(max(rect.minX + offset.width, 0), bounds.width - rect.width),
               y: min(max(rect.minY + offset.height, 0), bounds.height - rect.height), width: rect.width, height: rect.height)
    }

    static func between(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func clamped(_ point: CGPoint, in bounds: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), bounds.width), y: min(max(point.y, 0), bounds.height))
    }

    /// Moves the edges onto whole points, which are whole pixels at either scale.
    static func aligned(_ rect: CGRect) -> CGRect {
        between(CGPoint(x: rect.minX.rounded(), y: rect.minY.rounded()), CGPoint(x: rect.maxX.rounded(), y: rect.maxY.rounded()))
    }

    /// Moves the edges onto whole pixels.
    static func aligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
        let pixels = aligned(rect.applying(CGAffineTransform(scaleX: scale, y: scale)))
        return pixels.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }

    /// Where the far corner has to be for a square, as with ⇧ held.
    static func square(from start: CGPoint, to point: CGPoint, in bounds: CGSize) -> CGPoint {
        let point = clamped(point, in: bounds), x = point.x - start.x, y = point.y - start.y
        // The longer side counts, as far as there is room.
        let room = min(x < 0 ? start.x : bounds.width - start.x, y < 0 ? start.y : bounds.height - start.y)
        let side = min(max(abs(x), abs(y)), room)
        return CGPoint(x: start.x + (x < 0 ? -side : side), y: start.y + (y < 0 ? -side : side))
    }

    /// The right and bottom edges moved, but never past the others or off the screen.
    static func grown(_ rect: CGRect, by offset: CGSize, in bounds: CGSize) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY, width: min(max(rect.width + offset.width, 4), bounds.width - rect.minX),
               height: min(max(rect.height + offset.height, 4), bounds.height - rect.minY))
    }

    /// Where the toolbar goes: under the selection, above it when there is no room, or else inside it.
    static func toolbarOrigin(for rect: CGRect, size: CGSize, in bounds: CGSize) -> CGPoint {
        let gap: CGFloat = 10
        let x = min(max(rect.maxX - size.width, gap), max(bounds.width - size.width - gap, gap))
        if rect.maxY + gap + size.height <= bounds.height - gap { return CGPoint(x: x, y: rect.maxY + gap) }
        if rect.minY - gap - size.height >= gap { return CGPoint(x: x, y: rect.minY - gap - size.height) }
        return CGPoint(x: x, y: min(rect.maxY, bounds.height) - gap - size.height)
    }

    /// Where the size of the picture is written: above the selection, or inside it where there is no room or the toolbar is.
    static func labelOrigin(for rect: CGRect, toolbar: CGRect) -> CGPoint {
        let above = CGRect(x: rect.minX + 4, y: rect.minY - 22, width: 100, height: 18)
        return rect.minY < 24 || toolbar.intersects(above) ? CGPoint(x: above.minX, y: rect.minY + 6) : above.origin
    }
}

/// One screen while a screenshot is being made: its frozen picture, the selection and the marks.
@MainActor
final class CaptureSession: ObservableObject {
    enum Action { case scroll, save, pin, share, cancel, done, combine, read, later, reopen }

    private enum Dragging {
        case new(CGPoint), move(CGRect, CGPoint), resize(CGRect, Selection.Grip)
        case mark
        /// Marks are there already, so a new selection would lose them.
        case nothing
    }

    /// The screen in points.
    let bounds: CGSize
    let scale: CGFloat
    /// Front to back, in the same measure as the selection.
    let windows: [CGRect]
    @Published private(set) var selection: CGRect?
    /// The window under the mouse, which a click would select.
    @Published private(set) var highlighted: CGRect?
    /// nil while the selection itself is dragged around.
    @Published private(set) var tool: Mark.Tool?
    /// The page under the selection is live and being scrolled.
    @Published private(set) var isScrolling = false
    @Published private(set) var isDragging = false
    /// Saves a Retina screen with one pixel per point instead of two. Every screenshot starts sharp.
    @Published var isSingleScale = false {
        // Half a point would be half a pixel then.
        didSet { if isSingleScale, let selection { self.selection = Selection.aligned(selection) } }
    }
    /// The text in the selection is being looked for.
    @Published private(set) var isReading = false
    /// Said in the selection, or below the toolbar when that is too small.
    @Published private(set) var message: String?
    var saysInSelection: Bool { selection.map { $0.width >= 220 && $0.height >= 56 } ?? false }
    /// There is an earlier screenshot whose marks can still be changed.
    var canReopen = false
    /// The next picture goes on the canvas that is open, and not to the clipboard.
    let isForBoard: Bool
    let pointer: CapturePointer
    /// The ruler measures up and down instead of across.
    @Published private(set) var measuresDown = false
    /// What was selected last time on this screen.
    var lastArea: CGRect?
    /// Also holds the frozen picture of the screen.
    let annotation: AnnotationSession
    /// A click chose the selection. It may fill the screen and leave nowhere else to drag, so dragging in it starts a new one.
    private var isPicked = false
    private var dragging: Dragging?
    private var hasMoved = false
    /// Where the crosshair was when the mouse button went down.
    private var anchor: CGPoint?
    /// Whether it had been placed more exactly than the mouse can.
    private var isAnchorFine = false
    /// The key that is held. The A of the shortcut may still be down when the screen freezes, and repeats without ever being pressed here.
    private var heldKey: Int?
    private static let clickReach: CGFloat = 4

    /// Called when a selection starts here, so that other screens drop theirs.
    var onSelect: () -> Void = {}
    var perform: (Action) -> Void = { _ in }

    /// `picture` is where the memory of `image` comes from, if it has one.
    init(image: CGImage, picture: ScreenPicture? = nil, bounds: CGSize, windows: [CGRect] = [], isForBoard: Bool = false) {
        self.bounds = bounds
        self.windows = windows
        self.isForBoard = isForBoard
        scale = CGFloat(image.width) / bounds.width
        annotation = AnnotationSession(screen: image, picture: picture, scale: scale)
        annotation.isPicking = true
        pointer = CapturePointer(picture: picture, bounds: bounds, scale: scale)
    }

    /// How many pixels of the screen become one in the picture.
    var reduction: CGFloat { isSingleScale ? scale : 1 }

    /// Of the finished picture, in pixels.
    var pictureSize: CGSize {
        let size = selectionInPixels?.size ?? .zero
        return CGSize(width: size.width / reduction, height: size.height / reduction)
    }

    /// In pixels of the frozen picture, of which a Retina screen has two per point.
    var selectionInPixels: CGRect? {
        selection.map {
            CGRect(x: ($0.minX * scale).rounded(), y: ($0.minY * scale).rounded(),
                   width: ($0.width * scale).rounded(), height: ($0.height * scale).rounded())
        }
    }

    /// A corner is being placed, for which the crosshair helps.
    var isAiming: Bool {
        guard !isScrolling else { return false }
        switch dragging {
        case .new: return true
        case .resize: return hasMoved
        case .move, .mark, .nothing: return false
        case nil: return selection == nil
        }
    }

    /// Whether the mouse is over a mark that can be moved.
    func isOverMark(_ point: CGPoint) -> Bool {
        selection?.contains(point) == true && annotation.mark(at: inPixels(point), reach: AnnotationCanvas.reach * scale) != nil
    }

    /// Dragging inside the selection moves it. Marks stay, so with them there is no new selection.
    func moves(at point: CGPoint) -> Bool {
        selection?.contains(point) == true && !(isPicked && annotation.marks.isEmpty)
    }

    /// The frontmost window there. Windows behind it can be chosen where they show.
    func window(at point: CGPoint) -> CGRect? { windows.first { $0.contains(point) } }

    /// The mouse moved without a button pressed, or left the screen.
    func point(at point: CGPoint?) {
        if let point { pointer.move(to: point, isSlow: isSlow) } else { pointer.leave() }
        pointerMoved()
    }

    private var isSlow: Bool { pointer.meant(NSEvent.modifierFlags).contains(.command) }

    private func pointerMoved() {
        let window = selection == nil && !isScrolling ? pointer.point.flatMap { self.window(at: $0) } : nil
        if window != highlighted { highlighted = window }
        measure()
    }

    /// The mouse was pressed at `start` and is now at `point`. The crosshair may be elsewhere, and counts.
    func press(from start: CGPoint, to point: CGPoint) {
        let isFirst = anchor == nil
        if isFirst {
            anchor = pointer.move(to: start, isSlow: isSlow)
            isAnchorFine = pointer.isFine
        }
        // A click does not move what was lined up.
        let now = isFirst && point == start ? anchor! : pointer.move(to: point, isSlow: isSlow)
        drag(from: anchor!, to: now, isEven: pointer.meant(NSEvent.modifierFlags).contains(.shift))
    }

    func release() {
        endDrag()
        anchor = nil
        isAnchorFine = false
    }

    func drag(from start: CGPoint, to point: CGPoint, isEven: Bool = false) {
        if dragging == nil {
            isDragging = true
            let grip = selection.flatMap { Selection.grip(at: start, of: $0) }
            let mark = selection?.contains(start) == true
                ? annotation.mark(at: inPixels(start), reach: AnnotationCanvas.reach * scale) : nil
            // On the frame, the frame counts, unless that mark has been chosen already.
            let held = mark.flatMap { grip == nil || $0 == annotation.selected ? $0 : nil }
            annotation.select(held)
            if held != nil {
                dragging = .mark
                annotation.startMoving(at: inPixels(start))
            } else if let selection, let grip {
                dragging = .resize(selection, grip)
            } else if let selection, moves(at: start) {
                dragging = .move(selection, start)
            } else if selection != nil, !annotation.marks.isEmpty {
                dragging = .nothing
            } else {
                dragging = .new(start)
                onSelect()
            }
        }
        switch dragging {
        case .new(let start):
            // Until the mouse has moved a little this may be a click.
            guard hasMoved || max(abs(point.x - start.x), abs(point.y - start.y)) >= Self.clickReach else { return }
            hasMoved = true
            highlighted = nil
            let start = Selection.clamped(start, in: bounds)
            select(Selection.between(start, isEven ? Selection.square(from: start, to: point, in: bounds) : Selection.clamped(point, in: bounds)))
        case .move(let rect, let start):
            select(Selection.moved(rect, by: CGSize(width: point.x - start.x, height: point.y - start.y), in: bounds))
        case .resize(let rect, let grip):
            // A click on an edge is not meant to move it.
            guard hasMoved || max(abs(point.x - start.x), abs(point.y - start.y)) >= 1 else { return }
            hasMoved = true
            var point = point
            if isEven, grip.unit.x != 0.5, grip.unit.y != 0.5 {
                let fixed = CGPoint(x: grip.unit.x == 0 ? rect.maxX : rect.minX, y: grip.unit.y == 0 ? rect.maxY : rect.minY)
                point = Selection.square(from: fixed, to: point, in: bounds)
            }
            select(Selection.resized(rect, grip, to: point, in: bounds))
        case .mark: annotation.move(to: inPixels(point))
        case .nothing, nil: break
        }
    }

    func endDrag() {
        if case .new(let start) = dragging, !hasMoved {
            // A click selects the window there, or the whole screen on the desktop.
            highlighted = nil
            select(window(at: start) ?? CGRect(origin: .zero, size: bounds))
            isPicked = true
        } else if case .resize(_, let grip) = dragging, !hasMoved {
            // A click on the frame moves just that edge to the content.
            var edges: PixelGrid.Edges = []
            if grip.unit.x == 0 { edges.insert(.left) } else if grip.unit.x == 1 { edges.insert(.right) }
            if grip.unit.y == 0 { edges.insert(.top) } else if grip.unit.y == 1 { edges.insert(.bottom) }
            fit(edges)
        }
        if case .mark = dragging { annotation.endMoving() }
        dragging = nil
        hasMoved = false
        isDragging = false
        // Too thin to be meant.
        if let selection, selection.width < 4 || selection.height < 4 { deselect() }
    }

    /// With the mouse alone, whole points are meant. What was placed more exactly keeps to the pixel.
    func select(_ rect: CGRect) {
        let isExact = !isSingleScale && (isAnchorFine || pointer.isFine || selection.map { $0 != Selection.aligned($0) } == true)
        selection = isExact ? Selection.aligned(rect, scale: scale) : Selection.aligned(rect)
        isPicked = false
    }

    func deselect() {
        selection = nil
        putAwayTool()
    }

    private func inPixels(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }

    // MARK: Precision

    /// Moves the selection onto the outline or the text that it was roughly drawn around.
    func fit(_ edges: PixelGrid.Edges = .all) {
        guard let picture = pointer.picture, let area = selectionInPixels, !edges.isEmpty else { return }
        let box = PixelGrid.Box(left: Int(area.minX), top: Int(area.minY), right: Int(area.maxX), bottom: Int(area.maxY))
        let found = picture.look { $0.fitted(box, edges: edges, reach: Int(28 * scale)) }
        guard found != box else { return }
        let rect = CGRect(x: CGFloat(found.left) / scale, y: CGFloat(found.top) / scale,
                          width: CGFloat(found.right - found.left) / scale, height: CGFloat(found.bottom - found.top) / scale)
        guard rect.width >= 4, rect.height >= 4 else { return }
        selection = isSingleScale ? Selection.aligned(rect) : rect
        isPicked = false
    }

    /// One pixel of the finished picture, in points.
    private var step: CGFloat { isSingleScale ? 1 : 1 / scale }

    /// Shows what the ruler finds under the crosshair.
    private func measure() {
        guard tool == .ruler, annotation.drawing == nil, let selection, let point = pointer.point, selection.contains(point),
              let pixel = pointer.pixel, let picture = pointer.picture,
              let span = picture.look({ $0.span(x: pixel.x, y: pixel.y, along: measuresDown ? .vertical : .horizontal) }) else {
            if annotation.measuring != nil { annotation.measuring = nil }
            return
        }
        // What goes on outside of the selection will not be in the picture.
        let x = CGFloat(pixel.x) + 0.5, y = CGFloat(pixel.y) + 0.5
        let from = max(CGFloat(span.lowerBound), (measuresDown ? selection.minY : selection.minX) * scale)
        let to = min(CGFloat(span.upperBound), (measuresDown ? selection.maxY : selection.maxX) * scale)
        let found = measuresDown ? annotation.measurement(from: CGPoint(x: x, y: from), to: CGPoint(x: x, y: to))
            : annotation.measurement(from: CGPoint(x: from, y: y), to: CGPoint(x: to, y: y))
        if found != annotation.measuring { annotation.measuring = found }
    }

    private func nudgePointer(_ way: CGPoint, _ far: CGFloat) {
        pointer.nudge(x: way.x * far, y: way.y * far)
        guard let anchor, let point = pointer.point else { return pointerMoved() }
        // While the button is held, the corner being dragged moves.
        drag(from: anchor, to: point)
    }

    /// Returns false for keys that mean nothing here.
    func handle(_ event: NSEvent) -> Bool {
        let key = Int(event.keyCode), all = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let flags = ArrowKey.way(key) == nil ? all : pointer.meant(all)
        if event.type == .flagsChanged {
            _ = pointer.meant(all)
            return false
        }
        if event.type == .keyUp {
            if heldKey == key { heldKey = nil }
            if key == kVK_ANSI_Z { pointer.setZoomed(false) }
            return false
        }
        guard event.type == .keyDown, annotation.typing == nil, !isScrolling else { return false }
        if event.isARepeat, heldKey != key { return true }
        heldKey = key
        return handle(key: key, flags: flags, isRepeat: event.isARepeat)
    }

    func handle(key: Int, flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false) -> Bool {
        let far = step * (flags.contains(.shift) ? 10 : 1), isPlain = flags.isSubset(of: .shift)
        if isPlain, annotation.handle(key: key, isFar: flags.contains(.shift), step: step * scale) { return true }
        if let way = ArrowKey.way(key) {
            guard flags.isSubset(of: [.shift, .command]) else { return false }
            if tool == .ruler, isPlain {
                measuresDown = way.y != 0
                measure()
            } else if let selection, anchor == nil {
                let offset = CGSize(width: way.x * far, height: way.y * far)
                set(flags.contains(.command) ? Selection.grown(selection, by: offset, in: bounds)
                    : Selection.moved(selection, by: offset, in: bounds))
            } else {
                nudgePointer(way, far)
            }
            return true
        }
        guard isPlain else { return false }
        if selection == nil || anchor != nil || tool == .ruler, let way = ArrowKey.letterWay(key) {
            nudgePointer(way, far)
            return true
        }
        guard !isRepeat else { return [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_L, kVK_ANSI_R, kVK_ANSI_V, kVK_ANSI_Z].contains(key) }
        switch key {
        case kVK_ANSI_A: fit()
        case kVK_ANSI_Z: pointer.setZoomed(true)
        case kVK_ANSI_L: pointer.showsLoupe.toggle(); onLoupe(pointer.showsLoupe)
        case kVK_ANSI_C: copyColor()
        case kVK_ANSI_V: putAwayTool()
        case kVK_ANSI_T:
            guard selection != nil, !isReading else { return false }
            perform(.read)
        case kVK_ANSI_G:
            guard selection != nil, !isForBoard else { return false }
            perform(.combine)
        case kVK_ANSI_3, kVK_ANSI_Keypad3:
            guard selection == nil, anchor == nil else { return false }
            perform(.later)
        case kVK_ANSI_E:
            guard selection == nil, anchor == nil, canReopen else { return false }
            perform(.reopen)
        case kVK_ANSI_R:
            guard selection == nil, lastArea != nil else { return false }
            repeatLastArea()
        default: return false
        }
        return true
    }

    /// Exactly there, as keys move it.
    private func set(_ rect: CGRect) {
        selection = isSingleScale ? Selection.aligned(rect) : Selection.aligned(rect, scale: scale)
        isPicked = false
    }

    func repeatLastArea() {
        guard let area = lastArea?.intersection(CGRect(origin: .zero, size: bounds)), !area.isNull, area.width >= 4, area.height >= 4 else { return }
        highlighted = nil
        onSelect()
        set(area)
    }

    var onLoupe: (Bool) -> Void = { _ in }
    var onColor: (String) -> Void = { _ in }

    private func copyColor() {
        // Once something is selected there is no crosshair to say which one, except with the ruler.
        guard selection == nil || tool == .ruler, let color = pointer.color else { return }
        onColor(color)
        let note = L("已复制 \(color)", "Copied \(color)")
        pointer.note = note
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak pointer] in if pointer?.note == note { pointer?.note = nil } }
    }

    func startReading() {
        isReading = true
        let first = L("正在识别文字…", "Looking for text…")
        message = first
        // macOS loads what it needs the first time, which took 14 seconds on an iMac.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.message == first { self?.message = L("正在识别文字…第一次使用可能要十几秒", "Looking for text… The first time can take a while") }
        }
    }

    /// `problem` is why there is nothing to copy.
    func endReading(_ problem: String) {
        isReading = false
        message = problem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in if self?.message == problem { self?.message = nil } }
    }

    /// Choosing the tool in use again goes back to dragging the selection.
    func choose(_ tool: Mark.Tool) {
        annotation.commitText()
        if self.tool == tool { return putAwayTool() }
        self.tool = tool
        annotation.isPicking = false
        annotation.tool = tool
        measure()
    }

    /// Back to dragging the selection and the marks on it.
    func putAwayTool() {
        tool = nil
        annotation.isPicking = true
        annotation.measuring = nil
    }

    func undo() { annotation.undo() }

    /// From now on the live page counts, so the frozen picture is let go.
    func startScrolling() {
        isScrolling = true
        annotation.releaseImage()
        pointer.picture = nil
        pointer.leave()
    }
}
