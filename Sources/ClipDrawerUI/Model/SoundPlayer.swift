import AVFoundation
import ClipDrawerCore

/// Plays a mix of sounds without a gap. Recordings are read from disk a little at a time and noises are
/// generated, so nothing long is ever in memory, and while it is silent it holds no audio engine at all.
@MainActor
final class SoundPlayer {
    /// The recordings of the app. They are CC0; docs/sounds.md says where they come from.
    nonisolated static let recordings = Bundle.main.resourceURL?.appendingPathComponent("Sounds", isDirectory: true)

    /// A recording that could not be played, once for each.
    var onFailure: (Sound) -> Void = { _ in }
    /// Nothing at all can be played, for example because there is no sound output.
    var onSilence: () -> Void = {}

    private let folder: URL?
    private var engine: AVAudioEngine?
    private var mixer: AVAudioMixerNode?
    private var voices: [Sound: Voice] = [:]
    private var failed: Set<Sound> = []
    private var wanted: [Sound: Float] = [:]
    private var volume: Float = 0
    private var isPlaying = false
    private var fading: Timer?
    private var observer: Any?

    private let begin: (AVAudioEngine) throws -> Void

    init(folder: URL? = SoundPlayer.recordings, begin: @escaping (AVAudioEngine) throws -> Void = { try $0.start() }) {
        self.folder = folder
        self.begin = begin
    }

    var isIdle: Bool { engine == nil }

    /// `gains` leaves out what is silent.
    func play(_ gains: [Sound: Float], volume: Float) {
        wanted = gains
        self.volume = volume
        isPlaying = true
        if engine == nil, !gains.isEmpty { startEngine() }
        guard engine != nil || gains.isEmpty else {
            isPlaying = false
            onSilence()
            return
        }
        addVoices()
        fade()
    }

    /// Fades out, then lets go of everything.
    func stop() {
        isPlaying = false
        fade()
    }

    // MARK: Engine

    private func startEngine() {
        let engine = AVAudioEngine(), mixer = AVAudioMixerNode()
        // Nine sounds at once may add up to more than the output can take.
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        engine.attach(mixer)
        engine.attach(limiter)
        engine.connect(mixer, to: limiter, format: Self.format)
        engine.connect(limiter, to: engine.mainMixerNode, format: Self.format)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, 7, 0)
        mixer.outputVolume = 0
        do { try begin(engine) } catch {
            NSLog("The sounds did not start: %@", error.localizedDescription)
            return
        }
        self.engine = engine
        self.mixer = mixer
        // Sent when headphones come or go. The engine has stopped by then.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restart() }
            }
    }

    private func restart() {
        guard engine != nil else { return }
        release()
        guard isPlaying else { return }
        startEngine()
        if engine != nil { return play(wanted, volume: volume) }
        // The other output may need a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, isPlaying, engine == nil else { return }
            play(wanted, volume: volume)
        }
    }

    private func release() {
        fading?.invalidate()
        fading = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        voices.values.forEach { $0.stop() }
        voices = [:]
        engine?.stop()
        engine = nil
        mixer = nil
    }

    private func addVoices() {
        guard let engine, let mixer else { return }
        for sound in wanted.keys where voices[sound] == nil && !failed.contains(sound) {
            guard let voice = Voice(sound, folder: folder) else {
                failed.insert(sound)
                onFailure(sound)
                continue
            }
            engine.attach(voice.node)
            engine.connect(voice.node, to: mixer, format: voice.format)
            voice.volume = 0
            voice.start()
            voices[sound] = voice
        }
    }

    // MARK: Fading

    private func fade() {
        guard engine != nil, fading == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeStep() }
        }
        RunLoop.main.add(timer, forMode: .common)
        fading = timer
    }

    private func fadeStep() {
        guard let engine, let mixer else { return }
        var isDone = true
        func step(_ now: Float, to target: Float, per: Float) -> Float {
            if abs(target - now) <= per { return target }
            isDone = false
            return now + (target > now ? per : -per)
        }
        mixer.outputVolume = step(mixer.outputVolume, to: isPlaying ? volume : 0, per: 1.0 / 30)
        for (sound, voice) in voices {
            voice.volume = step(voice.volume, to: wanted[sound] ?? 0, per: 1.0 / 15)
            if isPlaying, wanted[sound] == nil, voice.volume < 0.001 {
                voice.stop()
                engine.detach(voice.node)
                voices[sound] = nil
            }
        }
        guard isDone else { return }
        fading?.invalidate()
        fading = nil
        // An empty mix needs no engine either.
        if !isPlaying || voices.isEmpty { release() }
    }

    /// The rate of the recordings, and of most outputs, so that they need not be converted.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
}

