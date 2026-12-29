import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import ImageIO
import UniformTypeIdentifiers

enum ArrowKey {
    /// Right and down are 1.
    static func way(_ key: Int) -> CGPoint? {
        switch key {
        case kVK_LeftArrow: return CGPoint(x: -1, y: 0)
        case kVK_RightArrow: return CGPoint(x: 1, y: 0)
        case kVK_UpArrow: return CGPoint(x: 0, y: -1)
        case kVK_DownArrow: return CGPoint(x: 0, y: 1)
        default: return nil
        }
    }

    /// The keys that lie like arrows under the left hand.
    static func letterWay(_ key: Int) -> CGPoint? {
        switch key {
        case kVK_ANSI_A: return CGPoint(x: -1, y: 0)
        case kVK_ANSI_D: return CGPoint(x: 1, y: 0)
        case kVK_ANSI_W: return CGPoint(x: 0, y: -1)
        case kVK_ANSI_S: return CGPoint(x: 0, y: 1)
        default: return nil
        }
    }
}

struct Mark: Equatable {
    enum Tool: String, CaseIterable, Identifiable {
        case arrow, rect, oval, pen, highlighter, counter, text, mosaic, spotlight, magnifier, ruler
        var id: String { rawValue }
        var isFreehand: Bool { self == .pen || self == .highlighter }
    }

    var tool: Tool
    /// Image pixels, measured from the top left corner.
    var start: CGPoint
    var end: CGPoint
    var color: NSColor
    /// Line width, font size for text, or the width of a numbered circle, in image pixels.
    var size: CGFloat
    var text = ""
    /// Behind text, to set it off from the image.
    var fill: NSColor?
    /// Every point of a freehand line.
    var path: [CGPoint] = []
    /// What a numbered circle says.
    var number = 0
    /// Pixels per point of the screen it was measured on.
    var density: CGFloat = 1
    /// How many image pixels one measured pixel takes, on a canvas where the picture has another size.
    var unit: CGFloat = 1
    /// What a magnifier shows. Until that is chosen, it is the box being drawn.
    var source: CGRect?

