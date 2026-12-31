import Foundation

/// The update window gets the notes of several versions, the newest first, each below its number.
public enum ReleaseNotes {
    /// Where the notes begin that somebody with `installed` has seen already, counted like `NSString` does. nil when all of them are new.
    public static func seen(in text: String, installed: String) -> Int? {
        guard let installed = parts(installed) else { return nil }
        var position = 0
        for line in text.components(separatedBy: "\n") {
            if position > 0, let version = parts(line.trimmingCharacters(in: .whitespaces)), !installed.lexicographicallyPrecedes(version) { return position }
            position += line.utf16.count + 1
        }
        return nil
    }

    /// "0.10.4", and nothing else.
    private static func parts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.count == 3 && !parts.contains(nil) ? parts.compactMap { $0 } : nil
    }
}
