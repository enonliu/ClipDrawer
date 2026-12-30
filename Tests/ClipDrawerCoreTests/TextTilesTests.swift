import XCTest
@testable import ClipDrawerCore

final class TextTilesTests: XCTestCase {
    func testTilesCoverThePictureAndOverlap() {
        XCTAssertEqual(TextTiles.tiles(width: 2000, height: 300).count, 1)
        for length in [2001, 2240, 3800, 3801, 4480, 5120, 16_600] {
            let spans = TextTiles.spans(length)
            XCTAssertEqual(spans.first?.start, 0)
            XCTAssertEqual(spans.last.map { $0.start + $0.length }, length)
            for (one, next) in zip(spans, spans.dropFirst()) { XCTAssertGreaterThanOrEqual(one.start + one.length - next.start, 200, "\(length)") }
        }
        XCTAssertEqual(TextTiles.tiles(width: 4480, height: 2520).count, 6)
    }

    func testStitching() {
        func join(_ left: String, _ right: String, _ a: Double, _ b: Double) -> String { TextTiles.stitched(left, right, sharedLeft: a, sharedRight: b) }
        XCTAssertEqual(join("the quick brown fo", "brown fox jumps", 0.4, 0.5), "the quick brown fox jumps")
        XCTAssertEqual(join("the quick brown f(", "'rown fox jumps", 0.4, 0.45), "the quick brown fox jumps")
        XCTAssertEqual(join("今天下午三点在二楼", "點在二楼会议室", 0.45, 0.6), "今天下午三点在二楼会议室")
        XCTAssertEqual(join("==========", "==========", 0.2, 0.2).count, 16, accuracy: 3)
        XCTAssertEqual(join("abcdefgh", "12345678", 0.5, 0.5), "abcdef345678", "nothing fits, so half of what they share from each")
    }

    /// Reads made-up lines of letters 20 pixels wide the way Vision would: what the edge cuts comes out wrong.
    private func read(_ lines: [(text: String, x: Int, y: Int)], width: Int, height: Int) -> [String] {
        let parts = TextTiles.tiles(width: width, height: height).map { tile in
            (tile: tile, lines: lines.compactMap { line -> TextLine? in
                guard line.y + 40 > tile.y, line.y < tile.y + tile.height else { return nil }
                let isCut = line.y < tile.y || line.y + 40 > tile.y + tile.height
                var text = "", from = Int.max, to = 0
                for (index, letter) in line.text.enumerated() {
                    let x = line.x + index * 20
                    guard x + 20 > tile.x, x < tile.x + tile.width else { continue }
                    text.append(isCut || x < tile.x || x + 20 > tile.x + tile.width ? "#" : letter)
                    from = min(from, max(x, tile.x))
                    to = max(to, min(x + 20, tile.x + tile.width))
                }
                guard !text.isEmpty else { return nil }
                let top = max(line.y, tile.y), bottom = min(line.y + 40, tile.y + tile.height)
                return TextLine(text: text, confidence: 1, x: Double(from - tile.x) / Double(tile.width), y: Double(top - tile.y) / Double(tile.height),
                                width: Double(to - from) / Double(tile.width), height: Double(bottom - top) / Double(tile.height))
            })
        }
        return TextTiles.whole(parts, width: width, height: height).map(\.text)
    }

    func testLinesAcrossTilesComeBackOnceAndWhole() {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        for (width, height) in [(4480, 2520), (5120, 2880), (2300, 2100), (1500, 2500)] {
            var lines: [(text: String, x: Int, y: Int)] = []
            for (number, y) in stride(from: 5, to: height - 45, by: 60).enumerated() {
                let x = number * 173 % 400, count = (width - x - 20) / 20 - number * 31 % 40
                lines.append((String((0..<count).map { alphabet[($0 * 7 + $0 / 36 * 5 + number) % 36] }), x, y))
            }
            let found = read(lines, width: width, height: height)
            XCTAssertEqual(found.count, lines.count)
            for (one, line) in zip(found, lines) { XCTAssertEqual(one, line.text, "\(width) x \(height), line at \(line.x), \(line.y)") }
        }
    }

    func testPiecesInTheOverlapAreNotDoubled() {
        XCTAssertEqual(read([("short", 1850, 100), ("left part", 100, 200), ("right part", 2500, 205), ("crosses the edge here", 1700, 300)], width: 3800, height: 1000),
                       ["short", "left part", "right part", "crosses the edge here"])
    }
}

private func XCTAssertEqual(_ a: Int, _ b: Int, accuracy: Int) { XCTAssertLessThanOrEqual(abs(a - b), accuracy, "\(a), not \(b)") }
