// Measures how much memory the packaged app uses while it is used, and fails when a step takes more than its budget.
// Usage: swiftc scripts/memory.swift -o memory && ./memory "dist-test/ClipDrawer Test.app" <folder for the results>
// It clears the app's settings and data first, so it only takes the test build (TEST=1 scripts/package.sh),
// which has its own. It uses the real mouse, keyboard and clipboard: leave the Mac alone meanwhile.
//
// The number is the physical footprint, which Activity Monitor shows as "Memory". It leaves out what the
// window server and the pasteboard server hold for the app. docs/memory.md explains the budgets.
import AppKit

guard let bundleID = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1]))?.bundleIdentifier, bundleID.hasSuffix(".test")
else { fatalError("This erases the app's data. Only for the test build.") }
let binary = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Contents/MacOS/ClipDrawer")
let results = URL(fileURLWithPath: CommandLine.arguments[2])
let support = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("ClipDrawer Test Data")
try? FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)

/// In MB: what may be left once a step has settled, and the most it may take on the way.
let budgets: [String: (settled: Double, peak: Double)] = [
    "Launch, 500 entries": (20, 25),
    "Open the drawer": (50, 55),
    "Scroll through the whole history": (65, 70),
    "Close the drawer": (55, 65),
    "Copy 6 pictures of 4K elsewhere": (80, 200),
    "Copy 5 texts of 5 MB elsewhere": (80, 110),
    "Copy a 4K picture from the drawer": (80, 130),
    "Annotate a 4K picture": (80, 180),
    "Edit a text": (80, 100),
    "Take a screenshot of the whole screen": (80, 100),
    "Take a long screenshot": (80, 130),
    "Play sounds with the drawer closed": (80, 100),
    "Open and close 30 times": (70, 90),
    // The state the app is in nearly all day.
    "Quiet for two minutes": (60, 90),
]
/// Only the steps that need no mouse or keyboard, and so no permission to control other apps.
let withoutInput = ProcessInfo.processInfo.environment["NO_INPUT"] != nil
/// Lists the largest blocks and who made them, after every step. Recording that takes memory itself, so nothing is compared then.
let isTracing = ProcessInfo.processInfo.environment["TRACE"] != nil

func pause(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
}

@discardableResult
func wait(_ seconds: Double = 6, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { pause(0.05) }
    return done()
}

var failures = 0
func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { return }
    print("FAIL  \(what)  \(detail())")
    failures += 1
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", results.appendingPathComponent("memory-fail-\(failures).png").path]
    try? task.run()
    task.waitUntilExit()
}

// MARK: Input and looking at the app

func mouse(_ type: CGEventType, _ point: CGPoint) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
    // Otherwise the ⌘ of an earlier shortcut still applies.
    event?.flags = []
    event?.post(tap: .cghidEventTap)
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

func scroll(_ points: Int32) {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points, wheel2: 0, wheel3: 0)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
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

func find(_ text: String, in element: AXUIElement? = nil, depth: Int = 0) -> CGRect? {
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
    return children.lazy.compactMap { find(text, in: $0, depth: depth + 1) }.first
}

/// The first names and texts on screen, for finding out why something is missing.
func labels() -> [String] {
    var found: [String] = []
    func collect(_ element: AXUIElement, _ depth: Int) {
        guard depth < 40, found.count < 40 else { return }
        for name in [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute] {
            if let value = attribute(element, name) as? String, !value.isEmpty { found.append(String(value.prefix(20))) }
        }
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).forEach { collect($0, depth + 1) }
    }
    collect(AXUIElementCreateApplication(app.processIdentifier), 0)
    return found
}

func center(_ text: String) -> CGPoint? {
    var frame: CGRect?
    wait(4) { frame = find(text); return frame != nil }
    check("found \(text)", frame != nil, "drawer: \(drawer().map { "\($0)" } ?? "closed"), shows: \(labels())")
    return frame.map { CGPoint(x: $0.midX, y: $0.midY) }
}

func clickOn(_ text: String) { if let point = center(text) { click(point) } }

// MARK: Measuring

/// The app together with the processes it started, such as the one that reads copied pictures.
func footprint() -> Double {
    var children = [pid_t](repeating: 0, count: 64)
    _ = proc_listchildpids(app.processIdentifier, &children, Int32(children.count * MemoryLayout<pid_t>.size))
    // One that has just ended counts as nothing.
    return children.filter { $0 > 0 }.map(footprint).filter { !$0.isNaN }.reduce(footprint(app.processIdentifier), +)
}

func footprint(_ process: pid_t) -> Double {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(process, RUSAGE_INFO_V4, $0) }
    }
    return status == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : .nan
}

