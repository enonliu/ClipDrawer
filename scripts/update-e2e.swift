// Presses the buttons of an update. Used by scripts/update-e2e.sh:
//   drive <app> updated <new version> <folder for screenshots>
//   drive <app> nothing <older version that is published> <folder for screenshots>
//   drive <app> refused <name of the case> <folder for screenshots>
import AppKit
import ApplicationServices

setbuf(stdout, nil)
let appURL = URL(fileURLWithPath: CommandLine.arguments[1])
/// LANGUAGE=en uses the English interface. The names below are the Chinese ones, and this gives those on screen.
let isEnglish = ProcessInfo.processInfo.environment["LANGUAGE"] == "en"
let englishNames = [
    "检查更新…": "Check for Updates…", "安装更新": "Install Update", "安装并重启应用": "Install and Relaunch",
]
func named(_ text: String) -> String { isEnglish ? englishNames[text] ?? text : text }

let expected = CommandLine.arguments[2], detail = CommandLine.arguments[3]
let shots = URL(fileURLWithPath: CommandLine.arguments[4])
let bundleID = Bundle(url: appURL)!.bundleIdentifier!
guard bundleID.hasSuffix(".test") else { fatalError("Only for the test build.") }

func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
    return done()
}

func shoot(_ name: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", shots.appendingPathComponent("update-\(detail)-\(name).png").path]
    try? task.run()
    task.waitUntilExit()
}

func running() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) }

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

/// Every element of the app with one of its texts.
func elements() -> [(AXUIElement, String)] {
    var found: [(AXUIElement, String)] = []
    func visit(_ element: AXUIElement, _ depth: Int) {
        for name in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
            if let text = attribute(element, name) as? String, !text.isEmpty { found.append((element, text)) }
        }
        guard depth < 25 else { return }
        for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { visit(child, depth + 1) }
    }
    for app in running() {
        for window in attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            visit(window, 0)
        }
    }
    return found
}

func fail(_ what: String) -> Never {
    shoot("fail")
    print("FAIL  \(detail): \(what). On screen: \(elements().map(\.1))")
    running().forEach { $0.forceTerminate() }
    exit(1)
}

func press(_ title: String, within seconds: Double) {
    var button: AXUIElement?
    guard wait(seconds, until: {
        button = elements().first { $0.1 == title && attribute($0.0, kAXRoleAttribute) as? String == kAXButtonRole }?.0
        return button != nil
    }), let button else { fail("no button \(title)") }
    shoot(title.replacingOccurrences(of: "…", with: ""))
    let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
    // A button that closes its window may not answer any more.
    if result != .success { print("      pressing \(title) returned \(result.rawValue)") }
}

/// Picks from the pop-up button that shows `current`.
func choose(_ item: String, insteadOf current: String) {
    func find(_ title: String, _ role: String) -> AXUIElement? {
        elements().first { $0.1 == title && attribute($0.0, kAXRoleAttribute) as? String == role }?.0
    }
    var popUp: AXUIElement?, choice: AXUIElement?
    guard wait(15, until: { popUp = find(current, kAXPopUpButtonRole); return popUp != nil }), let popUp else { fail("nothing shows \(current)") }
    // While the menu is open this may time out, although it worked.
    AXUIElementPerformAction(popUp, kAXPressAction as CFString)
    guard wait(10, until: { choice = find(item, kAXMenuItemRole); return choice != nil }), let choice else { fail("no choice \(item)") }
    AXUIElementPerformAction(choice, kAXPressAction as CFString)
}

func version() -> String? {
    NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
}

print("      accessibility: \(AXIsProcessTrusted())")
// Skips the questions of the first launch, and keeps the scheduled check from opening a window of its own.
let defaults = UserDefaults(suiteName: bundleID)!
defaults.removePersistentDomain(forName: bundleID)
defaults.set(appURL.deletingLastPathComponent().appendingPathComponent("ClipDrawer Test Data").path, forKey: "dataFolderPath")
defaults.set(Date(), forKey: "SULastCheckTime")
defaults.set(200, forKey: "historyLimit")
defaults.set([isEnglish ? "en" : "zh-Hans"], forKey: "AppleLanguages")
defaults.synchronize()

