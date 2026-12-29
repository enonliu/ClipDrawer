import AppKit
import ClipDrawerCore
import SwiftUI

/// The crosshair on one screen: where it is, and how closely one looks. Apart from the session, so that moving the mouse
/// draws only this again.
@MainActor
final class CapturePointer: ObservableObject {
    /// In points from the top left corner of the screen. nil while the mouse is on another screen.
    @Published private(set) var fine: FinePointer?
    /// The part of the screen shown ten times as large while Z is held.
    @Published private(set) var zoomed: CGRect?
    @Published var showsLoupe = false
    /// Said beside the loupe for a moment.
    @Published var note: String?
    /// Lets go of the frozen screen when a long screenshot starts.
    @Published var picture: ScreenPicture?

    static let zoom: CGFloat = 10
    let bounds: CGSize
    let scale: CGFloat
    /// ⌘ and ⇧ may still be down from the shortcut, and mean nothing until they have been let go.
    private var held = NSEvent.modifierFlags.intersection([.command, .shift])

    init(picture: ScreenPicture?, bounds: CGSize, scale: CGFloat) {
        self.picture = picture
        self.bounds = bounds
        self.scale = scale
    }

    var point: CGPoint? { fine?.point }
    var isFine: Bool { fine?.isFine == true }

    /// The pixel under the crosshair.
    var pixel: (x: Int, y: Int)? {
        point.map { (min(Int($0.x * scale), Int(bounds.width * scale) - 1), min(Int($0.y * scale), Int(bounds.height * scale) - 1)) }
    }

    var color: String? { pixel.flatMap { picture?.color(x: $0.x, y: $0.y) } }

    /// The mouse is at `mouse`. Returns where that puts the crosshair.
    @discardableResult
    func move(to mouse: CGPoint, isSlow: Bool) -> CGPoint {
        var next = fine ?? FinePointer(at: mouse)
        // Enlarged, the crosshair stays under the mouse, which is ten times slower on what is shown.
        let speed = (zoomed == nil ? 1 : 1 / Self.zoom) * (isSlow ? FinePointer.slow : 1)
        next.move(to: mouse, speed: speed, in: bounds)
        if next != fine { fine = next }
        follow()
        return next.point
    }

    func nudge(x: CGFloat, y: CGFloat) {
        fine?.nudge(x: x, y: y, in: bounds)
        follow()
    }

    func leave() {
        fine = nil
        zoomed = nil
    }

    /// The keys among `flags` that were pressed for what is done now.
    func meant(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        held.formIntersection(flags)
        return flags.intersection([.command, .shift, .option, .control]).subtracting(held)
    }

    func setZoomed(_ on: Bool) {
        guard on != (zoomed != nil) else { return }
        guard on, let point, picture != nil else { zoomed = nil; return }
        // What is under the crosshair stays where it is.
        let part = 1 / Self.zoom
        zoomed = CGRect(x: point.x * (1 - part), y: point.y * (1 - part), width: bounds.width * part, height: bounds.height * part)
    }

    /// Keeps the crosshair in the enlarged part.
    private func follow() {
        guard var part = zoomed, let point else { return }
        part.origin.x = min(max(part.minX, point.x - part.width), point.x)
        part.origin.y = min(max(part.minY, point.y - part.height), point.y)
        if part != zoomed { zoomed = part }
    }
}

/// Draws the crosshair, the loupe and the enlarged screen. They use the memory of the frozen picture itself: a canvas over
/// the whole screen would take 45 MB more.
struct PointerOverlay: NSViewRepresentable {
    @ObservedObject var pointer: CapturePointer
    let selection: CGRect?
    /// Whether the crosshair is of use now, and not only while enlarged.
    let isActive: Bool
    let showsLines: Bool

    func makeNSView(context: Context) -> PointerOverlayView { PointerOverlayView() }

    func updateNSView(_ view: PointerOverlayView, context: Context) {
        view.show(pointer, selection: selection, isActive: isActive, showsLines: showsLines)
    }

    static func dismantleNSView(_ view: PointerOverlayView, coordinator: ()) { view.clear() }
}

final class PointerOverlayView: NSView {
    private let enlarged = CALayer()
    private let frameLayer = CALayer()
    /// Each is only as large as its line, so it takes next to no memory.
    private let lines = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
    private let loupe = CALayer()
    private let lens = CALayer()
    private let middle = CALayer()
    private let label = CATextLayer()
    private let labelGround = CALayer()

