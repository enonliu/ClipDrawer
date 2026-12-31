import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

/// The drawer opens over another app, where the system's own tooltips stay hidden.
@MainActor
final class TipTests: XCTestCase {
    private func wait(_ seconds: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func anchors(in view: NSView) -> [TipAnchorView] {
        (view as? TipAnchorView).map { [$0] } ?? view.subviews.flatMap { anchors(in: $0) }
    }

    private func onScreen(_ view: some View, size: NSSize) -> DrawerPanel {
        let panel = DrawerPanel()
        panel.contentView = NSHostingView(rootView: view.environment(\.showsHover, true)
            .frame(width: size.width, height: size.height))
        panel.setFrame(NSRect(origin: NSScreen.main?.frame.origin ?? .zero, size: size), display: true)
        panel.orderFrontRegardless()
        wait()
        return panel
    }

    /// Every one of these buttons is there, and resting on any button shows its name above the drawer.
    private func checkTips(_ expected: [String], in panel: NSPanel, line: UInt = #line) {
        let found = anchors(in: panel.contentView!)
        XCTAssertEqual(Set(expected).subtracting(found.map(\.text)), [], line: line)
        var seen: Set<String> = []
        for anchor in found where seen.insert(anchor.text).inserted {
            TipBubble.shared.pointerEntered(anchor)
            // The first takes the full delay, the next ones hardly any.
            let limit = Date().addingTimeInterval(1 + TipBubble.delay)
            while TipBubble.shared.window == nil, Date() < limit { wait(0.02) }
            guard let tip = TipBubble.shared.window else { XCTFail("no tip for \(anchor.text)", line: line); continue }
            XCTAssertTrue(tip.isVisible, anchor.text, line: line)
            XCTAssertFalse(tip.hidesOnDeactivate, line: line)
            XCTAssertGreaterThan(tip.level.rawValue, panel.level.rawValue, line: line)
            XCTAssertGreaterThan(tip.frame.width, 24, anchor.text, line: line)
            let button = panel.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            XCTAssertFalse(tip.frame.intersects(button), anchor.text, line: line)
            TipBubble.shared.hide(from: anchor)
            XCTAssertNil(TipBubble.shared.window, line: line)
        }
    }

    override func tearDown() async throws { Language.current = .chinese }

    func testEveryIconInTheDrawerIsNamed() throws { try checkDrawer(in: .chinese) }
    func testEveryIconInTheDrawerIsNamedInEnglish() throws { try checkDrawer(in: .english) }

    private func checkDrawer(in language: Language) throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        let suite = "clipdrawer.tests.\(UUID().uuidString)"
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: support)
        }
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.language = language
        let model = try AppModel(settings: settings, supportDirectory: support,
                                 pasteboard: NSPasteboard(name: .init(suite)))
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        model.record(ClipPayload(png: picture.representation(using: .png, properties: [:])!, width: 40, height: 30))
        model.record(ClipPayload(text: "copied"))
        model.toggleFavorite(model.history[0])
        model.addTodo("todo")
        model.newNote()
        model.editNote("note")
        model.closeNote()

        // The offer to undo leaves while the other tips are looked at.
        let first = onScreen(RootView(model: model, settings: settings, drawer: DrawerState(open: true)), size: NSSize(width: 1400, height: 440))
        XCTAssertTrue(anchors(in: first.contentView!).contains { $0.text == (language == .chinese ? "撤销（⌘Z）" : "Undo (⌘Z)") })
        first.orderOut(nil)
        model.dismissUndo(try XCTUnwrap(model.undoable).id)

        let everything = DrawerState(open: true, page: .focus)
        everything.todoGroup = nil
        let focusPanel = onScreen(RootView(model: model, settings: settings, drawer: everything),
                                  size: NSSize(width: 1400, height: 440))
        checkTips(language == .chinese
                  ? ["搜索待办", "为它专注", "移到今天：点一下，或按住拖到上面的灯", "移到等待：点一下，或按住拖到上面的灯", "移到以后：点一下，或按住拖到上面的灯", "日期", "删除", "减 5 分钟", "开始计时", "加 5 分钟", "跳到休息", "播放声音，不用开始计时", "设置"]
                  : ["Search to-dos", "Focus on This", "Move to Today: click, or drag it to its lamp above", "Move to Waiting: click, or drag it to its lamp above", "Move to Later: click, or drag it to its lamp above", "Date", "Delete", "5 minutes less", "Start",
                     "5 minutes more", "Skip to the break", "Play without the timer", "Settings"], in: focusPanel)
        focusPanel.orderOut(nil)

        let panel = onScreen(RootView(model: model, settings: settings, drawer: DrawerState(open: true)),
                             size: NSSize(width: 1400, height: 440))
        defer { panel.orderOut(nil) }
        checkTips(language == .chinese
                  ? ["更多", "收藏", "取消收藏", "编辑", "标注", "转为待办", "删除", "搜索收藏", "标签", "管理标签", "新建笔记", "移到废纸篓", "设置"]
                  : ["More", "Add to Favorites", "Remove from Favorites", "Edit", "Annotate", "Make a To-Do", "Delete", "Search favorites", "Tags", "Manage Tags",
                     "New Note", "Move to Trash", "Settings"], in: panel)

        model.open(try XCTUnwrap(model.notes.first))
        let text = try XCTUnwrap(model.history.first { $0.kind == .text })
        model.edit(text)
        wait()
        checkTips(language == .chinese ? ["返回列表", "返回历史（自动保存）", "粗体 ⌘B", "列表", "清除格式", "文字颜色：蓝"]
                  : ["Back to the list", "Back to the history (saved automatically)", "Bold ⌘B", "List", "Clear Formatting", "Text color: Blue"],
                  in: panel)
        model.finishTextEdit()

        model.annotate(try XCTUnwrap(model.history.first { $0.kind == .image }))
        wait()
        checkTips(language == .chinese ? ["返回，不保存", "存为新记录并复制，原图保留"]
                  : ["Back without saving", "Save as a new entry and copy it. The original is kept"], in: panel)
        model.cancelAnnotation()
    }

    func testScreenshotButtonsAreNamed() throws { try checkScreenshot(in: .chinese) }
    func testScreenshotButtonsAreNamedInEnglish() throws { try checkScreenshot(in: .english) }

    private func checkScreenshot(in language: Language) throws {
        Language.current = language
        let size = CGSize(width: 1000, height: 500)
        let screen = CGContext(data: nil, width: 1000, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let panel = onScreen(CapturePreview.view(screen: screen, size: size, selection: CGRect(x: 100, y: 60, width: 700, height: 300),
                                                 drawing: true), size: size)
        defer { panel.orderOut(nil) }
        checkTips(language == .chinese ? ["撤销一步", "保存为文件", "钉在屏幕上", "分享", "取消（Esc）", "完成并复制（回车）"]
                  : ["Undo Last Step", "Save to File", "Pin to Screen", "Share", "Cancel (Esc)", "Done and Copy (Return)"], in: panel)
    }

    func testTheTipLeavesWithItsButton() throws {
        let panel = onScreen(IconButton("trash", help: "删除") {}, size: NSSize(width: 100, height: 100))
        defer { panel.orderOut(nil) }
        TipBubble.shared.pointerEntered(try XCTUnwrap(anchors(in: panel.contentView!).first))
        XCTAssertNil(TipBubble.shared.window)
        wait(0.2 + TipBubble.delay)
        XCTAssertEqual(TipBubble.shared.window?.isVisible, true)
        panel.contentView = nil
        XCTAssertNil(TipBubble.shared.window)
    }

    func testAPointerOnTheButtonBringsTheTip() throws {
        let panel = onScreen(IconButton("trash", help: "删除") {}, size: NSSize(width: 100, height: 100))
        defer { panel.orderOut(nil) }
        let anchor = try XCTUnwrap(anchors(in: panel.contentView!).first)
        anchor.hasPointer = true
        wait(0.2 + TipBubble.delay)
        XCTAssertEqual(TipBubble.shared.window?.isVisible, true)
        anchor.hasPointer = false
        XCTAssertNil(TipBubble.shared.window)
    }

    func testTheTipStaysOnTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 600), size = CGSize(width: 100, height: 24)
        XCTAssertEqual(TipBubble.frame(size: size, anchor: CGRect(x: 400, y: 300, width: 20, height: 20), screen: screen),
                       CGRect(x: 360, y: 271, width: 100, height: 24))
        XCTAssertEqual(TipBubble.frame(size: size, anchor: CGRect(x: 980, y: 10, width: 20, height: 20), screen: screen),
                       CGRect(x: 896, y: 35, width: 100, height: 24))
    }
}
