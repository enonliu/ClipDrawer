import Foundation

/// A pomodoro timer: 25 minutes of focus, then a break, a longer one after every fourth round.
///
/// It remembers when the phase ends instead of counting seconds, so it is still right after the Mac has slept.
public struct FocusTimer: Equatable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case focus, shortBreak, longBreak

        public var length: TimeInterval {
            switch self {
            case .focus: return 25 * 60
            case .shortBreak: return 5 * 60
            case .longBreak: return 15 * 60
            }
        }
    }

    public static let roundsBeforeLongBreak = 4
    static let shortest: TimeInterval = 60, longest: TimeInterval = 90 * 60

    public private(set) var phase = Phase.focus
    /// The length of this phase, with the minutes added to it or taken off.
    public private(set) var total = Phase.focus.length
    private var endsAt: Date?
    /// What was left when it was last stopped. Not used while it runs.
    private var left = Phase.focus.length
    private var rounds: Int
    private var day: String

    public init(rounds: Int = 0, day: String = "") {
        self.rounds = rounds
        self.day = day
    }

    /// What is needed to go on after the app was closed. The rounds are kept separately.
    public struct Saved: Codable, Equatable, Sendable {
        let phase: Phase
        let total: TimeInterval
        let left: TimeInterval
        let endsAt: Date?
    }

    /// nil when there is nothing to go on with.
    public var saved: Saved? {
        phase == .focus && isUntouched && total == phase.length ? nil : Saved(phase: phase, total: total, left: left, endsAt: endsAt)
    }

    /// Time that was running went on while the app was closed. If it ended only just now, `finishIfOver` handles it as usual.
    /// If that was longer ago, nobody can tell whether the round was finished, so the timer is as good as new.
    public mutating func resume(_ saved: Saved, at now: Date) {
        guard (Self.shortest...Self.longest).contains(saved.total), (0...saved.total).contains(saved.left) else { return }
        if let end = saved.endsAt, end < now - Self.grace || end > now + saved.total { return }
        (phase, total, left, endsAt) = (saved.phase, saved.total, saved.left, saved.endsAt)
    }

    /// Long enough to install an update or to restart the Mac.
    static let grace: TimeInterval = 5 * 60

    public var isRunning: Bool { endsAt != nil }
    /// True before the first start of a phase, so that the button can say “Start” and not “Resume”.
    public var isUntouched: Bool { endsAt == nil && left == total }

    public func remaining(at now: Date) -> TimeInterval {
        endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? left
    }

    /// Rounds finished on the given day, "2026-12-28".
    public func rounds(on today: String) -> Int { day == today ? rounds : 0 }

    public mutating func start(at now: Date) {
        guard endsAt == nil else { return }
        endsAt = now + left
    }

    public mutating func pause(at now: Date) {
        left = remaining(at: now)
        endsAt = nil
    }

    public mutating func add(_ seconds: TimeInterval, at now: Date) {
        let untouched = isUntouched
        let new = min(max(remaining(at: now) + seconds, Self.shortest), Self.longest)
        left = new
        if endsAt != nil { endsAt = now + new }
        total = untouched ? new : max(total, new)
    }

    /// Goes to the next phase without counting the round.
    public mutating func skip(at now: Date) {
        if phase == .focus { begin(.shortBreak, at: now) } else { begin(.focus, at: nil) }
    }

    /// Goes to the next phase if this one is over, and returns the phase that ended.
    /// The break starts by itself. The next round waits for a click, as nobody may be there.
    public mutating func finishIfOver(at now: Date, today: String) -> Phase? {
        guard let endsAt, endsAt <= now else { return nil }
        let ended = phase
        if ended == .focus {
            rounds = rounds(on: today) + 1
            day = today
            begin(rounds % Self.roundsBeforeLongBreak == 0 ? .longBreak : .shortBreak, at: now)
        } else {
            begin(.focus, at: nil)
        }
        return ended
    }

    private mutating func begin(_ next: Phase, at start: Date?) {
        phase = next
        total = next.length
        left = next.length
        endsAt = start.map { $0 + next.length }
    }
}
