import AppKit
import ClipDrawerCore

/// A canvas as it is on disk, next to its pictures.
struct SavedCanvas: Codable, Identifiable {
    struct Piece: Codable {
        var id: UUID
        var scale: CGFloat
        var frame: CGRect
        /// The entry of the history it was taken from.
        var item: UUID?
    }

    var id: UUID
    var savedAt: Date
    /// Its place in the list, which stays the same however often it is opened.
    var createdAt: Date?
    /// Earlier than that if it was only looked at since.
    var changedAt: Date?
    /// Made into a picture, or put aside for a new one. Otherwise the next picture still goes on it.
    var isFinished: Bool
    var isWhite: Bool
    var pieces: [Piece]
    var marks: [SavedMark]

    var beganAt: Date { createdAt ?? savedAt }
    var editedAt: Date { changedAt ?? savedAt }
}

struct SavedMark: Codable {
    var tool: String, start: CGPoint, end: CGPoint, color: [CGFloat], size: CGFloat, text: String, fill: [CGFloat]?, path: [CGPoint]
    var number: Int, density: CGFloat, unit: CGFloat, source: CGRect?

    init(_ mark: Mark) {
        func parts(_ color: NSColor) -> [CGFloat] {
            let color = color.usingColorSpace(.sRGB) ?? .black
            return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        }
        tool = mark.tool.rawValue
        (start, end, color, size) = (mark.start, mark.end, parts(mark.color), mark.size)
        (text, fill, path, number) = (mark.text, mark.fill.map(parts), mark.path, mark.number)
        (density, unit, source) = (mark.density, mark.unit, mark.source)
    }

    /// nil when it comes from a later version that has more tools.
    var mark: Mark? {
        func made(_ parts: [CGFloat]) -> NSColor? {
            parts.count == 4 ? NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: parts[3]) : nil
        }
        guard let tool = Mark.Tool(rawValue: tool), let color = made(color) else { return nil }
        var mark = Mark(tool: tool, start: start, end: end, color: color, size: size)
        (mark.text, mark.fill, mark.path, mark.number) = (text, fill.flatMap(made), path, number)
        (mark.density, mark.unit, mark.source) = (density, unit, source)
        return mark
    }
}

/// The drafts: canvases that were closed, so that work on them can go on. Only on this Mac, and only on disk.
/// None of them goes by itself, however many there are.
@MainActor
final class CanvasStore: ObservableObject {
    static let undoTime = 20

    /// The latest begun first. Read when it is first needed.
    @Published private(set) var canvases: [SavedCanvas] = []
    /// Deleted a moment ago, and still there to be brought back. The last one deleted comes last.
    @Published private(set) var removed: [SavedCanvas] = []
    /// On disk, all together.
    private(set) var bytes = 0
    private var isRead = false
    /// When each deleted one goes for good.
    private var ends: [UUID: Task<Void, Never>] = [:]
    private let directory: URL

    init(directory: URL) { self.directory = directory }

