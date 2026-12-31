import AppKit
import ClipDrawerCore
import ClipDrawerUI

/// The CPU and the memory that a running timer takes, first with the Focus page open and then with the drawer closed.
/// CPU is in percent of one core, for this process and for WindowServer, which draws for every app on this Mac.
@MainActor
func measureFocus() async throws -> Bool {
    let suite = "clipdrawer.focus.\(UUID().uuidString)", folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let pasteboard = NSPasteboard(name: .init(suite))
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
        pasteboard.releaseGlobally()
    }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder, pasteboard: pasteboard)
    let controller = DrawerController(model: model)
    guard let screen = NSScreen.main else { return false }
    for number in 1...30 { model.addTodo("to-do \(number)", to: .today) }

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func own() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }
    func server() -> Double {
        let ps = Process(), output = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-Ao", "time=,comm="]
        ps.standardOutput = output
        try? ps.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let line = text.split(separator: "\n").first(where: { $0.hasSuffix("/WindowServer") }) else { return .nan }
        return line.split(separator: " ")[0].split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? .nan) }
    }
    func sample(_ step: String, _ seconds: Double) async {
        let before = (own(), server(), Date())
        await pause(seconds)
        let time = Date().timeIntervalSince(before.2)
        print(String(format: "%@: CPU %.2f %%, WindowServer %.1f %%, memory %.1f MB", step, (own() - before.0) / time * 100,
                     (server() - before.1) / time * 100, footprint()))
    }
    setbuf(stdout, nil)
    await pause(3)
    await sample("nothing going on", 5)
    controller.state.page = .focus
    controller.open(on: screen)
    await pause(3)
    await sample("Focus page, timer stopped", 5)
    model.focus.start(for: model.todos[0].id)
    await pause(3)
    await sample("Focus page, timer running", 20)
    controller.close()
    // The views go 10 seconds after closing.
    await pause(15)
    await sample("drawer closed, timer running", 10)
    model.focus.pause()
    await pause(3)
    await sample("drawer closed, timer paused", 5)
    return true
}
