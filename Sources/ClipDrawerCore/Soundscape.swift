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

public enum SoundScene: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case focus, cozy, sleep

    public var levels: [Sound: Double] {
        switch self {
        case .focus: return [.rain: 0.35, .brown: 0.55]
        case .cozy: return [.rain: 0.45, .fire: 0.6]
        case .sleep: return [.waves: 0.55, .crickets: 0.35]
        }
    }
}

/// Which sounds play and how loud. Changes to a scene are kept with it until it is reset.
public struct Soundscape: Codable, Equatable, Sendable {
    public var scene = SoundScene.focus
    public var volume = 0.8
    public var isMuted = false
    private var changed: [SoundScene: [Sound: Double]] = [:]
    /// The level a sound had before it was switched off.
    private var before: [Sound: Double] = [:]

    public init() {}

    public var levels: [Sound: Double] { changed[scene] ?? scene.levels }
    public var isChanged: Bool { changed[scene] != nil }
    public func level(_ sound: Sound) -> Double { levels[sound] ?? 0 }

    public mutating func set(_ sound: Sound, to level: Double) {
        let level = min(max(level, 0), 1)
        var new = levels
        new[sound] = level > 0 ? level : nil
        if level > 0 { before[sound] = level }
        changed[scene] = new == scene.levels ? nil : new
    }

    public mutating func toggle(_ sound: Sound) {
        let level = level(sound)
        if level > 0 {
            set(sound, to: 0)
            before[sound] = level
        } else {
            set(sound, to: before[sound] ?? 0.5)
        }
    }

    public mutating func reset() { changed[scene] = nil }

    /// Loudness is heard roughly as the square of the gain, so the lower half of a slider stays useful.
    public static func gain(_ level: Double) -> Float { Float(level * level) }
}