    var rect: CGRect {
        if tool == .counter { return CGRect(x: end.x - size / 2, y: end.y - size / 2, width: size, height: size) }
        if tool.isFreehand, let first = path.first {
            return path.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        return CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// What it covers, or a little more. `cell` is the size of a mosaic cell.
    func extent(cell: CGFloat) -> CGRect {
        switch tool {
        case .rect, .oval, .pen, .highlighter, .spotlight: return rect.insetBy(dx: -size, dy: -size)
        case .magnifier: return rect.union(source ?? rect).insetBy(dx: -size * 2, dy: -size * 2)
        // The head reaches beyond the line.
        case .arrow: return rect.insetBy(dx: -size * 6, dy: -size * 6)
        case .mosaic: return rect.insetBy(dx: -cell, dy: -cell)
        case .counter: return rect.insetBy(dx: -size * 0.1, dy: -size * 0.1)
        case .ruler: return rect.insetBy(dx: -size * 5, dy: -size * 5).union(rulerLabel.area)
        case .text:
            let area = (text as NSString).size(withAttributes: Self.textAttributes(size: size, color: color))
            return CGRect(origin: start, size: area).insetBy(dx: -size * 0.4, dy: -size * 0.2)
        }
    }

    // MARK: Measurements

    var isLevel: Bool { abs(end.x - start.x) >= abs(end.y - start.y) }

    /// In pixels, and on a Retina screen also in points, which is what designs are measured in.
    var measured: String {
        let pixels = (max(abs(end.x - start.x), abs(end.y - start.y)) / unit).rounded()
        guard density > 1 else { return "\(Int(pixels)) px" }
        let points = Double(pixels / density)
        return "\(Int(pixels)) px · " + (points == points.rounded() ? "\(Int(points))" : String(format: "%.1f", points)) + " pt"
    }

    /// On the line, or beside it where the line is too short to show on both sides.
    private var rulerLabel: (area: CGRect, text: CGPoint, attributes: [NSAttributedString.Key: Any]) {
        let attributes = Self.textAttributes(size: size * 7, color: AnnotationSession.fill(behind: color))
        let text = (measured as NSString).size(withAttributes: attributes)
        let label = CGSize(width: text.width + size * 7, height: text.height + size * 3)
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        var center = middle
        if isLevel, rect.width < label.width + size * 16 {
            // Above it, unless that would be outside the picture.
            center.y += middle.y - label.height - size * 6 < 0 ? label.height / 2 + size * 6 : -label.height / 2 - size * 6
        } else if !isLevel, rect.height < label.height + size * 16 {
            center.x += label.width / 2 + size * 6
        } else if !isLevel, rect.height > (label.height + size * 8) * 4 {
            // Away from the middle, where the label of the width often is.
            center.y = rect.minY + rect.height / 4
        }
        let area = CGRect(x: center.x - label.width / 2, y: center.y - label.height / 2, width: label.width, height: label.height)
        return (area, CGPoint(x: center.x - text.width / 2, y: center.y - text.height / 2), attributes)
    }

    private func drawRuler(in context: CGContext) {
        context.setLineCap(.butt)
        let cap = size * 4, inset = min(size / 2, max(rect.width, rect.height) / 2)
        context.move(to: start)
        context.addLine(to: end)
        if isLevel {
            for x in [rect.minX + inset, rect.maxX - inset] {
                context.move(to: CGPoint(x: x, y: start.y - cap))
                context.addLine(to: CGPoint(x: x, y: start.y + cap))
            }
        } else {
            for y in [rect.minY + inset, rect.maxY - inset] {
                context.move(to: CGPoint(x: start.x - cap, y: y))
                context.addLine(to: CGPoint(x: start.x + cap, y: y))
            }
        }
        context.strokePath()
        let label = rulerLabel
        context.setFillColor(color.cgColor)
        context.addPath(CGPath(roundedRect: label.area, cornerWidth: size * 3, cornerHeight: size * 3, transform: nil))
        context.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        (measured as NSString).draw(at: label.text, withAttributes: label.attributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawMagnifier(in context: CGContext, _ lens: CGImage?) {
        guard let source else { context.stroke(rect); return }
        if !rect.contains(source) {
            context.stroke(source)
            // Only outside of what it is about.
            context.saveGState()
            context.addRect(extent(cell: 0))
            context.addRect(source)
            context.clip(using: .evenOdd)
            context.move(to: CGPoint(x: source.midX, y: source.midY))
            context.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
            context.strokePath()
            context.restoreGState()
        }
        let round = min(size * 4, min(rect.width, rect.height) / 2)
        let shape = CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil)
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        if let lens {
            context.interpolationQuality = .high
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(lens, in: CGRect(origin: .zero, size: rect.size))
        }
        context.restoreGState()
        context.addPath(shape)
        context.strokePath()
    }

    // MARK: Picking and moving

    func moved(by offset: CGSize) -> Mark {
        func shift(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + offset.width, y: point.y + offset.height) }
        var mark = self
        mark.start = shift(start)
        mark.end = shift(end)
        mark.path = path.map(shift)
        return mark
    }

    /// As it is once the picture it lies on has moved, or become larger or smaller.
    func mapped(from old: CGRect, to new: CGRect) -> Mark {
        guard old.width > 0 else { return self }
        let factor = new.width / old.width
        func map(_ point: CGPoint) -> CGPoint { CGPoint(x: new.minX + (point.x - old.minX) * factor, y: new.minY + (point.y - old.minY) * factor) }
        var mark = self
        mark.start = map(start)
        mark.end = map(end)
        mark.path = path.map(map)
        mark.size = size * factor
        mark.unit = unit * factor
        mark.source = source.map { CGRect(origin: map($0.origin), size: CGSize(width: $0.width * factor, height: $0.height * factor)) }
        return mark
    }

    /// It belongs to the picture, and is dimmed with it.
    var isBelowShade: Bool { tool == .mosaic || tool == .highlighter }

    /// Whether a click there means this mark. Of a box or an oval only its line counts, so what is in it can still be reached.
    func isHit(at point: CGPoint, reach: CGFloat, cell: CGFloat) -> Bool {
        let near = reach + size / 2
        switch tool {
        case .rect, .spotlight:
            let inner = rect.insetBy(dx: near, dy: near)
            return rect.insetBy(dx: -near, dy: -near).contains(point) && (inner.isNull || !inner.contains(point))
        case .oval:
            func isInside(_ grown: CGFloat) -> Bool {
                let a = rect.width / 2 + grown, b = rect.height / 2 + grown
                guard a > 0, b > 0 else { return false }
                return pow((point.x - rect.midX) / a, 2) + pow((point.y - rect.midY) / b, 2) <= 1
            }
            return isInside(near) && !isInside(-near)
        case .arrow: return Self.distance(point, start, end) <= near + size
        case .ruler: return Self.distance(point, start, end) <= near + size * 2 || rulerLabel.area.contains(point)
        case .pen, .highlighter:
            if path.count == 1 { return hypot(point.x - path[0].x, point.y - path[0].y) <= near }
            return zip(path, path.dropFirst()).contains { Self.distance(point, $0, $1) <= near }
        case .counter, .mosaic, .magnifier: return rect.insetBy(dx: -reach / 2, dy: -reach / 2).contains(point)
        case .text: return extent(cell: cell).contains(point)
        }
    }

    /// From a point to the line between two others.
    private static func distance(_ point: CGPoint, _ from: CGPoint, _ to: CGPoint) -> CGFloat {
        let line = CGSize(width: to.x - from.x, height: to.y - from.y), length = line.width * line.width + line.height * line.height
        let part = length == 0 ? 0 : min(max(((point.x - from.x) * line.width + (point.y - from.y) * line.height) / length, 0), 1)
        return hypot(point.x - from.x - part * line.width, point.y - from.y - part * line.height)
    }

    /// Draws into a context whose origin is the top left corner of the image.
    func draw(in context: CGContext, mosaic: Mosaic?, lens: CGImage? = nil) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(size)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch tool {
        case .rect: context.stroke(rect)
        case .oval: context.strokeEllipse(in: rect)
        case .arrow:
            let angle = atan2(end.y - start.y, end.x - start.x)
            let head = min(size * 5, max(hypot(end.x - start.x, end.y - start.y) * 0.6, size))
            func corner(_ turn: CGFloat) -> CGPoint {
                CGPoint(x: end.x - head * cos(angle + turn), y: end.y - head * sin(angle + turn))
            }
            context.move(to: start)
            context.addLine(to: end)
            context.move(to: corner(0.5))
            context.addLine(to: end)
            context.addLine(to: corner(-0.5))
            context.strokePath()
        case .pen, .highlighter:
            // See-through rather than darkening, so that it also shows on a dark window. One stroke, so it does not add up where it crosses itself.
            if tool == .highlighter { context.setAlpha(Self.highlighterAlpha) }
            guard let first = path.first, let last = path.last else { return }
            context.move(to: first)
            if tool == .highlighter {
                // Straight steps: a wide curve that turns back on itself would leave gaps, and the round joins hide the corners.
                context.addLines(between: path)
                context.strokePath()
                return
            }
            // Curves through the middle of every step hide the corners between mouse positions.
            for (point, next) in zip(path, path.dropFirst()) {
                context.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
            }
            context.addLine(to: last)
            context.strokePath()
        case .text:
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let attributes = Self.textAttributes(size: size, color: color)
            if let fill {
                let area = CGRect(origin: start, size: (text as NSString).size(withAttributes: attributes))
                    .insetBy(dx: -size * 0.3, dy: -size * 0.1)
                fill.setFill()
                NSBezierPath(roundedRect: area, xRadius: size * 0.25, yRadius: size * 0.25).fill()
            }
            (text as NSString).draw(at: start, withAttributes: attributes)
            NSGraphicsContext.restoreGraphicsState()
        case .mosaic: mosaic?.draw(over: rect, in: context)
        case .ruler: drawRuler(in: context)
        case .spotlight:
            // The rest of the picture is dimmed all at once, for every spotlight together.
            context.stroke(rect)
        case .magnifier: drawMagnifier(in: context, lens)
        case .counter:
            // The ring sets it off from an image of the same color.
            let ink = AnnotationSession.fill(behind: color), ring = size * 0.06
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: rect)
            context.setStrokeColor(ink.cgColor)
            context.setLineWidth(ring)
            context.strokeEllipse(in: rect.insetBy(dx: ring / 2, dy: ring / 2))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let label = String(number) as NSString
            let attributes = Self.textAttributes(size: size * (number < 10 ? 0.6 : number < 100 ? 0.48 : 0.36), color: ink)
            let area = label.size(withAttributes: attributes)
            label.draw(at: CGPoint(x: rect.midX - area.width / 2, y: rect.midY - area.height / 2), withAttributes: attributes)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static let highlighterAlpha: CGFloat = 0.4

    static func textAttributes(size: CGFloat, color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: color]
    }
}

/// The whole image as a grid of small cells. A mosaic mark joins the cells it touches into flat blocks,
/// larger ones for a larger area: cells that hide small text leave big letters readable.
struct Mosaic {
    let cell: CGFloat
    private let columns: Int
    private let rows: Int
    /// The shorter side of an area never has more blocks than this.
    static let blocksAcross = 3
    /// Average color of every cell, as premultiplied red, green, blue and alpha.
    private let averages: [UInt8]
    /// Exact averages can be matched against rendered text to guess it. Noise spoils that.
    /// It is kept, so that a block does not flicker when it is drawn again.
    private let noise: [Int8]
    private let size: CGSize

