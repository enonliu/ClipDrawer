import AppKit
import ClipDrawerCore
import ClipDrawerUI

/// CPU of this process, and of WindowServer that draws for it, in percent of one core.
@MainActor
func measureCPU() async throws -> Bool {
    let suite = "clipdrawer.cpu.\(UUID().uuidString)", folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let pasteboard = NSPasteboard(name: .init(suite))
    defer { try? FileManager.default.removeItem(at: folder); UserDefaults().removePersistentDomain(forName: suite); pasteboard.releaseGlobally() }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder, pasteboard: pasteboard)
    let controller = DrawerController(model: model), focus = model.focus
    guard let screen = NSScreen.main else { return false }
    model.addTodo("sample", to: .today)
    func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func own() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    func server() -> Double {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-Ao", "time=,comm="]; p.standardOutput = pipe
        try? p.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let line = text.split(separator: "\n").first(where: { $0.hasSuffix("/WindowServer") }) else { return .nan }
        return line.split(separator: " ")[0].split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? .nan) }
    }
    func sample(_ name: String, _ seconds: Double) async {
        let s0 = server(), c0 = own(), t0 = Date()
        await pause(seconds)
        let t = Date().timeIntervalSince(t0), c = own() - c0, s = server() - s0
        print(String(format: "%@: process %.2f %%, WindowServer %.1f %% (playing %@, working %@, %.0f s)", name, c / t * 100, s / t * 100,
                     "\(focus.isPlaying)", "\(focus.isWorking)", t)); fflush(stdout)
    }
    await pause(3)
    await sample("idle, closed", 10)
    focus.setVolume(0.02)
    for sound in Sound.allCases { focus.set(sound, to: 0) }
    for sound in [Sound.rain, .fire, .crickets] { focus.set(sound, to: 0.5) }
    focus.start(for: model.todos[0].id)
    if !focus.isPlaying { focus.play() }
    controller.state.page = .focus
    controller.open(on: screen)
    await pause(8)
    await sample("Focus page open, round and 3 sounds", 30)
    controller.close()
    await pause(14)
    await sample("same, drawer closed", 30)
    if let missing = focus.missing { print("missing \(missing)") }
    focus.stop(); focus.pause()
    return true
}

@MainActor
func measureOpen() async throws -> Bool {
    let suite = "clipdrawer.open.\(UUID().uuidString)", folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer { try? FileManager.default.removeItem(at: folder); UserDefaults().removePersistentDomain(forName: suite) }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder, pasteboard: NSPasteboard(name: .init(suite)))
    let controller = DrawerController(model: model), focus = model.focus
    guard let screen = NSScreen.main else { return false }
    model.addTodo("sample", to: .today)
    func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func say(_ n: String) { print(String(format: "%@: %.1f MB", n, footprint())); fflush(stdout) }
    focus.setVolume(0.02)
    for sound in Sound.allCases { focus.set(sound, to: 0) }
    await pause(2); say("closed")
    controller.state.page = .clipboard; controller.open(on: screen); await pause(5); say("clipboard page")
    controller.state.page = .focus; await pause(5); say("focus page, nothing on")
    for sound in Sound.allCases { focus.set(sound, to: 0.5) }
    await pause(5); say("nine sounds playing")
    focus.start(for: model.todos[0].id); await pause(6); say("and a round for a to-do")
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap"); p.arguments = ["\(getpid())"]
    let out = URL(fileURLWithPath: CommandLine.arguments.last!); FileManager.default.createFile(atPath: out.path, contents: nil)
    p.standardOutput = try FileHandle(forWritingTo: out); p.standardError = FileHandle.nullDevice; try p.run()
    while p.isRunning { await pause(0.2) }
    focus.stop(); await pause(4); say("sounds off, round goes on")
    focus.pause(); await pause(4); say("paused")
    controller.close(); await pause(14); say("closed again")
    return true
}
