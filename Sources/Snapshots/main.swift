// Renders the interface with made-up data to PNG files, to review its look without a Mac at hand.
import AppKit
import ClipDrawerCore
import ClipDrawerUI
import SwiftUI

@MainActor
func samplePNG(_ color: NSColor, _ label: String, size: NSSize = NSSize(width: 320, height: 200)) -> Data {
    let image = NSImage(size: size, flipped: false) { rect in
        NSGradient(starting: color, ending: .white)!.draw(in: rect, angle: 60)
        label.draw(at: NSPoint(x: 24, y: 80), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34)])
        return true
    }
    return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
}

/// A made-up desktop at 2x with two windows, and their frames, front to back.
@MainActor
func sampleDesktop(_ size: NSSize) -> (CGImage, [CGRect]) {
    let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: size.height * 2)
    context.scaleBy(x: 2, y: -2)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    NSGradient(starting: .systemIndigo, ending: .systemTeal)!.draw(in: NSRect(origin: .zero, size: size), angle: 60)

    func window(_ frame: CGRect, _ title: String, dark: Bool, _ lines: [String]) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.4)
        shadow.shadowBlurRadius = 24
        shadow.set()
        NSColor(white: dark ? 0.12 : 0.98, alpha: 1).setFill()
        NSBezierPath(roundedRect: frame, xRadius: 10, yRadius: 10).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: frame.minX + 14 + CGFloat(index) * 20, y: frame.minY + 12, width: 12, height: 12)).fill()
        }
        let ink = NSColor(white: dark ? 0.9 : 0.2, alpha: 1)
        title.draw(at: NSPoint(x: frame.minX + 90, y: frame.minY + 9),
                   withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink])
        for (index, line) in lines.enumerated() {
            line.draw(at: NSPoint(x: frame.minX + 20, y: frame.minY + 50 + CGFloat(index) * 26),
                      withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular), .foregroundColor: ink])
        }
    }
    let back = CGRect(x: 120, y: 130, width: 520, height: 380), front = CGRect(x: 460, y: 210, width: 600, height: 360)
    window(back, L("笔记", "Notes"), dark: false, [L("周报要点", "Weekly report"), L("1. 完成第一阶段", "1. Finish the first stage"), L("2. 整理示例图片", "2. Sort the sample images")])
    window(front, L("终端", "Terminal"), dark: true, ["$ swift build", "Building for debugging...", "Build complete!", "$ swift test", "All tests passed."])
    return (context.makeImage()!, [front, back])
}

/// Draws text sharply also on a screen with single scale, such as the one on GitHub.
final class SharpWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }
}

@MainActor
func render(_ view: some View, size: NSSize, theme: Theme, strong: Bool = false, onScreen: Bool = false, tip: String? = nil, to url: URL) throws {
    let window = SharpWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                             backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: theme == .dark ? .darkAqua : .aqua)
    ContrastPreview.isIncreased = strong
    defer { ContrastPreview.isIncreased = false }
    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    window.contentView = host
    window.orderFrontRegardless()
    let end = Date().addingTimeInterval(1.5)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
    defer {
        window.orderOut(nil)
        // A view left alive would keep following the model and take the shared text editor away from the next one.
        window.contentView = nil
    }
    if let tip {
        // The tip is a window of its own, so look at that part of the screen.
        window.level = .statusBar
        TipPreview.show(tip, in: window)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        defer { TipPreview.hide() }
        guard let frame = TipPreview.frame else { throw CocoaError(.featureUnsupported) }
        let area = frame.insetBy(dx: -150, dy: -60).intersection(window.frame)
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let top = NSScreen.screens[0].frame.maxY - area.maxY
        capture.arguments = ["-x", "-R", "\(area.minX),\(top),\(area.width),\(area.height)", url.path]
        try capture.run()
        capture.waitUntilExit()
        return
    }
    if onScreen || NSScreen.main?.backingScaleFactor == 2 {
        // The real result, with masks and the colors that the text view adapts to the dark theme itself.
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
        try capture.run()
        capture.waitUntilExit()
        return
    }
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    host.cacheDisplay(in: host.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

/// The Chinese interface goes to the folder itself, the English one to `en` in it.
@MainActor
func main() throws {
    let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "snapshots", isDirectory: true)
    try renderAll(in: .chinese, to: output)
    try renderAll(in: .english, to: output.appendingPathComponent("en"))
}