    /// `image` may be a smaller version of a picture of `size`.
    init(_ image: CGImage, size: CGSize, cell: CGFloat) {
        let columns = Int((size.width / cell).rounded(.up)), rows = Int((size.height / cell).rounded(.up))
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                                    bytesPerRow: columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.interpolationQuality = .high
            let height = size.height / cell
            context?.draw(image, in: CGRect(x: 0, y: CGFloat(rows) - height, width: size.width / cell, height: height))
        }
        self.size = size
        self.cell = cell
        self.columns = columns
        self.rows = rows
        averages = pixels
        noise = (0..<(columns * rows)).map { _ in Int8.random(in: -15...15) }
    }

    func draw(over rect: CGRect, in context: CGContext) {
        let area = rect.intersection(CGRect(origin: .zero, size: size))
        guard !area.isNull, area.width > 0, area.height > 0 else { return }
        context.setShouldAntialias(false)
        let touchedColumns = touched(from: area.minX, to: area.maxX, of: columns)
        let touchedRows = touched(from: area.minY, to: area.maxY, of: rows)
        let shorter = min(touchedColumns.count, touchedRows.count)
        let block = (shorter + Self.blocksAcross - 1) / Self.blocksAcross
        let across = Self.split(touchedColumns, by: block)
        for down in Self.split(touchedRows, by: block) {
            for part in across {
                // Blocks are opaque, so nothing below shows through.
                context.setFillColor(color(columns: part, rows: down))
                context.fill(CGRect(x: CGFloat(part.lowerBound) * cell, y: CGFloat(down.lowerBound) * cell,
                                    width: CGFloat(part.count) * cell, height: CGFloat(down.count) * cell))
            }
        }
    }

