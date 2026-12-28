import AppKit
import ClipDrawerCore

/// The focus timer and its sounds. It lives as long as the app, as both go on while the drawer is closed.
@MainActor
public final class FocusModel: ObservableObject {
    @Published public private(set) var timer: FocusTimer
    @Published public private(set) var sounds: Soundscape
    /// Whole seconds left, so that views change once a second.
    @Published public private(set) var secondsLeft = 0
    /// The to-do being worked on.
    @Published public var todo: UUID?
    /// A sound that could not be played.
    @Published public private(set) var missing: Sound?

    /// Called with the to-do that was worked on when a round is over.
    var roundFinished: (UUID) -> Void = { _ in }
    /// Called with the phase that has just ended by itself.
    var phaseEnded: (FocusTimer.Phase) -> Void = { _ in NSSound(named: "Glass")?.play() }

    private let defaults: UserDefaults
    private let player: SoundPlayer
    private let clock: () -> Date
    private var ticking: Timer?
    private var wakes: Any?
    /// Runs while a change to the mix can be heard although nobody is working.
    private var preview: Timer?

    init(defaults: UserDefaults = .standard, player: SoundPlayer? = nil, clock: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.player = player ?? SoundPlayer()
        self.clock = clock
        timer = FocusTimer(rounds: defaults.integer(forKey: "focusRounds"), day: defaults.string(forKey: "focusDay") ?? "")
        sounds = defaults.data(forKey: "focusSounds").flatMap { try? JSONDecoder().decode(Soundscape.self, from: $0) } ?? Soundscape()
        self.player.onFailure = { [weak self] in self?.missing = $0 }
        update()
        wakes = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
    }

    deinit { if let wakes { NSWorkspace.shared.notificationCenter.removeObserver(wakes) } }

    public var roundsToday: Int { timer.rounds(on: Day.string(clock())) }
    /// When the phase ends, or would if it went on now.
    public var endsAt: Date { clock() + timer.remaining(at: clock()) }
    /// Sounds belong to the work. They stop for a break, which also lets the Mac go to sleep.
    public var isPlaying: Bool { isWorking && !sounds.isMuted }

    public var isWorking: Bool { timer.isRunning && timer.phase == .focus }

    /// "24:59"
    static func clock(_ seconds: Int) -> String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }

    // MARK: Timer

    public func start() { timer.start(at: clock()); update() }
    public func pause() { timer.pause(at: clock()); update() }
    public func skip() { timer.skip(at: clock()); update() }
    public func add(minutes: Int) { timer.add(TimeInterval(minutes * 60), at: clock()); update() }

    /// Starts a round for a to-do, also during a break.
    public func start(for id: UUID) {
        todo = id
        if timer.phase != .focus { timer.skip(at: clock()) }
        start()
    }

    func tick() {
        let today = Day.string(clock())
        if let ended = timer.finishIfOver(at: clock(), today: today) {
            defaults.set(timer.rounds(on: today), forKey: "focusRounds")
            defaults.set(today, forKey: "focusDay")
            update()
            if ended == .focus, let todo { roundFinished(todo) }
            phaseEnded(ended)
        } else {
            showTime()
        }
    }

    private func showTime() {
        let seconds = Int(timer.remaining(at: clock()).rounded(.up))
        if seconds != secondsLeft { secondsLeft = seconds }
    }

    private func update() {
        showTime()
        if timer.isRunning, ticking == nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 0.1
            // Also while a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            ticking = timer
        } else if !timer.isRunning {
            ticking?.invalidate()
            ticking = nil
        }
        mix()
    }

    // MARK: Sounds

    public func choose(_ scene: SoundScene) { change { $0.scene = scene } }
    public func set(_ sound: Sound, to level: Double) { change { $0.set(sound, to: level) } }
    public func toggle(_ sound: Sound) { change { $0.toggle(sound) } }
    public func resetScene() { change { $0.reset() } }
    public func setVolume(_ volume: Double) { change { $0.volume = min(max(volume, 0), 1); $0.isMuted = false } }
    public func toggleMute() { change { $0.isMuted.toggle() } }

    private func change(_ change: (inout Soundscape) -> Void) {
        var new = sounds
        change(&new)
        guard new != sounds else { return }
        sounds = new
        defaults.set(try? JSONEncoder().encode(new), forKey: "focusSounds")
        preview?.invalidate()
        preview = isWorking ? nil : Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.preview = nil
                self?.mix()
            }
        }
        mix()
    }

    private func mix() {
        if isPlaying || preview != nil && !sounds.isMuted {
            player.play(sounds.levels.mapValues(Soundscape.gain), volume: Soundscape.gain(sounds.volume))
        } else {
            player.stop()
        }
    }
}
