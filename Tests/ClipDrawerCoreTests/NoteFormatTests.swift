import XCTest
@testable import ClipDrawerCore

final class NoteFormatTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private let bold = NoteFormat.Style(marks: .bold)

    private func format(_ part: String, in text: String) -> NoteFormat {
        let range = (text as NSString).range(of: part)
        return NoteFormat(runs: [.init(start: range.location, length: range.length, style: bold)])
    }

    private func formatted(_ format: NoteFormat, in text: String) -> [String] {
        format.runs.map { (text as NSString).substring(with: NSRange(location: $0.start, length: $0.length)) }
    }

    func testFormatFollowsChangesMadeElsewhere() {
        let old = "run --refresh now"
        let format = format("--refresh", in: old)
        for (new, expected) in [
            ("please run --refresh now", ["--refresh"]), ("run --refresh now 😀", ["--refresh"]),
            ("run --re-fresh now", ["--re-fresh"]), ("run it --refresh now", ["--refresh"]),
            ("run now", []), ("", []), ("something else", []),
        ] {
            XCTAssertEqual(formatted(format.adapted(from: old, to: new), in: new), expected, new)
        }
        // These two share the first half of their UTF-16 form, which must not be split.
        XCTAssertEqual(formatted(self.format("a😀", in: "a😀").adapted(from: "a😀", to: "a😁"), in: "a😁"), ["a😁"])
    }

    func testListMarkersAreReadableInTheFileAndComeBack() {
        let text = "todo\n• a -- \"b\"\n    ◦ 中文\n1. x\nend"
        let format = NoteFormat(
            runs: [.init(start: 5, length: 3, style: bold), .init(start: 22, length: 2, style: .init(color: .blue, link: "https://a.b"))],
            items: [.init(start: 5, levels: ["{disc}"]), .init(start: 16, levels: ["{disc}", "{circle}"])])
        let shown = StyledText(text: text, format: format)
        XCTAssertEqual(shown.string, "todo\n\t•\ta -- \"b\"\n\t◦\t中文\n1. x\nend")
        XCTAssertEqual((shown.string as NSString).substring(with: NSRange(location: shown.runs[1].start, length: 2)), "中文")
        let stored = shown.stored()
        XCTAssertEqual(stored.text, text)
        XCTAssertEqual(stored.format.items, format.items)
        XCTAssertEqual(formatted(stored.format, in: text), ["• a", "中文"])
        // Storing what was stored changes nothing any more.
        let again = StyledText(text: stored.text, format: stored.format).stored()
        XCTAssertEqual(again.text, stored.text)
        XCTAssertEqual(again.format, stored.format)
    }

    func testOnlyListItemsAreRewritten() {
        for text in ["\t-\ttyped --x \"y\"\r\nnext", "• typed", "  \n\n", ""] {
            XCTAssertEqual(StyledText(text: text, format: NoteFormat()).string, text)
            XCTAssertEqual(StyledText(string: text, runs: [], items: []).stored().text, text)
        }
        let withoutMarker = StyledText(string: "a\nb", runs: [], items: [.init(start: 0, levels: ["{disc}"])]).stored()
        XCTAssertEqual(withoutMarker.text, "a\nb")
        XCTAssertTrue(withoutMarker.format.isEmpty)
    }

    func testRunsSplitByTheTextViewAreJoined() {
        let shown = StyledText(string: "ab中文", runs: [.init(start: 0, length: 2, style: bold), .init(start: 2, length: 1, style: bold),
                                                     .init(start: 3, length: 1, style: .init())], items: [])
        XCTAssertEqual(shown.stored().format.runs, [.init(start: 0, length: 3, style: bold)])
    }

    func testTheNoteStaysAPlainTextFile() throws {
        let data = try DataFolder(root: dir)
        let note = try data.notes.create()
        XCTAssertEqual(try data.notes.save(note.filename, text: "run --refresh", base: ""), .saved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: data.notes.formats!.path))

        let format = format("--refresh", in: "run --refresh")
        XCTAssertEqual(try data.notes.save(note.filename, text: "run --refresh", format: format, base: "run --refresh"), .saved)
        XCTAssertEqual(try String(contentsOf: data.notes.url.appendingPathComponent(note.filename), encoding: .utf8), "run --refresh")
        XCTAssertEqual(data.notes.loadAll().first?.format, format)

        // Another app changes the text.
        try Data("then run --refresh".utf8).write(to: data.notes.url.appendingPathComponent(note.filename))
        let changed = try XCTUnwrap(data.notes.loadAll().first)
        XCTAssertEqual(formatted(changed.format, in: changed.text), ["--refresh"])

        // A damaged format costs no text.
        try Data("{".utf8).write(to: data.notes.formatFile(note.filename)!)
        XCTAssertEqual(data.notes.loadAll().map(\.text), ["then run --refresh"])
        XCTAssertEqual(data.notes.loadAll().map(\.format), [NoteFormat()])

        XCTAssertEqual(try data.notes.save(note.filename, text: "plain", base: "then run --refresh"), .saved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: data.notes.formatFile(note.filename)!.path))
    }

    func testFormatsMoveWithTheirNotes() throws {
        let old = try DataFolder(root: dir.appendingPathComponent("old")), new = try DataFolder(root: dir.appendingPathComponent("new"))
        for (folder, text) in [(old, "old text"), (new, "new text")] {
            _ = try folder.notes.save("n.txt", text: text, format: format(String(text.prefix(3)), in: text), base: "")
        }
        try new.merge(from: old)
        try new.merge(from: old)
        let notes = new.notes.loadAll()
        XCTAssertEqual(notes.count, 2)
        for note in notes { XCTAssertEqual(formatted(note.format, in: note.text), [String(note.text.prefix(3))]) }
    }

    func testPinnedNotesComeFirstAndStayPinned() throws {
        let data = try DataFolder(root: dir), notes = data.notes
        for (name, text) in [("a.txt", "one"), ("b.txt", "two")] { _ = try notes.save(name, text: text, base: "") }
        let file = notes.url.appendingPathComponent("a.txt").path
        let edited = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: edited], ofItemAtPath: file)
        XCTAssertEqual(notes.loadAll().map(\.filename), ["b.txt", "a.txt"])
        try notes.setPinned(true, "a.txt")
        XCTAssertEqual(notes.loadAll().map(\.filename), ["a.txt", "b.txt"])
        XCTAssertEqual(notes.loadAll()[0].modified, edited, "pinning is not an edit")

        // Editing, formatting and moving to another folder keep it.
        _ = try notes.save("a.txt", text: "one more", format: format("more", in: "one more"), base: "one")
        _ = try notes.save("a.txt", text: "plain", base: "one more")
        XCTAssertEqual(notes.loadAll().map(\.isPinned), [true, false])
        let other = try DataFolder(root: dir.appendingPathComponent("other"))
        try other.merge(from: data)
        XCTAssertEqual(other.notes.loadAll().map(\.isPinned), [true, false])

        _ = try notes.save("a.txt", text: "one more", format: format("more", in: "one more"), base: "plain")
        try notes.setPinned(false, "a.txt")
        XCTAssertEqual(formatted(try XCTUnwrap(notes.loadAll().first { $0.filename == "a.txt" }).format, in: "one more"), ["more"])
        _ = try notes.save("a.txt", text: "plain", base: "one more")
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.formatFile("a.txt")!.path))
    }

    func testBoxesAreReadableInTheFile() {
        let text = "☐ a\n☑ b", format = NoteFormat(items: [.init(start: 0, levels: ["☐"]), .init(start: 4, levels: ["☑"])])
        let shown = StyledText(text: text, format: format)
        XCTAssertEqual(shown.string, "\t☐\ta\n\t☑\tb")
        XCTAssertEqual(shown.stored().text, text)
        XCTAssertEqual(shown.stored().format, format)
    }

    func testAConflictKeepsBothFormats() throws {
        let notes = try DataFolder(root: dir).notes
        _ = try notes.save("n.txt", text: "remote", format: format("remote", in: "remote"), base: "")
        guard case .conflict(let copy) = try notes.save("n.txt", text: "local", format: format("cal", in: "local"), base: "base") else {
            return XCTFail("expected a conflict")
        }
        let all = notes.loadAll()
        XCTAssertEqual(formatted(try XCTUnwrap(all.first { $0.filename == copy }).format, in: "local"), ["cal"])
        XCTAssertEqual(formatted(try XCTUnwrap(all.first { $0.filename == "n.txt" }).format, in: "remote"), ["remote"])
    }
}
