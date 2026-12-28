/// Endless noise for one channel, at the loudness of the recordings. It is called on the audio thread,
/// so it must not allocate or wait.
public struct Noise {
    public enum Color: Sendable { case white, pink, brown }

    private let color: Color
    private var random: UInt32
    private var a: Float = 0, b: Float = 0, c: Float = 0

    public init(_ color: Color, seed: UInt32) {
        self.color = color
        random = max(seed, 1)
    }

    public mutating func next() -> Float {
        random ^= random << 13
        random ^= random >> 17
        random ^= random << 5
        let white = Float(random) / Float(UInt32.max) * 2 - 1
        switch color {
        case .white:
            a += 0.8 * (white - a)
            return a * 0.191
        case .pink:
            // Paul Kellet's filter: three low-passes that together fall by 3 dB an octave.
            a = 0.99765 * a + white * 0.099046
            b = 0.963 * b + white * 0.2965164
            c = 0.57 * c + white * 1.0526913
            return (a + b + c + white * 0.1848) * 0.0528
        case .brown:
            a = (a + 0.02 * white) / 1.02
            // Takes out what is too low to hear, which would only move the speaker.
            b += 0.0036 * (a - b)
            return (a - b) * 1.715
        }
    }
}
