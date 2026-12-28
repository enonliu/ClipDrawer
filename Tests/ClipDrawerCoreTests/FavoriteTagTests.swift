import XCTest
@testable import ClipDrawerCore

final class FavoriteTagTests: XCTestCase {
    private var dir: URL!

    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testNamesAreCleanedAndComparedWithoutCase() {
        XCTAssertEqual(FavoriteTag.cleanName("  客服 \n 回复 "), "客服 回复")
        XCTAssertEqual(FavoriteTag.cleanName(String(repeating: "a", count: 50)).count, 30)
        XCTAssertEqual(FavoriteTag.cleanName(" \n"), "")
        XCTAssertTrue(FavoriteTag(name: "Shop", order: 1).isNamed("shop"))
    }

    func testAConflictingCopyIsMergedIntoItsTag() throws {
        let folder = try DataFolder(root: dir).tags, a = UUID(), b = UUID()
        let tag = FavoriteTag(name: "shop", order: 1, favorites: [a])
        try folder.write(tag)
        var copy = tag
        copy.favorites = [b]
        try JSON.encode(copy).write(to: folder.url.appendingPathComponent("\(tag.id.uuidString) 2.json"))
        try folder.mergeDuplicates()
        XCTAssertEqual(folder.loadAll().map(\.id), [tag.id])
        XCTAssertEqual(folder.loadAll().first?.favorites, [a, b])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).count, 1)
    }

    func testACopyWhoseTagIsGoneIsKept() throws {
        let folder = try DataFolder(root: dir).tags, tag = FavoriteTag(name: "shop", order: 1)
        try JSON.encode(tag).write(to: folder.url.appendingPathComponent("\(tag.id.uuidString) 2.json"))
        try folder.mergeDuplicates()
        XCTAssertEqual(folder.loadAll(), [tag])
    }

    func testMergingFoldersJoinsTagsOfTheSameName() throws {
        let old = try DataFolder(root: dir.appendingPathComponent("old")), new = try DataFolder(root: dir.appendingPathComponent("new"))
        let a = UUID(), b = UUID()
        try old.tags.write(FavoriteTag(name: "Shop", order: 2, favorites: [a]))
        try new.tags.write(FavoriteTag(name: "shop", order: 1, favorites: [b]))
        try new.merge(from: old)
        try new.merge(from: old)
        XCTAssertEqual(new.tags.loadAll().map(\.name), ["shop"])
        XCTAssertEqual(new.tags.loadAll().first?.favorites, [b, a])
    }
}
