import AppKit
import ClipDrawerCore

/// The focus timer and its sounds. It lives as long as the app, as both go on while the drawer is closed.
@MainActor
public final class FocusModel: ObservableObject {
    @Published public private(set) var timer: FocusTimer
    @Published public private(set) var sounds: Soundscape
    /// Sounds started without a round. They go on whatever the timer does, until they are stopped by hand.
    @Published private var playsOnItsOwn = false
    /// Sounds started during a round, whichever button was used. They pause with the timer and end with the round.
    @Published private var playsForThisRound = false
    /// Whether to ask, because a round has just begun in silence. The timer never starts a sound by itself.
    @Published public private(set) var offersSounds = false
    /// How many phases have ended by themselves.
    @Published private(set) var phasesEnded = 0
    /// Whether the round that ended last took its sounds with it.
    private(set) var soundsEnded = false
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
    public var isPlaying: Bool { (playsOnItsOwn || playsForThisRound && isWorking) && !sounds.levels.isEmpty }
    public var isWorking: Bool { timer.isRunning && timer.phase == .focus }

    /// "24:59"
    static func clock(_ seconds: Int) -> String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }

    // MARK: Timer

    public func start() {
        let isNew = timer.isUntouched && timer.phase == .focus
        timer.start(at: clock())
        update()
        if isNew, !isPlaying, !sounds.levels.isEmpty { offersSounds = true }
    }

    public func pause() { timer.pause(at: clock()); update() }
    public func skip() { endRound(); timer.skip(at: clock()); update() }
    public func add(minutes: Int) { timer.add(TimeInterval(minutes * 60), at: clock()); update() }

    /// Starts a round for a to-do, also during a break.
    public func start(for id: UUID) {
        todo = id
        if timer.phase != .focus { timer.skip(at: clock()) }
        start()
    }

    /// The button of a to-do and the one below the time work the same timer.
    public func toggle(for id: UUID) {
        if todo == id, isWorking { pause() } else { start(for: id) }
    }

    private func endRound() {
        soundsEnded = playsForThisRound && !playsOnItsOwn && !sounds.levels.isEmpty
        playsForThisRound = false
        offersSounds = false
    }

    func tick() {
        let today = Day.string(clock())
        if let ended = timer.finishIfOver(at: clock(), today: today) {
            defaults.set(timer.rounds(on: today), forKey: "focusRounds")
            defaults.set(today, forKey: "focusDay")
            endRound()
            update()
            phasesEnded += 1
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
        if !isWorking { offersSounds = false }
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

    /// Until the round is over, or without one until it is stopped by hand.
    public func play() {
        guard !sounds.levels.isEmpty else { return }
        if isWorking { playsForThisRound = true } else { playsOnItsOwn = true }
        offersSounds = false
        mix()
    }

    public func dismissOffer() { offersSounds = false }

    public func stop() {
        playsOnItsOwn = false
        playsForThisRound = false
        mix()
    }

    public func choose(_ choice: Soundscape.Choice) { change { $0.choose(choice) } }
    /// A sound that is turned up is meant to be heard.
    public func set(_ sound: Sound, to level: Double) { adjust(sound) { $0.set(sound, to: level) } }
    public func toggle(_ sound: Sound) { adjust(sound) { $0.toggle(sound) } }
    public func resetSounds() { change { $0.reset() } }
    public func setVolume(_ volume: Double) { change { $0.volume = min(max(volume, 0), 1) } }

    @discardableResult
    public func saveMix(as name: String) -> UUID {
        var new = sounds
        let id = new.save(as: name)
        change { $0 = new }
        return id
    }

    public func updateMix() { change { $0.update() } }
    public func renameMix(_ id: UUID, to name: String) { change { $0.rename(id, to: name) } }
    public func deleteMix(_ id: UUID) { change { $0.delete(id) } }

    private func adjust(_ sound: Sound, _ adjustment: (inout Soundscape) -> Void) {
        change(adjustment)
        if sounds.levels.isEmpty {
            playsOnItsOwn = false
            playsForThisRound = false
        } else if sounds.level(sound) > 0, !isPlaying {
            play()
        }
    }

    private func change(_ change: (inout Soundscape) -> Void) {
        var new = sounds
        change(&new)
        guard new != sounds else { return }
        sounds = new
        defaults.set(try? JSONEncoder().encode(new), forKey: "focusSounds")
        mix()
    }

    private func mix() {
        if isPlaying {
            player.play(sounds.levels.mapValues(Soundscape.gain), volume: Soundscape.gain(sounds.volume))
        } else {
            player.stop()
        }
    }
}