let old = version()
func open() {
    var opened = false
    NSWorkspace.shared.openApplication(at: appURL, configuration: .init()) { _, error in
        if let error { print("      \(error.localizedDescription)") }
        opened = true
    }
    _ = wait(20) { opened }
}
open()
guard wait(20, until: { running().count == 1 }) else { fail("the app did not start") }
let first = running()[0].processIdentifier
_ = wait(3) { false }
// Opening it again shows the settings.
open()
press(named("检查更新…"), within: 15)
if expected != "nothing" {
    // The notes of the version that was skipped too, but not of the one that is running.
    let shows = { (text: String) in elements().contains { $0.1.contains(text) } }
    guard wait(30, until: { shows("测试更新") }) else { fail("the window does not say what is new") }
    guard shows("跳过的版本") else { fail("the notes of the version in between are missing") }
    guard !elements().contains(where: { $0.1.contains("测试更新") && $0.1.components(separatedBy: "\n").contains("0.6.0") }) else { fail("the notes of this version are shown again") }
    press(named("安装更新"), within: 30)
}

if expected == "nothing" {
    let says = { elements().contains { $0.1.contains("比公开发布的 \(detail) 还新") } }
    guard wait(30, until: says) else { fail("nothing says that \(detail) is older") }
    shoot("result")
    // An alert would hold the menu, the drawer and screenshots until it is answered.
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let alerts = windows.filter {
        $0[kCGWindowOwnerPID as String] as? pid_t == first && $0[kCGWindowLayer as String] as? Int == NSWindow.Level.modalPanel.rawValue
    }
    guard alerts.isEmpty else { fail("the result is an alert that holds the app") }
    // The settings still react: the same button looks again.
    press(named("检查更新…"), within: 5)
    guard wait(30, until: says) else { fail("checking again says nothing") }
    print("ok    says that \(old ?? "?") is newer than \(detail), without holding the app")
} else if expected == "updated" {
    press(named("安装并重启应用"), within: 60)
    guard wait(60, until: { version() == detail && running().count == 1 && running()[0].processIdentifier != first })
    else { fail("still \(version() ?? "nothing"), \(running().count) running") }
    _ = wait(3) { false }
    guard running().count == 1 else { fail("the new version did not keep running") }
    shoot("done")
    guard UserDefaults(suiteName: bundleID)!.integer(forKey: "historyLimit") == 200 else { fail("the settings are gone") }
    // Set in Info.plist, and only macOS itself passes it on. docs/memory.md tells why it matters.
    let ps = Process(), output = Pipe()
    ps.executableURL = URL(fileURLWithPath: "/bin/ps")
    ps.arguments = ["-Eww", "-o", "command=", "-p", "\(running()[0].processIdentifier)"]
    ps.standardOutput = output
    try? ps.run()
    let environment = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    guard environment.contains("MallocLargeCache=0") else { fail("the new version was opened without its memory setting") }
    print("ok    updated from \(old ?? "?") to \(detail), and the settings are still there")

    // The other language, chosen in the settings, shows at once.
    let (system, other, button) = isEnglish ? ("Same as System", "简体中文", "检查更新…") : ("跟随系统", "English", "Check for Updates…")
    open()
    choose(other, insteadOf: system)
    guard wait(10, until: { elements().contains { $0.1 == button } }) else { fail("the settings did not change to \(other)") }
    shoot("language")
    print("ok    changed the language to \(other)")
} else {
    // Whatever Sparkle says, it must not offer to install and the app must stay as it is.
    let refusal = wait(30) { elements().contains { $0.1.contains("没有通过安全验证") } }
    shoot("refused")
    guard refusal else { fail("nothing says that the update was refused") }
    guard version() == old, !elements().contains(where: { $0.1 == "安装并重启应用" }) else { fail("a bad update was accepted") }
    print("ok    refused (\(detail)): \(elements().map(\.1).filter { $0.contains("验证") })")
}
running().forEach { $0.forceTerminate() }
_ = wait(10) { running().isEmpty }
