// Drives the packaged app with real mouse, scroll and keyboard events and checks what it does.
// Usage: swiftc scripts/e2e.swift -o e2e && ./e2e "dist-test/ClipDrawer Test.app" <folder for screenshots>
// It clears the app's settings and data first, so it only takes the test build (TEST=1 scripts/package.sh),
// which has its own. It uses the real mouse, keyboard and clipboard: leave the Mac alone meanwhile.
import AppKit
import ApplicationServices

guard let bundleID = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1]))?.bundleIdentifier, bundleID.hasSuffix(".test")
else { fatalError("This erases the app's data. Only for the test build.") }
let appURL = URL(fileURLWithPath: CommandLine.arguments[1])
let shots = URL(fileURLWithPath: CommandLine.arguments[2])
let support = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("ClipDrawer Test Data")
try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)

func pause(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
}

@discardableResult
func wait(_ seconds: Double = 4, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { pause(0.05) }
    return done()
}

setbuf(stdout, nil)
var failures = 0
func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "ok    \(what)" : "FAIL  \(what)  \(detail())")
    if !ok { failures += 1; shoot("fail-\(failures)") }
}

/// What the app is doing, for when it does not answer.
func sample() {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    task.arguments = ["\(pid)", "2"]
    try? task.run()
    task.waitUntilExit()
}

func shoot(_ name: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", shots.appendingPathComponent("e2e-\(name).png").path]
    try? task.run()
    task.waitUntilExit()
}

// MARK: Input. Points are measured from the top left of the main screen.

func post(_ event: CGEvent?) { event?.post(tap: .cghidEventTap) }

func mouse(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton = .left, _ flags: CGEventFlags = []) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
    // ⌘ from the last shortcut would stay, and ⌘-click on a menu bar icon only moves the icon.
    event?.flags = flags
    post(event)
}

func move(_ point: CGPoint) { mouse(.mouseMoved, point); pause(0.15) }

func click(_ point: CGPoint, _ flags: CGEventFlags = []) {
    move(point)
    mouse(.leftMouseDown, point, .left, flags)
    pause(0.05)
    mouse(.leftMouseUp, point, .left, flags)
}

func drag(_ from: CGPoint, _ to: CGPoint) {
    move(from)
    mouse(.leftMouseDown, from)
    pause(0.4)
    for step in 1...20 {
        let t = CGFloat(step) / 20
        mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        pause(0.03)
    }
    pause(0.4)
    shoot("dragging")
    mouse(.leftMouseUp, to)
    pause(0.8)
}

func scroll(_ lines: Int32) {
    post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0))
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        post(event)
    }
}

func type(_ text: String) {
    for character in text {
        let units = Array(String(character).utf16)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            // Otherwise the ⌘ of an earlier shortcut still applies, and the text is not typed.
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            post(event)
        }
        pause(0.03)
    }
}

/// How far apart the rows with pictures are.
enum DropSize { static let row: CGFloat = 90 }

let escape: CGKeyCode = 53, enter: CGKeyCode = 36, keyV: CGKeyCode = 9, keyZ: CGKeyCode = 6, keyA: CGKeyCode = 0, keyB: CGKeyCode = 11

// MARK: Looking at the app

var pid: pid_t = 0

func windows(_ wanted: (CGRect, Int) -> Bool) -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
        guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              wanted(frame, info[kCGWindowLayer as String] as? Int ?? 0) else { return nil }
        return frame
    }
}

func drawer() -> CGRect? { windows { frame, _ in frame.height >= 200 && frame.width > 700 }.first }

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

/// Where the first element with this text, label or hint is.
/// LANGUAGE=en uses the English interface. The names below are the Chinese ones, and this gives those on screen.
let isEnglish = ProcessInfo.processInfo.environment["LANGUAGE"] == "en"
let englishNames = [
    "剪贴板": "Clipboard", "为它专注": "Focus on This", "暂停": "Pause", "继续": "Resume",
    "记到今天，按回车": "Add to Today, press Return", "记到收集箱，按回车": "Add to Inbox, press Return", "等待": "Waiting", "今天": "Today", "删除": "Delete",
    "撤销": "Undo", "新建笔记": "New Note", "返回列表": "Back to the list", "编辑": "Edit",
    "图片": "Image", "标注": "Annotate", "标注图片": "Annotate Image", "马赛克": "Mosaic",
    "文字": "Text", "完成": "Done", "打勾清单": "Checklist", "置顶": "Pin to Top", "取消置顶": "Unpin",
    "文字已复制": "Text copied",
    "已选，第 1 项": "Selected, number 1", "已选，第 2 项": "Selected, number 2",
    "更多": "More", "序号": "Number", "只看链接": "Show only links", "显示全部": "Show everything", "荧光笔": "Highlighter",
]
func named(_ text: String) -> String { isEnglish ? englishNames[text] ?? text : text }

