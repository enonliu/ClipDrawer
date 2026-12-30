import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

@MainActor
final class TagTests: XCTestCase {
    private var support: URL!
    private var suite: String!

    override func setUp() async throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        suite = "clipdrawer.tests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: support)
    }

    private func makeModel() throws -> AppModel {
        try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: support,
                     pasteboard: NSPasteboard(name: .init(suite)))
    }

    private func modelWithTwoFavorites() throws -> AppModel {
        let model = try makeModel()
        for text in ["b", "a"] { model.record(ClipPayload(text: text)) }
        for item in model.history { model.toggleFavorite(item) }
        return model
    }

    func testAddingRenamingAndTakingOffTags() throws {
        let model = try modelWithTwoFavorites(), first = model.favorites[0], second = model.favorites[1]
        let shop = try XCTUnwrap(model.addTag(" 网店 ", to: first))
        XCTAssertNil(model.addTag("  "))
        // The same name again uses the tag that is there.
        XCTAssertEqual(model.addTag("网店", to: second)?.id, shop.id)
        XCTAssertEqual(model.tags.map(\.name), ["网店"])
        XCTAssertEqual(model.count(of: model.tags[0]), 2)

        model.rename(model.tags[0], to: "素材")
        model.setTag(model.tags[0], on: first, false)
        let reopened = try makeModel()
        XCTAssertEqual(reopened.tags.map(\.name), ["素材"])
        XCTAssertNil(reopened.tagsByFavorite[first.id])
        XCTAssertEqual(reopened.tagsByFavorite[second.id]?.map(\.name), ["素材"])
    }

    func testATagCannotTakeTheNameOfAnother() throws {
        let model = try makeModel()
        model.addTag("Shop")
        let other = try XCTUnwrap(model.addTag("Work"))
        model.rename(other, to: "shop")
        XCTAssertEqual(model.tags.map(\.name), ["Shop", "Work"])
        XCTAssertNotNil(model.errorMessage)
        model.errorMessage = nil
        model.rename(other, to: "WORK")
        XCTAssertEqual(model.tags.map(\.name), ["Shop", "WORK"])
        XCTAssertNil(model.errorMessage)
    }

    func testDeletingATagKeepsItsFavoritesAndCanBeUndone() throws {
        let model = try modelWithTwoFavorites()
        let tag = try XCTUnwrap(model.addTag("shop", to: model.favorites[0]))
        model.delete(tag)
        XCTAssertTrue(model.tags.isEmpty)
        XCTAssertTrue(try makeModel().tags.isEmpty)
        XCTAssertEqual(model.favorites.count, 2)
        model.undo()
        XCTAssertEqual(try makeModel().tags, [tag])
    }

    func testAFavoriteBroughtBackHasItsTagsAgain() throws {
        let model = try modelWithTwoFavorites(), favorite = model.favorites[0]
        model.addTag("shop", to: favorite)
        model.delete(favorite)
        XCTAssertEqual(model.count(of: model.tags[0]), 0)
        model.undo()
        XCTAssertEqual(model.count(of: model.tags[0]), 1)
        XCTAssertEqual(model.tagsByFavorite[favorite.id]?.map(\.name), ["shop"])
    }

    /// 0.7.0 does not know tags. It writes a favorite anew when that is renamed or moved.
    func testTagsAreNotKeptInTheFavorite() throws {
        let model = try modelWithTwoFavorites(), file = model.folder.favorites.file(model.favorites[0].id, ext: "json")
        let before = try Data(contentsOf: file)
        model.addTag("shop", to: model.favorites[0])
        XCTAssertEqual(try Data(contentsOf: file), before)
    }
}
