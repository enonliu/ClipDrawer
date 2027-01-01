import XCTest
@testable import ClipDrawerCore

final class PicksTests: XCTestCase {
    private let list = (0..<6).map { _ in UUID() }

    func testEntriesKeepTheOrderTheyWerePickedIn() {
        var picks = Picks()
        XCTAssertFalse(picks.isOn)
        for index in [3, 0, 5] { picks.toggle(list[index]) }
        XCTAssertTrue(picks.isOn)
        XCTAssertEqual(picks.ids, [list[3], list[0], list[5]])
        picks.toggle(list[0])
        XCTAssertEqual(picks.ids, [list[3], list[5]])
        picks.toggle(list[3])
        picks.toggle(list[5])
        XCTAssertTrue(picks.isOn, "a click that copies would close the drawer, so picking only ends on purpose")
        picks.end()
        XCTAssertEqual(picks, Picks())
    }

    func testARangeGoesOnFromTheLastPick() {
        var picks = Picks()
        picks.extend(to: list[4], in: list)
        XCTAssertEqual(picks.ids, [list[4]], "without an earlier pick it is only this one")
        picks.extend(to: list[2], in: list)
        XCTAssertEqual(picks.ids, [list[4], list[3], list[2]])
        picks.extend(to: list[3], in: list)
        XCTAssertEqual(picks.ids, [list[4], list[3], list[2]], "nothing is picked twice or put back")
        // The last pick may be out of sight in another category.
        picks.extend(to: list[0], in: [list[0], list[1]])
        XCTAssertEqual(picks.ids, [list[4], list[3], list[2], list[0]])
    }

    func testEntriesThatAreGoneAreForgotten() {
        var picks = Picks()
        for id in list.prefix(3) { picks.toggle(id) }
        picks.keep(only: [list[0], list[1], list[5]])
        XCTAssertEqual(picks.ids, [list[0], list[1]])
        picks.extend(to: list[2], in: list)
        XCTAssertEqual(picks.ids, [list[0], list[1], list[2]])
    }
}
