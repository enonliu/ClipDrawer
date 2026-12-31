import Foundation

public struct Note: Identifiable, Equatable, Sendable {
    public var filename: String
    public var text: String
    public var format: NoteFormat
    public var modified: Date
    /// Stays at the top of the list.
    public var isPinned: Bool
    public var id: String { filename }

    public init(filename: String, text: String, format: NoteFormat = NoteFormat(), modified: Date, isPinned: Bool = false) {
        self.filename = filename
        self.text = text
        self.format = format
        self.modified = modified
        self.isPinned = isPinned
    }

    /// Pinned ones first, then the latest.
    public static func precedes(_ a: Note, _ b: Note) -> Bool {
        if a.isPinned != b.isPinned { return a.isPinned }
        return (a.modified, a.filename) > (b.modified, b.filename)
    }

    /// The first two lines that have something in them.
    public var preview: String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(2).joined(separator: "\n")
    }
}

/// Plain text files, one per note. Formatted and pinned ones have a second file, in a folder of its own, that says so.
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
            let name = file.lastPathComponent, beside = formatFile(name).flatMap(Self.readFormat)
            return Note(filename: name, text: text, format: beside?.format.adapted(from: beside?.text ?? "", to: text) ?? NoteFormat(),
                        modified: values?.contentModificationDate ?? .distantPast, isPinned: beside?.pinned == true)
        }
        .sorted(by: Note.precedes)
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

    /// Writes a note that was deleted again, as old as it was. Fails when there is a new one of that name.
    public func restore(_ note: Note) throws {
        let file = url.appendingPathComponent(note.filename)
        guard !FileManager.default.fileExists(atPath: file.path) else { throw CocoaError(.fileWriteFileExists) }
        try write(note.text, to: note.filename)
        try? FileManager.default.setAttributes([.modificationDate: note.modified], ofItemAtPath: file.path)
    }

    // MARK: Format

    private struct FormatFile: Codable {
        /// What the format was made for. The note may have been changed elsewhere since, or have synced first.
        var text: String
        var format: NoteFormat
        /// Missing unless the note is pinned.
        var pinned: Bool?
    }

    func formatFile(_ filename: String) -> URL? { formats?.appendingPathComponent("\(filename).json") }

    private static func readFormat(_ file: URL) -> FormatFile? {
        (try? Data(contentsOf: file)).flatMap { try? JSON.decode(FormatFile.self, from: $0) }
    }

    /// Notes without any format that are not pinned have no such file. Without `pinned`, that stays as it is.
    public func write(_ format: NoteFormat, of filename: String, text: String, pinned: Bool? = nil) throws {
        guard let formats, let file = formatFile(filename) else { return }
        let isPinned = pinned ?? (Self.readFormat(file)?.pinned == true)
        if format.isEmpty && !isPinned { return try removeFormat(of: filename) }
        try FileManager.default.createDirectory(at: formats, withIntermediateDirectories: true)
        try JSON.encode(FormatFile(text: text, format: format, pinned: isPinned ? true : nil)).write(to: file, options: .atomic)
    }

    /// For a note that is gone.
    public func removeFormat(of filename: String) throws {
        guard let file = formatFile(filename), FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    /// Leaves the note's own file alone, so that it does not count as edited.
    public func setPinned(_ pinned: Bool, _ filename: String) throws {
        let text = Self.read(url.appendingPathComponent(filename)) ?? ""
        let beside = formatFile(filename).flatMap(Self.readFormat)
        try write(beside?.format ?? NoteFormat(), of: filename, text: beside?.text ?? text, pinned: pinned)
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

    public struct Imported: Equatable, Sendable {
        public var count = 0
        /// The names of files whose text could not be read.
        public var unreadable: [String] = []
    }

    /// Copies notes from another folder and leaves the originals alone. Running it again adds nothing twice.
    public func importNotes(from source: URL) throws -> Imported {
        var known = Set(loadAll().map(\.text))
        var result = Imported()
        for file in Self.noteFiles(in: source, allowNoExtension: true) {
            guard let text = Self.read(file) else {
                result.unreadable.append(file.lastPathComponent)
                continue
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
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
            result.count += 1
        }
        return result
    }

    private func write(_ text: String, to name: String) throws {
        let file = url.appendingPathComponent(name), data = Data(text.utf8)
        do {
            try data.write(to: file, options: .atomic)
        } catch {
            guard FileManager.default.fileExists(atPath: file.path) else { throw error }
            Trash.unlock(file)
            try data.write(to: file, options: .atomic)
        }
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
        return String(data: data, encoding: .utf8) ?? OldChinese.text(data)
    }
}