/// `isStart` also takes longer texts, such as the lamp of a group, which tells how many to-dos it has.
func find(_ text: String, in element: AXUIElement? = nil, depth: Int = 0, isStart: Bool = false) -> CGRect? {
    let text = named(text)
    let element = element ?? AXUIElementCreateApplication(pid)
    for name in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute, kAXPlaceholderValueAttribute] {
        if let value = attribute(element, name) as? String, isStart ? value.hasPrefix(text) : value == text,
           let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute) {
            var origin = CGPoint.zero, extent = CGSize.zero
            AXValueGetValue(position as! AXValue, .cgPoint, &origin)
            AXValueGetValue(size as! AXValue, .cgSize, &extent)
            if extent.width > 0 { return CGRect(origin: origin, size: extent) }
        }
    }
    guard depth < 40 else { return nil }
    let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    // Not lazy.compactMap: it looks twice, and crashes when the element is gone the second time.
    for child in children {
        if let frame = find(text, in: child, depth: depth + 1, isStart: isStart) { return frame }
    }
    return nil
}

func center(_ text: String) -> CGPoint? {
    var frame: CGRect?
    wait(3) { frame = find(text); return frame != nil }
    if frame == nil { print("      not on screen: \(text)") }
    return frame.map { CGPoint(x: $0.midX, y: $0.midY) }
}

func clickOn(_ text: String) { if let point = center(text) { click(point); pause(0.4) } }

/// Where the lamp of a group is.
func lamp(_ group: String) -> CGPoint? {
    var frame: CGRect?
    wait(3) { frame = find(named(group) + (isEnglish ? ", " : "，"), isStart: true); return frame != nil }
    if frame == nil { print("      no lamp: \(group)") }
    return frame.map { CGPoint(x: $0.midX, y: $0.midY) }
}

/// Lights the lamp of a group, or puts it out.
func switchLamp(_ group: String) { if let point = lamp(group) { click(point); pause(0.8) } }

func json(_ path: String) -> [[String: Any]] {
    let url = support.appendingPathComponent(path)
    if url.pathExtension == "json" {
        return (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
    }
    let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    return files.filter { $0.pathExtension == "json" }
        .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
}

func history() -> [String] { json("History/index.json").map { $0["text"] as? String ?? "(\($0["kind"] ?? "?"))" } }

func todoTitles() -> [String] {
    json("Data/Todos").sorted { ($0["order"] as? Double ?? 0) < ($1["order"] as? Double ?? 0) }.compactMap { $0["title"] as? String }
}

// MARK: The app the person was working in

NSApplication.shared.setActivationPolicy(.regular)
let screen = NSScreen.screens[0].frame
let host = NSWindow(contentRect: NSRect(x: screen.midX - 200, y: 60, width: 400, height: 140), styleMask: [.titled],
                    backing: .buffered, defer: false)
host.title = "Host"

/// Takes what is dropped, as a chat app does.
final class DropBox: NSView {
    var files: [URL] = [], text: String?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        text = sender.draggingPasteboard.string(forType: .string)
        return true
    }
}
let editor = NSTextView(frame: host.contentView!.bounds)
host.contentView!.addSubview(editor)
// Somewhere to click. The text view would wait for the button to be released, and a click on the wallpaper
// makes Finder move all windows aside.
let plain = NSWindow(contentRect: NSRect(x: 20, y: 120, width: 80, height: 60), styleMask: [.borderless],
                     backing: .buffered, defer: false)
plain.orderFrontRegardless()
let elsewhere = CGPoint(x: 60, y: screen.height - 150)
let menu = NSMenu(), editItem = NSMenuItem(), edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
editItem.submenu = edit
menu.addItem(NSMenuItem())
menu.addItem(editItem)
NSApp.mainMenu = menu
NSApp.finishLaunching()

