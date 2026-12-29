import AppKit
import ClipDrawerCore

/// A canvas as it is on disk, next to its pictures.
struct SavedCanvas: Codable, Identifiable {
    struct Piece: Codable {
        var id: UUID
        var scale: CGFloat
        var frame: CGRect
    }

    var id: UUID
    var savedAt: Date
    /// Made into a picture. Otherwise the next picture still goes on it.
    var isFinished: Bool
    var isWhite: Bool
    var pieces: [Piece]
    var marks: [SavedMark]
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

/// The canvases that were closed, so that work on them can go on. Only on this Mac, and only on disk.
@MainActor
final class CanvasStore: ObservableObject {
    static let limit = 10

    /// Newest first. Read when it is first needed.
    @Published private(set) var canvases: [SavedCanvas] = []
    private var isRead = false
    private let directory: URL

    init(directory: URL) { self.directory = directory }

    func read() {
        guard !isRead else { return }
        isRead = true
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        canvases = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("canvas.json")),
                  let canvas = try? JSONDecoder().decode(SavedCanvas.self, from: data), canvas.id.uuidString == folder.lastPathComponent else { return nil }
            return canvas
        }.sorted { $0.savedAt > $1.savedAt }
    }

    /// The one that was closed last, if it was not finished.
    var unfinished: SavedCanvas? {
        read()
        return canvases.first.flatMap { $0.isFinished ? nil : $0 }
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
    func save(_ canvas: SavedCanvas, pictures: [UUID: Data], preview: Data?, keeping other: UUID? = nil) throws {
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
        canvases.removeAll { $0.id == canvas.id }
        canvases.insert(canvas, at: 0)
        for old in canvases.dropFirst(Self.limit) where old.id != other { remove(old.id) }
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
        canvases.removeAll { $0.id == id }
    }
}
