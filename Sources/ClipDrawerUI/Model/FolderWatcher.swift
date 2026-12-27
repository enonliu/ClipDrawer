import ClipDrawerCore
import CoreServices
import Foundation

/// Calls back when anything below a folder changes, including changes made by iCloud.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init(url: URL, onChange: @escaping () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
        }
        stream = FSEventStreamCreate(
            nil, callback, &context, [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}

/// iCloud keeps only one version visible when two Macs edit the same file. This writes the
/// other versions out as separate files, so both survive.
enum SyncConflicts {
    static func resolve(in folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for file in files {
            guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: file), !versions.isEmpty else { continue }
            let base = file.deletingPathExtension().lastPathComponent
            for version in versions {
                let copy = folder.appendingPathComponent(L("\(base) (冲突 \(UUID().uuidString.prefix(4))).\(file.pathExtension)", "\(base) (conflict \(UUID().uuidString.prefix(4))).\(file.pathExtension)"))
                do {
                    try version.replaceItem(at: copy, options: [])
                    version.isResolved = true
                } catch {
                    // Left unresolved: the next scan tries again.
                    NSLog("ClipDrawer: could not save a conflicting version: \(error)")
                }
            }
        }
    }
}
