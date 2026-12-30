import XCTest
@testable import ClipDrawerCore

final class TrashTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("n.txt") }
    private var spare: URL { dir.appendingPathComponent("spare") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("text".utf8).write(to: file)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func text(_ file: URL?) -> String? { file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } }

    func testAFileTheTrashRefusesIsDeletedAndKept() throws {
        let trash = Trash(spare: spare) { _ in throw CocoaError(.fileWriteNoPermission) }
        let kept = try trash.take(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(text(kept), "text")
        try Data("other".utf8).write(to: file)
        XCTAssertEqual(text(try trash.take(file)), "other")
        XCTAssertEqual(text(kept), "text")
    }

    func testTheCopyGoesToTheTrashOfThisMac() throws {
        let folder = dir!, spare = spare
        let trash = Trash(spare: spare) { file in
            guard file.deletingLastPathComponent().path == spare.path else { throw CocoaError(.fileWriteNoPermission) }
            let target = folder.appendingPathComponent("trashed")
            try FileManager.default.moveItem(at: file, to: target)
            return target
        }
        XCTAssertEqual(text(try trash.take(file)), "text")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: spare.path), [])
    }

    func testAMissingFileIsNoError() throws {
        try FileManager.default.removeItem(at: file)
        XCTAssertNil(try Trash(spare: spare) { _ in throw CocoaError(.fileNoSuchFile) }.take(file))
    }

    #if os(macOS)
    func testALockedNoteCanBeChangedAndDeleted() throws {
        let notes = try NotesFolder(url: dir)
        func lock() throws { try FileManager.default.setAttributes([.immutable: true, .posixPermissions: 0o444], ofItemAtPath: file.path) }
        try lock()
        XCTAssertThrowsError(try Data("x".utf8).write(to: file, options: .atomic), "or this tests nothing")
        XCTAssertEqual(try notes.save("n.txt", text: "new", base: "text"), .saved)
        XCTAssertEqual(text(file), "new")
        try lock()
        let kept = try Trash(spare: spare) { _ in throw CocoaError(.fileWriteNoPermission) }.take(file)
        XCTAssertEqual(text(kept), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    #endif
}
