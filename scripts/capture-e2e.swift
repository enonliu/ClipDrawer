// Takes screenshots with the packaged app, using real mouse, scroll and keyboard events.
// Usage: swiftc scripts/capture-e2e.swift -o capture-e2e && ./capture-e2e "dist-test/ClipDrawer Test.app" <folder for screenshots>
// It clears the app's settings and data first, so it only takes the test build (TEST=1 scripts/package.sh),
// which has its own. It uses the real mouse, keyboard and clipboard: leave the Mac alone meanwhile.
// The app runs as a child process, because then macOS asks whether the parent may record the screen.
import AppKit

guard let bundleID = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1]))?.bundleIdentifier, bundleID.hasSuffix(".test")
else { fatalError("This erases the app's data. Only for the test build.") }
let binary = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Contents/MacOS/ClipDrawer")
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
func wait(_ seconds: Double = 5, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { pause(0.05) }
    return done()
}

var failures = 0
@discardableResult
func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") -> Bool {
    print(ok ? "ok    \(what)" : "FAIL  \(what)  \(detail())")
    if !ok { failures += 1; shoot("fail-\(failures)") }
    return ok
}

func shoot(_ name: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", shots.appendingPathComponent("capture-e2e-\(name).png").path]
    try? task.run()
    task.waitUntilExit()
}

func mouse(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}

func click(_ point: CGPoint) {
    mouse(.mouseMoved, point); pause(0.2)
    mouse(.leftMouseDown, point); pause(0.05)
    mouse(.leftMouseUp, point); pause(0.4)
}

func drag(_ from: CGPoint, _ to: CGPoint) {
    mouse(.mouseMoved, from); pause(0.2)
    mouse(.leftMouseDown, from); pause(0.1)
    for step in 1...12 {
        let t = CGFloat(step) / 12
        mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        pause(0.02)
    }
    mouse(.leftMouseUp, to); pause(0.4)
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

let app = Process()

func windows(_ wanted: (CGRect) -> Bool) -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
        guard info[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds), wanted(frame) else { return nil }
        return frame
    }
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

/// LANGUAGE=en uses the English interface. The names below are the Chinese ones, and this gives those on screen.
let isEnglish = ProcessInfo.processInfo.environment["LANGUAGE"] == "en"
let englishNames = [
    "方框": "Box", "画笔": "Pen", "文字": "Text", "底色": "Fill",
    "按 1 倍输出": "Save at 1×", "分享": "Share", "保存为文件": "Save to File", "钉在屏幕上": "Pin to Screen",
    "放进拼图": "Add to a canvas", "再截一张放进来": "Add Another Screenshot",
    "长截图": "Scrolling screenshot", "完成并复制": "Done and Copy", "截图": "Screenshot",
]
func named(_ text: String) -> String { isEnglish ? englishNames[text] ?? text : text }

func find(_ text: String, in element: AXUIElement? = nil, depth: Int = 0) -> CGRect? {
    let text = named(text)
    let element = element ?? AXUIElementCreateApplication(app.processIdentifier)
    for name in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] {
        if let value = attribute(element, name) as? String, value.hasPrefix(text),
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
        if let frame = find(text, in: child, depth: depth + 1) { return frame }
    }
    return nil
}

func clickOn(_ text: String) {
    var frame: CGRect?
    wait(3) { frame = find(text); return frame != nil }
    guard let frame else { check("found the button \(text)", false); return }
    click(CGPoint(x: frame.midX, y: frame.midY))
}

func copied() -> NSBitmapImageRep? { NSPasteboard.general.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) } }

func color(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    var value = [0, 0, 0, 0]
    image.getPixel(&value, atX: x, y: y)
    return value
}

/// Every 40 points another number, so that no two parts of the page look the same.
final class Page: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        NSColor.white.setFill()
        dirty.fill()
        for line in 0..<Int(bounds.height / 40) {
            NSColor(calibratedHue: CGFloat(line * 37 % 100) / 100, saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
            NSRect(x: 0, y: line * 40, width: 30, height: 40).fill()
            "Line \(line) of the page, \(line * 7919 % 1000)".draw(at: NSPoint(x: 40, y: line * 40 + 10),
                                                               withAttributes: [.font: NSFont.systemFont(ofSize: 15)])
        }
    }
}