    /// Points on screen per pixel in the loupe, and how many pixels it shows across.
    private static let magnification: CGFloat = 8, across = 17
    private static let labelHeight: CGFloat = 24
    private static var lensSize: CGFloat { magnification * CGFloat(across) }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        enlarged.magnificationFilter = .nearest
        enlarged.contentsGravity = .resize
        frameLayer.borderWidth = 2
        frameLayer.borderColor = NSColor(CaptureView.frameColor).cgColor
        for (index, line) in lines.enumerated() {
            // Light dashes over a dark line can be seen on anything.
            line.strokeColor = index < 2 ? CGColor(gray: 0, alpha: 0.55) : CGColor(gray: 1, alpha: 0.95)
            line.lineWidth = 1
            if index >= 2 { line.lineDashPattern = [4, 4] }
        }
        loupe.cornerRadius = 16
        loupe.masksToBounds = true
        loupe.borderWidth = 1
        loupe.borderColor = CGColor(gray: 1, alpha: 0.35)
        loupe.backgroundColor = CGColor(gray: 0.08, alpha: 1)
        lens.magnificationFilter = .nearest
        lens.contentsGravity = .resize
        middle.borderWidth = 1
        middle.borderColor = CGColor(gray: 1, alpha: 1)
        middle.backgroundColor = CGColor(gray: 0, alpha: 0)
        middle.shadowColor = CGColor(gray: 0, alpha: 1)
        middle.shadowOpacity = 0.8
        middle.shadowRadius = 1
        middle.shadowOffset = .zero
        label.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        label.fontSize = 11
        label.alignmentMode = .center
        label.foregroundColor = CGColor(gray: 1, alpha: 1)
        labelGround.backgroundColor = CGColor(gray: 0.08, alpha: 1)
        for part in [enlarged, frameLayer] + lines + [loupe] { part.isHidden = true; layer?.addSublayer(part) }
        for part in [lens, middle, labelGround, label] { loupe.addSublayer(part) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func clear() {
        enlarged.contents = nil
        lens.contents = nil
    }

    /// A part of a picture measured from its top, as the layer counts it.
    private static func unit(_ part: CGRect, in layer: CALayer) -> CGRect {
        layer.contentsAreFlipped() ? part : CGRect(x: part.minX, y: 1 - part.maxY, width: part.width, height: part.height)
    }

    func show(_ pointer: CapturePointer, selection: CGRect?, isActive: Bool, showsLines: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: pointer.bounds), surface = pointer.picture?.surface
        guard let point = pointer.point, surface != nil else {
            for part in [enlarged, frameLayer, loupe] + lines { part.isHidden = true }
            clear()
            return
        }
        // From the screen to where it is shown now.
        var place = CGAffineTransform.identity
        enlarged.isHidden = pointer.zoomed == nil
        if let part = pointer.zoomed {
            place = CGAffineTransform(scaleX: CapturePointer.zoom, y: CapturePointer.zoom).translatedBy(x: -part.minX, y: -part.minY)
            enlarged.frame = bounds
            enlarged.contents = surface
            enlarged.contentsRect = Self.unit(part.applying(CGAffineTransform(scaleX: 1 / bounds.width, y: 1 / bounds.height)), in: enlarged)
        } else {
            enlarged.contents = nil
        }
        frameLayer.isHidden = pointer.zoomed == nil || selection == nil
        if let selection { frameLayer.frame = selection.applying(place).insetBy(dx: -2, dy: -2) }

        // On the edge between two pixels, where a selection would begin.
        let hair = 1 / pointer.scale
        let shown = CGPoint(x: (point.x * pointer.scale).rounded() / pointer.scale, y: (point.y * pointer.scale).rounded() / pointer.scale)
            .applying(place)
        let hasLines = (isActive && showsLines) || pointer.zoomed != nil
        for (index, line) in lines.enumerated() {
            line.isHidden = !hasLines
            guard hasLines else { continue }
            let isLevel = index % 2 == 0, path = CGMutablePath()
            line.frame = isLevel ? CGRect(x: 0, y: shown.y - hair, width: bounds.width, height: 1)
                : CGRect(x: shown.x - hair, y: 0, width: 1, height: bounds.height)
            path.move(to: isLevel ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0))
            path.addLine(to: isLevel ? CGPoint(x: bounds.width, y: 0.5) : CGPoint(x: 0.5, y: bounds.height))
            line.path = path
        }

        loupe.isHidden = !(isActive && pointer.showsLoupe) && pointer.note == nil
        guard !loupe.isHidden, let pixel = pointer.pixel else { lens.contents = nil; return }
        let side = Self.lensSize, size = CGSize(width: side, height: side + Self.labelHeight)
        // Away from the corner being chosen, and always on the screen.
        let at = point.applying(place), gap: CGFloat = 24
        loupe.frame = CGRect(x: at.x + gap + size.width > bounds.width ? at.x - gap - size.width : at.x + gap,
                             y: at.y + gap + size.height > bounds.height ? at.y - gap - size.height : at.y + gap,
                             width: size.width, height: size.height)
        lens.frame = CGRect(x: 0, y: 0, width: side, height: side)
        lens.contents = surface
        let wide = bounds.width * pointer.scale, high = bounds.height * pointer.scale, half = CGFloat(Self.across / 2)
        lens.contentsRect = Self.unit(CGRect(x: (CGFloat(pixel.x) - half) / wide, y: (CGFloat(pixel.y) - half) / high,
                                             width: CGFloat(Self.across) / wide, height: CGFloat(Self.across) / high), in: lens)
        middle.frame = CGRect(x: half * Self.magnification, y: half * Self.magnification, width: Self.magnification, height: Self.magnification)
            .insetBy(dx: -1, dy: -1)
        labelGround.frame = CGRect(x: 0, y: side, width: side, height: Self.labelHeight)
        label.frame = CGRect(x: 0, y: side + 5, width: side, height: 16)
        label.contentsScale = window?.backingScaleFactor ?? pointer.scale
        label.string = pointer.note ?? pointer.color ?? ""
    }
}
