import Foundation

/// The clipboard history. Always local, never inside the synced folder.
/// Not thread-safe: use it from one thread.
public final class HistoryStore {
    public private(set) var items: [ClipItem] = []
    public let directory: URL
    public private(set) var limit: Int

    private static let extensions = ["rtf", "html", "png"]
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    public init(directory: URL, limit: Int) throws {
        self.directory = directory
        self.limit = max(1, limit)
        // History may contain passwords, so only this user may read it.
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return }
        do {
            items = try JSON.decode([ClipItem].self, from: Data(contentsOf: indexURL))
        } catch {
            // Keep the unreadable index for inspection instead of overwriting it.
            let backup = directory.appendingPathComponent("index-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: indexURL, to: backup)
        }
        try trim()
    }

    @discardableResult
    public func add(_ payload: ClipPayload, at date: Date = Date()) throws -> ClipItem {
        let fingerprint = payload.fingerprint
        let existing = items.first { $0.fingerprint == fingerprint }
        let item = ClipItem(
            id: existing?.id ?? UUID(), kind: payload.kind, text: payload.text,
            hasRTF: payload.rtf != nil, hasHTML: payload.html != nil, paths: payload.paths,
            width: payload.width, height: payload.height,
            sourceBundleID: payload.sourceBundleID, sourceName: payload.sourceName,
            copiedAt: date, fingerprint: fingerprint)
        try write(payload.rtf, for: item.id, ext: "rtf")
        try write(payload.html, for: item.id, ext: "html")
        try write(payload.png, for: item.id, ext: "png")
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        try trim()
        try save()
        return item
    }

    /// Moves an entry to the top, as when it is copied again from the drawer.
    public func touch(_ id: UUID, at date: Date = Date()) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.copiedAt = date
        items.insert(item, at: 0)
        try save()
    }

    public func remove(_ id: UUID) throws {
        items.removeAll { $0.id == id }
        try save()
        removeFiles(of: id)
    }

    /// What `restore` needs to bring a removed entry back.
    public struct Removed: Sendable {
        let item: ClipItem
        let index: Int
        let files: [String: Data]
    }

    public func snapshot(_ id: UUID) -> Removed? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        var files: [String: Data] = [:]
        for ext in Self.extensions { files[ext] = data(id, ext: ext) }
        return Removed(item: items[index], index: index, files: files)
    }

    public func restore(_ removed: Removed) throws {
        // Copied again in the meantime: nothing to bring back.
        guard !items.contains(where: { $0.fingerprint == removed.item.fingerprint }) else { return }
        for (ext, data) in removed.files { try write(data, for: removed.item.id, ext: ext) }
        items.insert(removed.item, at: min(removed.index, items.count))
        try trim()
        try save()
    }

    public func removeAll() throws {
        let ids = items.map(\.id)
        items = []
        try save()
        ids.forEach(removeFiles)
    }

    public func setLimit(_ newLimit: Int) throws {
        limit = max(1, newLimit)
        try trim()
        try save()
    }

    public func file(_ id: UUID, ext: String) -> URL {
        directory.appendingPathComponent("\(id.uuidString).\(ext)")
    }

    public func data(_ id: UUID, ext: String) -> Data? {
        try? Data(contentsOf: file(id, ext: ext))
    }

    private func write(_ data: Data?, for id: UUID, ext: String) throws {
        let url = file(id, ext: ext)
        if let data {
            try data.write(to: url, options: .atomic)
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func trim() throws {
        guard items.count > limit else { return }
        let dropped = items[limit...].map(\.id)
        items = Array(items.prefix(limit))
        try save()
        dropped.forEach(removeFiles)
    }

    private func removeFiles(of id: UUID) {
        for ext in Self.extensions {
            try? FileManager.default.removeItem(at: file(id, ext: ext))
        }
    }

    private func save() throws {
        try JSON.encode(items).write(to: indexURL, options: .atomic)
    }
}
