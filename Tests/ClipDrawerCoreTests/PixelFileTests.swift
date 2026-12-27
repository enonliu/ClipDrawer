import XCTest
@testable import ClipDrawerCore

final class PixelFileTests: XCTestCase {
    func testAnotherProcessCanWriteToTheFile() throws {
        let file = try PixelFile()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/echo")
        process.arguments = ["hello"]
        process.standardOutput = file.handle
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(try file.mappedAsWritten(), Data("hello\n".utf8))
    }
}
