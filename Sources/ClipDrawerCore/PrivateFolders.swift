import Foundation

/// The folders in which macOS keeps the data of each app. From macOS 27 on, reading another app's is refused
/// without a question, and a notification tells the person that this app tried.
public enum PrivateFolders {
    /// Goes by the path alone, because looking at the file is what has to be avoided.
    public static func contain(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let parts = (path as NSString).pathComponents.map { $0.lowercased() }
        return ["Library/Containers", "Library/Group Containers"].contains { folder in
            let start = ((home as NSString).appendingPathComponent(folder) as NSString).pathComponents.map { $0.lowercased() }
            return parts.count > start.count && parts.starts(with: start)
        }
    }
}