func focusHost() {
    NSApp.activate(ignoringOtherApps: true)
    host.makeKeyAndOrderFront(nil)
    host.makeFirstResponder(editor)
    pause(0.4)
}

func copyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    pause(0.6)
}

print("may post events: \(CGPreflightPostEventAccess()), accessibility: \(AXIsProcessTrusted()), screen: \(screen)")

// MARK: Launch

let defaults = UserDefaults(suiteName: bundleID)!
defaults.removePersistentDomain(forName: bundleID)
// Skips the first-launch question.
defaults.set(support.appendingPathComponent("Data").path, forKey: "dataFolderPath")
defaults.set(10, forKey: "historyLimit")
// The screen on CI is narrow.
defaults.set(["history": 1.2, "favorites": 0.6, "notes": 0.9], forKey: "columnWeights")
defaults.set([isEnglish ? "en" : "zh-Hans"], forKey: "AppleLanguages")
defaults.synchronize()
try? FileManager.default.removeItem(at: support)
func launch() {
    pid = 0
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { app, error in
        if let error { print("launch: \(error)") }
        DispatchQueue.main.async { pid = app?.processIdentifier ?? -1 }
    }
    wait(15) { pid != 0 }
}

launch()
check("the app launches", pid > 0)
pause(1.5)
check("the drawer starts hidden", drawer() == nil)
focusHost()

// MARK: Recording

for text in ["first copy", "second copy", "third copy"] { copyText(text) }
check("copies are recorded", wait { history() == ["third copy", "second copy", "first copy"] }, "\(history())")

// MARK: Opening by scrolling

let top = CGPoint(x: screen.midX, y: 0)
move(CGPoint(x: screen.midX, y: 300))
for _ in 0..<3 { scroll(-3); pause(0.05) }
pause(0.4)
check("scrolling elsewhere does not open it", drawer() == nil)
move(top)
print("      pointer at \(NSEvent.mouseLocation)")
for _ in 0..<3 { scroll(3); pause(0.05) }
pause(0.4)
check("scrolling up at the top does not open it", drawer() == nil)
move(CGPoint(x: screen.midX, y: 300))
move(top)
for _ in 0..<3 { scroll(-3); pause(0.05) }
check("scrolling down at the top opens it", wait { drawer() != nil })
shoot("open-0")
pause(0.5)
shoot("open")
print("      row at \(String(describing: find("first copy")))")
check("the app in use stays active", NSApp.isActive)
key(escape)
check("Escape closes it", wait { drawer() == nil })
check("the keyboard returns to the app in use", wait { host.isKeyWindow })

func open() {
    if drawer() != nil { return }
    move(CGPoint(x: screen.midX, y: 300))
    move(top)
    for _ in 0..<3 { scroll(-3); pause(0.05) }
    wait { drawer() != nil }
    pause(0.5)
}

// MARK: Copy and paste

open()
/// The start of a text, which the buttons at the end of a hovered row do not cover.
func start(_ text: String) -> CGPoint? {
    move(CGPoint(x: screen.midX, y: 520))
    guard let middle = center(text), let frame = find(text) else { return nil }
    return CGPoint(x: frame.minX + 5, y: middle.y)
}

if let point = start("first copy") {
    move(point)
    mouse(.leftMouseDown, point)
    mouse(.leftMouseUp, point)
    // As fast as a person could follow the click.
    pause(0.12)
    key(keyV, .maskCommand)
}
pause(1)
check("⌘V right after a click pastes into the app in use", editor.string == "first copy", "'\(editor.string)'")
check("the entry moves to the top and is not recorded twice",
      history() == ["first copy", "third copy", "second copy"], "\(history())")

// MARK: Copying without the format

NSPasteboard.general.clearContents()
NSPasteboard.general.setString("styled", forType: .string)
NSPasteboard.general.setData(Data("{\\rtf1\\b styled}".utf8), forType: .rtf)
wait { history().first == "styled" }
for (flags, keeps) in [(CGEventFlags.maskAlternate, false), ([], true)] {
    open()
    if let point = start("styled") {
        move(point)
        mouse(.leftMouseDown, point, .left, flags)
        pause(0.05)
        mouse(.leftMouseUp, point, .left, flags)
        wait { drawer() == nil }
        pause(0.3)
        check(keeps ? "a click copies the format too" : "⌥-click copies plain text",
              NSPasteboard.general.string(forType: .string) == "styled" && (NSPasteboard.general.data(forType: .rtf) != nil) == keeps)
    }
}
open()
if let point = start("styled") {
    move(point)
    pause(0.3)
    clickOn("删除")
}
key(escape)
wait { drawer() == nil }

