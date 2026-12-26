import Foundation

/// The folder the user may put in iCloud Drive: notes, to-dos and favorites, a subfolder each.
public struct DataFolder: Sendable {
    public let root: URL
    public let notes: NotesFolder
    public let todos: RecordFolder<Todo>
    public let favorites: RecordFolder<Favorite>

    public static let subfolders = ["Notes", "Todos", "Favorites"]

    public init(root: URL) throws {
        self.root = root
        notes = try NotesFolder(url: root.appendingPathComponent("Notes", isDirectory: true))
        todos = try RecordFolder(url: root.appendingPathComponent("Todos", isDirectory: true))
        favorites = try RecordFolder(url: root.appendingPathComponent("Favorites", isDirectory: true))
    }

    /// Copies everything from `other` into this folder. Where both hold a different version, both stay.
    public func merge(from other: DataFolder) throws {
        for name in Self.subfolders {
            try FolderMerge.copyFiles(from: other.root.appendingPathComponent(name),
                                      to: root.appendingPathComponent(name))
        }
        try todos.adoptStrays()
        try favorites.adoptStrays()
    }
}

enum FolderMerge {
    static func copyFiles(from source: URL, to target: URL) throws {
        let manager = FileManager.default
        for file in try manager.contentsOfDirectory(
            at: source, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let destination = target.appendingPathComponent(file.lastPathComponent)
            if !manager.fileExists(atPath: destination.path) {
                try manager.copyItem(at: file, to: destination)
            } else if try Data(contentsOf: file) != Data(contentsOf: destination) {
                try manager.copyItem(at: file, to: target.appendingPathComponent(
                    freeName(file.lastPathComponent, in: target)))
            }
        }
    }

    static func freeName(_ wanted: String, in folder: URL) -> String {
        let name = wanted as NSString
        let ext = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        var candidate = wanted
        var number = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = "\(name.deletingPathExtension) \(number)\(ext)"
            number += 1
        }
        return candidate
    }
}
