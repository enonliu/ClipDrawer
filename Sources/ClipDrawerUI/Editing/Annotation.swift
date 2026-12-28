import AppKit
import ClipDrawerCore
import ImageIO
import UniformTypeIdentifiers

struct Mark: Equatable {
    enum Tool: String, CaseIterable, Identifiable {
        case arrow, rect, oval, pen, highlighter, counter, text, mosaic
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
        case .rect, .oval, .pen, .highlighter: return rect.insetBy(dx: -size, dy: -size)
        // The head reaches beyond the line.
        case .arrow: return rect.insetBy(dx: -size * 6, dy: -size * 6)
        case .mosaic: return rect.insetBy(dx: -cell, dy: -cell)
        case .counter: return rect.insetBy(dx: -size * 0.1, dy: -size * 0.1)
        case .text:
            let area = (text as NSString).size(withAttributes: Self.textAttributes(size: size, color: color))
            return CGRect(origin: start, size: area).insetBy(dx: -size * 0.4, dy: -size * 0.2)
        }
    }

    /// Draws into a context whose origin is the top left corner of the image.
    func draw(in context: CGContext, mosaic: Mosaic?) {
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
    private let dpi: Double?

    @Published private(set) var marks: [Mark] = []
    @Published private(set) var drawing: Mark?
    /// Where text is being typed, in image pixels.
    @Published private(set) var typing: Mark?
    @Published var typed = ""
    @Published var tool = Mark.Tool.arrow { didSet { commitText() } }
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
        tool == .counter ? [L("小", "Small"), L("中", "Medium"), L("大", "Large")][index] : Self.widths[index].name
    }

    /// In points on screen.
    private var lineWidth: CGFloat {
        switch tool {
        case .highlighter: return Self.highlighterWidths[widthIndex]
        case .counter: return Self.counterSizes[widthIndex]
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
    }

    private var mosaic: Mosaic? {
        if madeMosaic == nil, let image { madeMosaic = Mosaic(image, size: size, cell: mosaicCell) }
        return madeMosaic
    }

    func releaseImage() {
        image = nil
        picture = nil
    }

    func extent(of mark: Mark) -> CGRect { mark.extent(cell: mosaicCell) }

    func draw(_ mark: Mark, in context: CGContext) {
        mark.draw(in: context, mosaic: mark.tool == .mosaic ? mosaic : nil)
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
            if tool == .counter { drawing?.number = marks.filter { $0.tool == .counter }.count + 1 }
        }
    }

    func drag(to point: CGPoint) {
        let point = CGPoint(x: min(max(point.x, 0), size.width), y: min(max(point.y, 0), size.height))
        drawing?.end = point
        if drawing?.tool.isFreehand == true, drawing?.path.last != point { drawing?.path.append(point) }
    }

    func release(scale: CGFloat) {
        guard let mark = drawing else { return }
        drawing = nil
        // A plain click leaves nothing behind, except a number.
        if mark.tool == .counter || mark.rect.width + mark.rect.height > 6 * scale { marks.append(mark) }
    }

    func commitText() {
        guard var mark = typing else { return }
        mark.text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        mark.color = ink
        mark.fill = textFill
        typing = nil
        typed = ""
        if !mark.text.isEmpty { marks.append(mark) }
    }

    func undo() {
        if typing != nil {
            typing = nil
            typed = ""
        } else if !marks.isEmpty {
            marks.removeLast()
        }
    }

    /// One of each tool, for the interface snapshots.
    public func addSamples() {
        let w = size.width, h = size.height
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
        for (_, mark) in Self.inDrawingOrder(marks) { draw(mark, in: context) }
        return context.makeImage().flatMap { Images.payload(from: $0, dpi: dpi) }
    }
}
