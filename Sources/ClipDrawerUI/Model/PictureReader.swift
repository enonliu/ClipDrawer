import AppKit
import ClipDrawerCore

/// Reads a copied picture in a short-lived second process, which leaves its PNG in a file without a name.
/// AppKit keeps the last data it read from the pasteboard, 32 MB for a 4K TIFF, and the system is slow to take back
/// the memory that converting it needed. Both end with the process.
public final class PictureReader: @unchecked Sendable {
    /// The app itself, set when it starts. Without it, as in tests, pictures are read in this process.
    @MainActor public static var helper: URL?

    private static let option = "--read-picture"
    private static let nothingToRead: Int32 = 3
    private let process = Process()
    private let ended = DispatchSemaphore(value: 0)
    private let limit: TimeInterval
    private let file: PixelFile

    /// Starts reading at once, so that the picture is not missed when something else is copied soon after.
    @MainActor
    init?(_ pasteboard: NSPasteboard, change: Int, limit: TimeInterval = 10) {
        guard let helper = Self.helper, let file = try? PixelFile() else { return nil }
        self.file = file
        self.limit = limit
        process.executableURL = helper
        process.arguments = [Self.option, pasteboard.name.rawValue, String(change)]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = file.handle
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [ended] _ in ended.signal() }
        guard (try? process.run()) != nil else { return nil }
    }

    /// Waits for the other process: not for the main thread. One that hangs, perhaps behind a question from the system,
    /// is ended, because later copies wait for this one.
    func outcome() -> RawClip.Outcome {
        guard ended.wait(timeout: .now() + limit) == .success else {
            process.terminate()
            return .failed
        }
        if process.terminationReason == .exit, process.terminationStatus == Self.nothingToRead { return .nothing }
        guard process.terminationReason == .exit, process.terminationStatus == 0,
              let png = try? file.mappedAsWritten(), let payload = Images.payload(from: png) else { return .failed }
        return .payload(payload)
    }

    /// The other process's side. Returns its exit status, or nil when the app was started normally.
    @MainActor
    public static func run(_ arguments: [String]) -> Int32? {
        guard arguments.count == 4, arguments[1] == option, let change = Int(arguments[3]) else { return nil }
        let pasteboard = NSPasteboard(name: .init(arguments[2]))
        guard pasteboard.changeCount == change, let data = RawClip.picture(on: pasteboard),
              pasteboard.changeCount == change, let png = Images.payload(from: data)?.png else { return nothingToRead }
        do { try FileHandle.standardOutput.write(contentsOf: png) } catch { return 1 }
        return 0
    }
}
