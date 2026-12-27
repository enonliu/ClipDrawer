import Foundation
import XCTest
@testable import ClipDrawerCore

final class LanguageTests: XCTestCase {
    func testPreferredLanguage() {
        XCTAssertEqual(Language.preferred(from: ["zh-Hans-CN", "en-US"]), .chinese)
        XCTAssertEqual(Language.preferred(from: ["en-CN", "zh-Hans-CN"]), .english)
        XCTAssertEqual(Language.preferred(from: ["zh-Hant-TW"]), .chinese)
        XCTAssertEqual(Language.preferred(from: ["ja-JP", "zh-Hans-CN", "en-US"]), .chinese)
        XCTAssertEqual(Language.preferred(from: ["fr-FR"]), .english)
        XCTAssertEqual(Language.preferred(from: []), .english)
    }

    /// Finds Chinese in the source that is not the first argument of `L`, and English that is not English.
    func testEveryTextIsInBothLanguages() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let pair = try NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)",\s+"((?:[^"\\]|\\.)*)"\)"#)
        let chinese = #"[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]"#
        var pairs = 0
        for folder in ["ClipDrawer", "ClipDrawerCore", "ClipDrawerUI"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" && file.lastPathComponent != "Language.swift" {
                let text = try String(contentsOf: file, encoding: .utf8), all = NSRange(location: 0, length: (text as NSString).length)
                for match in pair.matches(in: text, range: all) {
                    let english = (text as NSString).substring(with: match.range(at: 2))
                    XCTAssertFalse(english.isEmpty, file.lastPathComponent)
                    XCTAssertNil(english.range(of: chinese, options: .regularExpression), "\(file.lastPathComponent): \(english)")
                    pairs += 1
                }
                for line in pair.stringByReplacingMatches(in: text, range: all, withTemplate: "").components(separatedBy: "\n")
                where line.range(of: chinese, options: .regularExpression) != nil {
                    XCTFail("\(file.lastPathComponent) has Chinese without English: \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        XCTAssertGreaterThan(pairs, 200)
    }
}
