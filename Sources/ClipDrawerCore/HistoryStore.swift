import Foundation

/// The clipboard history. Always local, never inside the synced folder.
/// Not thread-safe: use it from one thread.
public final class HistoryStore {
    public private(set) var items: [ClipItem] = []
    public let directory: URL
    public private(set) var limit: Int

    private static let extensions = ["txt", "rtf", "html", "png", "original.txt", "original.rtf", "original.html"]
    /// Texts of more bytes than this are kept in a file, with only their beginning in the index.
    static let longText = 60_000
    static let beginning = 15_000
    private var indexURL: URL { directory.appendingPathComponent("index.json") }
    /// The index before the last change, for when the present one cannot be read.
    private var backupURL: URL { directory.appendingPathComponent("index-backup.json") }

    public enum Damage: Sendable { case repaired, lost }
    /// Set when the index could not be read at the start.
    public private(set) var damage: Damage?

    public init(directory: URL, limit: Int) throws {
        self.directory = directory
        self.limit = max(1, limit)
        // History may contain passwords, so only this user may read it.
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let hasIndex = FileManager.default.fileExists(atPath: indexURL.path)
        guard hasIndex || FileManager.default.fileExists(atPath: backupURL.path) else { return }
        do {
            items = try JSON.decode([ClipItem].self, from: Data(contentsOf: indexURL))
        } catch {
            // Keep the unreadable index for inspection instead of overwriting it.
            if hasIndex {
                try replace(directory.appendingPathComponent("index-unreadable-\(Int(Date().timeIntervalSince1970)).json"), with: indexURL)
            }
            if let backup = try? JSON.decode([ClipItem].self, from: Data(contentsOf: backupURL)) {
                items = backup.filter(hasFiles)
                damage = .repaired
            } else {
                damage = .lost
            }
            try save()
        }
        if items.count > limit { try save() }
        try moveLongTextsToFiles()
    }

    /// The backup may list something whose files went with the last change.
    private func hasFiles(_ item: ClipItem) -> Bool {
        let needed = item.kind == .image ? "png" : item.isCut == true ? "txt" : nil
        return needed.map { FileManager.default.fileExists(atPath: file(item.id, ext: $0).path) } ?? true
    }

    /// Earlier versions kept long texts in the index.
    private func moveLongTextsToFiles() throws {
        var moved = false
        for index in items.indices where items[index].isCut != true && Self.isLong(items[index].text) {
            try keep(items[index].text, at: index)
            moved = true
        }
        if moved { try save() }
    }

    private static func isLong(_ text: String?) -> Bool { (text?.utf8.count ?? 0) > longText }

    /// Puts a text into an entry, and into a file as well when it is long.
    private func keep(_ text: String?, at index: Int) throws {
        let isLong = Self.isLong(text)
        try write(isLong ? text.map { Data($0.utf8) } : nil, for: items[index].id, ext: "txt")
        items[index].text = isLong ? text.map { String($0.prefix(Self.beginning)) } : text
        items[index].isCut = isLong ? true : nil
    }

    /// The whole text of an entry, or nil when its file is gone.
    public func text(of item: ClipItem) -> String? {
        guard item.isCut == true else { return item.text }
        return data(item.id, ext: "txt").map { String(decoding: $0, as: UTF8.self) }
    }

    @discardableResult
    public func add(_ payload: ClipPayload, at date: Date = Date()) throws -> ClipItem {
        let fingerprint = payload.fingerprint
        let existing = items.first { $0.fingerprint == fingerprint }
        let item = ClipItem(
            id: existing?.id ?? UUID(), kind: payload.kind, text: nil,
            hasRTF: payload.rtf != nil, hasHTML: payload.html != nil, paths: payload.paths,
            width: payload.width, height: payload.height,
            sourceBundleID: payload.sourceBundleID, sourceName: payload.sourceName,
            copiedAt: date, fingerprint: fingerprint)
        try write(payload.rtf, for: item.id, ext: "rtf")
        try write(payload.html, for: item.id, ext: "html")
        try write(payload.png, for: item.id, ext: "png")
        // Copied afresh, so an earlier edit of the same entry no longer has an original.
        for ext in ["original.txt", "original.rtf", "original.html"] { try write(nil, for: item.id, ext: ext) }
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        try keep(payload.text, at: 0)
        try save()
        return items[0]
    }

