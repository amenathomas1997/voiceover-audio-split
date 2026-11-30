// Tests for what keeps the app answering: the watchdog's decisions, the shortcut table
// read from the key thread while the main thread rebuilds it, and scripts kept ready.

import CoreAudio
import XCTest
@testable import VoiceOverAudioSplit

final class WatchdogTests: XCTestCase {
    func testAMainThreadThatAnswersIsNeverStuck() {
        var tracker = Watchdog.AnswerTracker()
        for _ in 0..<100 {
            XCTAssertFalse(tracker.look(answered: true, interval: 5, patience: 45))
        }
        XCTAssertEqual(tracker.unanswered, 0)
    }

    func testAMainThreadSilentForThePatienceIsStuck() {
        var tracker = Watchdog.AnswerTracker()
        // Eight looks, forty seconds: not yet.
        for _ in 0..<8 { XCTAssertFalse(tracker.look(answered: false, interval: 5, patience: 45)) }
        XCTAssertTrue(tracker.look(answered: false, interval: 5, patience: 45), "the ninth look makes forty-five seconds")
    }

    func testOneAnswerStartsTheCountAgain() {
        var tracker = Watchdog.AnswerTracker()
        for _ in 0..<8 { _ = tracker.look(answered: false, interval: 5, patience: 45) }
        XCTAssertFalse(tracker.look(answered: true, interval: 5, patience: 45))
        for _ in 0..<8 { XCTAssertFalse(tracker.look(answered: false, interval: 5, patience: 45)) }
    }

    func testAnAudioThreadDoingItsUsualWorkIsNeverStuck() {
        var tracker = Watchdog.BusyTracker()
        // A few hundredths of a second of work in every half minute, for an hour.
        for look in 0..<120 {
            let now = TimeInterval(look) * 30
            XCTAssertFalse(tracker.look([7: now * 0.02], now: now, patience: 300))
        }
    }

    func testAnAudioThreadRunningFlatOutForFiveMinutesIsStuck() {
        var tracker = Watchdog.BusyTracker()
        var stuckAt: TimeInterval?
        // Flat out from the start: every second awake is a second of work.
        for look in 0...12 {
            let now = TimeInterval(look) * 30
            if tracker.look([7: now, 8: now * 0.01], now: now, patience: 300) { stuckAt = stuckAt ?? now }
        }
        XCTAssertEqual(stuckAt, 300, "five minutes after it began, not before")
    }

    func testABusySpellThatEndsIsForgotten() {
        var tracker = Watchdog.BusyTracker()
        var used: TimeInterval = 0
        var now: TimeInterval = 0
        // Four minutes flat out, one quiet look, then four more: never five in a row.
        for look in 0..<17 {
            now += 30
            used += look == 8 ? 0.5 : 30
            XCTAssertFalse(tracker.look([7: used], now: now, patience: 300), "look \(look)")
        }
    }

    func testAThreadThatEndsIsForgotten() {
        var tracker = Watchdog.BusyTracker()
        for look in 0..<8 { _ = tracker.look([7: TimeInterval(look) * 30], now: TimeInterval(look) * 30, patience: 300) }
        // Thread 7 is gone; a new one with the same work to do starts from nothing.
        XCTAssertFalse(tracker.look([9: 1000], now: 240, patience: 300))
        XCTAssertFalse(tracker.look([9: 1030], now: 270, patience: 300))
        XCTAssertFalse(tracker.look([9: 1060], now: 300, patience: 300))
    }

    func testTimeAsleepDoesNotCount() {
        var tracker = Watchdog.BusyTracker()
        _ = tracker.look([7: 0], now: 100, patience: 300)
        // The clock used doesn't move while the Mac sleeps: a look at the same moment decides nothing.
        XCTAssertFalse(tracker.look([7: 0], now: 100, patience: 300))
    }

