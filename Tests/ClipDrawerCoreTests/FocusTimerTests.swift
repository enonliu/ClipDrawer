import XCTest
@testable import ClipDrawerCore

final class FocusTimerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let today = "2026-12-28"

    func testPausingKeepsWhatIsLeft() {
        var timer = FocusTimer()
        XCTAssertTrue(timer.isUntouched)
        timer.start(at: start)
        timer.pause(at: start + 100)
        XCTAssertFalse(timer.isRunning)
        XCTAssertFalse(timer.isUntouched)
        XCTAssertEqual(timer.remaining(at: start + 5000), 1400)
        timer.start(at: start + 5000)
        XCTAssertEqual(timer.remaining(at: start + 5100), 1300)
        // Starting twice does not begin again.
        timer.start(at: start + 5100)
        XCTAssertEqual(timer.remaining(at: start + 5100), 1300)
    }

    func testARoundLeadsToABreakThatStartsAndThenWaits() {
        var timer = FocusTimer()
        timer.start(at: start)
        XCTAssertNil(timer.finishIfOver(at: start + 1499, today: today))
        // The Mac slept through the end.
        let woke = start + 9000
        XCTAssertEqual(timer.finishIfOver(at: woke, today: today), .focus)
        XCTAssertEqual(timer.phase, .shortBreak)
        XCTAssertEqual(timer.remaining(at: woke), 300)
        XCTAssertEqual(timer.rounds(on: today), 1)
        XCTAssertEqual(timer.finishIfOver(at: woke + 300, today: today), .shortBreak)
        XCTAssertEqual(timer.phase, .focus)
        XCTAssertFalse(timer.isRunning)
        XCTAssertNil(timer.finishIfOver(at: woke + 9000, today: today))
    }

    func testEveryFourthBreakIsLongAndADayStartsAtZero() {
        var timer = FocusTimer(rounds: 3, day: today)
        timer.start(at: start)
        _ = timer.finishIfOver(at: start + 1500, today: today)
        XCTAssertEqual(timer.phase, .longBreak)
        XCTAssertEqual(timer.rounds(on: today), 4)
        XCTAssertEqual(timer.rounds(on: "2026-12-29"), 0)

        timer = FocusTimer(rounds: 3, day: today)
        timer.start(at: start)
        _ = timer.finishIfOver(at: start + 1500, today: "2026-12-29")
        XCTAssertEqual(timer.phase, .shortBreak)
        XCTAssertEqual(timer.rounds(on: "2026-12-29"), 1)
    }

    func testSkippingDoesNotCount() {
        var timer = FocusTimer()
        timer.start(at: start)
        timer.skip(at: start + 10)
        XCTAssertEqual(timer.phase, .shortBreak)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.rounds(on: today), 0)
        timer.skip(at: start + 20)
        XCTAssertEqual(timer.phase, .focus)
        XCTAssertFalse(timer.isRunning)
    }

    func testAddingMinutesStaysWithinLimits() {
        var timer = FocusTimer()
        timer.add(300, at: start)
        XCTAssertEqual(timer.total, 1800)
        XCTAssertTrue(timer.isUntouched)
        timer.start(at: start)
        timer.add(-300, at: start + 60)
        XCTAssertEqual(timer.remaining(at: start + 60), 1440)
        XCTAssertEqual(timer.total, 1800)
        timer.add(-6000, at: start + 60)
        XCTAssertEqual(timer.remaining(at: start + 60), 60)
        timer.add(60_000, at: start + 60)
        XCTAssertEqual(timer.remaining(at: start + 60), 5400)
        XCTAssertEqual(timer.total, 5400)
    }
}

final class SoundscapeTests: XCTestCase {
    func testChangesStayWithTheirSceneUntilReset() throws {
        var mix = Soundscape()
        mix.set(.wind, to: 0.4)
        mix.scene = .cozy
        XCTAssertEqual(mix.levels, SoundScene.cozy.levels)
        XCTAssertFalse(mix.isChanged)
        mix.scene = .focus
        XCTAssertEqual(mix.level(.wind), 0.4)
        XCTAssertEqual(mix.level(.brown), 0.55)

        let saved = try JSONDecoder().decode(Soundscape.self, from: JSONEncoder().encode(mix))
        XCTAssertEqual(saved, mix)
        mix.reset()
        XCTAssertEqual(mix.levels, SoundScene.focus.levels)
    }

    func testSwitchingASoundBackOnRestoresItsLevel() {
        var mix = Soundscape()
        mix.toggle(.rain)
        XCTAssertEqual(mix.level(.rain), 0)
        XCTAssertTrue(mix.isChanged)
        mix.toggle(.rain)
        XCTAssertEqual(mix.level(.rain), 0.35)
        // Back where the scene began, so there is nothing to reset.
        XCTAssertFalse(mix.isChanged)
        mix.toggle(.fire)
        XCTAssertEqual(mix.level(.fire), 0.5)
        mix.set(.fire, to: 7)
        XCTAssertEqual(mix.level(.fire), 1)
    }

    func testNoisesAreEquallyLoudAndNeverClip() {
        for color in [Noise.Color.white, .pink, .brown] {
            var noise = Noise(color, seed: 7)
            var sum = 0.0, peak: Float = 0
            for _ in 0..<480_000 {
                let sample = noise.next()
                sum += Double(sample) * Double(sample)
                peak = max(peak, abs(sample))
            }
            XCTAssertEqual((sum / 480_000).squareRoot(), 0.09, accuracy: 0.012, "\(color)")
            XCTAssertLessThan(peak, 0.7, "\(color)")
        }
    }
}
