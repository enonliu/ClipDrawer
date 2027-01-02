import AVFoundation
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class FocusModelTests: XCTestCase {
    private static let sounds = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Sounds", isDirectory: true)
    private var suite = ""
    private var defaults: UserDefaults!
    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        suite = "clipdrawer.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws { UserDefaults().removePersistentDomain(forName: suite) }

    private func makeModel() -> FocusModel {
        let model = FocusModel(defaults: defaults, player: SoundPlayer(folder: Self.sounds), clock: { [unowned self] in now })
        model.setVolume(0)
        return model
    }

    func testARoundBeginsInSilenceAndOffersSoundsThatEndWithIt() {
        let model = makeModel()
        var ended: [FocusTimer.Phase] = []
        model.phaseEnded = { ended.append($0) }
        XCTAssertFalse(model.offersSounds)
        model.start()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.offersSounds)
        model.play()
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.offersSounds)
        model.pause()
        XCTAssertFalse(model.isPlaying)
        model.start()
        XCTAssertTrue(model.isPlaying, "they go on with the round")

        let first = UUID()
        var rounds: [UUID] = []
        model.todo = first
        model.roundFinished = { rounds.append($0) }
        now += 1500
        model.tick()
        XCTAssertEqual(ended, [.focus])
        XCTAssertEqual(rounds, [first])
        XCTAssertEqual(model.timer.phase, .shortBreak)
        XCTAssertEqual(model.secondsLeft, 300)
        XCTAssertFalse(model.isPlaying)
        // A to-do chosen during the break ends it.
        let todo = UUID()
        model.start(for: todo)
        XCTAssertEqual(model.todo, todo)
        XCTAssertEqual(model.timer.phase, .focus)
        XCTAssertFalse(model.isPlaying, "every round begins in silence")
        XCTAssertTrue(model.offersSounds)
        model.dismissOffer()
        now += 60
        model.pause()
        model.start()
        XCTAssertFalse(model.offersSounds, "a round that goes on does not ask again")
        model.pause()
    }

    func testSoundsStartedByHandAreStoppedByHand() {
        let model = makeModel()
        model.phaseEnded = { _ in }
        model.play()
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.timer.isRunning)
        model.start()
        XCTAssertFalse(model.offersSounds, "there is something to be heard already")
        now += 1500
        model.tick()
        XCTAssertEqual(model.timer.phase, .shortBreak)
        XCTAssertTrue(model.isPlaying, "also during the break")
        model.stop()
        XCTAssertFalse(model.isPlaying)
        model.skip()
        model.start()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.offersSounds)
        model.skip()
        XCTAssertFalse(model.offersSounds, "the round it was for is over")
    }

    /// Whichever button was used: the offer, the one of the sounds, or a tile.
    func testSoundsStartedDuringARoundEndWithIt() {
        let model = makeModel()
        model.phaseEnded = { _ in }
        model.start()
        model.play()
        now += 1500
        model.tick()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.soundsEnded)
        now += 300
        model.tick()
        model.start()
        model.set(.wind, to: 0.4)
        XCTAssertTrue(model.isPlaying)
        model.pause()
        XCTAssertFalse(model.isPlaying)
        model.start()
        XCTAssertTrue(model.isPlaying)
        model.skip()
        XCTAssertFalse(model.isPlaying)
    }

    func testTheButtonOfATodoPausesAndGoesOn() {
        let model = makeModel(), todo = UUID(), other = UUID()
        model.toggle(for: todo)
        XCTAssertTrue(model.isWorking)
        now += 600
        model.toggle(for: todo)
        XCTAssertFalse(model.timer.isRunning)
        model.toggle(for: todo)
        XCTAssertEqual(model.secondsLeft, 900)
        model.toggle(for: other)
        XCTAssertEqual(model.todo, other)
        XCTAssertTrue(model.isWorking)
        XCTAssertEqual(model.secondsLeft, 900, "the time goes on for another to-do")
        model.pause()
    }

    func testTurningASoundUpPlaysIt() {
        let model = makeModel()
        model.choose(.scene(.cozy))
        XCTAssertFalse(model.isPlaying)
        model.toggle(.rain)
        XCTAssertFalse(model.isPlaying, "switching one off does not")
        model.toggle(.wind)
        XCTAssertTrue(model.isPlaying)
        model.toggle(.wind)
        model.toggle(.fire)
        XCTAssertFalse(model.isPlaying, "nothing is left to play")
        model.choose(.scene(.focus))
        XCTAssertFalse(model.isPlaying)
        model.play()
        XCTAssertTrue(model.isPlaying)
        model.stop()
    }

    func testTheMixAndTheRoundsAreThereAfterARelaunch() {
        let model = makeModel()
        model.phaseEnded = { _ in }
        model.choose(.scene(.rest))
        model.set(.wind, to: 0.3)
        model.start()
        now += 1500
        model.tick()
        let again = FocusModel(defaults: defaults, player: SoundPlayer(folder: Self.sounds), clock: { [unowned self] in now })
        XCTAssertEqual(again.sounds, model.sounds)
        XCTAssertEqual(again.roundsToday, 1)
        XCTAssertEqual(again.timer.phase, .shortBreak)
        XCTAssertTrue(again.timer.isRunning, "the break goes on")
        again.pause()
        now += 86_400
        XCTAssertEqual(again.roundsToday, 0)
    }

    func testTheTimerGoesOnAfterARelaunch() {
        let model = makeModel(), todo = UUID()
        model.start(for: todo)
        now += 600
        let again = makeModel()
        var ended: [FocusTimer.Phase] = [], rounds: [UUID] = []
        again.phaseEnded = { ended.append($0) }
        again.roundFinished = { rounds.append($0) }
        XCTAssertTrue(again.isWorking)
        XCTAssertEqual(again.secondsLeft, 900)
        XCTAssertEqual(again.todo, todo)
        XCTAssertFalse(again.isPlaying)
        XCTAssertFalse(again.offersSounds, "nobody has just started it")
        now += 900
        again.tick()
        XCTAssertEqual(ended, [.focus])
        XCTAssertEqual(rounds, [todo])
        again.skip()
        XCTAssertNil(defaults.data(forKey: "focusTimer"), "nothing to go on with")
        model.pause()
    }

    func testOnlyTheTimeChangesEverySecond() {
        let model = makeModel()
        model.start()
        var changes = 0, seconds = 0
        let watching = [model.objectWillChange.sink { changes += 1 }, model.time.objectWillChange.sink { seconds += 1 }]
        for _ in 0..<8 {
            now += 0.25
            model.tick()
        }
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(seconds, 2)
        XCTAssertEqual(model.secondsLeft, 1498)
        watching.forEach { $0.cancel() }
        model.pause()
    }

    /// It wakes up once a second, so that has to be when the time shown changes.
    func testTheTimeChangesOnTheSecond() {
        for left in [1500, 1499.99, 1499.5, 1498.02, 1, 0.3, 0] as [TimeInterval] {
            let wait = FocusModel.untilNextSecond(left)
            XCTAssertGreaterThan(wait, 0)
            XCTAssertLessThanOrEqual(wait, 1.02)
            XCTAssertEqual(max(0, left - wait).rounded(.up), max(0, left.rounded(.up) - 1), "\(left)")
            XCTAssertEqual((left - wait + 0.02).rounded(.up), max(1, left.rounded(.up)), "\(left)")
        }
    }

    func testSoundsThatDoNotStartAreNotShownAsPlaying() {
        let player = SoundPlayer(folder: Self.sounds) { _ in throw CocoaError(.featureUnsupported) }
        let model = FocusModel(defaults: defaults, player: player, clock: { [unowned self] in now })
        var failures = 0
        model.soundsFailed = { failures += 1 }
        model.play()
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(failures, 1)
        XCTAssertTrue(player.isIdle)
        model.start()
        model.play()
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(failures, 2)
        XCTAssertTrue(model.timer.isRunning, "the round goes on")
        model.pause()
    }

    func testAMissingRecordingIsReported() throws {
        let player = SoundPlayer(folder: URL(fileURLWithPath: "/nowhere"))
        var missing: [Sound] = []
        player.onFailure = { missing.append($0) }
        player.play([.rain: 0.1, .white: 0.1], volume: 0)
        try XCTSkipIf(player.isIdle, "This Mac has no sound output.")
        player.play([.rain: 0.2], volume: 0)
        XCTAssertEqual(missing, [.rain])
    }

    func testNothingIsKeptOnceTheSoundHasFadedOut() async throws {
        let player = SoundPlayer(folder: Self.sounds)
        player.play([.rain: 0.1, .brown: 0.1], volume: 0.01)
        try XCTSkipIf(player.isIdle, "This Mac has no sound output.")
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(player.isIdle)
        player.stop()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertTrue(player.isIdle)
    }

    /// Plays every recording past its end, without a sound output, and compares both passes.
    func testRecordingsRepeatWithoutAGap() throws {
        for sound in Sound.allCases {
            guard let loop = sound.loop else { continue }
            let recording = try XCTUnwrap(Recording(Self.sounds.appendingPathComponent("\(sound.rawValue).caf"), loop: loop), sound.rawValue)
            let format = recording.file.processingFormat
            let engine = AVAudioEngine()
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            engine.attach(recording.player)
            engine.connect(recording.player, to: engine.mainMixerNode, format: format)
            try engine.start()
            recording.start()

            let end = Int(loop * format.sampleRate), compared = 8000
            var played: [Float] = []
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096))
            while played.count < end + compared {
                XCTAssertEqual(try engine.renderOffline(4096, to: buffer), .success)
                played += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            }
            recording.stop()
            engine.stop()

            // Only below 2 kHz: the high-frequency noise is decoded a little differently each time. What is below it
            // has to repeat to the sample.
            let first = lowPassed(played[..<compared]), second = lowPassed(played[end..<end + compared])
            var difference: Float = 0, energy: Float = 0
            // The filter needs a moment to settle.
            for i in 1000..<compared {
                difference += pow(second[i] - first[i], 2)
                energy += pow(first[i], 2)
            }
            XCTAssertGreaterThan(energy, 0, sound.rawValue)
            XCTAssertLessThan(difference, energy * 0.0004, "\(sound.rawValue) starts again differently")
            // The step across the seam is no larger than the steps around it.
            let steps = (end - 2000..<end + 2000).map { abs(played[$0] - played[$0 - 1]) }
            XCTAssertLessThanOrEqual(steps[2000], steps.max()! * 0.9 + 0.01, sound.rawValue)
        }
    }

    /// Leaves what is below about 2 kHz.
    private func lowPassed(_ samples: ArraySlice<Float>) -> [Float] {
        var result = Array(samples)
        for _ in 0..<4 {
            var last: Float = 0
            for i in result.indices {
                last += 0.248 * (result[i] - last)
                result[i] = last
            }
        }
        return result
    }
}