// MARK: Closing by a click elsewhere, and the menu bar icon

open()
click(elsewhere)
check("a click elsewhere closes it", wait { drawer() == nil })

let icons = windows { frame, _ in frame.minY < 5 && frame.height < 60 && frame.width < 100 }
let icon = icons.first.map { CGPoint(x: $0.midX, y: $0.midY) }
    ?? (attribute(AXUIElementCreateApplication(pid), "AXExtrasMenuBar").flatMap { find("ClipDrawer", in: ($0 as! AXUIElement)) })
        .map { CGPoint(x: $0.midX, y: $0.midY) }
print("      menu bar icon: \(String(describing: icon)), windows \(icons)")
if let icon {
    click(icon)
    check("the menu bar icon opens it", wait { drawer() != nil })
    pause(0.6)
    click(icon)
    pause(1)
    check("the menu bar icon closes it again", drawer() == nil)
    var answered = 0
    for _ in 0..<8 {
        open()
        click(elsewhere)
        wait { drawer() == nil }
        click(icon)
        if wait(2, until: { drawer() != nil }) { answered += 1 }
        key(escape)
        wait { drawer() == nil }
    }
    check("the icon answers every click right after a click elsewhere", answered == 8, "\(answered) of 8")
}

// MARK: Star

focusHost()
open()
if let point = start("second copy") {
    move(point)
    pause(0.4)
    shoot("hover")
    // The star is the last button of the row, a little to the left of the one that clears the history.
    if let row = find("second copy"), let more = find("更多") { click(CGPoint(x: more.midX - 6, y: row.midY + 8)) }
    pause(0.8)
    check("the star adds a favorite", json("Data/Favorites").compactMap { $0["text"] as? String } == ["second copy"],
          "\(json("Data/Favorites"))")
    check("the drawer stays open after starring", drawer() != nil)
}

// MARK: Categories

copyText("https://example.com/a")
wait { history().first == "https://example.com/a" }
open()
wait { find("https://example.com/a") != nil }
clickOn("只看链接")
check("only links are shown", find("https://example.com/a") != nil && wait(2) { find("first copy") == nil })
shoot("links")
clickOn("显示全部")
check("everything is shown again", wait(2) { find("first copy") != nil })
if let point = start("https://example.com/a") {
    move(point)
    pause(0.3)
    clickOn("删除")
}

// MARK: To-dos

clickOn("Focus")
for title in ["todo 1", "买牛奶", "todo 3"] {
    clickOn("记到今天，按回车")
    type(title)
    key(enter)
    pause(0.5)
}
check("to-dos are typed in the drawer", todoTitles() == ["todo 1", "买牛奶", "todo 3"], "\(todoTitles())")
shoot("todos")
if let from = start("todo 1"), let to = start("买牛奶") {
    drag(from, to)
    check("dragging a to-do down one place", todoTitles() == ["买牛奶", "todo 1", "todo 3"], "\(todoTitles())")
    if let from = start("todo 3"), let to = lamp("等待") {
        drag(from, to)
        let group = json("Data/Todos").first { $0["title"] as? String == "todo 3" }?["group"] as? String
        check("dragging a to-do to another group", group == "waiting", group ?? "")
    }
    shoot("dragged")
}
// Only the to-dos of the lamp that is lit are listed.
switchLamp("等待")
if let row = start("todo 3") {
    for (type, count) in [(CGEventType.leftMouseDown, 1), (.leftMouseUp, 1), (.leftMouseDown, 2), (.leftMouseUp, 2)] {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: row, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        post(event)
    }
    pause(0.6)
    shoot("renaming")
    type(" changed")
    shoot("renamed")
    key(escape)
    pause(0.5)
    check("Escape cancels a rename", todoTitles().contains("todo 3"), "\(todoTitles())")
    check("and leaves the drawer open", drawer() != nil)
}

// MARK: Deleting and taking it back

