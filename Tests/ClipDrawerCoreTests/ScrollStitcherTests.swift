import XCTest
@testable import ClipDrawerCore

final class ScrollStitcherTests: XCTestCase {
    private let width = 200, view = 300

    /// A page of text-like lines with blank space between them, 4 bytes per pixel.
    private func page(_ height: Int, seed: UInt64 = 7) -> [UInt8] {
        var random = Seeded(state: seed)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        var y = 6
        while y + 10 < height {
            let length = Int.random(in: 40..<180, using: &random)
            var x = 10
            while x < length {
                let word = Int.random(in: 2..<9, using: &random)
                for row in y..<(y + 8) where Int.random(in: 0..<4, using: &random) > 0 {
                    for column in x..<min(x + word, length) {
                        for part in 0..<3 { pixels[(row * width + column) * 4 + part] = 40 }
                    }
                }
                x += word + 3
            }
            y += Int.random(in: 14..<40, using: &random)
        }
        return pixels
    }

    private func rows(_ page: [UInt8], _ from: Int, _ count: Int) -> [UInt8] {
        Array(page[(from * width * 4)..<((from + count) * width * 4)])
    }

    private func frame(_ page: [UInt8], at y: Int, header: [UInt8] = [], footer: [UInt8] = []) -> ScrollFrame {
        let bars = (header.count + footer.count) / (width * 4)
        return ScrollFrame(width: width, height: view, pixels: header + rows(page, y, view - bars) + footer)!
    }

    private func bar(_ height: Int, _ shade: UInt8) -> [UInt8] {
        var pixels = [UInt8](repeating: shade, count: width * height * 4)
        for x in stride(from: 20, to: 160, by: 9) { for part in 0..<3 { pixels[(height / 2 * width + x) * 4 + part] = 255 - shade } }
        return pixels
    }

    func testJoinsAPageExactly() throws {
        let page = page(1500)
        let stitcher = try ScrollStitcher(first: frame(page, at: 0))
        for y in [1, 4, 60, 61, 230, 400, 640, 900, 1100, 1200] {
            XCTAssertEqual(stitcher.add(frame(page, at: y)), .extended, "at \(y)")
        }
        XCTAssertEqual(stitcher.add(frame(page, at: 1200)), .unchanged)
        XCTAssertEqual(stitcher.height, 1500)
        XCTAssertEqual(Array(try stitcher.pixels()), page)
    }

    func testScrollingBackAndForthAddsNothingTwice() throws {
        let page = page(1000)
        let stitcher = try ScrollStitcher(first: frame(page, at: 100))
        for y in [200, 350, 220, 40, 150, 340, 500, 700] { XCTAssertNotEqual(stitcher.add(frame(page, at: y)), .lost, "at \(y)") }
        XCTAssertEqual(Array(try stitcher.pixels()), rows(page, 100, 900))
    }

    func testBarsThatStayInPlaceAppearOnce() throws {
        let page = page(1200), header = bar(30, 60), footer = bar(24, 90)
        let stitcher = try ScrollStitcher(first: frame(page, at: 0, header: header, footer: footer))
        for y in [90, 200, 390, 500] { XCTAssertEqual(stitcher.add(frame(page, at: y, header: header, footer: footer)), .extended) }
        XCTAssertEqual(Array(try stitcher.pixels()), header + rows(page, 0, 500 + view - 54) + footer)
    }

    func testAJumpIsReportedAndCanBeRecovered() throws {
        let page = page(2000)
        let stitcher = try ScrollStitcher(first: frame(page, at: 0))
        XCTAssertEqual(stitcher.add(frame(page, at: 900)), .lost)
        XCTAssertEqual(stitcher.height, view)
        XCTAssertEqual(stitcher.add(frame(page, at: 150)), .extended)
        XCTAssertEqual(Array(try stitcher.pixels()), rows(page, 0, 450))
    }

    func testOtherContentIsNotJoined() throws {
        let stitcher = try ScrollStitcher(first: frame(page(400), at: 0))
        XCTAssertEqual(stitcher.add(frame(page(400, seed: 99), at: 0)), .lost)
    }

    func testStopsAtTheGreatestHeight() throws {
        let page = page(1000)
        let stitcher = try ScrollStitcher(first: frame(page, at: 0), maxHeight: 450)
        XCTAssertEqual(stitcher.add(frame(page, at: 100)), .extended)
        XCTAssertEqual(stitcher.add(frame(page, at: 250)), .full)
        XCTAssertEqual(stitcher.add(frame(page, at: 400)), .full)
        XCTAssertEqual(Array(try stitcher.pixels()), rows(page, 0, 450))
    }

    func testAMovingScrollBarDoesNotMatter() throws {
        var page = page(1000)
        func frame(_ y: Int) -> ScrollFrame {
            var pixels = rows(page, y, view)
            for row in (y / 4)..<(y / 4 + 60) { for x in 194..<199 { pixels[(row * width + x) * 4] = 120 } }
            return ScrollFrame(width: width, height: view, pixels: pixels)!
        }
        let stitcher = try ScrollStitcher(first: frame(0))
        for y in [80, 200, 390] { XCTAssertEqual(stitcher.add(frame(y)), .extended) }
        XCTAssertEqual(stitcher.height, 690)
        page = []
    }

    func testRejectsBadFrames() throws {
        XCTAssertNil(ScrollFrame(width: 10, height: 10, pixels: []))
        let stitcher = try ScrollStitcher(first: frame(page(400), at: 0))
        XCTAssertEqual(stitcher.add(ScrollFrame(width: 8, height: 8, pixels: [UInt8](repeating: 0, count: 256))!), .lost)
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 31)
    }
}
