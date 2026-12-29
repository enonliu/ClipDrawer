import AppKit
import Carbon.HIToolbox
import ClipDrawerCore

/// Several pictures on one canvas, to arrange freely, draw on and turn into one picture.
/// Everything is measured in pixels of a Retina screen, from the top left corner of a canvas far larger than needed.
@MainActor
final class Board: ObservableObject {
    /// A picture as it came. It stays compressed, apart from a smaller version to look at.
    final class Source {
        /// The file itself.
        let data: Data
        let picture: Images.Compressed
        let preview: ScreenPicture
        /// Pixels per point of the screen it was taken from.
        let scale: CGFloat
        /// A whole screen looks sharp at this size, and takes 9 MB.
        static let longest: CGFloat = 2000

        init?(_ png: Data, scale: CGFloat?) {
            guard let picture = Images.Compressed(png), let preview = autoreleasepool(invoking: {
                picture.preview(maxHeight: Self.longest * min(picture.size.height / picture.size.width, 1)).flatMap { ScreenPicture($0) }
            }) else { return nil }
            data = png
            self.picture = picture
            self.preview = preview
            self.scale = scale ?? ((picture.dpi ?? 72) > 100 ? 2 : 1)
        }
    }

    struct Piece: Identifiable, Equatable {
        let id: UUID
        let source: Source
        var frame: CGRect
        /// The entry of the history it was taken from.
        var item: UUID?
        static func == (a: Piece, b: Piece) -> Bool { a.id == b.id && a.frame == b.frame }
    }

    private struct Step {
        let pieces: [Piece]
        let marks: [Mark]
    }

    private enum Dragging {
        case mark, piece(CGRect), corner(CGRect, BoardLayout.Corner)
    }

    static let size = CGSize(width: 40_000, height: 40_000)
    static let scale: CGFloat = 2
    static let gap: CGFloat = 24
    /// On screen, in points.
    static let handle: CGFloat = 9, reach: CGFloat = 6
    private static let shortest: CGFloat = 32
    /// A picture with more pixels than this is hard to use anywhere, and takes 160 MB to make.
    private static let mostPixels: CGFloat = 40_000_000

    /// The last one lies on top.
    @Published private(set) var pieces: [Piece] = []
    @Published private(set) var selected: UUID?
    @Published private(set) var guides: [BoardLayout.Guide] = []
    @Published private(set) var isDragging = false
    /// nil while pictures and marks are moved around.
    @Published private(set) var tool: Mark.Tool?
    /// Between the pictures, instead of nothing.
    @Published var isWhite = true { didSet { hasChanges = true } }
    @Published private var undoSteps: [Step] = []
    @Published private var redoSteps: [Step] = []
    /// Not copied or saved to a file since.
    private(set) var hasChanges = false { didSet { if hasChanges { (isStored, isFinished) = (false, false); version += 1 } } }
    /// Goes up with every change, and with another canvas.
    @Published private(set) var version = 0
    /// What it looks like now, to recognize it by in the list. nil when it is as on disk.
    @Published private(set) var thumbnail: CGImage?
    /// Made into a picture, and not changed since.
    private var isFinished = false
    /// Exactly like this on disk, to go on with it later.
    private var isStored = true
    private var changedAt: Date?
    private var createdAt: Date?
    private(set) var id = UUID()
    private(set) var annotation: AnnotationSession!
    private var dragging: Dragging?
    /// Everything as it was when the drag began.
    private var before: Step?
    /// The marks that lie on the picture being dragged, and go with it.
    private var riders: [Int] = []

    init() {
        annotation = AnnotationSession(canvas: Self.size, scale: Self.scale, ground: { [weak self] in self?.ground() }, detail: { [weak self] in
            // White where there is no picture, as nothing would come out black.
            self?.context(size: $0.size, showing: $0, isWhite: true, full: $1)?.makeImage()
        })
        annotation.isPicking = true
        annotation.onStep = { [weak self] marks in
            guard let self else { return }
            remember(Step(pieces: pieces, marks: marks))
        }
    }

    // MARK: Steps

    private var now: Step { Step(pieces: pieces, marks: annotation.marks) }

    private func remember(_ step: Step) {
        undoSteps.append(step)
        redoSteps = []
        hasChanges = true
    }

    private func change(_ body: () -> Void) {
        annotation.commitText()
        let old = now
        body()
        guard old.pieces != pieces || old.marks != annotation.marks else { return }
        remember(old)
        annotation.groundChanged()
    }