func delete(_ title: String) {
    guard let row = start(title) else { return }
    move(row)
    pause(0.3)
    clickOn("删除")
}
delete("todo 3")
check("a to-do is deleted and can be taken back", !todoTitles().contains("todo 3") && find("撤销") != nil, "\(todoTitles())")
clickOn("撤销")
check("undo brings it back", todoTitles().contains("todo 3"), "\(todoTitles())")
check("and the offer goes away", wait(1) { find("撤销") == nil })
delete("todo 3")
if let offer = center("撤销") { move(offer) }
pause(6)
check("the offer waits while the pointer is on it", find("撤销") != nil)
key(6, .maskCommand)
check("⌘Z brings it back too", wait { todoTitles().contains("todo 3") }, "\(todoTitles())")
delete("todo 3")
check("the offer goes away by itself", find("撤销") != nil && wait(7) { find("撤销") == nil })

// MARK: Focus timer

switchLamp("今天")
if let row = start("todo 1") {
    move(row)
    pause(0.3)
    clickOn("为它专注")
    check("a to-do starts the timer", wait { find("暂停") != nil })
    pause(1.5)
    shoot("focus")
    key(escape)
    wait { drawer() == nil }
    shoot("focus-menu-bar")
    open()
    check("it goes on while the drawer is closed, which opens on the same page", find("暂停") != nil)
    clickOn("暂停")
    check("the timer pauses", wait { find("继续") != nil })
}

// MARK: Notes

clickOn("剪贴板")
clickOn("新建笔记")
pause(0.4)
type("hello 你好")
key(keyZ, .maskCommand)
pause(0.3)
type("note")
pause(1)
let notes = (try? FileManager.default.contentsOfDirectory(at: support.appendingPathComponent("Data/Notes"),
                                                          includingPropertiesForKeys: nil)) ?? []
check("undo and typing in a note, saved by itself", notes.count == 1 && (try? String(contentsOf: notes[0], encoding: .utf8)) == "note",
      "\(notes.map { (try? String(contentsOf: $0, encoding: .utf8)) ?? "?" })")
shoot("note")
clickOn("返回列表")

// MARK: A checklist in a pinned note

func noteTexts() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(at: support.appendingPathComponent("Data/Notes"), includingPropertiesForKeys: nil)) ?? [])
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
}
clickOn("新建笔记")
pause(0.4)
// In a column this narrow the last buttons of the formatting toolbar have to be scrolled to.
func moveNotesDivider(by distance: CGFloat) {
    guard let back = find("返回列表") else { return check("the notes column can be found", false) }
    let divider = CGPoint(x: back.minX - 18, y: 250)
    drag(divider, CGPoint(x: divider.x + distance, y: divider.y))
    pause(0.4)
}
moveNotesDivider(by: -120)
clickOn("打勾清单")
type("milk")
key(enter)
type("eggs")
pause(1)
check("Return continues a checklist", noteTexts().contains("☐ milk\n☐ eggs"), "\(noteTexts())")
if let text = find("\t☐\tmilk\n\t☐\teggs") {
    click(CGPoint(x: text.minX + 28, y: text.minY + 21))
    pause(1)
    check("a click on the box ticks it", noteTexts().contains("☑ milk\n☐ eggs"), "\(noteTexts())")
} else {
    check("the checklist is on screen", false)
}
clickOn("置顶")
check("a note is pinned", find("取消置顶") != nil)
shoot("checklist")
moveNotesDivider(by: 120)
clickOn("返回列表")
pause(0.4)
shoot("pinned")

// MARK: Text that has to stay as typed

for (field, saved) in [("新建笔记", "Notes"), ("记到今天，按回车", "Todos")] {
    if saved == "Todos" { clickOn("Focus") }
    clickOn(field)
    let line = "claude --permission-mode \"a\" 'b' ... teh "
    type(line)
    pause(0.5)
    key(enter)
    pause(1)
    if saved == "Notes" {
        clickOn("返回列表")
        key(escape)
        wait { drawer() == nil }
        open()
    }
    let folder = support.appendingPathComponent("Data/\(saved)")
    let texts = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    let kept = saved == "Notes" ? texts.contains(line + "\n") : todoTitles().contains(line.trimmingCharacters(in: .whitespaces))
    check("\(saved) keep -- and straight quotes", kept, "\(saved == "Notes" ? texts : todoTitles())")
}