// MARK: A page to photograph

NSApplication.shared.setActivationPolicy(.regular)
let screen = NSScreen.screens[0], scale = screen.backingScaleFactor
let window = NSWindow(contentRect: NSRect(x: 100, y: screen.frame.height - 600, width: 500, height: 400), styleMask: .borderless,
                      backing: .buffered, defer: false)
let scroller = NSScrollView(frame: window.contentView!.bounds)
let page = Page(frame: NSRect(x: 0, y: 0, width: 500, height: 2000))
scroller.documentView = page
scroller.hasVerticalScroller = false
window.contentView!.addSubview(scroller)
NSApp.finishLaunching()
NSApp.activate(ignoringOtherApps: true)
window.makeKeyAndOrderFront(nil)
// The window in points from the top left corner of the screen.
let area = CGRect(x: 100, y: 200, width: 500, height: 400)
pause(0.5)

// MARK: Launch

let defaults = UserDefaults(suiteName: bundleID)!
defaults.removePersistentDomain(forName: bundleID)
defaults.set(support.appendingPathComponent("Data").path, forKey: "dataFolderPath")
defaults.set([isEnglish ? "en" : "zh-Hans"], forKey: "AppleLanguages")
defaults.synchronize()
try? FileManager.default.removeItem(at: support)
app.executableURL = binary
try app.run()
pause(3)
print("this process may record the screen: \(CGPreflightScreenCaptureAccess()), accessibility: \(AXIsProcessTrusted()), scale \(scale)")
window.makeKeyAndOrderFront(nil)

func cover() -> CGRect? { windows { $0.width >= screen.frame.width && $0.height >= screen.frame.height }.first }

// MARK: Screenshot

key(0, [.maskCommand, .maskShift])
guard wait(8, until: { cover() != nil }) else {
    check("⌘⇧A covers the screen", false)
    app.terminate()
    exit(1)
}
check("⌘⇧A covers the screen", true)
pause(0.5)
shoot("start")
key(53)
check("Escape ends it", wait { cover() == nil })

key(0, [.maskCommand, .maskShift])
wait { cover() != nil }
pause(0.4)
drag(CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY))
shoot("selected")
clickOn("方框")
drag(CGPoint(x: area.minX + 100, y: area.minY + 60), CGPoint(x: area.minX + 300, y: area.minY + 180))
clickOn("画笔")
drag(CGPoint(x: area.minX + 320, y: area.minY + 60), CGPoint(x: area.minX + 460, y: area.minY + 180))
clickOn("文字")
clickOn("底色")
click(CGPoint(x: area.minX + 100, y: area.minY + 240))
for character in "a--b" {
    let units = Array(String(character).utf16)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
        event?.flags = []
        event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        event?.post(tap: .cghidEventTap)
    }
    pause(0.05)
}
pause(0.3)
shoot("marked")
NSPasteboard.general.clearContents()
key(36)
pause(0.4)
check("Return first ends the typing", cover() != nil)
key(36)
check("Return finishes", wait { cover() == nil && copied() != nil })
if let picture = copied() {
    try? NSPasteboard.general.data(forType: .png)?.write(to: shots.appendingPathComponent("capture-e2e-result.png"))
    check("the picture has the size of the selection",
          picture.pixelsWide == Int(500 * scale) && picture.pixelsHigh == Int(400 * scale), "\(picture.pixelsWide) x \(picture.pixelsHigh)")
    let line = color(picture, Int(200 * scale), Int(60 * scale))
    check("the box is in the picture", line[0] > 170 && line[1] < 130, "\(line)")
    let red = (100..<170).reduce(0) { sum, x in sum + (240..<275).filter { y in
        let p = color(picture, Int(CGFloat(x) * scale), Int(CGFloat(y) * scale))
        return p[0] > 170 && p[1] < 130
    }.count }
    // The page has black text there, which the background covers.
    let dark = (95..<140).reduce(0) { sum, x in sum + (244..<262).filter { y in
        color(picture, Int(CGFloat(x) * scale), Int(CGFloat(y) * scale)).prefix(3).allSatisfy { $0 < 90 }
    }.count }
    check("the text has a background", dark == 0, "\(dark) dark pixels")
    check("the text is in the picture", red > 40, "\(red) red pixels")
}
let history = (try? Data(contentsOf: support.appendingPathComponent("History/index.json")))
    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