    private func touched(from start: CGFloat, to end: CGFloat, of count: Int) -> Range<Int> {
        let first = min(Int(start / cell), count - 1)
        let last = min(Int(((end - 0.001) / cell).rounded(.down)), count - 1)
        return first..<(max(first, last) + 1)
    }

    /// Parts of nearly the same length, none shorter than `length`: a thin rest would show more detail.
    private static func split(_ range: Range<Int>, by length: Int) -> [Range<Int>] {
        let parts = max(range.count / length, 1)
        return (0..<parts).map { index in
            (range.lowerBound + range.count * index / parts)..<(range.lowerBound + range.count * (index + 1) / parts)
        }
    }

    private func color(columns part: Range<Int>, rows down: Range<Int>) -> CGColor {
        var red = 0, green = 0, blue = 0, alpha = 0
        for row in down {
            for column in part {
                let index = (row * columns + column) * 4
                red += Int(averages[index])
                green += Int(averages[index + 1])
                blue += Int(averages[index + 2])
                alpha += Int(averages[index + 3])
            }
        }
        // Cells at the right and bottom edge may be partly outside the image; alpha leaves that part out.
        let shift = CGFloat(noise[down.lowerBound * columns + part.lowerBound]) / 255
        func level(_ sum: Int) -> CGFloat { min(max(CGFloat(sum) / CGFloat(max(alpha, 1)) + shift, 0), 1) }
        return CGColor(srgbRed: level(red), green: level(green), blue: level(blue), alpha: 1)
    }
}

@MainActor
public final class AnnotationSession: ObservableObject {
    static var colors: [(name: String, color: NSColor)] { [
        (L("红", "Red"), rgb(0xE5383B)), (L("橙", "Orange"), rgb(0xF28C18)), (L("黄", "Yellow"), rgb(0xF6D13A)),
        (L("蓝", "Blue"), rgb(0x2E6FE8)), (L("黑", "Black"), rgb(0x1B1C1F)), (L("白", "White"), rgb(0xFFFFFF)),
    ] }