/// Looks every few milliseconds, because the highest point of a copy lasts only a moment.
final class PeakMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var highest = 0.0

    init() {
        Thread.detachNewThread { [self] in
            while true {
                let now = footprint()
                lock.withLock { if now > highest { highest = now } }
                usleep(4000)
            }
        }
    }

    func take() -> Double { lock.withLock { defer { highest = 0 }; return highest } }
}

var table = ["| Step | Settled MB | Peak MB |", "| --- | --- | --- |"]

/// Runs a step, gives the app time to let go of what it no longer needs, and compares with the budget.
func measure(_ name: String, settle: Double = 3, _ step: () -> Void) {
    _ = meter.take()
    step()
    pause(settle)
    let settled = footprint(), peak = max(meter.take(), settled)
    let line = String(format: "%7.1f settled %7.1f peak  ", settled, peak)
    print("      \(line)\(name)")
    table.append(String(format: "| \(name) | %.1f | %.1f |", settled, peak))
    check("\(name): the app is running", app.isRunning && settled > 1)
    if name != "Launch, 500 entries" { trace(name) }
    if !isTracing, let budget = budgets[name] {
        check("\(name): settled", settled <= budget.settled, String(format: "%.1f MB, budget %.0f MB", settled, budget.settled))
        check("\(name): peak", peak <= budget.peak, String(format: "%.1f MB, budget %.0f MB", peak, budget.peak))
    }
}

/// Output of a tool that looks into the app. On CI that takes `sudo`, which is never used on a person's Mac.
func inspect(_ tool: String, _ arguments: [String]) -> String {
    let onCI = ProcessInfo.processInfo.environment["CI"] != nil
    for command in onCI ? [["/usr/bin/sudo", "-n", tool], [tool]] : [[tool]] {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: command[0])
        task.arguments = command.dropFirst() + arguments
        task.standardOutput = pipe
        task.standardError = pipe
        guard (try? task.run()) != nil else { continue }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        if task.terminationStatus == 0 || command.count == 1 { return output }
    }
    return ""
}

/// What the memory consists of, for finding out why a number is high.
func details(_ name: String) {
    let output = inspect("/usr/bin/footprint", ["\(app.processIdentifier)"])
    try? Data(output.utf8).write(to: results.appendingPathComponent("memory-\(name).txt"))
    print("      --- \(name)")
    for line in output.split(separator: "\n").dropFirst(4).prefix(16) { print("        \(line)") }
}

/// Blocks in use come with who made them. Blocks that were freed but kept for reuse only show in the summary, as empty.
func trace(_ name: String) {
    guard isTracing else { return }
    print("TRACE ===== after: \(name)")
    let summary = inspect("/usr/bin/vmmap", ["--summary", "\(app.processIdentifier)"])
    for line in summary.split(separator: "\n").prefix(100) where line.contains("Malloc") || line.contains("Zone") || line.contains("Physical") {
        print("TRACE \(line)")
    }
    let output = inspect("/usr/bin/malloc_history", ["\(app.processIdentifier)", "-allBySize"])
    for line in output.split(separator: "\n").prefix(40) { print("TRACE \(line.prefix(4000))") }
}

// MARK: Test data

/// Looks like a screenshot: flat areas, text and a gradient. `number` makes each one different.
func picture(_ number: Int, width: Int = 3840, height: Int = 2160) -> NSBitmapImageRep {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let color = NSColor(calibratedHue: CGFloat(number * 37 % 100) / 100, saturation: 0.6, brightness: 0.8, alpha: 1)
    NSGradient(starting: color, ending: .white)!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 60)
    for line in 0..<30 {
        "Picture \(number), line \(line)".draw(at: NSPoint(x: 80, y: line * 70), withAttributes: [.font: NSFont.systemFont(ofSize: 44)])
    }
    NSGraphicsContext.restoreGraphicsState()
    return image
}

func write(_ value: Any, to url: URL) {
    try! JSONSerialization.data(withJSONObject: value).write(to: url)
}

