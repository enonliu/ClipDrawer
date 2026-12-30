// Takes screenshots with the shortcut after a choice from the menu of the icon, while the app looks for updates and after it. Used by scripts/update-e2e.sh:
//   capture <app> <seconds that the server takes> <folder for screenshots>
// The app runs as a child process, because then macOS asks whether the parent may record the screen.
import AppKit

setbuf(stdout, nil)
let appURL = URL(fileURLWithPath: CommandLine.arguments[1])
let slow = Double(CommandLine.arguments[2])!
let shots = URL(fileURLWithPath: CommandLine.arguments[3])
let bundleID = Bundle(url: appURL)!.bundleIdentifier!
guard bundleID.hasSuffix(".test") else { fatalError("Only for the test build.") }
let screen = NSScreen.screens[0]
let app = Process()

func pause(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
@discardableResult
func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { pause(0.02) }
    return done()
}

func shoot(_ name: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", shots.appendingPathComponent("update-capture-\(name).png").path]
    try? task.run()
    task.waitUntilExit()
}

func fail(_ what: String) -> Never {
    shoot("fail")
    print("FAIL  \(what)")
    app.terminate()
    exit(1)
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

func mouse(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

func find(_ text: String, in element: AXUIElement, depth: Int = 0) -> CGRect? {
    for name in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
        if let value = attribute(element, name) as? String, value.contains(text),
           let position = attribute(element, kAXPositionAttribute), let size = attribute(element, kAXSizeAttribute) {
            var origin = CGPoint.zero, extent = CGSize.zero
            AXValueGetValue(position as! AXValue, .cgPoint, &origin)
            AXValueGetValue(size as! AXValue, .cgSize, &extent)
            if extent.width > 0 { return CGRect(origin: origin, size: extent) }
        }
    }
    guard depth < 25 else { return nil }
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let frame = find(text, in: child, depth: depth + 1) { return frame }
    }
    return nil
}

func windows() -> [(frame: CGRect, layer: Int)] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap {
        guard $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier, let bounds = $0[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return (frame, $0[kCGWindowLayer as String] as? Int ?? 0)
    }
}
func isCovered() -> Bool { windows().contains { $0.frame.width >= screen.frame.width && $0.frame.height >= screen.frame.height } }

/// How long the shortcut takes to cover the screen, or nil.
func shootWithShortcut() -> Double? {
    let start = Date()
    key(0, [.maskCommand, .maskShift])
    guard wait(3, until: isCovered) else { return nil }
    let took = Date().timeIntervalSince(start)
    pause(0.2)
    key(53)
    guard wait(3, until: { !isCovered() }) else { fail("Escape does not end the screenshot") }
    return took
}

let defaults = UserDefaults(suiteName: bundleID)!
defaults.removePersistentDomain(forName: bundleID)
let data = appURL.deletingLastPathComponent().appendingPathComponent("ClipDrawer Test Data")
defaults.set(data.appendingPathComponent("Data").path, forKey: "dataFolderPath")
defaults.set(Date(), forKey: "SULastCheckTime")
defaults.set(["zh-Hans"], forKey: "AppleLanguages")
defaults.synchronize()
app.executableURL = appURL.appendingPathComponent("Contents/MacOS/ClipDrawer")
try app.run()
pause(4)
print("      may record the screen: \(CGPreflightScreenCaptureAccess()), accessibility: \(AXIsProcessTrusted())")
let element = AXUIElementCreateApplication(app.processIdentifier)
guard let before = shootWithShortcut() else { fail("the shortcut does not work at all") }
print("      before looking for updates: \(before)")

// The way people do it, from the menu of the icon.
guard let bar = attribute(element, "AXExtrasMenuBar"), let icon = find("ClipDrawer", in: bar as! AXUIElement)
    ?? windows().first(where: { $0.frame.minY < 5 && $0.frame.height < 60 && $0.frame.width < 100 })?.frame else { fail("no icon in the menu bar") }
let point = CGPoint(x: icon.midX, y: icon.midY)
mouse(.mouseMoved, point, .left); pause(0.3)
mouse(.rightMouseDown, point, .right); pause(0.1)
mouse(.rightMouseUp, point, .right); pause(1)
shoot("menu")
var item: CGRect?
wait(5) { item = find("检查更新", in: element); return item != nil }
guard let item else { fail("no menu item; windows \(windows())") }
mouse(.mouseMoved, CGPoint(x: item.midX, y: item.midY), .left); pause(0.3)
mouse(.leftMouseDown, CGPoint(x: item.midX, y: item.midY), .left); pause(0.05)
mouse(.leftMouseUp, CGPoint(x: item.midX, y: item.midY), .left)

let start = Date()
// An open menu gets the keys itself, in every app, so the shortcut counts from when it is gone.
let menuLevel = NSWindow.Level.popUpMenu.rawValue
guard wait(5, until: { !windows().contains { $0.layer == menuLevel } }) else { fail("the menu stays open") }
print("      the menu was gone after \(Date().timeIntervalSince(start)) s")
pause(0.2)
var missed = 0
/// What the app is doing instead.
func sample() {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    let report = shots.appendingPathComponent("update-capture-sample.txt")
    task.arguments = ["\(app.processIdentifier)", "1", "-file", report.path]
    try? task.run()
    task.waitUntilExit()
    let text = (try? String(contentsOf: report, encoding: .utf8)) ?? ""
    print((text.range(of: "Call graph:").map { text[$0.lowerBound...] } ?? "").components(separatedBy: "\n").prefix(50).joined(separator: "\n"))
}
while Date().timeIntervalSince(start) < slow + 8 {
    let at = Date().timeIntervalSince(start), took = shootWithShortcut()
    if took == nil { missed += 1; if missed == 1 { sample() } }
    print("      \(String(format: "%.1f", at)) s after the click: \(took.map { String(format: "%.2f s", $0) } ?? "nothing")  windows \(windows().map { "\(Int($0.frame.width))x\(Int($0.frame.height))@\($0.layer)" })")
    pause(0.3)
}
guard missed == 0 else { fail("the shortcut did nothing \(missed) times") }
app.terminate()
print("ok    screenshots work while the app looks for updates and after it")