    /// White or near black, whichever makes text of this color easier to read.
    nonisolated static func fill(behind color: NSColor) -> NSColor {
        guard let color = color.usingColorSpace(.sRGB) else { return .white }
        func linear(_ part: CGFloat) -> CGFloat { part <= 0.04 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
        // Contrast as defined by WCAG; 0.011 is the luminance of the dark one.
        return 1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.061 ? .white : rgb(0x1B1C1F)
    }

    nonisolated private static func rgb(_ hex: Int) -> NSColor {
        let red = CGFloat((hex >> 16) & 255), green = CGFloat((hex >> 8) & 255), blue = CGFloat(hex & 255)
        return NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }

    static var widths: [(name: String, points: CGFloat)] { [(L("细", "Thin"), 2), (L("中", "Medium"), 4), (L("粗", "Thick"), 7)] }
    static let fontPoints: CGFloat = 22
    /// A highlighter covers a line of text, and a number has to be readable, so both are larger than a line.
    static let highlighterWidths: [CGFloat] = [10, 18, 30]
    static let counterSizes: [CGFloat] = [20, 28, 40]
    static let rulerWidth: CGFloat = 1.5
    /// How much larger a magnifier shows things.
    static let magnifications: [CGFloat] = [1.5, 2, 3]
    static let shadeAlpha: CGFloat = 0.55

    /// The history entry the image comes from. A screenshot has none.
    let item: ClipItem?
    /// What is shown. For a copied picture this is a smaller version; `original` has all of it.
    /// nil once a long screenshot has begun, which needs no frozen picture.
    private(set) var image: CGImage?
    private let original: Images.Compressed?
    private var picture: ScreenPicture?
    /// In pixels of the full picture. Marks use the same measure.
    let size: CGSize
    private let mosaicCell: CGFloat
    /// Made when the first mark needs it.
    private var madeMosaic: Mosaic?
    /// Where the picture for mosaics lies, when it is not all of `size`.
    private var mosaicOrigin = CGPoint.zero
    /// For a canvas of several pictures: what is on it now, and where.
    private let ground: (() -> (image: CGImage, area: CGRect)?)?
    /// The same for a part of it, with all its detail or only as much as the screen shows.
    private let detail: ((CGRect, Bool) -> CGImage?)?
    /// Pixels per point, if it is known what the picture was on screen.
    private let density: CGFloat
    private let dpi: Double?

    @Published private(set) var marks: [Mark] = []
    @Published private(set) var drawing: Mark?
    /// What the ruler would leave where the mouse is.
    @Published var measuring: Mark?
    /// Clicks choose marks and move them, instead of drawing.
    @Published var isPicking = false { didSet { if isPicking { commitText() } else { selected = nil } } }
    @Published private(set) var selected: Int?
    /// What is being drawn, or what the ruler finds until it is dragged by hand.
    var unfinished: Mark? {
        if let measuring, drawing.map({ max($0.rect.width, $0.rect.height) < 6 * density }) ?? true { return measuring }
        return drawing
    }
    private var undoSteps: [[Mark]] = []
    private var redoSteps: [[Mark]] = []
    /// Marks as they were before the one being dragged moved, and where the drag began.
    private var moving: (marks: [Mark], from: CGPoint)?
    /// Called after every step that can be taken back, with the marks as they were before.
    var onStep: ([Mark]) -> Void = { _ in }
    /// Where text is being typed, in image pixels.
    @Published private(set) var typing: Mark?
    @Published var typed = ""
    @Published var tool = Mark.Tool.arrow { didSet { commitText(); measuring = nil } }
    @Published private var inkIndex = 0
    /// The highlighter has a color of its own: yellow, until another is chosen.
    @Published private var highlighterIndex = 2
    @Published var widthIndex = 1
    @Published var fillsText = false

    var colorIndex: Int {
        get { tool == .highlighter ? highlighterIndex : inkIndex }
        set { if tool == .highlighter { highlighterIndex = newValue } else { inkIndex = newValue } }
    }
    var color: NSColor { Self.colors[colorIndex].color }
    /// Of text. When another tool is chosen, text still being typed is finished in it.
    private var ink: NSColor { Self.colors[inkIndex].color }
    var textFill: NSColor? { fillsText ? Self.fill(behind: ink) : nil }

    func widthName(_ index: Int) -> String {
        switch tool {
        case .counter: return [L("小", "Small"), L("中", "Medium"), L("大", "Large")][index]
        case .magnifier: return L("\(Self.magnifications[index].formatted()) 倍", "\(Self.magnifications[index].formatted())×")
        default: return Self.widths[index].name
        }
    }

    /// In points on screen.
    private var lineWidth: CGFloat {
        switch tool {
        case .highlighter: return Self.highlighterWidths[widthIndex]
        case .counter: return Self.counterSizes[widthIndex]
        case .ruler, .spotlight, .magnifier: return Self.rulerWidth
        default: return Self.widths[widthIndex].points
        }
    }

    /// `maxHeight` is the height of the drawer in pixels.
    init?(item: ClipItem, url: URL, maxHeight: CGFloat) {
        // Files of the history are never changed in place, so they can stay on disk. Other files might be.
        guard let data = try? Data(contentsOf: url, options: item.kind == .image ? .mappedIfSafe : []),
              let original = Images.Compressed(data), let image = original.preview(maxHeight: maxHeight) else { return nil }
        self.item = item
        self.image = image
        self.original = original
        size = original.size
        mosaicCell = max(16, (max(size.width, size.height) / 60).rounded())
        dpi = original.dpi
        ground = nil
        detail = nil
        density = 1
    }

    /// A picture of a screen with `scale` pixels per point.
    init(screen image: CGImage, picture: ScreenPicture? = nil, scale: CGFloat) {
        self.picture = picture
        item = nil
        self.image = image
        original = nil
        size = CGSize(width: image.width, height: image.height)
        mosaicCell = (10 * scale).rounded()
        dpi = 72 * scale
        ground = nil
        detail = nil
        density = scale
    }

    /// A canvas for several pictures, on which `ground` tells what is there.
    init(canvas size: CGSize, scale: CGFloat, ground: @escaping () -> (image: CGImage, area: CGRect)?,
         detail: @escaping (CGRect, Bool) -> CGImage?) {
        item = nil
        image = nil
        original = nil
        self.size = size
        mosaicCell = (10 * scale).rounded()
        dpi = nil
        self.ground = ground
        self.detail = detail
        density = scale
    }

    /// The pictures on the canvas have moved.
    func groundChanged() {
        guard madeMosaic != nil || marks.contains(where: { $0.source != nil }) else { return }
        madeMosaic = nil
        objectWillChange.send()
    }

    private var mosaic: Mosaic? {
        if madeMosaic == nil, let (image, area) = ground?() {
            madeMosaic = Mosaic(image, size: area.size, cell: mosaicCell)
            mosaicOrigin = area.origin
        }
        if madeMosaic == nil, let image { madeMosaic = Mosaic(image, size: size, cell: mosaicCell) }
        return madeMosaic
    }

    func releaseImage() {
        image = nil
        picture = nil
    }

    func extent(of mark: Mark) -> CGRect { mark.extent(cell: mosaicCell) }

    /// `isFinal` when it is for the finished picture, and not only to look at.
    func draw(_ mark: Mark, in context: CGContext, isFinal: Bool = false) {
        if mark.source != nil { return mark.draw(in: context, mosaic: nil, lens: lens(mark, isFinal)) }
        guard mark.tool == .mosaic, let mosaic else { return mark.draw(in: context, mosaic: nil) }
        context.saveGState()
        context.translateBy(x: mosaicOrigin.x, y: mosaicOrigin.y)
        mark.moved(by: CGSize(width: -mosaicOrigin.x, height: -mosaicOrigin.y)).draw(in: context, mosaic: mosaic)
        context.restoreGState()
    }

    /// The part of the picture under a magnifier. What a mosaic hides stays hidden.
    private func lens(_ mark: Mark, _ isFinal: Bool) -> CGImage? {
        guard let source = mark.source?.integral.intersection(CGRect(origin: .zero, size: size)), source.width >= 1, source.height >= 1,
              let context = plain(source, isFinal) else { return nil }
        let hidden = marks.filter { $0.tool == .mosaic && $0.rect.intersects(source) }
        if !hidden.isEmpty {
            context.saveGState()
            context.translateBy(x: 0, y: CGFloat(context.height))
            context.scaleBy(x: CGFloat(context.width) / source.width, y: -CGFloat(context.height) / source.height)
            context.translateBy(x: -source.minX, y: -source.minY)
            for mark in hidden { draw(mark, in: context) }
            context.restoreGState()
        }
        return context.makeImage()
    }

    private func plain(_ source: CGRect, _ isFinal: Bool) -> CGContext? {
        if let picture { return picture.copy(of: source) }
        // The preview of a copied picture is smaller than the picture.
        let full = isFinal ? original?.full() : nil
        let found: CGImage?
        if let detail { found = detail(source, isFinal) } else {
            found = (full ?? image).flatMap { whole in
                let part = CGFloat(whole.width) / size.width
                return whole.cropping(to: source.applying(CGAffineTransform(scaleX: part, y: part)))
            }
        }
        guard let found, let context = Images.context(width: found.width, height: found.height) else { return nil }
        context.draw(found, in: CGRect(x: 0, y: 0, width: found.width, height: found.height))
        return context
    }

    /// Dims all of `area` that no spotlight is on. Nothing when there is none.
    func shade(in area: CGRect) -> [CGRect] {
        Shade.around((marks + [drawing].compactMap { $0 }).filter { $0.tool == .spotlight }.map(\.rect), in: area)
    }

    /// Everything that belongs in the finished picture, of which `area` is shown.
    func drawAll(in context: CGContext, _ area: CGRect) {
        let ordered = Self.inDrawingOrder(marks).map(\.element)
        for mark in ordered where mark.isBelowShade { draw(mark, in: context, isFinal: true) }
        context.saveGState()
        // Or there would be lines where the parts meet.
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(gray: 0, alpha: Self.shadeAlpha))
        context.fill(shade(in: area))
        context.restoreGState()
        for mark in ordered where !mark.isBelowShade { draw(mark, in: context, isFinal: true) }
    }

