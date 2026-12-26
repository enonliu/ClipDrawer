import Foundation

public struct Note: Identifiable, Equatable, Sendable {
    public var filename: String
    public var text: String
    public var modified: Date
    public var id: String { filename }

    public init(filename: String, text: String, modified: Date) {
        self.filename = filename
        self.text = text
        self.modified = modified
    }

    /// The first two lines that have something in them.
    public var preview: String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(2).joined(separator: "\n")
    }
}

/// Plain text files, one per note.
public struct NotesFolder: Sendable {
    public enum SaveResult: Equatable, Sendable {
        case saved
        /// The file changed elsewhere meanwhile: it was left alone and our text went to this new file.
        case conflict(filename: String)
    }

    public let url: URL

    public init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func loadAll() -> [Note] {
        Self.noteFiles(in: url).compactMap { file in
            guard let text = Self.read(file) else { return nil }
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
            return Note(filename: file.lastPathComponent, text: text,
                        modified: values?.contentModificationDate ?? .distantPast)
        }
        .sorted { ($0.modified, $0.filename) > ($1.modified, $1.filename) }
    }

    public func create(text: String = "", at date: Date = Date()) throws -> Note {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = freeName("\(stamp.string(from: date)).txt")
        try write(text, to: name)
        return Note(filename: name, text: text, modified: date)
    }

    /// `base` is the text as it was when editing began or was last saved.
    public func save(_ filename: String, text: String, base: String) throws -> SaveResult {
        let file = url.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: file.path) {
            let onDisk = Self.read(file)
            if onDisk == text { return .saved }
            if onDisk != base {
                let name = conflictName(filename)
                try write(text, to: name)
                return .conflict(filename: name)
            }
        }
        try write(text, to: filename)
        return .saved
    }

    public func conflictName(_ filename: String) -> String {
        let name = filename as NSString
        return freeName("\(name.deletingPathExtension) (冲突).\(name.pathExtension)")
    }

    /// Copies notes from another folder and leaves the originals alone. Running it again adds nothing twice.
    public func importNotes(from source: URL) throws -> Int {
        var known = Set(loadAll().map(\.text))
        var count = 0
        for file in Self.noteFiles(in: source, allowNoExtension: true) {
            guard let text = Self.read(file),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !known.contains(text) else { continue }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let ext = file.pathExtension.lowercased() == "md" ? "md" : "txt"
            let name = freeName("\(file.deletingPathExtension().lastPathComponent).\(ext)")
            try write(text, to: name)
            if let modified {
                try FileManager.default.setAttributes(
                    [.modificationDate: modified], ofItemAtPath: url.appendingPathComponent(name).path)
            }
            known.insert(text)
            count += 1
        }
        return count
    }

    private func write(_ text: String, to name: String) throws {
        try Data(text.utf8).write(to: url.appendingPathComponent(name), options: .atomic)
    }

    private func freeName(_ wanted: String) -> String {
        FolderMerge.freeName(wanted, in: url)
    }

    private static func noteFiles(in folder: URL, allowNoExtension: Bool = false) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: .skipsHiddenFiles)) ?? []
        return files.filter { file in
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return false }
            let ext = file.pathExtension.lowercased()
            return ["txt", "md"].contains(ext) || (allowNoExtension && ext.isEmpty)
        }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func read(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8)
    }
}