check("the picture is in the history", history.first?["kind"] as? String == "image", "\(history)")

// MARK: Windows

/// The size of the picture that a click or drag and Return give, in points.
func taken(_ select: () -> Void, _ name: String) -> CGSize? {
    NSPasteboard.general.clearContents()
    key(0, [.maskCommand, .maskShift])
    wait { cover() != nil }
    pause(0.4)
    select()
    shoot(name)
    key(36)
    wait { cover() == nil && copied() != nil }
    return copied().map { CGSize(width: CGFloat($0.pixelsWide) / scale, height: CGFloat($0.pixelsHigh) / scale) }
}

let clicked = taken({
    mouse(.mouseMoved, CGPoint(x: area.midX - 10, y: area.midY)); pause(0.2)
    mouse(.mouseMoved, CGPoint(x: area.midX, y: area.midY)); pause(0.3)
    shoot("window-highlighted")
    click(CGPoint(x: area.midX, y: area.midY))
}, "window-selected")
check("a click selects the window", clicked == area.size, "\(String(describing: clicked))")
if let picture = copied() {
    // The first lines of the page, at its left edge.
    let corner = color(picture, Int(10 * scale), Int(10 * scale)), text = color(picture, Int(400 * scale), Int(20 * scale))
    check("it is that window", corner.prefix(3).max()! - corner.prefix(3).min()! > 60 && text.prefix(3).min()! > 240, "\(corner) \(text)")
}
let dragged = taken({ drag(CGPoint(x: 150, y: 250), CGPoint(x: 270, y: 350)) }, "window-dragged")
check("dragging in a window selects freely", dragged == CGSize(width: 120, height: 100), "\(String(describing: dragged))")

// Over the Apple menu, up to the very corner, where the mouse stops when it is thrown there.
func menusOpen() -> Int {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
        .filter { ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == Int(CGWindowLevelForKey(.popUpMenuWindow)) }.count
}
for (index, start) in [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 12), CGPoint(x: 20, y: 0), CGPoint(x: 20, y: 12)].enumerated() {
    var menus = 0
    let corner = taken({
        drag(start, CGPoint(x: 300, y: 200))
        menus = menusOpen()
    }, "corner-\(index)")
    let size = CGSize(width: 300 - start.x, height: 200 - start.y)
    check("dragging from \(start) over the Apple menu selects", corner.map { abs($0.width - size.width) <= 1 && abs($0.height - size.height) <= 1 } == true && menus == 0,
          "\(String(describing: corner)), \(menus) menus")
    // Out of the way of the next one.
    if cover() != nil { key(53); wait { cover() == nil } }
}

let redrawn = taken({
    click(CGPoint(x: area.midX, y: area.midY))
    drag(CGPoint(x: 150, y: 250), CGPoint(x: 270, y: 350))
}, "window-redrawn")
check("dragging in a window that was clicked selects freely", redrawn == CGSize(width: 120, height: 100), "\(String(describing: redrawn))")

