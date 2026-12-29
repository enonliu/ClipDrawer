import XCTest
@testable import ClipDrawerCore

final class TextLinesTests: XCTestCase {
    private func line(_ text: String, _ confidence: Double = 0.5, x: Double = 0.1, y: Double, width: Double = 0.4) -> TextLine {
        TextLine(text: text, confidence: confidence, x: x, y: y, width: width, height: 0.05)
    }

    func testThaiReplacesWhatWasMistakenForIt() {
        let first = [line("你好世界", 1, y: 0.1), line("aJaanoius", 0.3, y: 0.2), line("Hello", 1, y: 0.4)]
        let second = [line("ปร", 0.3, y: 0.1), line("สวัสดีครับ", 1, y: 0.2), line("ราคา", 1, y: 0.3), line("Hello", 1, y: 0.4)]
        XCTAssertEqual(TextLines.merged(first, second).map(\.text), ["你好世界", "สวัสดีครับ", "ราคา", "Hello"])
        XCTAssertEqual(TextLines.merged(first, []).map(\.text), first.map(\.text))
        // One long line instead of two parts.
        let parts = [line("aaa", y: 0.2, width: 0.2), line("bbb", x: 0.3, y: 0.2, width: 0.2)]
        XCTAssertEqual(TextLines.merged(parts, [line("ขอบคุณมาก", 1, y: 0.2)]).map(\.text), ["ขอบคุณมาก"])
    }

    func testTheSurerOfTwoReadings() {
        let large = [line("小好，截咚", 0.3, y: 0.1), line("第二行", 1, y: 0.2), line("whole line", 0.3, y: 0.4)]
        let small = [line("你好，截图", 0.5, y: 0.1), line("第二", 0.5, y: 0.2), line("第三行", 0.5, y: 0.3), line("line", 1, x: 0.3, y: 0.4, width: 0.1)]
        XCTAssertEqual(TextLines.surer(large, small).map(\.text), ["你好，截图", "第二行", "第三行", "whole line"])
        XCTAssertEqual(TextLines.surer([], small).count, 4)
    }

    func testEnglishKeepsItsOwnPunctuation() {
        XCTAssertEqual(TextLines.merged([line("Total： $12 （incl. 7%）， due", y: 0.1), line("价格（含税）：12", y: 0.2)], []).map(\.text),
                       ["Total: $12 (incl. 7%), due", "价格（含税）：12"])
    }

    func testPartsOfOneLineStayTogether() {
        XCTAssertEqual(TextLines.joined([line("姓名", y: 0.1, width: 0.1), line("王小明", x: 0.5, y: 0.105), line("电话", y: 0.2)]), "姓名 王小明\n电话")
        XCTAssertEqual(TextLines.joined([]), "")
    }

    func testTheShadeLeavesTheSpotsOut() {
        let area = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(Shade.around([], in: area), [])
        for spots in [[CGRect(x: 10, y: 10, width: 20, height: 20)],
                      [CGRect(x: 10, y: 10, width: 40, height: 40), CGRect(x: 30, y: 30, width: 90, height: 20), CGRect(x: 0, y: 0, width: 5, height: 100)]] {
            let parts = Shade.around(spots, in: area)
            for x in stride(from: 0.5, to: 100, by: 1) { for y in stride(from: 0.5, to: 100, by: 1) {
                let point = CGPoint(x: x, y: y), covered = parts.filter { $0.contains(point) }.count
                if covered != (spots.contains { $0.contains(point) } ? 0 : 1) { return XCTFail("\(point) is covered \(covered) times") }
            } }
        }
    }
}
