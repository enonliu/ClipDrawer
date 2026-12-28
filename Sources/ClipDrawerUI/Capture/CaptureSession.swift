import AppKit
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
    enum Action { case scroll, save, pin, share, cancel, done }

    private enum Dragging {
        case new(CGPoint), move(CGRect, CGPoint), resize(CGRect, Selection.Grip)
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
    @Published var isSingleScale = false
    /// Also holds the frozen picture of the screen.
    let annotation: AnnotationSession
    /// A click chose the selection. It may fill the screen and leave nowhere else to drag, so dragging in it starts a new one.
    private var isPicked = false
    private var dragging: Dragging?
    private var hasMoved = false
    private static let clickReach: CGFloat = 4

    /// Called when a selection starts here, so that other screens drop theirs.
    var onSelect: () -> Void = {}
    var perform: (Action) -> Void = { _ in }

    /// `picture` is where the memory of `image` comes from, if it has one.
    init(image: CGImage, picture: ScreenPicture? = nil, bounds: CGSize, windows: [CGRect] = []) {
        self.bounds = bounds
        self.windows = windows
        scale = CGFloat(image.width) / bounds.width
        annotation = AnnotationSession(screen: image, picture: picture, scale: scale)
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

    /// Dragging inside the selection moves it. Marks stay, so with them there is no new selection.
    func moves(at point: CGPoint) -> Bool {
        selection?.contains(point) == true && !(isPicked && annotation.marks.isEmpty)
    }

    /// The frontmost window there. Windows behind it can be chosen where they show.
    func window(at point: CGPoint) -> CGRect? { windows.first { $0.contains(point) } }

    /// The mouse moved without a button pressed, or left the screen.
    func point(at point: CGPoint?) {
        let window = selection == nil && !isScrolling ? point.flatMap { self.window(at: $0) } : nil
        if window != highlighted { highlighted = window }
    }

    func drag(from start: CGPoint, to point: CGPoint) {
        if dragging == nil {
            isDragging = true
            if let selection, let grip = Selection.grip(at: start, of: selection) {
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
            select(Selection.between(Selection.clamped(start, in: bounds), Selection.clamped(point, in: bounds)))
        case .move(let rect, let start):
            select(Selection.moved(rect, by: CGSize(width: point.x - start.x, height: point.y - start.y), in: bounds))
        case .resize(let rect, let grip): select(Selection.resized(rect, grip, to: point, in: bounds))
        case .nothing, nil: break
        }
    }

    func endDrag() {
        if case .new(let start) = dragging, !hasMoved {
            // A click selects the window there, or the whole screen on the desktop.
            highlighted = nil
            select(window(at: start) ?? CGRect(origin: .zero, size: bounds))
            isPicked = true
        }
        dragging = nil
        hasMoved = false
        isDragging = false
        // Too thin to be meant.
        if let selection, selection.width < 4 || selection.height < 4 { deselect() }
    }

    func select(_ rect: CGRect) {
        selection = Selection.aligned(rect)
        isPicked = false
    }

    func deselect() {
        selection = nil
        tool = nil
    }

    /// Choosing the tool in use again goes back to dragging the selection.
    func choose(_ tool: Mark.Tool) {
        annotation.commitText()
        self.tool = self.tool == tool ? nil : tool
        if let tool = self.tool { annotation.tool = tool }
    }

    func undo() { annotation.undo() }

    /// From now on the live page counts, so the frozen picture is let go.
    func startScrolling() {
        isScrolling = true
        annotation.releaseImage()
    }
}