/// One sound in the mix.
@MainActor
private final class Voice {
    let node: AVAudioNode & AVAudioMixing
    let format: AVAudioFormat
    private let recording: Recording?

    init?(_ sound: Sound, folder: URL?) {
        if let loop = sound.loop {
            guard let url = folder?.appendingPathComponent("\(sound.rawValue).caf"),
                  let recording = Recording(url, loop: loop) else { return nil }
            self.recording = recording
            node = recording.player
            format = recording.file.processingFormat
        } else {
            recording = nil
            // What the filters of the noises are made for.
            format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
            node = NoiseSource.node(sound == .white ? .white : sound == .pink ? .pink : .brown, format: format)
        }
    }

    var volume: Float {
        get { node.volume }
        set { node.volume = newValue }
    }

    func start() { recording?.start() }
    func stop() { recording?.stop() }
}

/// A file that holds one loop and then its first half second again. Any stretch exactly one loop long therefore
/// joins up with itself, whatever silence the encoder has put at the ends.
final class Recording: @unchecked Sendable {
    static let lead = 0.2

    let player = AVAudioPlayerNode()
    let file: AVAudioFile
    private let first: AVAudioFramePosition
    private let count: AVAudioFrameCount
    private let lock = NSLock()
    private var isStopped = false

    init?(_ url: URL, loop: TimeInterval) {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let rate = file.processingFormat.sampleRate
        first = AVAudioFramePosition(Self.lead * rate)
        count = AVAudioFrameCount(loop * rate)
        guard file.length >= first + AVAudioFramePosition(count) else { return nil }
        self.file = file
    }

    func start() {
        // The next pass always waits behind the one that plays.
        schedule()
        schedule()
        player.play()
    }

    func stop() {
        lock.withLock { isStopped = true }
        player.stop()
    }

    private func schedule() {
        guard !lock.withLock({ isStopped }) else { return }
        player.scheduleSegment(file, startingFrame: first, frameCount: count, at: nil,
                               completionCallbackType: .dataConsumed) { [weak self] _ in
            // Not on the player's own queue, which `stop` waits for.
            DispatchQueue.global(qos: .userInitiated).async { self?.schedule() }
        }
    }
}

private enum NoiseSource {
    static func node(_ color: Noise.Color, format: AVAudioFormat) -> AVAudioSourceNode {
        let channels = Channels(color, count: Int(format.channelCount))
        return AVAudioSourceNode(format: format) { _, _, frames, buffers in
            for (channel, buffer) in UnsafeMutableAudioBufferListPointer(buffers).enumerated() where channel < channels.count {
                guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<Int(frames) { samples[i] = channels.noise[channel].next() }
            }
            return noErr
        }
    }

    /// Only the audio thread touches it. A pointer, so that filling it never copies an array.
    private final class Channels: @unchecked Sendable {
        let noise: UnsafeMutablePointer<Noise>
        let count: Int

        init(_ color: Noise.Color, count: Int) {
            self.count = count
            noise = .allocate(capacity: count)
            for i in 0..<count { (noise + i).initialize(to: Noise(color, seed: UInt32(i + 1) &* 2_654_435_769)) }
        }

        deinit {
            noise.deinitialize(count: count)
            noise.deallocate()
        }
    }
}