    func read() {
        guard !isRead else { return }
        isRead = true
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        // Deleted, or half written, when the app ended.
        for folder in folders where [".deleted-", ".new-"].contains(where: folder.lastPathComponent.hasPrefix) { try? FileManager.default.removeItem(at: folder) }
        canvases = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("canvas.json")),
                  let canvas = try? JSONDecoder().decode(SavedCanvas.self, from: data), canvas.id.uuidString == folder.lastPathComponent else { return nil }
            return canvas
        }.sorted { $0.beganAt > $1.beganAt }
        measure()
    }

    private func measure() {
        bytes = canvases.reduce(0) { sum, canvas in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder(canvas.id), includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return files.reduce(sum) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        }
    }

    /// An empty canvas was closed, so the next one starts empty too, instead of with an old one.
    func setAside() {
        guard var last = unfinished else { return }
        last.isFinished = true
        guard let data = try? JSONEncoder().encode(last), (try? data.write(to: folder(last.id).appendingPathComponent("canvas.json"), options: .atomic)) != nil else { return }
        if let index = canvases.firstIndex(where: { $0.id == last.id }) { canvases[index] = last }
    }

    /// The one that was on screen last.
    var last: SavedCanvas? { canvases.max { $0.savedAt < $1.savedAt } }

    /// The one that was closed last, if it was not finished.
    var unfinished: SavedCanvas? {
        read()
        return last.flatMap { $0.isFinished ? nil : $0 }
    }

    private func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }

    /// The name changes with every save, or an old small picture would be shown from memory.
    func preview(_ canvas: SavedCanvas) -> URL {
        folder(canvas.id).appendingPathComponent("preview-\(Int(canvas.savedAt.timeIntervalSince1970 * 1000)).png")
    }

    func picture(_ piece: UUID, of canvas: UUID) -> Data? {
        // It can still be read after the file has been replaced or removed.
        try? Data(contentsOf: folder(canvas).appendingPathComponent("\(piece.uuidString).png"), options: .mappedIfSafe)
    }

    /// Everything goes into a new folder first, so that a full disk does not cost what was there.
    func save(_ canvas: SavedCanvas, pictures: [UUID: Data], preview: Data?) throws {
        read()
        let files = FileManager.default, target = folder(canvas.id)
        let fresh = directory.appendingPathComponent(".new-\(canvas.id.uuidString)", isDirectory: true)
        try? files.removeItem(at: fresh)
        try files.createDirectory(at: fresh, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            for piece in canvas.pieces {
                guard let png = pictures[piece.id] else { throw CocoaError(.fileNoSuchFile) }
                try png.write(to: fresh.appendingPathComponent("\(piece.id.uuidString).png"))
            }
            try preview?.write(to: fresh.appendingPathComponent(self.preview(canvas).lastPathComponent))
            try JSONEncoder().encode(canvas).write(to: fresh.appendingPathComponent("canvas.json"))
            if files.fileExists(atPath: target.path) {
                _ = try files.replaceItemAt(target, withItemAt: fresh)
            } else {
                try files.moveItem(at: fresh, to: target)
            }
        } catch {
            try? files.removeItem(at: fresh)
            throw error
        }
        canvases = (canvases.filter { $0.id != canvas.id } + [canvas]).sorted { $0.beganAt > $1.beganAt }
        measure()
    }

    /// For good.
    func erase(_ id: UUID) {
        guard canvases.contains(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: folder(id))
        canvases.removeAll { $0.id == id }
        measure()
    }

    private func bin(_ id: UUID) -> URL { directory.appendingPathComponent(".deleted-\(id.uuidString)", isDirectory: true) }

    /// Can be taken back for a while, each one on its own. Returns false when it could not be deleted.
    @discardableResult
    func remove(_ id: UUID) -> Bool {
        guard let canvas = canvases.first(where: { $0.id == id }), (try? FileManager.default.moveItem(at: folder(id), to: bin(id))) != nil else { return false }
        canvases.removeAll { $0.id == id }
        removed.append(canvas)
        measure()
        ends[id]?.cancel()
        ends[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.undoTime))
            if !Task.isCancelled { self?.forget(id) }
        }
        return true
    }

    /// The last one deleted, unless it says which.
    @discardableResult
    func restore(_ id: UUID? = nil) -> SavedCanvas? {
        guard let canvas = id == nil ? removed.last : removed.first(where: { $0.id == id }), (try? FileManager.default.moveItem(at: bin(canvas.id), to: folder(canvas.id))) != nil else { return nil }
        removed.removeAll { $0.id == canvas.id }
        ends.removeValue(forKey: canvas.id)?.cancel()
        canvases = (canvases + [canvas]).sorted { $0.beganAt > $1.beganAt }
        measure()
        return canvas
    }

    /// What is shown once this one is gone: the one below it in the list, or else the one above.
    func neighbor(of id: UUID) -> SavedCanvas? {
        guard let index = canvases.firstIndex(where: { $0.id == id }) else { return canvases.first }
        return index + 1 < canvases.count ? canvases[index + 1] : index > 0 ? canvases[index - 1] : nil
    }

    /// All of them, unless it says which.
    func forget(_ id: UUID? = nil) {
        for canvas in removed where id == nil || canvas.id == id {
            try? FileManager.default.removeItem(at: bin(canvas.id))
            ends.removeValue(forKey: canvas.id)?.cancel()
        }
        removed.removeAll { id == nil || $0.id == id }
    }
}