let others = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
    .filter { (0..<20).contains(($0[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0) }
    .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
let free = stride(from: screen.frame.height - 120, to: 60, by: -40).lazy.flatMap { y in
    stride(from: screen.frame.width - 40, to: 40, by: -40).lazy.map { CGPoint(x: $0, y: y) }
}.first { point in !others.contains { $0.contains(point) } }
if let free {
    let whole = taken({ click(free) }, "desktop-selected")
    check("a click on the desktop selects the screen", whole == screen.frame.size, "\(String(describing: whole))")
} else {
    print("skip  no free part of the desktop to click")
}

// MARK: Precision

let nudged = taken({
    drag(CGPoint(x: 150, y: 250), CGPoint(x: 270, y: 350))
    key(124); pause(0.1)
    key(124, .maskCommand); pause(0.1)
    key(125, [.maskCommand, .maskShift]); pause(0.3)
}, "nudged")
check("the arrows resize the selection by a pixel, or ten", nudged == CGSize(width: 120 + 1 / scale, height: 100 + 10 / scale),
      "\(String(describing: nudged))")
let again = taken({ key(15); pause(0.3) }, "repeated")
check("R selects the same area again", again == nudged, "\(String(describing: again))")
let placed = taken({
    mouse(.mouseMoved, CGPoint(x: 300, y: 300)); pause(0.2)
    for _ in 0..<4 { key(124); pause(0.05) }
    mouse(.leftMouseDown, CGPoint(x: 300, y: 300)); pause(0.1)
    for step in 1...10 { mouse(.leftMouseDragged, CGPoint(x: 300 + step * 10, y: 300 + step * 5)); pause(0.02) }
    mouse(.leftMouseUp, CGPoint(x: 400, y: 350)); pause(0.4)
}, "placed-with-keys")
check("the arrows move the crosshair before a selection", placed == CGSize(width: 100 - 4 / scale, height: 50), "\(String(describing: placed))")

// MARK: Canvas

func boardWindow() -> CGRect? { windows { $0.width >= 800 && $0.height >= 460 && $0.width < screen.frame.width }.first }
key(0, [.maskCommand, .maskShift])
wait { cover() != nil }
pause(0.4)
key(20)
check("3 puts the screenshot off", wait(1.5) { cover() == nil })
check("and it comes three seconds later", wait(6) { cover() != nil })
pause(0.4)
key(14)
check("E opens the last screenshot with marks on a canvas", wait { cover() == nil && boardWindow() != nil }, "\(windows { _ in true })")
pause(1)
shoot("reopened")
NSPasteboard.general.clearContents()
clickOn("完成并复制")
check("and it can be finished again", wait { copied() != nil && boardWindow() == nil })

key(0, [.maskCommand, .maskShift])
if !check("⌘⇧A covers the screen right after a canvas", wait { cover() != nil }, "\(windows { _ in true })") {
    shoot("no-cover")
    pause(1)
    key(0, [.maskCommand, .maskShift])
    check("⌘⇧A covers the screen a while after a canvas", wait { cover() != nil }, "\(windows { _ in true })")
}
pause(0.4)
drag(CGPoint(x: 150, y: 250), CGPoint(x: 270, y: 350))
check("and stays", cover() != nil, "\(windows { _ in true })")
shoot("after-canvas")
clickOn("放进拼图")
check("the canvas opens", wait { cover() == nil && boardWindow() != nil }, "\(windows { _ in true })")
pause(1)
shoot("canvas-one")
clickOn("再截一张放进来")
check("it makes way for another screenshot", wait { cover() != nil && boardWindow() == nil })
pause(0.4)
drag(CGPoint(x: 150, y: 250), CGPoint(x: 230, y: 330))
key(36)
check("and comes back with it", wait { cover() == nil && boardWindow() != nil })
pause(1)
shoot("canvas-two")
if let frame = boardWindow() {
    // Everything is shown in the middle, at the size it had on screen. The recent pictures are on the left.
    let content = CGSize(width: 120 + 12 + 80, height: 100)
    let first = CGPoint(x: frame.midX + 106 - content.width / 2 + 60, y: frame.midY + 20)
    drag(first, CGPoint(x: first.x, y: first.y - 80))
    shoot("canvas-moved")
    key(6, .maskCommand)
    pause(0.4)
}
NSPasteboard.general.clearContents()
clickOn("完成并复制")
check("the canvas gives one picture", wait { copied() != nil && boardWindow() == nil })
let joined = copied().map { CGSize(width: CGFloat($0.pixelsWide) / scale, height: CGFloat($0.pixelsHigh) / scale) }
check("with both side by side, as moving was taken back", joined == CGSize(width: 212, height: 100), "\(String(describing: joined))")
window.makeKeyAndOrderFront(nil)
NSApp.activate(ignoringOtherApps: true)
pause(0.5)

// MARK: Single scale

if scale > 1 {
    NSPasteboard.general.clearContents()
    key(0, [.maskCommand, .maskShift])
    wait { cover() != nil }
    pause(0.4)
    drag(CGPoint(x: 150, y: 250), CGPoint(x: 250, y: 350))
    clickOn("按 1 倍输出")
    shoot("single-scale")
    key(36)
    check("100 x 100 at single scale is 100 x 100 pixels",
          wait { copied().map { $0.pixelsWide == 100 && $0.pixelsHigh == 100 } == true }, "\(String(describing: copied()?.pixelsWide))")
    wait { cover() == nil }
}

// MARK: Save and share

func savedFiles() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "png" && $0.lastPathComponent.hasPrefix(named("截图")) }
}