    /// `scale` is image pixels per point on screen, so marks look the same size on any image.
    func press(at point: CGPoint, scale: CGFloat) {
        if tool == .text {
            commitText()
            typing = Mark(tool: .text, start: point, end: point, color: color, size: Self.fontPoints * scale)
        } else {
            drawing = Mark(tool: tool, start: point, end: point, color: color, size: lineWidth * scale)
            if tool.isFreehand { drawing?.path = [point] }
            // After undoing one, its number is used again.
            if tool == .counter { drawing?.number = (marks.map(\.number).max() ?? 0) + 1 }
            if tool == .ruler { drawing?.density = density }
        }
    }

    /// `isEven` makes a box a square and an oval a circle, as with ⇧ held.
    func drag(to point: CGPoint, isEven: Bool = false) {
        var point = CGPoint(x: min(max(point.x, 0), size.width), y: min(max(point.y, 0), size.height))
        if let mark = drawing {
            let x = point.x - mark.start.x, y = point.y - mark.start.y
            if isEven, [.rect, .oval, .spotlight, .magnifier].contains(mark.tool) {
                let side = min(abs(x), abs(y))
                point = CGPoint(x: mark.start.x + (x < 0 ? -side : side), y: mark.start.y + (y < 0 ? -side : side))
            } else if mark.tool == .ruler {
                // Straight along the way it is mostly dragged.
                if abs(x) >= abs(y) { point.y = mark.start.y } else { point.x = mark.start.x }
            }
        }
        drawing?.end = point
        if drawing?.tool.isFreehand == true, drawing?.path.last != point { drawing?.path.append(point) }
    }

