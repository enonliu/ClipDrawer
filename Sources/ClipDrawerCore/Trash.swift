import Foundation

/// Files that came from elsewhere may be locked, and macOS refuses some apps the Trash of iCloud Drive.
/// Neither may keep people from changing and deleting what is theirs.
public struct Trash: Sendable {
    /// Where a copy goes when the file itself cannot be moved to the Trash. On this Mac, so its own Trash takes it from there.
    let spare: URL
    let move: @Sendable (URL) throws -> URL?

    public init(spare: URL, move: @escaping @Sendable (URL) throws -> URL? = Trash.system) {
        self.spare = spare
        self.move = move
    }

    public static let system: @Sendable (URL) throws -> URL? = { file in
        #if os(macOS)
        var trashed: NSURL?
        try FileManager.default.trashItem(at: file, resultingItemURL: &trashed)
        return trashed as URL?
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    /// Whether a file that was taken had to stay in the spare place.
    public func isSpare(_ file: URL?) -> Bool { file?.deletingLastPathComponent().standardizedFileURL.path == spare.standardizedFileURL.path }

    /// Returns where the file is now, if that is known. It is never removed before there is a copy.
    @discardableResult
    public func take(_ file: URL) throws -> URL? {
        if let trashed = try? move(file) { return trashed }
        // It may be gone although the system did not say where to.
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return nil }
        Self.unlock(file)
        if let trashed = try? move(file) { return trashed }
        guard manager.fileExists(atPath: file.path) else { return nil }

        try manager.createDirectory(at: spare, withIntermediateDirectories: true)
        let copy = spare.appendingPathComponent(FolderMerge.freeName(file.lastPathComponent, in: spare))
        try manager.copyItem(at: file, to: copy)
        do {
            try manager.removeItem(at: file)
        } catch {
            try? manager.removeItem(at: copy)
            throw error
        }
        return (try? move(copy)) ?? copy
    }

    /// Takes away what keeps the owner from changing a file: the lock of the Finder, missing permissions and access lists.
    static func unlock(_ file: URL) {
        let manager = FileManager.default
        #if os(macOS)
        try? manager.setAttributes([.immutable: false], ofItemAtPath: file.path)
        if let none = acl_init(0) {
            acl_set_file(file.path, ACL_TYPE_EXTENDED, none)
            acl_free(UnsafeMutableRawPointer(none))
        }
        #endif
        try? manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    }
}
