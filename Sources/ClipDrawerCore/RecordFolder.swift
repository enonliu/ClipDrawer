import Foundation

public protocol FolderRecord: Codable, Identifiable, Equatable, Sendable where ID == UUID {
    var id: UUID { get set }
    var order: Double { get set }
}

/// Stores each record in its own small JSON file, so that two Macs syncing the same
/// folder only collide when they change the very same record.
public struct RecordFolder<Record: FolderRecord>: Sendable {
    public let url: URL
    static var blobExtensions: [String] { ["png", "rtf", "html"] }

    public init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func loadAll() -> [Record] {
        jsonFiles().compactMap { file in
            guard let record = read(file), Self.name(record.id) == file.lastPathComponent else { return nil }
            return record
        }
        .sorted(by: Ordering.precedes)
    }

    /// iCloud and folder merges leave copies such as "<id> 2.json". Each becomes a record
    /// of its own, so neither version is lost.
    @discardableResult
    public func adoptStrays() throws -> Int {
        var count = 0
        for file in jsonFiles() {
            guard var record = read(file), Self.name(record.id) != file.lastPathComponent else { continue }
            let oldID = record.id
            if let original = read(self.file(oldID, ext: "json")), original == record {
                try FileManager.default.removeItem(at: file)
                continue
            }
            record.id = UUID()
            for ext in Self.blobExtensions {
                let blob = self.file(oldID, ext: ext)
                if FileManager.default.fileExists(atPath: blob.path) {
                    try FileManager.default.copyItem(at: blob, to: self.file(record.id, ext: ext))
                }
            }
            try write(record)
            try FileManager.default.removeItem(at: file)
            count += 1
        }
        return count
    }

    public func write(_ record: Record, blobs: [String: Data] = [:]) throws {
        for (ext, data) in blobs {
            try data.write(to: file(record.id, ext: ext), options: .atomic)
        }
        try JSON.encode(record).write(to: file(record.id, ext: "json"), options: .atomic)
    }

    /// Reads the current file first, so a change synced from another Mac is kept.
    @discardableResult
    public func update(_ id: UUID, _ change: (inout Record) -> Void) throws -> Record? {
        guard var record = read(file(id, ext: "json")) else { return nil }
        let before = record
        change(&record)
        if record != before { try write(record) }
        return record
    }

    public func delete(_ id: UUID, using remove: (URL) throws -> Void) throws {
        for ext in ["json"] + Self.blobExtensions {
            let target = file(id, ext: ext)
            if FileManager.default.fileExists(atPath: target.path) { try remove(target) }
        }
    }

    public func file(_ id: UUID, ext: String) -> URL {
        url.appendingPathComponent("\(id.uuidString).\(ext)")
    }

    private static func name(_ id: UUID) -> String { "\(id.uuidString).json" }

    private func read(_ file: URL) -> Record? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSON.decode(Record.self, from: data)
    }

    private func jsonFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "json" }
    }
}

public enum Ordering {
    /// Two Macs can hand out the same order value, so ties need a fixed rule too.
    public static func precedes<R: FolderRecord>(_ a: R, _ b: R) -> Bool {
        (a.order, a.id.uuidString) < (b.order, b.id.uuidString)
    }

    /// The order values to store after `id` is dropped on `target`, or at the end when that is nil.
    /// `records` is the list it lands in. Dropped on something further down, it goes below it,
    /// otherwise above, so that both the first and the last place can be reached.
    public static func changes<R: FolderRecord>(moving id: UUID, onto target: UUID?, in records: [R]) -> [UUID: Double] {
        let sorted = records.sorted(by: precedes)
        let others = sorted.filter { $0.id != id }
        var index = others.count
        if let target, let hit = others.firstIndex(where: { $0.id == target }) {
            // `hit` skips the moving record, so it is smaller than the real index when that one is above.
            index = sorted[hit].id == target ? hit : hit + 1
        }
        let value = position(before: index < others.count ? others[index].id : nil, in: others, moving: nil)
        if (index == 0 || others[index - 1].order < value) && (index == others.count || value < others[index].order) {
            return [id: value]
        }
        // No room between the neighbors, for example because their values are equal: number the list anew.
        var changes: [UUID: Double] = [id: Double(index + 1)]
        for (place, record) in others.enumerated() {
            let order = Double(place < index ? place + 1 : place + 2)
            if record.order != order { changes[record.id] = order }
        }
        return changes
    }

    /// The order value that puts a record right before `target`, or last when `target` is nil.
    public static func position<R: FolderRecord>(before target: UUID?, in records: [R], moving id: UUID?) -> Double {
        let others = records.filter { $0.id != id }.sorted(by: precedes)
        guard let target, let index = others.firstIndex(where: { $0.id == target }) else {
            return (others.last?.order ?? 0) + 1
        }
        guard index > 0 else { return others[index].order - 1 }
        return (others[index - 1].order + others[index].order) / 2
    }
}