key(0, [.maskCommand, .maskShift])
wait { cover() != nil }
pause(0.4)
drag(CGPoint(x: 150, y: 250), CGPoint(x: 450, y: 450))
/// Whether any app shows a menu. The first share menu after the Mac starts can take several seconds, and Escape
/// before it is there ends the screenshot.
func menuIsOpen() -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains { $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
}
clickOn("分享")
check("the share menu opens", wait(15) { menuIsOpen() })
pause(0.5)
shoot("share")
key(53)
pause(0.6)
check("closing the share menu keeps the screenshot", cover() != nil)
clickOn("保存为文件")
check("saving makes way for the file dialog", wait { cover() == nil })
pause(2)
shoot("save")
key(53)
check("cancelling the dialog brings the screenshot back", wait { cover() != nil })
clickOn("保存为文件")
pause(2.5)
key(36)
check("the file is saved", wait { savedFiles().count == 1 }, "\(savedFiles())")
check("and the screenshot ends", wait { cover() == nil })
window.makeKeyAndOrderFront(nil)
NSApp.activate(ignoringOtherApps: true)
pause(0.5)

// MARK: Pin

key(0, [.maskCommand, .maskShift])
wait { cover() != nil }
pause(0.4)
drag(CGPoint(x: 700, y: 250), CGPoint(x: 900, y: 400))
clickOn("钉在屏幕上")
func pinned() -> CGRect? { windows { abs($0.width - 200) < 3 && abs($0.height - 150) < 3 }.first }
check("the picture is pinned where it was taken", wait { pinned().map { abs($0.minX - 700) < 3 && abs($0.minY - 250) < 3 } == true },
      "\(windows { _ in true })")
drag(CGPoint(x: 800, y: 330), CGPoint(x: 850, y: 380))
check("a pinned picture can be dragged", pinned().map { abs($0.minX - 750) < 8 } == true, "\(String(describing: pinned()))")
shoot("pinned")

// MARK: Scrolling

key(0, [.maskCommand, .maskShift])
wait { cover() != nil }
pause(0.4)
drag(CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY))
clickOn("长截图")
pause(1)
let middle = CGPoint(x: area.midX, y: area.midY)
mouse(.mouseMoved, middle)
for _ in 0..<40 {
    CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    pause(0.08)
}
pause(1)
let scrolled = scroller.contentView.bounds.minY
check("the page below can be scrolled", scrolled > 300, "\(scrolled)")
shoot("scrolling")
NSPasteboard.general.clearContents()
clickOn("完成并复制")
check("the long picture is copied", wait(10) { copied() != nil })
if let picture = copied() {
    try? NSPasteboard.general.data(forType: .png)?.write(to: shots.appendingPathComponent("capture-e2e-long.png"))
    check("it holds everything that went by", picture.pixelsHigh == Int((400 + scrolled) * scale),
          "\(picture.pixelsHigh) instead of \(Int((400 + scrolled) * scale))")
}

// MARK: A window in full screen, on a Space of its own

let full = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 400, height: 300), styleMask: [.titled, .resizable],
                    backing: .buffered, defer: false)
full.collectionBehavior = .fullScreenPrimary
full.contentView = Page(frame: .zero)
full.makeKeyAndOrderFront(nil)
pause(0.5)
full.toggleFullScreen(nil)
if wait(10, until: { full.styleMask.contains(.fullScreen) && full.frame.width == screen.frame.width }) {
    pause(2)
    let inside = CGPoint(x: screen.frame.midX, y: screen.frame.midY), size = CGSize(width: 120, height: 100)
    func dragInside() { drag(inside, CGPoint(x: inside.x + size.width, y: inside.y + size.height)) }
    let direct = taken(dragInside, "fullscreen-dragged")
    check("dragging over a full screen window selects freely", direct == size, "\(String(describing: direct))")
    let after = taken({ click(inside); dragInside() }, "fullscreen-redrawn")
    check("also after a click has selected all of it", after == size, "\(String(describing: after))")
} else {
    check("a window goes full screen", false, "\(full.frame)")
}
check("the app is still running", app.isRunning)

print(failures == 0 ? "All passed." : "\(failures) failed.")
app.terminate()
exit(failures == 0 ? 0 : 1)
