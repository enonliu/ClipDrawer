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
        .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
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
    /// The order value that puts a record right before `target`, or last when `target` is nil.
    public static func position<R: FolderRecord>(before target: UUID?, in records: [R], moving id: UUID?) -> Double {
        let others = records.filter { $0.id != id }.sorted { $0.order < $1.order }
        guard let target, let index = others.firstIndex(where: { $0.id == target }) else {
            return (others.last?.order ?? 0) + 1
        }
        guard index > 0 else { return others[index].order - 1 }
        return (others[index - 1].order + others[index].order) / 2
    }
}