// MARK: Editing a copied text

clickOn("剪贴板")
if let point = start("third copy") {
    move(point)
    pause(0.3)
    if let button = center("编辑") {
        move(button)
        pause(0.8)
        check("a button is named while the pointer rests on it", !windows { frame, _ in frame.height == 24 }.isEmpty)
        shoot("tip")
    }
    clickOn("编辑")
    pause(0.5)
    key(keyA, .maskCommand)
    type("edited -- \"text\"")
    key(keyA, .maskCommand)
    key(keyB, .maskCommand)
    pause(0.3)
    shoot("editing")
    // Closing without pressing anything has to keep the edit.
    key(escape)
    wait { drawer() == nil }
    pause(0.3)
    check("an edited text is saved when the drawer closes", history().contains("edited -- \"text\""), "\(history())")
    let item = json("History/index.json").first { $0["text"] as? String == "edited -- \"text\"" }
    let rtf = (item?["id"] as? String).flatMap { try? String(contentsOf: support.appendingPathComponent("History/\($0).rtf"), encoding: .utf8) }
    check("⌘B makes it bold", rtf?.contains("\\b") == true, rtf ?? "no rtf")
    check("the original text is kept", item?["originalText"] as? String == "third copy")
}

// MARK: Annotating a copied image

let picture = NSImage(size: NSSize(width: 400, height: 240), flipped: false) { rect in
    NSColor.white.setFill()
    rect.fill()
    for x in stride(from: 0, to: 400, by: 4) { NSColor.black.setFill(); NSRect(x: x, y: 0, width: 2, height: 240).fill() }
    return true
}
NSPasteboard.general.clearContents()
NSPasteboard.general.writeObjects([picture])
wait { history().first == "(image)" }
check("a copied image is recorded", history().first == "(image)", "\(history())")
open()
if let point = start("图片") {
    move(point)
    pause(0.3)
    clickOn("标注")
    pause(0.5)
    let canvas = CGPoint(x: screen.midX, y: 31 + 230)
    clickOn("马赛克")
    drag(CGPoint(x: canvas.x - 60, y: canvas.y - 40), CGPoint(x: canvas.x + 60, y: canvas.y + 40))
    clickOn("序号")
    for x in [-150.0, -120] { click(CGPoint(x: canvas.x + x, y: canvas.y + 60)); pause(0.2) }
    clickOn("荧光笔")
    drag(CGPoint(x: canvas.x + 80, y: canvas.y - 60), CGPoint(x: canvas.x + 150, y: canvas.y - 60))
    clickOn("文字")
    click(CGPoint(x: canvas.x - 120, y: canvas.y - 80))
    pause(0.5)
    type("cancelled")
    shoot("annotating")
    key(escape)
    pause(0.4)
    check("Escape only cancels the text being typed", drawer() != nil && find("标注图片") != nil)
    click(CGPoint(x: canvas.x - 120, y: canvas.y - 80))
    pause(0.5)
    type("A -- B")
    key(enter)
    pause(0.3)
    let before = history().count
    clickOn("完成")
    pause(1)
    let images = json("History/index.json").filter { $0["kind"] as? String == "image" }
    check("the annotated image is a new entry and the original stays", images.count == 2, "\(before) \(history())")
    if let id = images.first?["id"] as? String {
        try? FileManager.default.copyItem(at: support.appendingPathComponent("History/\(id).png"),
                                          to: shots.appendingPathComponent("e2e-annotated.png"))
    }
    check("it is on the clipboard", NSPasteboard.general.data(forType: .png) != nil)
}
key(escape)
wait { drawer() == nil }

// MARK: Several entries in one drag

