import Foundation

public struct Note: Identifiable, Equatable, Sendable {
    public var filename: String
    public var text: String
    public var format: NoteFormat
    public var modified: Date
    public var id: String { filename }

    public init(filename: String, text: String, format: NoteFormat = NoteFormat(), modified: Date) {
        self.filename = filename
        self.text = text
        self.format = format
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

/// Plain text files, one per note. Formatted ones have a second file, in a folder of its own, that says what looks how.
public struct NotesFolder: Sendable {
    public enum SaveResult: Equatable, Sendable {
        case saved
        /// The file changed elsewhere meanwhile: it was left alone and our text went to this new file.
        case conflict(filename: String)
    }

    public let url: URL

    /// Without it, notes have no format.
    let formats: URL?

    public init(url: URL, formats: URL? = nil) throws {
        self.url = url
        self.formats = formats
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func loadAll() -> [Note] {
        Self.noteFiles(in: url).compactMap { file in
            guard let text = Self.read(file) else { return nil }
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
            return Note(filename: file.lastPathComponent, text: text, format: format(of: file.lastPathComponent, text: text),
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
    public func save(_ filename: String, text: String, format: NoteFormat = NoteFormat(), base: String) throws -> SaveResult {
        let file = url.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: file.path) {
            let onDisk = Self.read(file)
            if onDisk == text {
                try write(format, of: filename, text: text)
                return .saved
            }
            if onDisk != base {
                let name = conflictName(filename)
                try write(text, to: name)
                try write(format, of: name, text: text)
                return .conflict(filename: name)
            }
        }
        try write(text, to: filename)
        try write(format, of: filename, text: text)
        return .saved
    }

    // MARK: Format

    private struct FormatFile: Codable {
        /// What the format was made for. The note may have been changed elsewhere since, or have synced first.
        var text: String
        var format: NoteFormat
    }

    func formatFile(_ filename: String) -> URL? { formats?.appendingPathComponent("\(filename).json") }

    private func format(of filename: String, text: String) -> NoteFormat {
        guard let file = formatFile(filename), let data = try? Data(contentsOf: file),
              let stored = try? JSON.decode(FormatFile.self, from: data) else { return NoteFormat() }
        return stored.format.adapted(from: stored.text, to: text)
    }

    /// Notes without any format have no file for it.
    public func write(_ format: NoteFormat, of filename: String, text: String) throws {
        guard let formats, let file = formatFile(filename) else { return }
        let manager = FileManager.default
        if format.isEmpty {
            if manager.fileExists(atPath: file.path) { try manager.removeItem(at: file) }
            return
        }
        try manager.createDirectory(at: formats, withIntermediateDirectories: true)
        try JSON.encode(FormatFile(text: text, format: format)).write(to: file, options: .atomic)
    }

    /// `names` tells what each note of `other` is called here.
    func copyFormats(from other: NotesFolder, names: [String: String]) throws {
        guard let formats else { return }
        let manager = FileManager.default
        for (old, new) in names {
            guard let source = other.formatFile(old), let target = formatFile(new),
                  manager.fileExists(atPath: source.path), !manager.fileExists(atPath: target.path) else { continue }
            try manager.createDirectory(at: formats, withIntermediateDirectories: true)
            try manager.copyItem(at: source, to: target)
        }
    }

    public func conflictName(_ filename: String) -> String {
        let name = filename as NSString
        return freeName(L("\(name.deletingPathExtension) (冲突).\(name.pathExtension)", "\(name.deletingPathExtension) (conflict).\(name.pathExtension)"))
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