    func testNoSecondRestartSoonAfterTheFirst() {
        XCTAssertTrue(Watchdog.mayRestart(last: 0, now: 1_000_000), "never restarted before")
        XCTAssertFalse(Watchdog.mayRestart(last: 1_000_000, now: 1_000_300), "five minutes later: no")
        XCTAssertTrue(Watchdog.mayRestart(last: 1_000_000, now: 1_000_601))
        XCTAssertTrue(Watchdog.mayRestart(last: 2_000_000, now: 1_000_000), "a clock set back doesn't block it for good")
    }

    func testTheAppsOwnAudioThreadsAreFoundByName() {
        // No sound is started here, so there may be none; what matters is that looking is safe
        // and that the time it reports makes sense.
        let times = Watchdog.audioThreadTimes()
        for (_, used) in times { XCTAssertGreaterThanOrEqual(used, 0) }
        XCTAssertGreaterThan(Watchdog.awakeTime(), 0)
    }
}

final class KeyThreadTests: XCTestCase {
    override func tearDown() {
        KeyMap.update(custom: [:])
        Hotkeys.modifier = .option
    }

    /// The key thread reads the table for every key pressed while Settings rebuilds it on
    /// the main thread. Before, the two touched the same dictionary with nothing between them.
    func testTheShortcutTableCanBeReadWhileItIsRebuilt() {
        let reading = expectation(description: "read throughout")
        let stop = NSLock()
        var done = false
        DispatchQueue.global().async {
            var reads = 0
            while true {
                stop.lock()
                let finished = done
                stop.unlock()
                if finished { break }
                // Whichever table is in place, it is a whole one.
                let table = KeyMap.commandForKey
                XCTAssertFalse(table.isEmpty)
                _ = KeyMap.userCommandForKey
                reads += 1
            }
            XCTAssertGreaterThan(reads, 0)
            reading.fulfill()
        }
        for round in 0..<300 {
            KeyMap.update(custom: round % 2 == 0 ? [:] : [Command.systemStatus.rawValue: 40])
        }
        stop.lock()
        done = true
        stop.unlock()
        wait(for: [reading], timeout: 10)
    }

    func testTheModifierIsTheOneLastSet() {
        Hotkeys.modifier = .control
        XCTAssertEqual(Hotkeys.modifier, .control)
        Hotkeys.modifier = .option
        XCTAssertEqual(Hotkeys.modifier, .option)
    }

    func testAnObserverIsKeptAndCleared() {
        let generation = Hotkeys.keyObserverGeneration
        Hotkeys.keyObserver = { _, _, _ in true }
        XCTAssertNotNil(Hotkeys.keyObserver)
        XCTAssertNotEqual(Hotkeys.keyObserverGeneration, generation)
        Hotkeys.keyObserver = nil
        XCTAssertNil(Hotkeys.keyObserver)
    }
}

final class KeptScriptTests: XCTestCase {
    func testAScriptRunOverAndOverIsMadeOnce() {
        let before = AppleScriptRunner.keptCount
        for _ in 0..<5 {
            XCTAssertEqual(AppleScriptRunner.run("return \"kept\"", keep: true), "kept")
        }
        XCTAssertEqual(AppleScriptRunner.keptCount, before + 1)
    }

    func testAOneOffScriptIsNotKept() {
        let before = AppleScriptRunner.keptCount
        XCTAssertEqual(AppleScriptRunner.run("return \"once\""), "once")
        XCTAssertEqual(AppleScriptRunner.keptCount, before)
    }

    func testAKeptScriptThatFailsIsMadeAfreshNextTime() {
        let before = AppleScriptRunner.keptCount
        XCTAssertNil(AppleScriptRunner.run("error \"no\" number 1", logErrors: false, keep: true))
        XCTAssertEqual(AppleScriptRunner.keptCount, before, "not kept after failing")
    }
}

final class KeepAwakeTests: XCTestCase {
    func testTurningItOffWhenItWasNeverOnIsHarmless() {
        KeepAudioAwake.update(enabled: false)
        XCTAssertFalse(KeepAudioAwake.isRunning())
    }
}