    /// Moves an entry to the top, as when it is copied again from the drawer.
    public func touch(_ id: UUID, at date: Date = Date()) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.copiedAt = date
        items.insert(item, at: 0)
        try save()
    }

    /// Replaces the text of an entry in place. The first edit keeps what was copied.
    public func edit(_ id: UUID, text: String, rtf: Data?, html: Data?) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].originalText == nil {
            try write(data(id, ext: "txt"), for: id, ext: "original.txt")
            try write(data(id, ext: "rtf"), for: id, ext: "original.rtf")
            try write(data(id, ext: "html"), for: id, ext: "original.html")
            items[index].originalText = items[index].text ?? ""
        }
        try setText(text, rtf: rtf, html: html, at: index)
    }

    public func restoreOriginal(_ id: UUID) throws {
        guard let index = items.firstIndex(where: { $0.id == id }), let text = items[index].originalText else { return }
        let whole = data(id, ext: "original.txt").map { String(decoding: $0, as: UTF8.self) }
        try setText(whole ?? text, rtf: data(id, ext: "original.rtf"), html: data(id, ext: "original.html"), at: index)
        items[index].originalText = nil
        for ext in ["original.txt", "original.rtf", "original.html"] { try write(nil, for: id, ext: ext) }
        try save()
    }

    private func setText(_ text: String, rtf: Data?, html: Data?, at index: Int) throws {
        let id = items[index].id
        try write(rtf, for: id, ext: "rtf")
        try write(html, for: id, ext: "html")
        try keep(text, at: index)
        items[index].hasRTF = rtf != nil
        items[index].hasHTML = html != nil
        items[index].fingerprint = ClipPayload(text: text).fingerprint
        try saveWithoutTrace()
    }

    public func remove(_ id: UUID) throws {
        items.removeAll { $0.id == id }
        try saveWithoutTrace()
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
        try save()
    }

    public func removeAll() throws {
        items = []
        try saveWithoutTrace()
        // Also what an unreadable index left behind: it may hold passwords.
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            let isBlob = UUID(uuidString: String(name.prefix(36))) != nil
                && Self.extensions.contains { name.dropFirst(36) == ".\($0)" }
            if isBlob || name.hasPrefix("index-unreadable-") {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }

    public func setLimit(_ newLimit: Int) throws {
        limit = max(1, newLimit)
        try save()
    }

    public func file(_ id: UUID, ext: String) -> URL {
        directory.appendingPathComponent("\(id.uuidString).\(ext)")
    }

    /// Mapped, so a picture only takes memory while it is looked at. Files are replaced and never changed
    /// in place, so what was mapped stays readable even after the entry is deleted.
    public func data(_ id: UUID, ext: String) -> Data? {
        try? Data(contentsOf: file(id, ext: ext), options: .mappedIfSafe)
    }

    private func write(_ data: Data?, for id: UUID, ext: String) throws {
        let url = file(id, ext: ext)
        if let data {
            try data.write(to: url, options: .atomic)
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func removeFiles(of id: UUID) {
        for ext in Self.extensions {
            try? FileManager.default.removeItem(at: file(id, ext: ext))
        }
    }

    /// Entries over the limit go, without a trace. Their files follow once the index no longer names them.
    private func save(withoutTrace: Bool = false) throws {
        let dropped = items.dropFirst(limit).map(\.id)
        items.removeLast(dropped.count)
        let new = directory.appendingPathComponent("index-new.json"), index = try JSON.encode(items)
        try index.write(to: new)
        // Renaming costs nothing, and the previous index is on disk for longer than the one just written.
        if FileManager.default.fileExists(atPath: indexURL.path) { try replace(backupURL, with: indexURL) }
        try replace(indexURL, with: new)
        if withoutTrace || !dropped.isEmpty {
            try index.write(to: new)
            try replace(backupURL, with: new)
        }
        dropped.forEach(removeFiles)
    }

    /// What was deleted or changed on purpose may be a password, so it must not live on in the backup.
    private func saveWithoutTrace() throws { try save(withoutTrace: true) }

    private func replace(_ target: URL, with source: URL) throws {
        guard rename(source.path, target.path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path])
        }
    }
}
