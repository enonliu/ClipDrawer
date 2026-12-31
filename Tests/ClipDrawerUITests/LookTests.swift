import AppKit
import SwiftUI
import XCTest
@testable import ClipDrawerUI

@MainActor
final class LookTests: XCTestCase {
    func testOnlyTheDigitThatChangesRolls() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = RollingDigitsView()
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 60, weight: .thin), ink = CGColor(gray: 1, alpha: 1), faint = CGColor(gray: 0.5, alpha: 1)
        func show(_ text: String, rolls: Bool = true) { view.show(text, font: font, color: ink, colon: faint, rolls: rolls) }
        func pictures() -> [CGImage?] { (view.layer?.sublayers ?? []).enumerated().filter { $0.offset % 2 == 1 }.map { $0.element.contents.map { $0 as! CGImage } } }
        func rolling() -> [Int] { (view.layer?.sublayers ?? []).enumerated().filter { $0.element.animation(forKey: "roll") != nil }.map { $0.offset / 2 } }

        show("24:59")
        let before = pictures()
        XCTAssertEqual(before.count, 5)
        XCTAssertFalse(before.contains { $0 == nil })
        XCTAssertEqual(rolling(), [], "it is simply there at first")
        // From left to right, in the middle of the view.
        let places = (view.layer?.sublayers ?? []).map(\.position.x)
        XCTAssertEqual(places, places.sorted())
        XCTAssertEqual(try XCTUnwrap(places.first) + XCTUnwrap(places.last), 300, accuracy: 1)
        show("24:58")
        let after = pictures()
        XCTAssertEqual(zip(before, after).map { $0 === $1 }, [true, true, true, true, false])
        XCTAssertEqual(rolling(), [4, 4])
        show("24:57", rolls: false)
        XCTAssertFalse(pictures()[4] === after[4])
        // In a narrow place it gets smaller instead of being cut off.
        let whole = try XCTUnwrap(view.layer?.sublayers?.first).bounds.height
        window.setContentSize(NSSize(width: 100, height: 120))
        view.layoutSubtreeIfNeeded()
        XCTAssertLessThan(try XCTUnwrap(view.layer?.sublayers?.first).bounds.height, whole * 0.8)
    }

    func testIncreasedContrast() throws {
        func resolved(_ color: Color, _ name: NSAppearance.Name) throws -> NSColor {
            var result: NSColor?
            try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance { result = NSColor(color).usingColorSpace(.sRGB) }
            return try XCTUnwrap(result)
        }
        func luminance(_ color: NSColor) -> CGFloat {
            func part(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(color.redComponent) + 0.7152 * part(color.greenComponent) + 0.0722 * part(color.blueComponent)
        }
        func contrast(_ color: Color, _ name: NSAppearance.Name) throws -> CGFloat {
            let front = luminance(try resolved(color, name)), back = luminance(try resolved(DS.Palette.base, name))
            return (max(front, back) + 0.05) / (min(front, back) + 0.05)
        }
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        defer { DS.Palette.isStrong = false }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let lines = [DS.Palette.line, DS.Palette.separator, DS.Palette.divider]
            DS.Palette.isStrong = false
            for color in lines { XCTAssertLessThan(try resolved(color, name).alphaComponent, 0.16, "as faint as ever for everybody else") }
            DS.Palette.isStrong = true
            for color in lines { XCTAssertGreaterThanOrEqual(try resolved(color, name).alphaComponent, 0.399) }
            for color in [DS.Palette.secondaryText, DS.Palette.faintText] { XCTAssertGreaterThan(try contrast(color, name), 10) }
        }
    }
}
