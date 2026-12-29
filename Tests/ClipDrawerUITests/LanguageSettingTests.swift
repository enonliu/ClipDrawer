import Carbon.HIToolbox
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class LanguageSettingTests: XCTestCase {
    private let suite = "clipdrawer.tests.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        Language.current = .chinese
    }

    func testFollowsMacOSUntilALanguageIsChosen() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        // The way System Settings sets a language for one app.
        defaults.set(["en-CN", "zh-Hans-CN"], forKey: "AppleLanguages")
        XCTAssertNil(AppSettings(defaults: defaults).language)
        XCTAssertEqual(Language.current, .english)
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["en-CN", "zh-Hans-CN"], "nothing is written unasked")

        defaults.set(["zh-Hans-CN", "en-CN"], forKey: "AppleLanguages")
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(Language.current, .chinese)
        XCTAssertFalse(settings.needsReopeningForLanguage)

        settings.language = .english
        XCTAssertEqual(Language.current, .english)
        XCTAssertEqual(Column.favorites.title, "Favorites")
        XCTAssertTrue(settings.needsReopeningForLanguage)
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["en"])

        let reopened = AppSettings(defaults: defaults)
        XCTAssertEqual(reopened.language, .english)
        XCTAssertFalse(reopened.needsReopeningForLanguage)

        reopened.language = nil
        XCTAssertNil(defaults.string(forKey: "language"))
        XCTAssertNil(defaults.persistentDomain(forName: suite)?["AppleLanguages"], "the languages of the Mac count again")
    }

    func testDatesAndKeysFollowTheLanguage() throws {
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2025, month: 6, day: 20, hour: 12)))
        let sameYear = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2025, month: 3, day: 5, hour: 9, minute: 7)))
        let yearBefore = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2024, month: 3, day: 5, hour: 9, minute: 7)))
        // Stored by an earlier version with its Chinese name.
        let space = Shortcut(keyCode: UInt16(kVK_Space), flags: .command, key: "空格")

        Language.current = .chinese
        XCTAssertEqual(DateLabel.edited(sameYear, now: now), "编辑于 3月5日 \(DateLabel.time(sameYear))")
        XCTAssertEqual(DateLabel.edited(yearBefore, now: now), "编辑于 2024年3月5日 \(DateLabel.time(sameYear))")
        XCTAssertEqual(DateLabel.ago(now.addingTimeInterval(-300), now: now), "5分钟前")
        XCTAssertEqual(space.title, "⌘空格")

        Language.current = .english
        XCTAssertEqual(DateLabel.edited(sameYear, now: now), "Edited Mar 5, \(DateLabel.time(sameYear))")
        XCTAssertEqual(DateLabel.edited(yearBefore, now: now), "Edited Mar 5, 2024, \(DateLabel.time(yearBefore))")
        XCTAssertEqual(DateLabel.ago(now.addingTimeInterval(-300), now: now), "5 minutes ago")
        XCTAssertEqual(space.title, "⌘Space")
    }
}
