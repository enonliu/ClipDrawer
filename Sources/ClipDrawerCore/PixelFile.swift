import Foundation

/// Pixels or a picture kept in a temporary file instead of memory, because a long screenshot can take 160 MB.
/// The file has no name any more, so nobody else can open it and it is gone when this is, even after a crash.
/// Not thread-safe: use it from one place at a time.
public final class PixelFile {
    struct Failure: Error {}

    private let descriptor: Int32
    private(set) var count = 0

    public init() throws {
        var path = Array(FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-XXXXXX").path.utf8CString)
        descriptor = mkstemp(&path)
        guard descriptor >= 0 else { throw Failure() }
        unlink(path)
    }

    deinit { close(descriptor) }

    /// For another process to write to. Valid as long as this is.
    public var handle: FileHandle { FileHandle(fileDescriptor: descriptor, closeOnDealloc: false) }

    /// The contents after something else wrote them through `handle`.
    public func mappedAsWritten() throws -> Data {
        let end = lseek(descriptor, 0, SEEK_END)
        guard end >= 0 else { throw Failure() }
        count = Int(end)
        return try mapped()
    }

    /// Cuts the file to `end` and continues there. After a failure the file is as before, up to `end`.
    func write(_ bytes: UnsafeRawBufferPointer, at end: Int) throws {
        var written = 0
        while written < bytes.count {
            let size = pwrite(descriptor, bytes.baseAddress! + written, bytes.count - written, off_t(end + written))
            guard size > 0 else { throw Failure() }
            written += size
        }
        count = end + bytes.count
    }

    /// The contents without reading them: the system loads what is looked at, and may drop it again.
    func mapped() throws -> Data {
        guard count > 0 else { return Data() }
        guard let start = mmap(nil, count, PROT_READ, MAP_SHARED, descriptor, 0), start != MAP_FAILED else { throw Failure() }
        return Data(bytesNoCopy: start, count: count, deallocator: .custom { start, size in munmap(start, size) })
    }
}
