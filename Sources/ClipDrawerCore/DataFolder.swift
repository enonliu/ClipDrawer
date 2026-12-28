import Foundation

/// The folder the user may put in iCloud Drive: notes, to-dos, favorites and their tags, a subfolder each.
public struct DataFolder: Sendable {
    public let root: URL
    public let notes: NotesFolder
    public let todos: RecordFolder<Todo>
    public let favorites: RecordFolder<Favorite>
    public let tags: RecordFolder<FavoriteTag>

    public static let subfolders = ["Notes", "Todos", "Favorites", "Tags"]

    public init(root: URL) throws {
        self.root = root
        notes = try NotesFolder(url: root.appendingPathComponent("Notes", isDirectory: true),
                                formats: root.appendingPathComponent("NoteFormats", isDirectory: true))
        todos = try RecordFolder(url: root.appendingPathComponent("Todos", isDirectory: true))
        favorites = try RecordFolder(url: root.appendingPathComponent("Favorites", isDirectory: true))
        tags = try RecordFolder(url: root.appendingPathComponent("Tags", isDirectory: true))
    }

    /// Copies everything from `other` into this folder. Where both hold a different version, both stay.
    public func merge(from other: DataFolder) throws {
        for name in Self.subfolders {
            let names = try FolderMerge.copyFiles(from: other.root.appendingPathComponent(name),
                                                  to: root.appendingPathComponent(name))
            if name == "Notes" { try notes.copyFormats(from: other.notes, names: names) }
        }
        try todos.adoptStrays()
        try favorites.adoptStrays()
        try tags.mergeDuplicates()
    }
}

enum FolderMerge {
    /// Returns the name each file has in `target`.
    @discardableResult
    static func copyFiles(from source: URL, to target: URL) throws -> [String: String] {
        let manager = FileManager.default
        var names: [String: String] = [:]
        for file in try manager.contentsOfDirectory(
            at: source, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            // An earlier merge may have left this very version under a numbered name.
            var number = 1
            var destination = target.appendingPathComponent(file.lastPathComponent)
            while manager.fileExists(atPath: destination.path),
                  !manager.contentsEqual(atPath: file.path, andPath: destination.path) {
                number += 1
                destination = target.appendingPathComponent(numbered(file.lastPathComponent, number))
            }
            if !manager.fileExists(atPath: destination.path) { try manager.copyItem(at: file, to: destination) }
            names[file.lastPathComponent] = destination.lastPathComponent
        }
        return names
    }

    static func freeName(_ wanted: String, in folder: URL) -> String {
        var candidate = wanted
        var number = 1
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            number += 1
            candidate = numbered(wanted, number)
        }
        return candidate
    }

    private static func numbered(_ wanted: String, _ number: Int) -> String {
        let name = wanted as NSString
        let ext = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        return "\(name.deletingPathExtension) \(number)\(ext)"
    }
}
