import XCTest
@testable import ClipDrawerCore

final class CoreTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: dir) }

    private func names(_ folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    // MARK: History

    func testHistoryKeepsNewestAndSurvivesRelaunch() throws {
        let store = try HistoryStore(directory: dir, limit: 3)
        for i in 1...5 { try store.add(ClipPayload(text: "t\(i)")) }
        XCTAssertEqual(store.items.map(\.text), ["t5", "t4", "t3"])
        XCTAssertEqual(try HistoryStore(directory: dir, limit: 3).items.map(\.text), ["t5", "t4", "t3"])
    }

    func testCategories() throws {
        let store = try HistoryStore(directory: dir, limit: 50)
        func category(_ text: String) throws -> ClipCategory { try store.add(ClipPayload(text: text)).category }
        for text in ["https://example.com/a?b=c#d", " http://localhost:8080\n", "www.example.com", "mailto:a@example.com", "ssh://host"] {
            XCTAssertEqual(try category(text), .links, text)
        }
        for text in ["see https://example.com", "https://a.com https://b.com", "https://", "main.swift", "example.com", "://x", "a b://c", "1://x",
                     "#", "#12", "#1234", "#12345", "#ggg", "# title", "rgb(1, 2)", "rgb(a, b, c)", "rgb", "color #fff", "",
                     String(repeating: "https://a.com/", count: 2000)] {
            XCTAssertEqual(try category(text), .text, String(text.prefix(40)))
        }
        for text in ["#fff", "#F6BC45", " #f6bc4580\n", "#fffa", "rgb(246, 188, 69)", "rgba(0,0,0,.5)", "hsl(120deg 100% 50% / 50%)"] {
            XCTAssertEqual(try category(text), .colors, text)
        }
        XCTAssertEqual(try store.add(ClipPayload(png: Data([1]), width: 1, height: 1)).category, .images)
        XCTAssertEqual(try store.add(ClipPayload(paths: ["/a.png"])).category, .files)
    }

    func testReadingColors() throws {
        func check(_ text: String, _ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1, line: UInt = #line) throws {
            let color = try XCTUnwrap(ClipColor(text), line: line)
            for (part, wanted) in [(color.red, red), (color.green, green), (color.blue, blue), (color.alpha, alpha)] {
                XCTAssertEqual(part, wanted, accuracy: 0.001, text, line: line)
            }
        }
        try check("#f00", 1, 0, 0)
        try check("#336699", 0.2, 0.4, 0.6)
        try check("#33669900", 0.2, 0.4, 0.6, 0)
        try check("rgb(51 102 153 / 50%)", 0.2, 0.4, 0.6, 0.5)
        try check("RGB(300, -5, 0)", 1, 0, 0)
        try check("hsl(120, 100%, 50%)", 0, 1, 0)
        try check("hsl(-120, 100%, 25%)", 0, 0, 0.5)
        try check("hsla(210, 50%, 40%, 0.25)", 0.2, 0.4, 0.6, 0.25)
    }

    func testLongTextsStayOnDisk() throws {
        let long = String(repeating: "一行日志 with -- dashes\n", count: 20_000), other = long + "end"
        var store = try HistoryStore(directory: dir, limit: 5)
        let item = try store.add(ClipPayload(text: long, rtf: Data("rtf".utf8)))
        XCTAssertEqual(item.text?.count, HistoryStore.beginning)
        XCTAssertLessThan(try Data(contentsOf: dir.appendingPathComponent("index.json")).count, 60_000)
        store = try HistoryStore(directory: dir, limit: 5)
        XCTAssertEqual(store.text(of: store.items[0]), long)
        XCTAssertEqual(try store.add(ClipPayload(text: long)).id, item.id)
        XCTAssertEqual(store.items.count, 1)

        try store.edit(item.id, text: other, rtf: nil, html: nil)
        XCTAssertEqual(store.text(of: store.items[0]), other)
        try store.edit(item.id, text: "short", rtf: nil, html: nil)
        XCTAssertEqual(store.text(of: store.items[0]), "short")
        try store.restoreOriginal(item.id)
        XCTAssertEqual(store.text(of: store.items[0]), long)

        let removed = try XCTUnwrap(store.snapshot(item.id))
        try store.remove(item.id)
        XCTAssertEqual(try names(dir), ["index.json"])
        try store.restore(removed)
        XCTAssertEqual(store.text(of: store.items[0]), long)
    }

    func testLongTextsOfAnOlderIndexMoveToFiles() throws {
        let long = String(repeating: "x", count: 100_000)
        try HistoryStore(directory: dir, limit: 5).add(ClipPayload(text: "y"))
        let index = dir.appendingPathComponent("index.json")
        let old = try String(contentsOf: index, encoding: .utf8).replacingOccurrences(of: "\"text\" : \"y\"", with: "\"text\" : \"\(long)\"")
        try Data(old.utf8).write(to: index)
        let store = try HistoryStore(directory: dir, limit: 5)
        XCTAssertEqual(store.items[0].text?.count, HistoryStore.beginning)
        XCTAssertEqual(store.text(of: store.items[0]), long)
    }

    func testCopyingAgainMovesUpInsteadOfDuplicating() throws {
        let store = try HistoryStore(directory: dir, limit: 10)
        let first = try store.add(ClipPayload(text: "a", rtf: Data("rtf".utf8)))
        try store.add(ClipPayload(text: "b"))
        let again = try store.add(ClipPayload(text: "a"))
        XCTAssertEqual(first.id, again.id)
        XCTAssertEqual(store.items.map(\.text), ["a", "b"])
        XCTAssertNil(store.data(first.id, ext: "rtf"))
        try store.touch(store.items[1].id)
        XCTAssertEqual(store.items.map(\.text), ["b", "a"])
    }

    func testDroppedAndRemovedImagesLeaveNoFiles() throws {
        let store = try HistoryStore(directory: dir, limit: 1)
        try store.add(ClipPayload(png: Data([1, 2]), width: 1, height: 1))
        let second = try store.add(ClipPayload(png: Data([3, 4]), width: 1, height: 1))
        XCTAssertEqual(try names(dir), ["\(second.id.uuidString).png", "index.json"].sorted())
        try store.removeAll()
        XCTAssertEqual(try names(dir), ["index.json"])
    }

    func testRemovedEntryComesBackWhereItWas() throws {
        let store = try HistoryStore(directory: dir, limit: 10)
        try store.add(ClipPayload(text: "a"))
        let image = try store.add(ClipPayload(png: Data([1]), width: 1, height: 1))
        try store.add(ClipPayload(text: "c"))
        let removed = try XCTUnwrap(store.snapshot(image.id))
        try store.remove(image.id)
        XCTAssertNil(store.data(image.id, ext: "png"))
        try store.restore(removed)
        XCTAssertEqual(store.items[1].id, image.id)
        XCTAssertEqual(store.data(image.id, ext: "png"), Data([1]))
    }

    func testEditingKeepsTheOriginalUntilRestored() throws {
        let store = try HistoryStore(directory: dir, limit: 10)
        try store.add(ClipPayload(text: "newer"))
        let item = try store.add(ClipPayload(text: "copied", rtf: Data("r0".utf8)))
        try store.touch(store.items[1].id)
        try store.edit(item.id, text: "one", rtf: Data("r1".utf8), html: Data("h1".utf8))
        try store.edit(item.id, text: "two", rtf: Data("r2".utf8), html: nil)
        let reloaded = try HistoryStore(directory: dir, limit: 10)
        XCTAssertEqual(reloaded.items.map(\.text), ["newer", "two"])
        XCTAssertEqual(reloaded.items[1].originalText, "copied")
        XCTAssertEqual(reloaded.data(item.id, ext: "rtf"), Data("r2".utf8))
        XCTAssertNil(reloaded.data(item.id, ext: "html"))
        try reloaded.restoreOriginal(item.id)
        XCTAssertEqual(reloaded.items[1].text, "copied")
        XCTAssertNil(reloaded.items[1].originalText)
        XCTAssertEqual(reloaded.items[1].fingerprint, item.fingerprint)
        XCTAssertEqual(reloaded.data(item.id, ext: "rtf"), Data("r0".utf8))
        try reloaded.remove(item.id)
        XCTAssertEqual(try names(dir), ["index.json"])
    }

    func testLoweringLimitTrims() throws {
        let store = try HistoryStore(directory: dir, limit: 10)
        for i in 1...5 { try store.add(ClipPayload(text: "t\(i)")) }
        try store.setLimit(2)
        XCTAssertEqual(store.items.map(\.text), ["t5", "t4"])
    }

    func testUnreadableIndexIsKeptAside() throws {
        try Data("broken".utf8).write(to: dir.appendingPathComponent("index.json"))
        let store = try HistoryStore(directory: dir, limit: 5)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(try names(dir).contains { $0.hasPrefix("index-unreadable") })
    }

    func testClearingAlsoRemovesWhatABrokenIndexLeftBehind() throws {
        try Data("broken".utf8).write(to: dir.appendingPathComponent("index.json"))
        for ext in ["png", "original.rtf"] {
            try Data([1]).write(to: dir.appendingPathComponent("\(UUID().uuidString).\(ext)"))
        }
        try HistoryStore(directory: dir, limit: 5).removeAll()
        XCTAssertEqual(try names(dir), ["index.json"])
    }

    func testSearch() throws {
        let store = try HistoryStore(directory: dir, limit: 5)
        let item = try store.add(ClipPayload(text: "Hello 世界"))
        XCTAssertTrue(item.matches("hello"))
        XCTAssertTrue(item.matches(" 世界 "))
        XCTAssertFalse(item.matches("bye"))
    }

    // MARK: Records

    func testRecordsRoundTripAndUpdateReadsDiskFirst() throws {
        let folder = try RecordFolder<Todo>(url: dir)
        let todo = Todo(title: "a", order: 1, createdAt: Date(timeIntervalSince1970: 100))
        try folder.write(todo)
        // Another Mac renames it; ticking it here must not undo that.
        var remote = todo
        remote.title = "renamed"
        try folder.write(remote)
        try folder.update(todo.id) { $0.doneAt = Date(timeIntervalSince1970: 200) }
        XCTAssertEqual(folder.loadAll().first?.title, "renamed")
        XCTAssertNotNil(folder.loadAll().first?.doneAt)
    }

    func testSyncCopiesBecomeTheirOwnRecords() throws {
        let folder = try RecordFolder<Favorite>(url: dir)
        let favorite = Favorite(kind: .image, name: "mine", order: 1, createdAt: Date(timeIntervalSince1970: 1))
        try folder.write(favorite, blobs: ["png": Data([9])])
        var other = favorite
        other.name = "theirs"
        try JSON.encode(other).write(to: dir.appendingPathComponent("\(favorite.id.uuidString) 2.json"))
        try JSON.encode(favorite).write(to: dir.appendingPathComponent("\(favorite.id.uuidString) 3.json"))
        XCTAssertEqual(try folder.adoptStrays(), 1)
        let all = folder.loadAll()
        XCTAssertEqual(Set(all.map(\.name)), ["mine", "theirs"])
        for record in all {
            XCTAssertEqual(try Data(contentsOf: folder.file(record.id, ext: "png")), Data([9]))
        }
        XCTAssertEqual(try names(dir).count, 4)
    }

    func testOrdering() {
        let a = Todo(title: "a", order: 1), b = Todo(title: "b", order: 2), c = Todo(title: "c", order: 3)
        XCTAssertEqual(Ordering.position(before: b.id, in: [a, b, c], moving: c.id), 1.5)
        XCTAssertEqual(Ordering.position(before: a.id, in: [a, b, c], moving: c.id), 0)
        XCTAssertEqual(Ordering.position(before: nil, in: [a, b, c], moving: a.id), 4)
        XCTAssertEqual(Ordering.position(before: nil, in: [Todo](), moving: nil), 1)
    }

    // MARK: To-dos

    func testDueItemsMoveToTodayAndCanBeMovedOut() {
        var todo = Todo(title: "x", order: 1)
        todo.setDue("2026-12-28", today: "2026-12-26")
        XCTAssertEqual(todo.group, .inbox)
        XCTAssertFalse(todo.shouldMoveToToday("2026-12-27"))
        XCTAssertTrue(todo.shouldMoveToToday("2026-12-28"))
        XCTAssertTrue(todo.shouldMoveToToday("2027-01-02"))
        todo.move(to: .today, today: "2026-12-28")
        XCTAssertEqual(todo.due, "2026-12-28")
        todo.move(to: .later, today: "2026-12-28")
        XCTAssertNil(todo.due)
        XCTAssertFalse(todo.shouldMoveToToday("2026-12-29"))
    }

    func testFutureDateLeavesToday() {
        var todo = Todo(title: "x", group: .today, order: 1)
        todo.setDue("2026-12-30", today: "2026-12-26")
        XCTAssertEqual(todo.group, .later)
        todo.setDue("2026-12-26", today: "2026-12-26")
        XCTAssertEqual(todo.group, .today)
    }

    func testDoneItemsStayPut() {
        let todo = Todo(title: "x", order: 1, due: "2026-01-01", doneAt: Date())
        XCTAssertFalse(todo.shouldMoveToToday("2026-12-26"))
    }

    func testTitleFromCopiedText() {
        XCTAssertEqual(Todo.title(from: "  买牛奶\n\n 和\t面包 "), "买牛奶 和 面包")
    }

    func testOnlyRealEditsChangeTheEditTime() throws {
        var todo = Todo(title: "a", order: 1, createdAt: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(todo.lastEdited, todo.createdAt)
        let later = Date(timeIntervalSince1970: 200)
        todo.edit(at: later) { $0.title = "a"; $0.order = 2; $0.doneAt = later }
        XCTAssertNil(todo.editedAt)
        todo.edit(at: later) { $0.move(to: .waiting, today: "2026-12-26") }
        XCTAssertEqual(todo.lastEdited, later)
    }

    func testTodoFilesWithoutAnEditTimeStillLoad() throws {
        let old = """
        {"id":"\(UUID().uuidString)","title":"a","group":"inbox","order":1,"createdAt":"2026-12-26T10:00:00Z"}
        """
        let todo = try JSON.decode(Todo.self, from: Data(old.utf8))
        XCTAssertEqual(todo.lastEdited, todo.createdAt)
    }

    func testDayRoundTrip() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let date = Day.date("2026-12-31", calendar: calendar)!
        XCTAssertEqual(Day.string(date, calendar: calendar), "2026-12-31")
        XCTAssertEqual(Day.adding(1, to: date, calendar: calendar), "2027-01-01")
    }

    // MARK: Notes

    func testNotesSaveAndPreview() throws {
        let folder = try NotesFolder(url: dir)
        let note = try folder.create()
        XCTAssertEqual(try folder.save(note.filename, text: "\n一\n\n二\n三", base: ""), .saved)
        XCTAssertEqual(folder.loadAll().first?.preview, "一\n二")
        XCTAssertNotEqual(try folder.create().filename, note.filename)
    }

    func testEditingTheSameNoteOnTwoMacsKeepsBoth() throws {
        let folder = try NotesFolder(url: dir)
        let note = try folder.create(text: "base")
        XCTAssertEqual(try folder.save(note.filename, text: "remote", base: "base"), .saved)
        guard case .conflict(let copy) = try folder.save(note.filename, text: "local", base: "base") else {
            return XCTFail("expected a conflict")
        }
        XCTAssertNotEqual(copy, note.filename)
        XCTAssertEqual(Set(folder.loadAll().map(\.text)), ["remote", "local"])
    }

    func testImportCopiesOnceAndLeavesOriginals() throws {
        let source = dir.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: source.appendingPathComponent("a.txt"))
        try Data("two".utf8).write(to: source.appendingPathComponent("b"))
        try Data([0, 1]).write(to: source.appendingPathComponent("c.png"))
        let folder = try NotesFolder(url: dir.appendingPathComponent("new"))
        XCTAssertEqual(try folder.importNotes(from: source), 2)
        XCTAssertEqual(try folder.importNotes(from: source), 0)
        XCTAssertEqual(Set(folder.loadAll().map(\.text)), ["one", "two"])
        XCTAssertEqual(try names(source), ["a.txt", "b", "c.png"])
    }

    // MARK: Moving the data folder

    func testMergeKeepsBothVersions() throws {
        let old = try DataFolder(root: dir.appendingPathComponent("old"))
        let new = try DataFolder(root: dir.appendingPathComponent("new"))
        var todo = Todo(title: "old", order: 1, createdAt: Date(timeIntervalSince1970: 1))
        try old.todos.write(todo)
        todo.title = "new"
        try new.todos.write(todo)
        try Data("x".utf8).write(to: old.notes.url.appendingPathComponent("n.txt"))
        try Data("y".utf8).write(to: new.notes.url.appendingPathComponent("n.txt"))
        try new.merge(from: old)
        try new.merge(from: new)
        XCTAssertEqual(Set(new.todos.loadAll().map(\.title)), ["old", "new"])
        XCTAssertEqual(Set(new.notes.loadAll().map(\.text)), ["x", "y"])
    }
}