@MainActor
func renderAll(in language: Language, to output: URL) throws {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let support = FileManager.default.temporaryDirectory.appendingPathComponent("snapshots-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: support) }
    let suite = "clipdrawer.snapshots.\(UUID().uuidString)"
    let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
    defer { UserDefaults().removePersistentDomain(forName: suite) }
    settings.language = language
    let model = try AppModel(settings: settings, supportDirectory: support,
                             pasteboard: NSPasteboard(name: .init("clipdrawer.snapshots")))

    func add(_ payload: ClipPayload, from bundleID: String, _ name: String, star: Bool = false) {
        var payload = payload
        payload.sourceBundleID = bundleID
        payload.sourceName = name
        model.record(payload)
        if star { model.toggleFavorite(model.history[0]) }
    }
    add(ClipPayload(text: L("您好，资料已收到，我会在两个工作日内回复。", "Hello, thank you for the documents. I will reply within two working days.")), from: "com.apple.mail", L("邮件", "Mail"), star: true)
    add(ClipPayload(text: "https://example.com/docs/getting-started"), from: "com.apple.Safari", "Safari", star: true)
    add(ClipPayload(png: samplePNG(.systemTeal, "Logo"), width: 320, height: 200), from: "com.apple.Preview", L("预览", "Preview"), star: true)
    add(ClipPayload(png: samplePNG(.systemOrange, L("二维码", "QR code")), width: 320, height: 200), from: "com.apple.Preview", L("预览", "Preview"), star: true)
    add(ClipPayload(text: "#F6BC45"), from: "com.apple.TextEdit", L("文本编辑", "TextEdit"))
    add(ClipPayload(text: "swift build -c release --arch arm64"), from: "com.apple.Terminal", L("终端", "Terminal"))
    add(ClipPayload(paths: ["/Applications/Safari.app", "/Applications/Mail.app"]), from: "com.apple.finder", L("访达", "Finder"))
    add(ClipPayload(png: samplePNG(.systemPurple, L("截图", "Screenshot")), width: 320, height: 200), from: "com.apple.Safari", "Safari")
    add(ClipPayload(text: L("会议改到周三下午三点，地点不变。\n请提前十分钟到场。", "The meeting is now on Wednesday at 3 pm, same place.\nPlease come ten minutes early.")), from: "com.apple.Notes", L("备忘录", "Notes"))
    if let reply = model.favorites.first(where: { $0.text?.hasPrefix(L("您好", "Hello")) == true }) { model.rename(reply, to: L("常用回复", "Usual reply")) }
    if let logo = model.favorites.first(where: { $0.kind == .image }) { model.rename(logo, to: L("店铺图", "Shop image")) }
    for (name, places) in [(L("客服回复", "Support"), [3]), (L("开发资料", "Development"), [2]), (L("网店素材", "Shop"), [0, 1]), (L("常用", "Often used"), [3, 0])] {
        for place in places where model.favorites.indices.contains(place) { model.addTag(name, to: model.favorites[place]) }
    }

    model.addTodo(L("看一下新的显示器", "Look at the new monitor"))
    model.addTodo(L("回复客户邮件", "Answer the client’s email"), to: .today)
    model.addTodo(L("整理报销单", "Sort out the expenses"), to: .today)
    model.addTodo(L("等快递到货", "Parcel delivery"), to: .waiting)
    model.addTodo(L("研究一下家庭备份方案", "Look into backups at home"), to: .later)
    if let report = model.todos.first(where: { $0.title == L("整理报销单", "Sort out the expenses") }) { model.setDue(report, model.today) }
    for (title, hours) in [(L("等快递到货", "Parcel delivery"), 26.0), (L("研究一下家庭备份方案", "Look into backups at home"), 24.0 * 6), (L("回复客户邮件", "Answer the client’s email"), 0.5)] {
        guard let todo = model.todos.first(where: { $0.title == title }) else { continue }
        try model.folder.todos.update(todo.id) { $0.editedAt = Date().addingTimeInterval(-hours * 3600) }
    }
    model.reload()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let done = model.addTodo(L("买牛奶", "Buy milk"))
    if let done { model.setDone(done, true) }
    for text in [L("购物清单\n鸡蛋、面包、咖啡豆", "Shopping list\nEggs, bread, coffee beans"), L("周报要点\n1. 完成第一阶段", "Weekly report\n1. Finish the first stage"), L("常用命令\ngit status --short", "Useful commands\ngit status --short")] {
        model.newNote()
        model.editNote(text)
        model.closeNote()
    }
    if let list = model.notes.last { model.togglePin(list.filename) }
    if let step = model.undoable { model.dismissUndo(step.id) }

    let drawer = DrawerState(open: true)
    for theme in [Theme.dark, .light] {
        settings.theme = theme
        let root = RootView(model: model, settings: settings, drawer: drawer)
        try render(root, size: NSSize(width: 1512, height: 540), theme: theme,
                   to: output.appendingPathComponent("drawer-\(theme.rawValue).png"))
    }
    let root = RootView(model: model, settings: settings, drawer: drawer)
    let focusRoot = RootView(model: model, settings: settings, drawer: DrawerState(open: true, page: .focus))
    if let report = model.todos.first(where: { $0.title == L("回复客户邮件", "Answer the client’s email") }) {
        // Hardly to be heard by whoever sits there.
        model.focus.setVolume(0.05)
        model.focus.choose(.scene(.cozy))
        model.focus.start(for: report.id)
        for (name, theme, width, height) in [("dark", Theme.dark, 1512.0, 540.0), ("light", .light, 1512, 540),
                                             ("narrow", .dark, 1024, 540), ("small", .dark, 1100, 260)] {
            settings.theme = theme
            try render(focusRoot, size: NSSize(width: width, height: height), theme: theme,
                       to: output.appendingPathComponent("focus-\(name).png"))
        }
        for theme in [Theme.dark, .light] {
            settings.theme = theme
            // A saved mix, once as it is and once changed.
            if theme == .dark {
                model.focus.set(.crickets, to: 0.4)
                model.focus.saveMix(as: L("自定义 1", "Mix 1"))
            } else {
                model.focus.set(.rain, to: 0.7)
            }
            try render(focusRoot, size: NSSize(width: 1512, height: 540), theme: theme,
                       to: output.appendingPathComponent("focus-mix-\(theme.rawValue).png"))
            try render(NoticePreview.view(focus: model.focus), size: NSSize(width: 560, height: 90), theme: theme,
                       to: output.appendingPathComponent("notice-\(theme.rawValue).png"))
        }
        // Heard during the round, all groups at once, and paused.
        let all = DrawerState(open: true, page: .focus)
        all.todoGroup = nil
        let allRoot = RootView(model: model, settings: settings, drawer: all)
        model.focus.play()
        for theme in [Theme.dark, .light] {
            settings.theme = theme
            try render(allRoot, size: NSSize(width: 1512, height: 540), theme: theme, to: output.appendingPathComponent("focus-all-\(theme.rawValue).png"))
        }
        settings.theme = .dark
        model.focus.pause()
        for group in TodoGroup.allCases {
            all.todoGroup = group
            try render(allRoot, size: NSSize(width: 1512, height: 540), theme: .dark, to: output.appendingPathComponent("focus-\(group.rawValue).png"))
        }
    }
    // With macOS set to increase the contrast.
    for theme in [Theme.dark, .light] {
        settings.theme = theme
        try render(root, size: NSSize(width: 1512, height: 540), theme: theme, strong: true, to: output.appendingPathComponent("contrast-\(theme.rawValue).png"))
        try render(focusRoot, size: NSSize(width: 1512, height: 540), theme: theme, strong: true, to: output.appendingPathComponent("contrast-focus-\(theme.rawValue).png"))
    }
    settings.theme = .dark
    // The timer would go on where it was.
    for key in ["focusTimer", "focusTodo"] { UserDefaults(suiteName: suite)?.removeObject(forKey: key) }
    let none = output.appendingPathComponent("no-data")
    let empty = try AppModel(settings: settings, supportDirectory: none, pasteboard: NSPasteboard(name: .init("clipdrawer.snapshots.empty")))
    for page in DrawerPage.allCases {
        try render(RootView(model: empty, settings: settings, drawer: DrawerState(open: true, page: page)), size: NSSize(width: 1512, height: 540), theme: .dark,
                   to: output.appendingPathComponent("empty-\(page).png"))
    }
    try? FileManager.default.removeItem(at: none)
    try render(root.environment(\.showsHover, true), size: NSSize(width: 1512, height: 540), theme: .dark,
               to: output.appendingPathComponent("hover.png"))
    for (name, tip) in [("history", L("编辑", "Edit")), ("favorite", L("取消收藏", "Remove from Favorites")), ("todo", L("移到以后：点一下，或按住拖到上面的灯", "Move to Later: click, or drag it to its lamp above")), ("notes", L("新建笔记", "New Note"))] {
        try render((name == "todo" ? focusRoot : root).environment(\.showsHover, true), size: NSSize(width: 1512, height: 540), theme: .dark, tip: tip,
                   to: output.appendingPathComponent("tip-\(name).png"))
    }
    // Two pictures and a text, picked to be dragged out together.
    for item in model.history.filter({ $0.kind == .image }).prefix(2) + model.history.filter({ $0.kind == .text }).prefix(1) { drawer.picks.toggle(item.id) }
    for theme in [Theme.dark, .light] {
        settings.theme = theme
        try render(RootView(model: model, settings: settings, drawer: drawer), size: NSSize(width: 1512, height: 540), theme: theme,
                   to: output.appendingPathComponent("picks-\(theme.rawValue).png"))
    }
    drawer.picks.end()
    settings.theme = .dark
    try renderManyFavorites(in: language, settings: settings, to: output)
    for (name, favorite) in [("tags", model.favorites.last), ("tags-all", nil)] {
        try render(TagPreview.view(model, favorite: favorite), size: NSSize(width: 250, height: 190), theme: .dark,
                   to: output.appendingPathComponent("\(name).png"))
    }
    if let report = model.todos.first(where: { $0.title == L("看一下新的显示器", "Look at the new monitor") }) { model.setDone(report, true) }
    try render(root, size: NSSize(width: 1512, height: 540), theme: .dark, to: output.appendingPathComponent("undo.png"))
    if let step = model.undoable { model.dismissUndo(step.id) }
    if let item = model.history.first(where: { $0.kind == .text }) {
        model.edit(item)
        try render(root, size: NSSize(width: 1512, height: 540), theme: .dark, onScreen: true,
                   to: output.appendingPathComponent("text-edit.png"))
        model.finishTextEdit()
    }
    if let item = model.history.first(where: { $0.kind == .image }) {
        model.annotate(item)
        model.annotation?.addSamples()
        try render(root, size: NSSize(width: 1512, height: 540), theme: .dark, to: output.appendingPathComponent("annotate.png"))
        try render(root, size: NSSize(width: 2240, height: 560), theme: .light,
                   to: output.appendingPathComponent("annotate-wide-light.png"))
        model.finishAnnotation()
        try FileManager.default.copyItem(at: model.imageURL(model.history[0])!,
                                         to: output.appendingPathComponent("annotated-result.png"))
    }
    let screenSize = NSSize(width: 1200, height: 675)
    let screenPicture = NSBitmapImageRep(data: samplePNG(.systemIndigo, L("屏幕", "Screen")))!.cgImage!
    let screen = CGContext(data: nil, width: 2400, height: 1350, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    screen.draw(screenPicture, in: CGRect(x: 0, y: 0, width: 2400, height: 1350))
    for (name, selection, drawing) in [("select", CGRect(x: 200, y: 120, width: 560, height: 320), false),
                                       ("draw", CGRect(x: 60, y: 40, width: 1080, height: 500), true),
                                       ("low", CGRect(x: 500, y: 300, width: 600, height: 365), true)] {
        try render(CapturePreview.view(screen: screen.makeImage()!, size: screenSize, selection: selection, drawing: drawing, text: name == "low"),
                   size: screenSize, theme: .light, onScreen: true, to: output.appendingPathComponent("capture-\(name).png"))
    }
    let (desk, deskWindows) = sampleDesktop(screenSize)
    try render(CapturePreview.view(screen: desk, size: screenSize, windows: deskWindows, pointer: CGPoint(x: 700, y: 400)),
               size: screenSize, theme: .light, onScreen: true, to: output.appendingPathComponent("capture-window.png"))
    for close in CapturePreview.Close.allCases {
        try render(CapturePreview.view(screen: desk, size: screenSize, showing: close, at: close == .ruler ? CGPoint(x: 700, y: 400) : CGPoint(x: 482, y: 266),
                                       selection: CGRect(x: 60, y: 40, width: 1080, height: 520)),
                   size: screenSize, theme: .light, onScreen: true, to: output.appendingPathComponent("capture-\(close.rawValue).png"))
    }
    let pictures: [(png: Data, scale: CGFloat)] = [
        (NSBitmapImageRep(cgImage: desk).representation(using: .png, properties: [:])!, 2),
        (samplePNG(.systemOrange, L("第二张", "Second"), size: NSSize(width: 640, height: 400)), 1),
    ]
    for draft in [pictures, [pictures[1]], [pictures[0]]] { BoardPreview.keep(draft, in: model) }
    for (theme, name) in [(Theme.dark, "board"), (.light, "board-light")] {
        try render(BoardPreview.view(pictures, drawing: theme == .dark, model: model), size: NSSize(width: 1100, height: 740), theme: theme, onScreen: true,
                   to: output.appendingPathComponent("\(name).png"))
    }
    try render(BoardPreview.empty(model), size: NSSize(width: 860, height: 460), theme: .dark, onScreen: true, to: output.appendingPathComponent("board-empty.png"))
    try render(BoardPreview.deleted(model), size: NSSize(width: 1100, height: 740), theme: .light, onScreen: true, to: output.appendingPathComponent("board-deleted.png"))
    if let note = model.notes.first {
        model.open(note)
        let text = L("周报要点\n• 完成第一阶段\n• 运行 git status --short\n☑ 整理示例图片\n☐ 约下周的会议", "Weekly report\n• Finish the first stage\n• Run git status --short\n☑ Sort the sample images\n☐ Arrange next week’s meeting"), source = text as NSString
        let sorted = source.range(of: L("整理示例图片", "Sort the sample images"))
        let stage = source.range(of: L("第一阶段", "first stage"))
        model.editNote(text, format: NoteFormat(
            runs: [.init(start: 0, length: source.range(of: "\n").location, style: .init(marks: .bold)),
                   .init(start: stage.location, length: stage.length, style: .init(color: .orange)),
                   .init(start: sorted.location, length: sorted.length, style: .init(marks: .strikethrough))],
            items: [.init(start: source.range(of: "•").location, levels: ["{disc}"]), .init(start: source.range(of: L("• 运行", "• Run")).location, levels: ["{disc}"]),
                    .init(start: source.range(of: "☑").location, levels: ["☑"]), .init(start: source.range(of: "☐").location, levels: ["☐"])]))
    }
    for (theme, name) in [(Theme.light, "drawer-note-open-light"), (.dark, "drawer-note-open")] {
        settings.theme = theme
        try render(RootView(model: model, settings: settings, drawer: drawer), size: NSSize(width: 1512, height: 540),
                   theme: theme, to: output.appendingPathComponent("\(name).png"))
    }
    let (text, format) = Markdown.parse(L("""
    # 发版清单
    先看 **改动** 和 [仓库](https://github.com)，再运行 `swift test`。
    ## 步骤
    1. 改版本号
    2. 打包
       - 检查签名
    - [x] 写发布说明
    > 发布后更新 README。
    ```
    VERSION=1.0.0 scripts/package.sh
    git push --tags
    ```
    | 版本 | 大小 |
    |---|---|
    | 1.0.0 | **12 MB** |
    """, """
    # Release checklist
    Look at the **changes** and the [repository](https://github.com), then run `swift test`.
    ## Steps
    1. Change the version
    2. Build the app
       - Check the signature
    - [x] Write the release notes
    > Update the README afterwards.
    ```
    VERSION=1.0.0 scripts/package.sh
    git push --tags
    ```
    | Version | Size |
    |---|---|
    | 1.0.0 | **12 MB** |
    """))
    model.editNote(text, format: format)
    for (theme, name) in [(Theme.light, "drawer-note-markdown-light"), (.dark, "drawer-note-markdown")] {
        settings.theme = theme
        try render(RootView(model: model, settings: settings, drawer: drawer), size: NSSize(width: 1512, height: 680),
                   theme: theme, to: output.appendingPathComponent("\(name).png"))
    }
    try render(SettingsView(model: model, updater: SampleUpdater()), size: NSSize(width: 520, height: 640), theme: .dark,
               to: output.appendingPathComponent("settings.png"))
    try render(SettingsView(model: model, updater: SampleUpdater(), height: 1500), size: NSSize(width: 520, height: 1500), theme: .dark,
               to: output.appendingPathComponent("settings-all.png"))
}

/// Enough favorites to have to look for one, in a drawer as wide as a large screen and in a narrow one.
@MainActor
func renderManyFavorites(in language: Language, settings: AppSettings, to output: URL) throws {
    let support = FileManager.default.temporaryDirectory.appendingPathComponent("snapshots-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: support) }
    let model = try AppModel(settings: settings, supportDirectory: support, pasteboard: NSPasteboard(name: .init("clipdrawer.snapshots")))
    let tags = [L("客服回复", "Support"), L("开发资料", "Development"), L("网店素材", "Shop")]
    for number in 1...24 {
        if number % 2 == 0 {
            let wide = number % 4 == 0
            model.record(ClipPayload(png: samplePNG([.systemTeal, .systemOrange, .systemPurple][number / 2 % 3], "\(number)",
                                                   size: wide ? NSSize(width: 640, height: 200) : NSSize(width: 240, height: 320)),
                                     width: wide ? 640 : 240, height: wide ? 200 : 320))
        } else {
            model.record(ClipPayload(text: L("第 \(number) 条：您好，资料已收到，我会在两个工作日内回复，如有急事请直接来电。", "No. \(number): Hello, thank you for the documents. I will reply within two working days.")))
        }
        model.toggleFavorite(model.history[0])
        if number % 5 != 0 { model.addTag(tags[number % 3], to: model.favorites[0]) }
    }
    if let step = model.undoable { model.dismissUndo(step.id) }
    let root = RootView(model: model, settings: settings, drawer: DrawerState(open: true))
    for (name, width) in [("wide", 2240.0), ("narrow", 1280)] {
        try render(root, size: NSSize(width: width, height: 540), theme: .dark, to: output.appendingPathComponent("favorites-\(name).png"))
    }
}

@MainActor
final class SampleUpdater: Updater {
    let version = "0.7.0"
    var checksAutomatically = true
    func check() {}
}

NSApplication.shared.setActivationPolicy(.accessory)
try MainActor.assumeIsolated { try main() }