let chat = NSWindow(contentRect: NSRect(x: screen.midX + 220, y: 60, width: 200, height: 140), styleMask: [.titled], backing: .buffered, defer: false)
let box = DropBox(frame: chat.contentView!.bounds)
box.registerForDraggedTypes([.fileURL, .string, .png])
chat.contentView!.addSubview(box)
chat.orderFrontRegardless()
let inbox = CGPoint(x: chat.frame.midX, y: screen.height - chat.frame.midY)
copyText("picked text")
wait { history().first == "picked text" }
open()
if let text = start("picked text"), let image = start("图片") {
    click(text, .maskCommand)
    pause(0.4)
    check("⌘-click picks instead of copying", find("已选，第 1 项") != nil && drawer() != nil)
    click(image)
    pause(0.4)
    check("then a plain click picks too", find("已选，第 2 项") != nil && drawer() != nil)
    shoot("picks")
    // Nothing takes it on the plain window.
    drag(image, elsewhere)
    check("the drawer leaves after a drag that nobody took", wait { drawer() == nil })
    open()
    check("and what was picked is still there", wait(2) { find("已选，第 2 项") != nil })
    drag(image, inbox)
    check("the picture arrives", wait(2) { box.files.count == 1 && box.text == nil }, "\(box.files) \(box.text ?? "-")")
    check("and the text waits to be pasted", wait(2) { NSPasteboard.general.string(forType: .string) == "picked text" })
    check("which a message says", find("文字已复制") != nil)
    shoot("text-copied")
    open()
    check("nothing is picked after that", wait(2) { find("已选，第 1 项") == nil })
    // Two pictures: the annotated one and the one it was made from.
    let size = DropSize.row
    click(image, .maskCommand)
    click(CGPoint(x: image.x, y: image.y + size))
    pause(0.4)
    box.files = []
    drag(image, inbox)
    check("two pictures arrive as two files", wait(2) { box.files.count == 2 }, "\(box.files)")
    check("in full", box.files.allSatisfy { NSImage(contentsOf: $0) != nil })
}
chat.orderOut(nil)
key(escape)
wait { drawer() == nil }

// MARK: Under load

for index in 0..<12 { copyText("bulk \(index)") }
check("the oldest entries are dropped", history().count == 10 && history().first == "bulk 11", "\(history())")
for _ in 0..<15 { open(); key(escape); pause(0.1) }
wait { drawer() == nil }
check("still running after opening and closing repeatedly", kill(pid, 0) == 0 && drawer() == nil)

// MARK: Every launch shows the drawer

/// ROUNDS=40 looks for what goes wrong only now and then.
for round in 1...(ProcessInfo.processInfo.environment["ROUNDS"].flatMap { Int($0) } ?? 8) {
    NSRunningApplication(processIdentifier: pid)?.terminate()
    let old = pid
    wait { kill(old, 0) != 0 }
    // Otherwise the to-dos of earlier rounds push the next group out of sight.
    let todos = support.appendingPathComponent("Data/Todos")
    for file in (try? FileManager.default.contentsOfDirectory(at: todos, includingPropertiesForKeys: nil)) ?? []
    where (try? String(contentsOf: file, encoding: .utf8))?.contains("\"round ") == true { try? FileManager.default.removeItem(at: file) }
    launch()
    pause(Double((round - 1) % 8 + 1) * 0.3)
    open()
    let row = find("bulk 11")
    shoot("launch-\(round)")
    let image = (try? Data(contentsOf: shots.appendingPathComponent("e2e-launch-\(round).png"))).flatMap(NSBitmapImageRep.init(data:))
    // The desktop on CI is black and the dark drawer nearly so, but the text of a row is bright.
    var brightest = 0.0
    if let image, let row {
        let scale = CGFloat(image.pixelsWide) / screen.width
        for x in stride(from: row.minX * scale, to: row.maxX * scale, by: 1) {
            for y in stride(from: row.minY * scale, to: row.maxY * scale, by: 1) {
                brightest = max(brightest, image.colorAt(x: Int(x), y: Int(y))?.greenComponent ?? 0)
            }
        }
    }
    check("launch \(round) shows the drawer", brightest > 0.5, "\(brightest) row \(String(describing: row))")
    // SwiftUI animations have to run too: the group below moves down when a to-do is added.
    clickOn("Focus")
    // With no lamp lit, all groups are listed.
    switchLamp("今天")
    let before = find("今天")?.minY ?? 0
    clickOn("记到收集箱，按回车")
    type("round \(round)")
    key(enter)
    pause(0.8)
    let after = find("今天")
    if (after?.minY ?? 0) <= before + 20 { sample() }
    check("launch \(round) animates a new to-do into place", (after?.minY ?? 0) > before + 20, "\(before) \(String(describing: after))")
}

print(failures == 0 ? "All passed." : "\(failures) failed.")
if let app = NSRunningApplication(processIdentifier: pid) { app.terminate() }
exit(failures == 0 ? 0 : 1)