/// The most the settings allow: 500 entries, every second one a 4K picture, and 40 favorites, 20 of them pictures.
func fillStores() {
    let history = support.appendingPathComponent("History"), data = support.appendingPathComponent("Data")
    let favorites = data.appendingPathComponent("Favorites"), notes = data.appendingPathComponent("Notes")
    for folder in [history, favorites, notes] { try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    let pictures = (0..<8).map { number in autoreleasepool { picture(number).representation(using: .png, properties: [:])! } }
    print("4K test pictures as PNG: \(pictures.map { $0.count / 1024 }) KB")
    let date = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))
    let apps = ["com.apple.Safari", "com.apple.finder", "com.apple.Notes", "com.apple.TextEdit"]
    write((0..<500).map { index -> [String: Any] in
        let id = UUID().uuidString, isPicture = index % 2 == 0
        var item: [String: Any] = ["id": id, "kind": isPicture ? "image" : "text", "hasRTF": false, "hasHTML": false, "paths": [String](),
                                   "sourceBundleID": apps[index % 4], "sourceName": "App", "copiedAt": date, "fingerprint": "seed-\(index)"]
        if isPicture {
            item["width"] = 3840
            item["height"] = 2160
            try! pictures[index / 2 % 8].write(to: history.appendingPathComponent("\(id).png"))
        } else {
            item["text"] = "entry \(index) " + String(repeating: "some copied text ", count: 40)
        }
        return item
    }, to: history.appendingPathComponent("index.json"))
    for index in 0..<40 {
        let id = UUID().uuidString, isPicture = index % 2 == 0
        var favorite: [String: Any] = ["id": id, "kind": isPicture ? "image" : "text", "name": "", "order": index, "createdAt": date]
        if isPicture {
            favorite["width"] = 3840
            favorite["height"] = 2160
            try! pictures[index / 2 % 8].write(to: favorites.appendingPathComponent("\(id).png"))
        } else {
            favorite["text"] = "favorite \(index)"
        }
        write(favorite, to: favorites.appendingPathComponent("\(id).json"))
    }
    for index in 0..<50 {
        try! Data("Note \(index)\n\(String(repeating: "words in a note ", count: 60))".utf8)
            .write(to: notes.appendingPathComponent("Note \(index).txt"))
    }
}

/// Every 40 points another number, so that no two parts of the page look the same.
final class Page: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        NSColor.white.setFill()
        dirty.fill()
        for line in Int(dirty.minY / 40)...Int(dirty.maxY / 40) {
            NSColor(calibratedHue: CGFloat(line * 37 % 100) / 100, saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
            NSRect(x: 0, y: line * 40, width: 30, height: 40).fill()
            "Line \(line) of the page, \(line * 7919 % 1000)".draw(at: NSPoint(x: 40, y: line * 40 + 10),
                                                               withAttributes: [.font: NSFont.systemFont(ofSize: 15)])
        }
    }
}

// MARK: Start

NSApplication.shared.setActivationPolicy(.regular)
let screen = NSScreen.screens[0].frame
let window = NSWindow(contentRect: NSRect(x: 0, y: 80, width: screen.width, height: screen.height - 120), styleMask: .borderless,
                      backing: .buffered, defer: false)
let scroller = NSScrollView(frame: window.contentView!.bounds)
scroller.documentView = Page(frame: NSRect(x: 0, y: 0, width: screen.width, height: 20_000))
window.contentView!.addSubview(scroller)
NSApp.finishLaunching()
NSApp.activate(ignoringOtherApps: true)
window.makeKeyAndOrderFront(nil)

let defaults = UserDefaults(suiteName: bundleID)!
defaults.removePersistentDomain(forName: bundleID)
defaults.set(support.appendingPathComponent("Data").path, forKey: "dataFolderPath")
defaults.set(500, forKey: "historyLimit")
// The names used here are the Chinese ones.
defaults.set(["zh-Hans"], forKey: "AppleLanguages")
defaults.synchronize()
try? FileManager.default.removeItem(at: support)
fillStores()
print("screen \(screen.size) at \(NSScreen.screens[0].backingScaleFactor)x, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")

app.executableURL = binary
// Started from here, the app would miss the environment that its Info.plist asks macOS to start it with.
let ownEnvironment = Bundle(path: CommandLine.arguments[1])?.object(forInfoDictionaryKey: "LSEnvironment") as? [String: String] ?? [:]
app.environment = ProcessInfo.processInfo.environment.merging(ownEnvironment) { $1 }
    .merging(isTracing ? ["MallocStackLogging": "1"] : [:]) { $1 }
try app.run()
let meter = PeakMeter()

func drawer() -> CGRect? { windows { $0.height >= 200 && $0.height < screen.height && $0.width >= screen.width }.first }
func cover() -> CGRect? { windows { $0.width >= screen.width && $0.height >= screen.height }.first }
func historyCount() -> Int {
    ((try? Data(contentsOf: support.appendingPathComponent("History/index.json")))
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [Any] })?.count ?? 0
}
func newestID() -> String {
    ((try? Data(contentsOf: support.appendingPathComponent("History/index.json")))
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] })?.first?["id"] as? String ?? ""
}

func open() {
    mouse(.mouseMoved, CGPoint(x: screen.midX, y: 300)); pause(0.1)
    mouse(.mouseMoved, CGPoint(x: screen.midX, y: 0)); pause(0.1)
    for _ in 0..<3 { scroll(-30); pause(0.05) }
    check("the drawer opens", wait { drawer() != nil })
}

func close() {
    key(53)
    check("the drawer closes", wait { drawer() == nil })
}

