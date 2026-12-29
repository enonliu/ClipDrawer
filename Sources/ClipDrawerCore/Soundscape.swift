import Foundation

public enum Sound: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case rain, waves, stream, wind, fire, crickets, white, pink, brown

    /// How long the recording is before it repeats. nil for the noises, which are generated.
    public var loop: TimeInterval? {
        switch self {
        case .rain: return 66
        case .waves, .wind, .fire: return 80
        case .stream: return 70
        case .crickets: return 60
        case .white, .pink, .brown: return nil
        }
    }
}

public enum SoundScene: String, CaseIterable, Codable, Sendable {
    case focus, cozy
    /// Under the name it was first stored with.
    case rest = "sleep"

    public var levels: [Sound: Double] {
        switch self {
        case .focus: return [.rain: 0.35, .brown: 0.55]
        case .cozy: return [.rain: 0.45, .fire: 0.6]
        case .rest: return [.waves: 0.55, .crickets: 0.35]
        }
    }
}

/// A mix that somebody has put together and named.
public struct SoundMix: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var levels: [Sound: Double]
}

/// Which sounds play and how loud.
///
/// A scene always starts with its own levels. Changes last until something else is chosen, unless they are saved as a mix.
public struct Soundscape: Codable, Equatable, Sendable {
    public enum Choice: Codable, Hashable, Sendable {
        case scene(SoundScene), mix(UUID)
    }

    public private(set) var choice = Choice.scene(.focus)
    public private(set) var levels = SoundScene.focus.levels
    public private(set) var mixes: [SoundMix] = []
    public var volume = 0.8
    /// Whether the sounds start and stop with the work on the timer.
    public var followsTimer = true
    /// The level a sound had before it was switched off.
    private var before: [Sound: Double] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey { case choice, levels, mixes, volume, followsTimer, before }

    /// Version 0.8.0 kept every change to a scene. Of that, only the volume counts now.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        volume = try values.decodeIfPresent(Double.self, forKey: .volume) ?? volume
        guard let choice = try values.decodeIfPresent(Choice.self, forKey: .choice) else { return }
        self.choice = choice
        levels = try values.decode([Sound: Double].self, forKey: .levels)
        mixes = try values.decode([SoundMix].self, forKey: .mixes)
        followsTimer = try values.decode(Bool.self, forKey: .followsTimer)
        before = try values.decode([Sound: Double].self, forKey: .before)
    }

    /// The mix that is chosen, if it is not a scene.
    public var mix: SoundMix? { mixes.first { choice == .mix($0.id) } }
    /// Whether the levels differ from those of the scene or the mix that is chosen.
    public var isChanged: Bool { levels != original }
    public func level(_ sound: Sound) -> Double { levels[sound] ?? 0 }

    private var original: [Sound: Double] {
        if case .scene(let scene) = choice { return scene.levels }
        return mix?.levels ?? [:]
    }

    public mutating func choose(_ choice: Choice) {
        if case .mix(let id) = choice, !mixes.contains(where: { $0.id == id }) { return }
        self.choice = choice
        reset()
    }

    public mutating func set(_ sound: Sound, to level: Double) {
        let level = min(max(level, 0), 1)
        levels[sound] = level > 0 ? level : nil
        if level > 0 { before[sound] = level }
    }

    public mutating func toggle(_ sound: Sound) {
        let level = level(sound)
        if level > 0 { before[sound] = level }
        set(sound, to: level > 0 ? 0 : before[sound] ?? 0.5)
    }

    public mutating func reset() { levels = original }

    // MARK: Mixes

    /// Keeps the levels as a new mix, and chooses it.
    @discardableResult
    public mutating func save(as name: String) -> UUID {
        let mix = SoundMix(id: UUID(), name: name, levels: levels)
        mixes.append(mix)
        choice = .mix(mix.id)
        return mix.id
    }

    /// Keeps the levels in the mix that is chosen.
    public mutating func update() {
        guard let index = mixes.firstIndex(where: { choice == .mix($0.id) }) else { return }
        mixes[index].levels = levels
    }

    public mutating func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = mixes.firstIndex(where: { $0.id == id }) else { return }
        mixes[index].name = name
    }

    /// What plays goes on as a change to the first scene, so a mix deleted by mistake can be saved again.
    public mutating func delete(_ id: UUID) {
        mixes.removeAll { $0.id == id }
        if choice == .mix(id) { choice = .scene(.focus) }
    }

    /// Loudness is heard roughly as the square of the gain, so the lower half of a slider stays useful.
    public static func gain(_ level: Double) -> Float { Float(level * level) }
}
