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

    func testGoingOnAfterTheAppWasClosed() throws {
        func reopened(_ timer: FocusTimer, at now: Date) throws -> FocusTimer {
            let saved = try JSONDecoder().decode(FocusTimer.Saved.self, from: JSONEncoder().encode(XCTUnwrap(timer.saved)))
            var new = FocusTimer(rounds: 2, day: today)
            new.resume(saved, at: now)
            return new
        }
        XCTAssertNil(FocusTimer().saved)
        var timer = FocusTimer()
        timer.add(300, at: start)
        XCTAssertEqual(try reopened(timer, at: start).remaining(at: start), 1800, "changed but not started")
        timer.start(at: start)
        var again = try reopened(timer, at: start + 600)
        XCTAssertTrue(again.isRunning)
        XCTAssertEqual(again.remaining(at: start + 600), 1200)
        XCTAssertEqual(again.total, 1800)
        // It ended while an update was installed.
        again = try reopened(timer, at: start + 1860)
        XCTAssertEqual(again.finishIfOver(at: start + 1860, today: today), .focus)
        XCTAssertEqual(again.rounds(on: today), 3)
        // The next day, or with a clock that was set back.
        for now in [start + 86_400, start - 86_400] {
            again = try reopened(timer, at: now)
            XCTAssertTrue(again.isUntouched)
            XCTAssertEqual(again.rounds(on: today), 2)
        }
        timer.pause(at: start + 700)
        again = try reopened(timer, at: start + 86_400)
        XCTAssertFalse(again.isRunning)
        XCTAssertEqual(again.remaining(at: start), 1100)
        timer.skip(at: start + 700)
        XCTAssertEqual(try reopened(timer, at: start + 710).phase, .shortBreak)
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
    func testAnotherSceneStartsWithItsOwnLevels() {
        var mix = Soundscape()
        mix.set(.wind, to: 0.4)
        XCTAssertTrue(mix.isChanged)
        mix.choose(.scene(.cozy))
        XCTAssertEqual(mix.levels, SoundScene.cozy.levels)
        mix.choose(.scene(.focus))
        XCTAssertEqual(mix.levels, SoundScene.focus.levels)
        XCTAssertFalse(mix.isChanged)
        mix.set(.wind, to: 0.4)
        mix.reset()
        XCTAssertEqual(mix.levels, SoundScene.focus.levels)
    }

    func testAMixIsKeptUntilItIsDeleted() throws {
        var mix = Soundscape()
        mix.set(.wind, to: 0.4)
        let id = mix.save(as: "a"), saved = mix.levels
        XCTAssertFalse(mix.isChanged)
        mix.set(.wind, to: 0.9)
        XCTAssertTrue(mix.isChanged)
        mix.choose(.scene(.rest))
        mix.choose(.mix(id))
        XCTAssertEqual(mix.levels, saved)
        mix.set(.wind, to: 0.9)
        mix.update()
        XCTAssertFalse(mix.isChanged)
        mix.rename(id, to: "  ")
        XCTAssertEqual(mix.mix?.name, "a")
        mix.rename(id, to: " b ")
        XCTAssertEqual(mix.mix?.name, "b")
        XCTAssertEqual(try JSONDecoder().decode(Soundscape.self, from: JSONEncoder().encode(mix)), mix)

        mix.delete(id)
        XCTAssertEqual(mix.choice, .scene(.focus))
        XCTAssertEqual(mix.level(.wind), 0.9, "what plays goes on")
        XCTAssertTrue(mix.isChanged)
        mix.choose(.mix(id))
        XCTAssertEqual(mix.choice, .scene(.focus))
    }

    func testTheVolumeOfVersion080IsKept() throws {
        let old = #"{"scene":"sleep","volume":0.3,"isMuted":false,"changed":{"sleep":{"wind":0.4}},"before":{"wind":0.4}}"#
        let mix = try JSONDecoder().decode(Soundscape.self, from: Data(old.utf8))
        XCTAssertEqual(mix.volume, 0.3)
        XCTAssertEqual(mix.levels, SoundScene.focus.levels)
        XCTAssertFalse(mix.isChanged)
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