    func release(scale: CGFloat) {
        guard var mark = drawing else { return }
        drawing = nil
        if mark.tool == .magnifier {
            guard mark.rect.width > 6 * scale, mark.rect.height > 6 * scale else { return }
            enlarge(&mark)
        }
        // A plain click leaves nothing behind, except a number, or what the ruler shows.
        if mark.tool == .counter || mark.rect.width + mark.rect.height > 6 * scale {
            change(marks + [mark])
        } else if mark.tool == .ruler, let measuring {
            change(marks + [measuring])
        }
    }

    /// In place, as far as the picture reaches. From there it can be moved away.
    private func enlarge(_ mark: inout Mark) {
        let source = mark.rect, factor = Self.magnifications[widthIndex]
        let lens = CGSize(width: source.width * factor, height: source.height * factor)
        func start(_ middle: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat { max(min(middle - length / 2, room - length), 0) }
        mark.source = source
        mark.start = CGPoint(x: start(source.midX, lens.width, size.width), y: start(source.midY, lens.height, size.height))
        mark.end = CGPoint(x: mark.start.x + lens.width, y: mark.start.y + lens.height)
    }

    /// What the ruler shows between two points, in image pixels.
    func measurement(from start: CGPoint, to end: CGPoint) -> Mark {
        Mark(tool: .ruler, start: start, end: end, color: ink, size: Self.rulerWidth * density, density: density)
    }

    // MARK: Steps

    private func change(_ new: [Mark]) {
        let old = marks
        undoSteps.append(old)
        redoSteps = []
        marks = new
        onStep(old)
    }

    /// For a canvas, which keeps the steps itself, because its pictures belong to them.
    func replace(_ new: [Mark]) {
        moving = nil
        if new.count != marks.count { selected = nil }
        if new != marks { marks = new }
    }

    var canUndo: Bool { typing != nil || !undoSteps.isEmpty }
    var canRedo: Bool { typing == nil && !redoSteps.isEmpty }

    // MARK: Picking

    /// The topmost mark there. The one already chosen can be taken hold of anywhere.
    func mark(at point: CGPoint, reach: CGFloat) -> Int? {
        if let selected, marks.indices.contains(selected), extent(of: marks[selected]).contains(point) { return selected }
        return Self.inDrawingOrder(marks).last { $0.element.isHit(at: point, reach: reach, cell: mosaicCell) }?.offset
    }

    func select(_ index: Int?) { if selected != index { selected = index } }

    func startMoving(at point: CGPoint) { moving = (marks, point) }

    func move(to point: CGPoint) {
        guard let moving, let selected, moving.marks.indices.contains(selected) else { return }
        marks[selected] = moving.marks[selected].moved(by: CGSize(width: point.x - moving.from.x, height: point.y - moving.from.y))
    }

    func endMoving() {
        guard let moving else { return }
        self.moving = nil
        guard marks != moving.marks else { return }
        let moved = marks
        marks = moving.marks
        change(moved)
    }

    func removeSelected() {
        guard let selected, marks.indices.contains(selected) else { return }
        var rest = marks
        rest.remove(at: selected)
        self.selected = nil
        moving = nil
        change(rest)
    }

    /// Delete, and the arrows, while a mark is chosen. `step` is one move, in image pixels.
    func handle(key: Int, isFar: Bool, step: CGFloat) -> Bool {
        guard typing == nil, let selected, marks.indices.contains(selected) else { return false }
        if key == kVK_Delete || key == kVK_ForwardDelete { removeSelected(); return true }
        guard let way = ArrowKey.way(key) else { return false }
        let far = step * (isFar ? 10 : 1)
        var moved = marks
        moved[selected] = moved[selected].moved(by: CGSize(width: way.x * far, height: way.y * far))
        change(moved)
        return true
    }

    func commitText() {
        guard var mark = typing else { return }
        mark.text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        mark.color = ink
        mark.fill = textFill
        typing = nil
        typed = ""
        if !mark.text.isEmpty { change(marks + [mark]) }
    }

    func undo() {
        if typing != nil {
            typing = nil
            typed = ""
        } else if let last = undoSteps.popLast() {
            selected = nil
            moving = nil
            redoSteps.append(marks)
            marks = last
        }
    }

    func redo() {
        guard typing == nil, let next = redoSteps.popLast() else { return }
        selected = nil
        moving = nil
        undoSteps.append(marks)
        marks = next
    }

    /// One of each tool, for the interface snapshots.
    public func addSamples() {
        let w = size.width, h = size.height
        undoSteps.append(marks)
        func add(_ tool: Mark.Tool, _ from: CGPoint, _ to: CGPoint, size: CGFloat = 4, text: String = "") {
            marks.append(Mark(tool: tool, start: from, end: to, color: color, size: size, text: text))
        }
        add(.mosaic, CGPoint(x: w * 0.05, y: h * 0.4), CGPoint(x: w * 0.3, y: h * 0.6))
        add(.rect, CGPoint(x: w * 0.6, y: h * 0.1), CGPoint(x: w * 0.9, y: h * 0.35))
        add(.oval, CGPoint(x: w * 0.6, y: h * 0.65), CGPoint(x: w * 0.9, y: h * 0.9))
        add(.arrow, CGPoint(x: w * 0.4, y: h * 0.8), CGPoint(x: w * 0.58, y: h * 0.3))
        add(.text, CGPoint(x: w * 0.1, y: h * 0.08), .zero, size: h * 0.1, text: L("这里下降", "Drops here"))
        marks.append(Mark(tool: .text, start: CGPoint(x: w * 0.32, y: h * 0.45), end: .zero, color: color, size: h * 0.06,
                          text: L("加了底色", "With a fill"), fill: Self.fill(behind: color)))
        var line = Mark(tool: .pen, start: .zero, end: .zero, color: color, size: 4)
        line.path = stride(from: 0.0, through: 1, by: 0.02).map { CGPoint(x: w * (0.1 + 0.25 * $0), y: h * (0.82 + 0.06 * sin($0 * 12))) }
        marks.append(line)
        var highlight = Mark(tool: .highlighter, start: .zero, end: .zero, color: Self.colors[2].color, size: h * 0.08)
        highlight.path = [CGPoint(x: w * 0.4, y: h * 0.12), CGPoint(x: w * 0.56, y: h * 0.12)]
        marks.append(highlight)
        add(.spotlight, CGPoint(x: w * 0.02, y: h * 0.02), CGPoint(x: w * 0.97, y: h * 0.95))
        var lens = Mark(tool: .magnifier, start: CGPoint(x: w * 0.36, y: h * 0.62), end: CGPoint(x: w * 0.54, y: h * 0.82), color: color, size: 3)
        lens.source = CGRect(x: w * 0.62, y: h * 0.42, width: w * 0.09, height: h * 0.1)
        marks.append(lens)
        marks.append(measurement(from: CGPoint(x: w * 0.1, y: h * 0.32), to: CGPoint(x: w * 0.35, y: h * 0.32)))
        for (index, number) in [1, 2, 12].enumerated() {
            let point = CGPoint(x: w * (0.4 + 0.07 * CGFloat(index)), y: h * 0.25)
            marks.append(Mark(tool: .counter, start: point, end: point, color: Self.colors[[0, 3, 2][index]].color, size: h * 0.1, number: number))
        }
    }

    /// Mosaics first: they hide the image, never the marks made on it. Then what is highlighted, below the other marks.
    static func inDrawingOrder(_ marks: [Mark]) -> [(offset: Int, element: Mark)] {
        let all = Array(marks.enumerated())
        func layer(_ tool: Mark.Tool) -> Int { tool == .mosaic ? 0 : tool == .highlighter ? 1 : 2 }
        return (0...2).flatMap { number in all.filter { layer($0.element.tool) == number } }
    }

    /// A part of the image without its marks.
    func plainPicture(_ crop: CGRect) -> ClipPayload? {
        image?.cropping(to: crop).flatMap { Images.payload(from: $0, dpi: dpi) }
    }

    /// Adds marks from elsewhere, as one with what else is changed.
    func append(_ more: [Mark]) { marks += more }

    /// The image with its marks, or only the part of it inside `crop`, in image pixels.
    /// `reduction` is how many image pixels become one, in each direction.
    func export(crop: CGRect? = nil, reducedBy reduction: CGFloat = 1) -> ClipPayload? {
        guard let image else { return nil }
        let area = crop ?? CGRect(origin: .zero, size: size)
        let dpi = dpi.map { $0 / reduction }
        // A plain part of the screen needs no second copy of its pixels.
        if marks.isEmpty, reduction == 1, original == nil, let part = image.cropping(to: area) {
            return Images.payload(from: part, dpi: dpi)
        }
        if reduction == 1, let context = picture?.copy(of: area) { return drawMarks(in: context, area, dpi: dpi) }
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: Int((area.width / reduction).rounded()),
                                      height: Int((area.height / reduction).rounded()), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        guard let full = original == nil ? image : original?.full() else { return nil }
        context.interpolationQuality = .high
        context.scaleBy(x: 1 / reduction, y: 1 / reduction)
        context.draw(full, in: CGRect(origin: CGPoint(x: -area.minX, y: area.maxY - size.height), size: size))
        return drawMarks(in: context, area, dpi: dpi)
    }

    /// `context` holds the part of the image inside `area`.
    private func drawMarks(in context: CGContext, _ area: CGRect, dpi: Double?) -> ClipPayload? {
        context.translateBy(x: -area.minX, y: area.maxY)
        context.scaleBy(x: 1, y: -1)
        drawAll(in: context, area)
        return context.makeImage().flatMap { Images.payload(from: $0, dpi: dpi) }
    }
}