/// The first picture in the list, with the pointer over it. Newer texts may have pushed it out of sight.
func pointAtPicture() -> CGPoint? {
    clickOn("只看图片")
    pause(0.5)
    guard let title = center("图片") else { return nil }
    // The picture itself, left of its title: on this narrow screen the buttons that appear cover the title.
    let point = CGPoint(x: title.x - 76, y: title.y)
    mouse(.mouseMoved, point)
    pause(0.3)
    return point
}

// MARK: Steps

measure("Launch, 500 entries", settle: 6) {}
details("idle")
if !withoutInput {
measure("Open the drawer") { open() }
details("open")
measure("Scroll through the whole history") {
    mouse(.mouseMoved, CGPoint(x: 120, y: 300))
    for _ in 0..<170 { scroll(-240); pause(0.04) }
}
details("scrolled")
measure("Close the drawer", settle: 14) { close() }
details("closed")
}

measure("Copy 6 pictures of 4K elsewhere") {
    for number in 100..<106 {
        let before = newestID()
        autoreleasepool {
            let tiff = picture(number).tiffRepresentation!
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(tiff, forType: .tiff)
        }
        check("the picture is recorded", wait(10) { newestID() != before })
    }
}
details("copied")
measure("Copy 5 texts of 5 MB elsewhere") {
    for number in 0..<5 {
        let before = newestID()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(number) " + String(repeating: "a line of a long log\n", count: 250_000), forType: .string)
        check("the text is recorded", wait(10) { newestID() != before })
    }
}
if withoutInput {
    measure("Quiet for two minutes", settle: 120) {}
    details("waited")
    print(table.joined(separator: "\n"))
    app.terminate()
    exit(failures == 0 ? 0 : 1)
}
measure("Copy a 4K picture from the drawer", settle: 14) {
    open()
    if let point = pointAtPicture() { click(point) }
    check("copying closes the drawer", wait { drawer() == nil })
}
measure("Annotate a 4K picture", settle: 14) {
    open()
    _ = pointAtPicture()
    clickOn("标注")
    pause(0.5)
    clickOn("马赛克")
    drag(CGPoint(x: screen.midX - 60, y: 220), CGPoint(x: screen.midX + 60, y: 300))
    let before = newestID()
    clickOn("完成")
    check("the annotated picture is recorded", wait(10) { newestID() != before })
    close()
}
measure("Edit a text", settle: 14) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.declareTypes([.string, .html], owner: nil)
    NSPasteboard.general.setString("bold text", forType: .string)
    NSPasteboard.general.setData(Data("<p><b>bold</b> text</p>".utf8), forType: .html)
    pause(1)
    open()
    if let point = center("bold text") { mouse(.mouseMoved, point); pause(0.3) }
    clickOn("编辑")
    pause(0.5)
    close()
}
measure("Take a screenshot of the whole screen", settle: 5) {
    window.makeKeyAndOrderFront(nil)
    key(0, [.maskCommand, .maskShift])
    check("the screenshot starts", wait { cover() != nil })
    pause(0.4)
    drag(CGPoint(x: 2, y: 2), CGPoint(x: screen.width - 2, y: screen.height - 2))
    key(36)
    check("the screenshot ends", wait { cover() == nil })
}
measure("Take a long screenshot", settle: 5) {
    key(0, [.maskCommand, .maskShift])
    check("the screenshot starts", wait { cover() != nil })
    pause(0.4)
    drag(CGPoint(x: 10, y: 60), CGPoint(x: screen.width - 10, y: screen.height - 140))
    clickOn("长截图")
    pause(1)
    mouse(.mouseMoved, CGPoint(x: screen.midX, y: 300))
    for _ in 0..<200 { scroll(-60); pause(0.05) }
    pause(0.5)
    let before = newestID()
    clickOn("完成并复制")
    check("the long screenshot is recorded", wait(15) { newestID() != before })
    if let png = NSPasteboard.general.data(forType: .png), let image = NSBitmapImageRep(data: png) {
        print("      long picture: \(image.pixelsWide) x \(image.pixelsHigh)")
    }
}
measure("Play sounds with the drawer closed", settle: 14) {
    open()
    clickOn("Focus")
    clickOn("开始计时")
    close()
}
open()
clickOn("暂停")
clickOn("剪贴板")
close()
measure("Open and close 30 times", settle: 14) {
    for _ in 0..<30 { open(); close() }
}
measure("Quiet for two minutes", settle: 120) {}
details("end")

let summary = table.joined(separator: "\n") + "\n"
try? Data(summary.utf8).write(to: results.appendingPathComponent("memory.md"))
if let path = ProcessInfo.processInfo.environment["GITHUB_STEP_SUMMARY"], let file = FileHandle(forWritingAtPath: path) {
    file.seekToEndOfFile()
    file.write(Data(summary.utf8))
}
print(failures == 0 ? "All passed." : "\(failures) failed.")
app.terminate()
exit(failures == 0 ? 0 : 1)