    private func show(_ step: Step) {
        pieces = step.pieces
        annotation.replace(step.marks)
        annotation.groundChanged()
        if !pieces.contains(where: { $0.id == selected }) { selected = nil }
        hasChanges = true
    }

    var canUndo: Bool { !undoSteps.isEmpty }
    var canRedo: Bool { !redoSteps.isEmpty }

    func undo() {
        if annotation.typing != nil { return annotation.undo() }
        guard let step = undoSteps.popLast() else { return }
        redoSteps.append(now)
        show(step)
    }

    func redo() {
        guard annotation.typing == nil, let step = redoSteps.popLast() else { return }
        undoSteps.append(now)
        show(step)
    }

    /// It has been copied or saved.
    func isKept() { (hasChanges, isStored, isFinished) = (false, false, true) }

    // MARK: Keeping it

    /// Keeps it for later. Returns false when that failed. An empty one is not kept, and an old copy of it goes.
    func store(in store: CanvasStore) -> Bool {
        annotation.commitText()
        guard !pieces.isEmpty else { store.erase(id); return true }
        store.read()
        // Also when nothing on it has changed, it becomes the last one.
        guard !isStored || store.last?.id != id else { return true }
        if !isStored { changedAt = Date() }
        let began = createdAt ?? Date()
        createdAt = began
        let saved = SavedCanvas(id: id, savedAt: Date(), createdAt: began, changedAt: changedAt, isFinished: isFinished, isWhite: isWhite,
                                pieces: pieces.map { .init(id: $0.id, scale: $0.source.scale, frame: $0.frame, item: $0.item) }, marks: annotation.marks.map(SavedMark.init))
        do {
            try store.save(saved, pictures: Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, $0.source.data) }), preview: small().flatMap { Images.payload(from: $0, dpi: 72)?.png })
        } catch { return false }
        isStored = true
        thumbnail = nil
        return true
    }

    /// Goes on with one from disk, or with an empty one. Returns false when its files cannot be read.
    @discardableResult
    func open(_ saved: SavedCanvas?, from store: CanvasStore) -> Bool {
        var found: [Piece] = []
        for piece in saved?.pieces ?? [] {
            guard let id = saved?.id, let png = store.picture(piece.id, of: id), let source = Source(png, scale: piece.scale) else { return false }
            found.append(Piece(id: piece.id, source: source, frame: piece.frame, item: piece.item))
        }
        annotation.commitText()
        putAwayTool()
        annotation.select(nil)
        selected = nil
        pieces = found
        annotation.replace(saved?.marks.compactMap(\.mark) ?? [])
        annotation.groundChanged()
        isWhite = saved?.isWhite ?? true
        undoSteps = []
        redoSteps = []
        id = saved?.id ?? UUID()
        createdAt = saved?.beganAt
        thumbnail = nil
        hasChanges = false
        isStored = true
        version += 1
        changedAt = saved?.editedAt
        isFinished = saved?.isFinished ?? false
        return true
    }

    /// To recognize it by.
    private func small() -> CGImage? {
        guard let content else { return nil }
        let part = min(560 / max(content.width, content.height), 1)
        let size = CGSize(width: max((content.width * part).rounded(), 1), height: max((content.height * part).rounded(), 1))
        guard let context = context(size: size, showing: content, isWhite: isWhite, full: false) else { return nil }
        annotation.drawAll(in: context, content)
        return context.makeImage()
    }

    func drawThumbnail() { if !isStored { thumbnail = small() } }

    /// How many pictures on it come from an entry of the history.
    func count(of item: UUID) -> Int { pieces.count { $0.item == item } }

    // MARK: Pictures

    /// Beside what is there already. Returns false when it is no picture. `marks` lie on it, measured in its pixels.
    @discardableResult
    func add(_ png: Data, scale: CGFloat? = nil, marks: [Mark] = [], item: UUID? = nil) -> Bool {
        guard let source = Source(png, scale: scale) else { return false }
        let factor = Self.scale / source.scale
        let size = CGSize(width: (source.picture.size.width * factor).rounded(), height: (source.picture.size.height * factor).rounded())
        let content = BoardLayout.bounds(pieces.map(\.frame))
        let origin = content.map { CGPoint(x: $0.maxX + Self.gap, y: $0.minY) } ?? CGPoint(x: Self.size.width / 4, y: Self.size.height / 4)
        let piece = Piece(id: UUID(), source: source, frame: CGRect(origin: origin, size: size), item: item)
        change {
            pieces.append(piece)
            let whole = CGRect(origin: .zero, size: source.picture.size)
            annotation.append(marks.map { $0.mapped(from: whole, to: piece.frame) })
        }
        putAwayTool()
        selected = piece.id
        return true
    }

    func remove() {
        if annotation.selected != nil { return annotation.removeSelected() }
        guard let selected, let index = pieces.firstIndex(where: { $0.id == selected }) else { return }
        let gone = Set(marks(on: pieces[index]))
        change {
            pieces.remove(at: index)
            annotation.replace(annotation.marks.enumerated().filter { !gone.contains($0.offset) }.map(\.element))
        }
        self.selected = nil
    }

    var canBringForward: Bool { selected != nil && selected != pieces.last?.id }

    func bringForward() {
        guard let index = pieces.firstIndex(where: { $0.id == selected }) else { return }
        change { pieces.append(pieces.remove(at: index)) }
    }

    /// All of them side by side, or one below the other.
    func line(down: Bool) {
        let frames = BoardLayout.lined(pieces.map(\.frame), down: down, gap: Self.gap)
        change {
            var marks = annotation.marks
            for (piece, frame) in zip(pieces, frames) {
                for index in self.marks(on: piece) { marks[index] = annotation.marks[index].mapped(from: piece.frame, to: frame) }
            }
            for index in pieces.indices { pieces[index].frame = frames[index] }
            annotation.replace(marks)
        }
    }

    private func topmost(at point: CGPoint) -> Piece? { pieces.last { $0.frame.contains(point) } }

    /// The marks whose middle lies on a picture, and not on one above it.
    private func marks(on piece: Piece) -> [Int] {
        annotation.marks.indices.filter {
            let rect = annotation.extent(of: annotation.marks[$0])
            return topmost(at: CGPoint(x: rect.midX, y: rect.midY))?.id == piece.id
        }
    }

    // MARK: Mouse and keyboard

    /// What a press at a point would take hold of. `fit` is points on screen per pixel.
    enum Hold: Equatable { case mark(Int), corner(BoardLayout.Corner), piece(UUID) }

    func hold(at point: CGPoint, fit: CGFloat) -> Hold? {
        if let mark = annotation.mark(at: point, reach: AnnotationCanvas.reach / fit) { return .mark(mark) }
        if let piece = pieces.first(where: { $0.id == selected }),
           let corner = BoardLayout.Corner.allCases.first(where: {
               let place = $0.point(of: piece.frame)
               return max(abs(place.x - point.x), abs(place.y - point.y)) <= Self.handle / fit
           }) { return .corner(corner) }
        return topmost(at: point).map { .piece($0.id) }
    }

    /// `isFree` keeps it from lining up with the others.
    func drag(from start: CGPoint, to point: CGPoint, fit: CGFloat, isFree: Bool = false) {
        if before == nil {
            before = now
            let hold = hold(at: start, fit: fit)
            if case .mark(let index) = hold { annotation.select(index) } else { annotation.select(nil) }
            switch hold {
            case .mark:
                selected = nil
                dragging = .mark
                annotation.startMoving(at: start)
            case .corner(let corner): dragging = pieces.first { $0.id == selected }.map { .corner($0.frame, corner) }
            case .piece(let id):
                selected = id
                dragging = pieces.first { $0.id == id }.map { .piece($0.frame) }
            case nil:
                selected = nil
                dragging = nil
            }
            riders = pieces.first { $0.id == selected }.map { marks(on: $0) } ?? []
        }
        // A click only selects.
        guard isDragging || max(abs(point.x - start.x), abs(point.y - start.y)) * fit >= 3 else { return }
        isDragging = true
        let others = isFree ? [] : pieces.filter { $0.id != selected }.map(\.frame)
        switch dragging {
        case .mark: annotation.move(to: point)
        case .piece(let frame):
            let moved = BoardLayout.snapped(frame.offsetBy(dx: point.x - start.x, dy: point.y - start.y), to: others, reach: Self.reach / fit)
            place(moved.rect.origin == frame.origin ? frame : CGRect(x: moved.rect.minX.rounded(), y: moved.rect.minY.rounded(),
                                                                    width: frame.width, height: frame.height), moved.guides)
        case .corner(let frame, let corner):
            let resized = BoardLayout.resized(frame, corner, to: point, others: others, reach: Self.reach / fit, shortest: Self.shortest)
            place(resized.rect, resized.guides)
        case nil: break
        }
    }

    /// Puts the picture being dragged there, with the marks on it.
    private func place(_ frame: CGRect, _ guides: [BoardLayout.Guide]) {
        guard let before, let index = pieces.firstIndex(where: { $0.id == selected }),
              CGRect(origin: .zero, size: Self.size).contains(frame) else { return }
        pieces[index].frame = frame
        if self.guides != guides { self.guides = guides }
        guard !riders.isEmpty, let old = before.pieces.first(where: { $0.id == selected })?.frame else { return }
        var marks = before.marks
        for rider in riders { marks[rider] = marks[rider].mapped(from: old, to: frame) }
        annotation.replace(marks)
    }

    func endDrag() {
        guard let before else { return }
        self.before = nil
        if case .mark = dragging {
            annotation.endMoving()
        } else if before.pieces != pieces {
            remember(before)
            annotation.groundChanged()
        }
        dragging = nil
        riders = []
        guides = []
        isDragging = false
    }

    /// Returns false for keys that mean nothing here.
    func handle(key: Int, isFar: Bool = false) -> Bool {
        guard annotation.typing == nil, before == nil else { return false }
        if annotation.handle(key: key, isFar: isFar, step: 1) { return true }
        guard selected != nil else { return false }
        if key == kVK_Delete || key == kVK_ForwardDelete { remove(); return true }
        guard let way = ArrowKey.way(key), let index = pieces.firstIndex(where: { $0.id == selected }) else { return false }
        let far: CGFloat = isFar ? 10 : 1, old = pieces[index], riders = marks(on: old)
        let frame = old.frame.offsetBy(dx: way.x * far, dy: way.y * far)
        change {
            var marks = annotation.marks
            for rider in riders { marks[rider] = marks[rider].mapped(from: old.frame, to: frame) }
            pieces[index].frame = frame
            annotation.replace(marks)
        }
        return true
    }

    /// Choosing the tool in use again puts it away.
    func choose(_ tool: Mark.Tool) {
        annotation.commitText()
        if self.tool == tool { return putAwayTool() }
        self.tool = tool
        selected = nil
        annotation.isPicking = false
        annotation.tool = tool
    }

    func putAwayTool() {
        tool = nil
        annotation.isPicking = true
    }

    /// Lets go of what is chosen, one after the other. Returns false when there is nothing left.
    func letGo() -> Bool {
        if tool != nil { putAwayTool(); return true }
        guard selected != nil || annotation.selected != nil else { return false }
        selected = nil
        annotation.select(nil)
        return true
    }

    // MARK: The finished picture

    /// All pictures and marks, and no more.
    var content: CGRect? {
        BoardLayout.bounds(pieces.map(\.frame) + annotation.marks.map { annotation.extent(of: $0) })?.integral
    }

    /// How many pixels of the canvas become one: two when nothing on it is from a Retina screen, and more for a very large one.
    var reduction: CGFloat {
        guard let content else { return 1 }
        let plain = pieces.allSatisfy { $0.source.scale <= 1 } ? Self.scale : 1
        return max(plain, (content.width * content.height / Self.mostPixels).squareRoot())
    }

    var pictureSize: CGSize {
        guard let content else { return .zero }
        return CGSize(width: (content.width / reduction).rounded(), height: (content.height / reduction).rounded())
    }

    func export() -> ClipPayload? {
        annotation.commitText()
        guard let content, let context = context(size: pictureSize, showing: content, isWhite: isWhite, full: true) else { return nil }
        annotation.drawAll(in: context, content)
        return context.makeImage().flatMap { Images.payload(from: $0, dpi: 72 * Self.scale / reduction) }
    }

    /// What mosaics are made of. Averages need no detail.
    private func ground() -> (image: CGImage, area: CGRect)? {
        guard let area = BoardLayout.bounds(pieces.map(\.frame))?.integral else { return nil }
        let part = min(1200 / max(area.width, area.height), 1)
        let size = CGSize(width: (area.width * part).rounded(.up), height: (area.height * part).rounded(.up))
        // White between them, or the empty parts would come out black.
        return context(size: size, showing: area, isWhite: true, full: false)?.makeImage().map { ($0, area) }
    }

    /// With the pictures drawn. From now on it is measured like the canvas.
    private func context(size: CGSize, showing area: CGRect, isWhite: Bool, full: Bool) -> CGContext? {
        guard let context = Images.context(width: Int(size.width), height: Int(size.height)) else { return nil }
        if isWhite {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
        }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: size.width / area.width, y: -size.height / area.height)
        context.translateBy(x: -area.minX, y: -area.minY)
        for piece in pieces {
            // One after the other, because each is decoded in full.
            autoreleasepool {
                guard let image = full ? piece.source.picture.full() : piece.source.preview.image() else { return }
                context.saveGState()
                context.translateBy(x: piece.frame.minX, y: piece.frame.maxY)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: piece.frame.size))
                context.restoreGState()
            }
        }
        return context
    }
}
