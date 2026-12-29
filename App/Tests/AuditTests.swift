// Tests for what the reliability audit added: the rule that the main thread never waits on
// the sound system or another app, work that gets through while a menu or dialog is open,
// keys that only go by way of the app when it is in front, and the retries that slow down
// instead of going on for ever.

import AppKit
import CoreAudio
import XCTest
@testable import VoiceOverAudioSplit

final class MainRunLoopTests: XCTestCase {
    /// What a menu opened with its shortcut, or an alert, does: a loop of its own, started
    /// from a job of the main queue. Work given to the main run loop must get through while
    /// it runs; work given to the main queue does not, which is why the watchdog and the
    /// commands no longer use the main queue.
    func testWorkGetsThroughWhileALoopStartedFromTheMainQueueRuns() {
        let done = expectation(description: "the loop ended")
        var throughRunLoop = false, throughQueue = false
        DispatchQueue.main.async {
            MainRunLoop.perform { throughRunLoop = true }
            DispatchQueue.main.async { throughQueue = true }
            let modal = CFRunLoopMode(RunLoop.Mode.modalPanel.rawValue as CFString)
            let began = Date()
            while Date().timeIntervalSince(began) < 0.3 { CFRunLoopRunInMode(modal, 0.05, false) }
            XCTAssertTrue(throughRunLoop, "a job of the main run loop runs inside the loop")
            XCTAssertFalse(throughQueue, "a job of the main queue waits until the loop is over")
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    func testWorkFromAnotherThreadArrivesOnTheMainThread() {
        let arrived = expectation(description: "arrived")
        DispatchQueue.global().async {
            MainRunLoop.perform {
                XCTAssertTrue(Thread.isMainThread)
                arrived.fulfill()
            }
        }
        wait(for: [arrived], timeout: 5)
    }

    func testWorkAskedForLaterArrivesLater() {
        let arrived = expectation(description: "arrived")
        let asked = Date()
        MainRunLoop.perform(after: 0.2) {
            XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(asked), 0.19)
            arrived.fulfill()
        }
        wait(for: [arrived], timeout: 5)
    }
}

final class MainThreadRuleTests: XCTestCase {
    func testASlowCallOnTheMainThreadIsNoted() {
        MainThreadRule.forget()
        MainThreadRule.check("a test call")
        MainThreadRule.check("a test call")
        XCTAssertEqual(MainThreadRule.broken["a test call"], 2)
        XCTAssertEqual(MainThreadRule.summary, "a test call (2)")
        MainThreadRule.forget()
        XCTAssertEqual(MainThreadRule.summary, "none")
    }

    func testTheSameCallOffTheMainThreadIsNot() {
        MainThreadRule.forget()
        let done = expectation(description: "done")
        DispatchQueue.global().async {
            MainThreadRule.check("a test call")
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertNil(MainThreadRule.broken["a test call"])
    }

    /// The readers of the sound system check in, so one that slips onto the main thread is found.
    func testReadingTheSoundSystemOnTheMainThreadIsNoted() {
        MainThreadRule.forget()
        _ = defaultOutputDevice()
        XCTAssertNotNil(MainThreadRule.broken["reading the sound system"])
        MainThreadRule.forget()
    }

    /// What the menu, the Settings window and the spoken descriptions use instead.
    func testThePictureOfTheDevicesIsReadWithoutAskingTheSoundSystem() {
        MainThreadRule.forget()
        _ = AudioSystem.known.outputs
        _ = AudioSystem.known.outputKind
        _ = AudioSystem.inputDeviceName
        _ = Controller.shared.describeSplit()
        _ = BugReport.details
        XCTAssertNil(MainThreadRule.broken["reading the sound system"], MainThreadRule.summary)
    }

    func testThePictureOfTheDevicesIsBroughtUpToDateOffTheMainThread() {
        MainThreadRule.forget()
        let done = expectation(description: "refreshed")
        AudioSystem.refresh { known in
            XCTAssertTrue(Thread.isMainThread, "the answer comes back on the main thread")
            XCTAssertEqual(known.outputs, AudioSystem.known.outputs)
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        XCTAssertNil(MainThreadRule.broken["reading the sound system"], MainThreadRule.summary)
    }
}

final class WorkingMainThreadTests: XCTestCase {
    func testAMainThreadThatIsWaitingIsStuckAfterThePatience() {
        var tracker = Watchdog.AnswerTracker()
        for _ in 0..<8 { XCTAssertFalse(tracker.look(answered: false, working: false, interval: 5, patience: 45)) }
        XCTAssertTrue(tracker.look(answered: false, working: false, interval: 5, patience: 45))
    }

    /// Reading in a very long document on the main thread: slow, not stuck.
    func testAMainThreadHardAtWorkIsGivenLonger() {
        var tracker = Watchdog.AnswerTracker()
        // Four minutes fifty-five of work without an answer: not yet.
        for look in 1..<60 {
            XCTAssertFalse(tracker.look(answered: false, working: true, interval: 5, patience: 45, workingPatience: 300), "look \(look)")
        }
        XCTAssertTrue(tracker.look(answered: false, working: true, interval: 5, patience: 45, workingPatience: 300),
                      "five minutes of work without a break is stuck too")
    }

    func testWorkThatEndsInAWaitIsStuckOnceTheWaitIsLongEnough() {
        var tracker = Watchdog.AnswerTracker()
        for _ in 0..<12 { XCTAssertFalse(tracker.look(answered: false, working: true, interval: 5, patience: 45)) }
        for _ in 0..<8 { XCTAssertFalse(tracker.look(answered: false, working: false, interval: 5, patience: 45)) }
        XCTAssertTrue(tracker.look(answered: false, working: false, interval: 5, patience: 45))
    }

    func testAnAnswerClearsBothCounts() {
        var tracker = Watchdog.AnswerTracker()
        for _ in 0..<8 { _ = tracker.look(answered: false, working: false, interval: 5, patience: 45) }
        XCTAssertFalse(tracker.look(answered: true, interval: 5, patience: 45))
        XCTAssertEqual(tracker.unanswered, 0)
        XCTAssertEqual(tracker.waiting, 0)
    }

    func testWorkingMeansMostOfTheTimeSpentComputing() {
        XCTAssertTrue(Watchdog.isWorking(used: 4.9, over: 5))
        XCTAssertTrue(Watchdog.isWorking(used: 2.5, over: 5))
        XCTAssertFalse(Watchdog.isWorking(used: 0.01, over: 5), "waiting on a lock uses no processor time")
        XCTAssertFalse(Watchdog.isWorking(used: 1, over: 0))
    }

    func testAThreadsProcessorTimeCanBeRead() {
        let before = Watchdog.processorTime(of: mach_thread_self())
        XCTAssertNotNil(before)
        var sum = 0.0
        for i in 1...2_000_000 { sum += sin(Double(i)) }
        XCTAssertTrue(sum.isFinite)
        XCTAssertGreaterThan(Watchdog.processorTime(of: mach_thread_self()) ?? 0, before ?? 0)
    }
}

final class KeyObserverScopeTests: XCTestCase {
    func testAKeyIsOnlyShownToAnObserverThatCanUseIt() {
        XCTAssertFalse(Hotkeys.asksObserver(set: false, needsThisApp: false, appInFront: true), "no observer")
        XCTAssertTrue(Hotkeys.asksObserver(set: true, needsThisApp: false, appInFront: false), "one that works everywhere")
        XCTAssertTrue(Hotkeys.asksObserver(set: true, needsThisApp: true, appInFront: true), "a lesson, with the app in front")
        XCTAssertFalse(Hotkeys.asksObserver(set: true, needsThisApp: true, appInFront: false),
                       "a lesson left open behind another app: keys typed there never wait on this app")
    }

    func testTheNextObserverStartsWithoutTheLastOnesLimit() {
        let before = Hotkeys.keyObserver
        defer { Hotkeys.keyObserver = before }
        Hotkeys.keyObserver = { _, _, _ in false }
        Hotkeys.keyObserverOnlyInThisApp = true
        XCTAssertTrue(Hotkeys.keyObserverOnlyInThisApp)
        Hotkeys.keyObserver = { _, _, _ in false }
        XCTAssertFalse(Hotkeys.keyObserverOnlyInThisApp)
        Hotkeys.keyObserver = nil
    }

    func testAKeyDoesNotWaitForEverOnAnObserver() {
        XCTAssertLessThanOrEqual(Hotkeys.observerPatience + Hotkeys.observerLimit, 1,
                                 "longer than a second and macOS switches the listener off")
    }
}

final class FlowTests: XCTestCase {
    func testSoundThatKeepsPassingSaysNothing() {
        var flow = Splitter.FlowTracker()
        for look in 0..<200 {
            XCTAssertNil(flow.look(passes: UInt64(look) * 3000, now: TimeInterval(look) * 30))
        }
    }

    func testNothingBuiltIsNotAStall() {
        var flow = Splitter.FlowTracker()
        for look in 0..<20 { XCTAssertNil(flow.look(passes: nil, now: TimeInterval(look) * 30)) }
    }

    func testOneLookWithoutMovementIsChanceAndTwoAreAStall() {
        var flow = Splitter.FlowTracker()
        XCTAssertNil(flow.look(passes: 500, now: 0))
        XCTAssertNil(flow.look(passes: 500, now: 30), "one look: just rebuilt, or just woken")
        XCTAssertEqual(flow.look(passes: 500, now: 60), .stopped, "two in a row")
    }

    func testAStallIsSaidOnceHoweverLongItLasts() {
        var flow = Splitter.FlowTracker()
        var said = 0
        for look in 0...40 where flow.look(passes: 500, now: TimeInterval(look) * 30) != nil { said += 1 }
        XCTAssertEqual(said, 1)
    }

    func testSoundComingBackIsSaidWithHowLongItWasGone() {
        var flow = Splitter.FlowTracker()
        _ = flow.look(passes: 500, now: 0)
        _ = flow.look(passes: 500, now: 30)
        XCTAssertEqual(flow.look(passes: 500, now: 60), .stopped)
        XCTAssertNil(flow.look(passes: 500, now: 90))
        XCTAssertEqual(flow.look(passes: 900, now: 240), .resumed(180))
        XCTAssertNil(flow.look(passes: 1800, now: 270), "said once")
    }

    // How the passes are timed (found wanting on 1 December 2026: the split was said to make
    // VoiceOver late during a call, and nothing recorded how sound was passing).

    func testAPassThatComesOnTimeIsNotLate() {
        let timing = Splitter.PassTiming(frames: 512, rate: 48000, ahead: 0.0117, held: 0.022, longestGap: 0.0112)
        XCTAssertEqual(timing.pass, 512.0 / 48000, accuracy: 1e-9)
        XCTAssertFalse(timing.cameLate)
    }

    func testAWaitOfThreePassesIsLate() {
        var timing = Splitter.PassTiming(frames: 512, rate: 48000, longestGap: 0.031)
        XCTAssertFalse(timing.cameLate, "under a thirtieth of a second")
        timing.longestGap = 0.034
        XCTAssertTrue(timing.cameLate)
        // Three very short passes are 8 ms, which no ear notices.
        XCTAssertFalse(Splitter.PassTiming(frames: 128, rate: 48000, longestGap: 0.02).cameLate)
        // A long pass is judged by its own length.
        XCTAssertFalse(Splitter.PassTiming(frames: 4096, rate: 48000, longestGap: 0.2).cameLate)
        XCTAssertTrue(Splitter.PassTiming(frames: 4096, rate: 48000, longestGap: 0.26).cameLate)
    }

    func testNothingPassedYetIsNotLate() {
        let timing = Splitter.PassTiming()
        XCTAssertFalse(timing.cameLate)
        XCTAssertEqual(timing.summary, "no sound has passed yet")
        XCTAssertEqual(Splitter.PassTiming(frames: 512, rate: 0).pass, 0, "a device mid-switch can report no rate")
    }

    func testTheTimingIsSaidInThousandthsOfASecond() {
        let timing = Splitter.PassTiming(frames: 512, rate: 48000, ahead: 0.0117, held: 0.0224, longestGap: 0.0109)
        XCTAssertEqual(timing.summary,
                       "512 frames a pass (10.7 ms), written 11.7 ms ahead, held 22.4 ms, longest wait between passes 10.9 ms")
    }

    func testMovementStartsTheCountAgain() {
        var flow = Splitter.FlowTracker()
        _ = flow.look(passes: 500, now: 0)
        XCTAssertNil(flow.look(passes: 500, now: 30))
        XCTAssertNil(flow.look(passes: 501, now: 60))
        XCTAssertNil(flow.look(passes: 501, now: 90))
        XCTAssertEqual(flow.look(passes: 501, now: 120), .stopped)
    }

    func testTakingTheAudioApartEndsAStallQuietly() {
        var flow = Splitter.FlowTracker()
        _ = flow.look(passes: 500, now: 0)
        _ = flow.look(passes: 500, now: 30)
        XCTAssertEqual(flow.look(passes: 500, now: 60), .stopped)
        XCTAssertNil(flow.look(passes: nil, now: 90))
        XCTAssertNil(flow.look(passes: 900, now: 120), "built afresh: not a stall on its first look, and nothing resumed")
        XCTAssertNil(flow.look(passes: 1800, now: 150))
    }
}

final class SlowingDownTests: XCTestCase {
    func testRecognitionThatEndsOnItsOwnIsFollowedAtTheUsualPace() {
        var pacing = RecognitionPacing()
        for _ in 0..<50 {
            XCTAssertEqual(pacing.delay(lasted: 12, failed: false, base: 1), 1)
            XCTAssertEqual(pacing.delay(lasted: 4, failed: true, base: 1), 1, "an error after listening a while is an ordinary end")
        }
        XCTAssertEqual(pacing.quickEnds, 0)
    }

    func testRecognitionThatFailsAtOnceIsTriedLessAndLessOften() {
        var pacing = RecognitionPacing()
        let waits = (0..<8).map { _ in pacing.delay(lasted: 0.01, failed: true, base: 1) }
        XCTAssertEqual(waits, [2, 4, 8, 16, 30, 30, 30, 30])
        // In an hour of failing at once: about two tries a minute, not sixty.
        var tries = 0, clock: TimeInterval = 0
        var all = RecognitionPacing()
        while clock < 3600 { clock += all.delay(lasted: 0.01, failed: true, base: 1); tries += 1 }
        XCTAssertLessThan(tries, 130)
    }

    func testOneGoodRunPutsThePaceBack() {
        var pacing = RecognitionPacing()
        for _ in 0..<6 { _ = pacing.delay(lasted: 0.01, failed: true, base: 0.5) }
        XCTAssertEqual(pacing.delay(lasted: 30, failed: false, base: 0.5), 0.5)
        XCTAssertEqual(pacing.delay(lasted: 0.01, failed: true, base: 0.5), 1)
    }

    func testStartingAfreshIsAllowedAFewTimesThenNotForAWhile() {
        var limit = RestartLimit()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(limit.allow(now: start))
        XCTAssertTrue(limit.allow(now: start.addingTimeInterval(1)))
        XCTAssertTrue(limit.allow(now: start.addingTimeInterval(2)))
        XCTAssertFalse(limit.allow(now: start.addingTimeInterval(3)), "a fourth within half a minute")
        XCTAssertFalse(limit.allow(now: start.addingTimeInterval(29)))
        XCTAssertTrue(limit.allow(now: start.addingTimeInterval(31)), "the first has aged out")
        // Six times a second for a minute, as it was: three starts get through, then two more.
        var storm = RestartLimit()
        let allowed = (0..<360).filter { storm.allow(now: start.addingTimeInterval(Double($0) / 6)) }.count
        XCTAssertEqual(allowed, 6)
    }

    func testAKeptScriptThatKeepsFailingWaitsLongerEachTime() {
        var wait: TimeInterval?
        var waits: [TimeInterval] = []
        for _ in 0..<6 {
            wait = AppleScriptRunner.nextWait(after: wait)
            waits.append(wait!)
        }
        XCTAssertEqual(waits, [1, 2, 4, 8, 8, 8])
    }

    /// The second try comes back at once, without the script being made or run again.
    func testAKeptScriptThatJustFailedIsNotRunAgainAtOnce() {
        let source = "error \"not now\" number 7 -- \(UUID().uuidString)"
        XCTAssertNil(AppleScriptRunner.run(source, logErrors: false, keep: true))
        let began = Date()
        for _ in 0..<200 { XCTAssertNil(AppleScriptRunner.run(source, logErrors: false, keep: true)) }
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.2, "two hundred tries that ran nothing")
    }

    func testAKeptScriptThatWorksIsNeverMadeToWait() {
        let source = "return \"fine \(UUID().uuidString)\""
        for _ in 0..<5 { XCTAssertNotNil(AppleScriptRunner.run(source, keep: true)) }
    }

    func testALongAnnouncementDoesNotCountAsSpeakingForHours() {
        XCTAssertEqual(Announcer.speakingSeconds("Speech left"), 1.8, accuracy: 0.001)
        let page = Array(repeating: "word", count: 20000).joined(separator: " ")
        XCTAssertEqual(Announcer.speakingSeconds(page), Announcer.longestSpeaking)
    }

    /// After a choice in the menu VoiceOver says where the keyboard landed, cutting off
    /// whatever it was saying. An answer waits until VoiceOver has begun on something new,
    /// or has had long enough to, and never for longer than that.
    func testAnAnswerAfterAMenuChoiceWaitsForVoiceOverToLand() {
        let chosen = Date()
        let landing = Announcer.Landing(began: chosen, saidBefore: "What's Next on My Calendar")
        func isOver(after seconds: TimeInterval, saying: String?) -> Bool {
            landing.isOver(at: chosen.addingTimeInterval(seconds), saying: saying)
        }
        // At once: not yet, whatever VoiceOver says. It needs a moment to notice.
        XCTAssertFalse(isOver(after: 0, saying: "Mail, Inbox, table"))
        XCTAssertFalse(isOver(after: Announcer.Landing.shortest - 0.01, saying: "Mail, Inbox, table"))
        // VoiceOver is still on the menu item's name: it hasn't landed.
        XCTAssertFalse(isOver(after: 0.5, saying: "What's Next on My Calendar"))
        // It didn't answer just now: that is not news of a landing.
        XCTAssertFalse(isOver(after: 0.5, saying: nil))
        // It has begun on something new: now the answer cuts that off, not the other way round.
        XCTAssertTrue(isOver(after: Announcer.Landing.shortest + 0.01, saying: "Mail, Inbox, table"))
        XCTAssertTrue(isOver(after: 0.5, saying: ""), "saying nothing new is also new")
        // However quiet VoiceOver stays, or however long it doesn't answer, the wait ends.
        XCTAssertTrue(isOver(after: Announcer.Landing.longest + 0.01, saying: "What's Next on My Calendar"))
        XCTAssertTrue(isOver(after: Announcer.Landing.longest + 0.01, saying: nil))
        XCTAssertTrue(isOver(after: 60, saying: nil))
        // A clock that was put back must not hold an answer for hours.
        XCTAssertTrue(isOver(after: -3600, saying: "What's Next on My Calendar"))
        XCTAssertLessThanOrEqual(Announcer.Landing.longest, 1.5, "an answer is never held long")

        // VoiceOver couldn't be asked what it had last said: a new phrase can't be told
        // from the old one, so the wait is a fixed one, whatever VoiceOver says meanwhile.
        let unheard = Announcer.Landing(began: chosen, saidBefore: nil)
        XCTAssertFalse(unheard.isOver(at: chosen.addingTimeInterval(0.5), saying: "Mail, Inbox, table"))
        XCTAssertTrue(unheard.isOver(at: chosen.addingTimeInterval(Announcer.Landing.unheard + 0.01), saying: nil))
        XCTAssertLessThan(Announcer.Landing.unheard, Announcer.Landing.longest)
    }
}

final class AudioHubTests: XCTestCase {
    /// The Audio Hub is set up with the rest of the app at every launch; its player isn't
    /// made until something is played, and the controls are harmless before that.
    func testTheHubsControlsAreHarmlessBeforeAnythingIsPlayed() throws {
        let hub = AudioHub.shared
        try XCTSkipUnless(hub.nowPlaying == nil, "something is playing in the hub")
        hub.applyMix(othersGain: 0.5, quiet: false)
        hub.skip(seconds: 30)
        hub.stop()
        XCTAssertFalse(hub.playing)
        hub.applyMix(othersGain: 1, quiet: false)
    }
}

/// What the TestFlight crash reports of November 2026 led to.
final class CrashReportTests: XCTestCase {
    private let me: pid_t = 100, safari: pid_t = 200, voiceOver: pid_t = 300, dock: pid_t = 400
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let settings = CGRect(x: 100, y: 100, width: 600, height: 500)
    private let inSettings = CGPoint(x: 400, y: 350)

    private func window(_ owner: pid_t, _ number: Int, layer: Int = 0, _ bounds: CGRect, alpha: Double = 1) -> ScreenPlace.Window {
        ScreenPlace.Window(owner: owner, number: number, layer: layer, bounds: bounds, alpha: alpha)
    }

    /// VoiceOver's cursor and the Dock each have a window over the whole screen, in front
    /// of everything, as on a real Mac.
    private func furniture() -> [ScreenPlace.Window] {
        [window(voiceOver, 1, layer: 2997, screen), window(dock, 2, layer: ScreenPlace.furnitureLayer, screen)]
    }

    private func whose(_ point: CGPoint, _ windows: [ScreenPlace.Window], clickThrough: Set<Int> = []) -> ScreenPlace {
        ScreenPlace.whose(point, among: windows, me: me, clickThrough: clickThrough)
    }

    /// The crash: a question about a place in one of the app's own windows, asked off the
    /// main thread, was answered inside the app on that thread. Such a place is the app's
    /// own, whatever system windows lie over it, and isn't asked about.
    func testAPlaceInTheAppsOwnWindowIsItsOwn() {
        let windows = furniture() + [window(me, 10, settings), window(safari, 20, screen)]
        XCTAssertEqual(whose(inSettings, windows), .thisApp)
    }

    func testAPlaceOutsideTheAppsWindowsIsLeftToTheSystem() {
        let windows = furniture() + [window(me, 10, settings), window(safari, 20, screen)]
        XCTAssertEqual(whose(CGPoint(x: 900, y: 700), windows), .anyone)
        XCTAssertEqual(whose(inSettings, furniture() + [window(safari, 20, screen)]), .anyone, "with none of the app's windows open")
    }

    /// Settings left open behind another app: what the cursor is on belongs to the app in
    /// front, which is asked itself, so the answer can never come from this app.
    func testAnotherAppsWindowInFrontIsAskedItself() {
        let windows = furniture() + [window(safari, 20, screen), window(me, 10, settings)]
        XCTAssertEqual(whose(inSettings, windows), .app(safari))
    }

    /// The focus frame sits on the VoiceOver cursor and lets clicks through; so do the
    /// captions. A question passes through them as a click does (checked on a real Mac with
    /// --check-own-window), so they change nothing.
    func testTheAppsClickThroughWindowsChangeNothing() {
        let frame = window(me, 11, layer: 1000, CGRect(x: 350, y: 300, width: 100, height: 100))
        XCTAssertEqual(whose(inSettings, furniture() + [frame, window(safari, 20, screen)], clickThrough: [11]), .anyone)
        XCTAssertEqual(whose(inSettings, furniture() + [frame, window(me, 10, settings), window(safari, 20, screen)], clickThrough: [11]), .thisApp)
        XCTAssertEqual(whose(inSettings, furniture() + [frame, window(safari, 20, screen), window(me, 10, settings)], clickThrough: [11]), .app(safari))
        // One the app was never told about counts as its own: the careful way round.
        XCTAssertEqual(whose(inSettings, furniture() + [frame, window(safari, 20, screen)]), .thisApp)
    }

    /// The app's menu and its menu bar icon are far above ordinary windows, and its own all the same.
    func testTheAppsOwnWindowsCountAtAnyLevel() {
        let menu = window(me, 12, layer: 101, CGRect(x: 300, y: 30, width: 300, height: 600))
        XCTAssertEqual(whose(inSettings, furniture() + [menu, window(safari, 20, screen)]), .thisApp)
    }

    /// Another app's menu or see-through window over the app's own: neither is taken for the
    /// app in front, so the place stays the app's own and nothing is asked.
    func testWindowsThatAreNotOrdinaryOnesAreNotAsked() {
        let othersMenu = window(safari, 21, layer: 101, CGRect(x: 300, y: 30, width: 300, height: 600))
        XCTAssertEqual(whose(inSettings, furniture() + [othersMenu, window(me, 10, settings)]), .thisApp)
        let unseen = window(safari, 22, screen, alpha: 0)
        XCTAssertEqual(whose(inSettings, furniture() + [unseen, window(me, 10, settings)]), .thisApp)
    }

    /// The live list comes from the window server and can be read on any thread.
    func testTheWindowsOnScreenCanBeListedOffTheMainThread() {
        let listed = expectation(description: "listed")
        DispatchQueue.global().async {
            _ = ScreenPlace.windowsOnScreen()
            _ = ScreenPlace.whose(CGPoint(x: 10, y: 10))
            listed.fulfill()
        }
        wait(for: [listed], timeout: 5)
    }

    /// With the permission granted, the sandbox still refused every question to another app
    /// until the app carried an exception for the accessibility server; the features found
    /// nothing and said nothing of why. The Finder and the Dock both failing at once is that
    /// refusal; one answer is enough to know the way is open.
    func testARefusalByMacOSIsToldFromABusyApp() {
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: true, answers: [.cannotComplete, .cannotComplete]), .refused)
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: true, answers: [.success, .success]), .yes)
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: true, answers: [.cannotComplete, .success]), .yes, "one busy app")
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: true, answers: []), .unknown, "nobody to ask")
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: true, answers: [.apiDisabled, .cannotComplete]), .unknown)
        // Without the permission the features already say to allow it in Settings.
        XCTAssertEqual(AX.whetherOthersAnswer(trusted: false, answers: [.cannotComplete, .cannotComplete]), .unknown)
        XCTAssertFalse(AX.refusedMessage.isEmpty)
    }

    /// The exception itself: without this line in the entitlements the app can read no
    /// other app's controls. It must name the accessibility server and nothing else.
    func testTheAppCarriesTheExceptionForTheAccessibilityServer() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/VoiceOverAudioSplit.entitlements")
        guard let data = try? Data(contentsOf: file) else { throw XCTSkip("the source folder isn't here") }
        let entitlements = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(entitlements["com.apple.security.temporary-exception.mach-lookup.local-name"] as? [String], ["com.apple.axserver"])
        XCTAssertEqual(entitlements["com.apple.security.app-sandbox"] as? Bool, true)
    }

    /// The other crash: the sound system read a tone that had been freed when its player
    /// stopped. The last few handed to a player are held, oldest dropped first.
    func testTheLastFewSoundsAreKept() {
        final class Sound {}
        var recent = Recent<Sound>(most: 3)
        weak var first: Sound?
        weak var last: Sound?
        for number in 1...5 {
            let sound = Sound()
            if number == 1 { first = sound }
            if number == 5 { last = sound }
            recent.keep(sound)
        }
        XCTAssertEqual(recent.items.count, 3)
        XCTAssertNil(first, "the oldest is let go")
        XCTAssertNotNil(last, "the newest is held, though nothing else refers to it")
        XCTAssertEqual(Recent<Int>(most: 0).most, 1, "never fewer than one")
        XCTAssertGreaterThanOrEqual(Tones.keptPerPlayer, 2)
    }
}

/// The second round after the audit: work that went on while nobody was there, features
/// with no end, big documents on the main thread, and a runaway nobody would have seen.
final class RunningOnTests: XCTestCase {
    // MARK: A lot of processor for a long time

    /// One look a minute; `share` of a core is used throughout.
    private func looks(_ watch: inout ProcessorWatch, minutes: ClosedRange<Int>, share: Double, usedBefore: Double = 0) -> [Int] {
        var warnedAt: [Int] = []
        for minute in minutes {
            let now = TimeInterval(minute * 60)
            if watch.look(used: usedBefore + now * share, at: now) != nil { warnedAt.append(minute) }
        }
        return warnedAt
    }

    func testARunawayIsWrittenDownAfterTenMinutesAndThenOnceAnHour() {
        var watch = ProcessorWatch()
        // Flat out from the start: nothing until ten minutes are known, then once, then hourly.
        XCTAssertEqual(looks(&watch, minutes: 0...135, share: 1.0), [10, 70, 130])
    }

    func testOrdinaryWorkIsNotARunaway() {
        var watch = ProcessorWatch()
        XCTAssertEqual(looks(&watch, minutes: 0...120, share: 0.05), [], "the split at work uses a few percent")
        // A burst is work, not a runaway, however hard: eight minutes flat out (reading a
        // very long document) among quiet ones is never busy through all of ten.
        var burst = ProcessorWatch()
        var used = 0.0, warned = false
        for minute in 0...60 {
            used += (20...27).contains(minute) ? 60 : 1
            if burst.look(used: used, at: TimeInterval(minute * 60)) != nil { warned = true }
        }
        XCTAssertFalse(warned)
        // Half a core, on and off but never resting for a whole minute, is one.
        var steady = ProcessorWatch()
        XCTAssertEqual(looks(&steady, minutes: 0...20, share: 0.5), [10])
    }

    func testTheShareIsOfTheLastTenMinutesOnly() {
        var watch = ProcessorWatch()
        // An hour of nothing, then flat out: seen ten minutes later, not diluted by the hour.
        for minute in 0...60 { XCTAssertNil(watch.look(used: 0, at: TimeInterval(minute * 60))) }
        var first: Int?
        for minute in 61...80 where first == nil {
            if let share = watch.look(used: TimeInterval((minute - 60) * 60), at: TimeInterval(minute * 60)) {
                first = minute
                XCTAssertGreaterThan(share, 0.9)
            }
        }
        XCTAssertNotNil(first)
        XCTAssertLessThanOrEqual(first ?? 99, 71)
    }

    func testTheBusiestThreadsAreNamed() {
        XCTAssertEqual(ProcessorWatch.busiest([("a", 0.2), ("com.apple.audio.IOThread.client", 0.97), ("idle", 0.001), ("b", 0.5), ("c", 0.3)]),
                       "com.apple.audio.IOThread.client 97%, b 50%, c 30%")
        XCTAssertEqual(ProcessorWatch.busiest([("idle", 0.001)]), "none stood out")
    }

    // MARK: Nobody at the Mac

    func testAsleepLockedOrAnotherUserMeansAway() {
        var state = Away.State()
        XCTAssertFalse(state.isAway)
        state = Away.after(.locked, state)
        XCTAssertTrue(state.isAway)
        state = Away.after(.willSleep, state)
        state = Away.after(.didWake, state)
        XCTAssertTrue(state.isAway, "awake again, but still locked")
        state = Away.after(.unlocked, state)
        XCTAssertFalse(state.isAway)
        state = Away.after(.sessionResigned, state)
        XCTAssertTrue(state.isAway)
        state = Away.after(.sessionBecameActive, state)
        XCTAssertFalse(state.isAway)
    }

    /// A notification missed must not leave the app waiting for good: one of its commands
    /// being run is someone at the Mac.
    func testACommandMeansSomeoneIsHere() {
        var state = Away.after(.willSleep, Away.after(.locked, Away.State()))
        XCTAssertTrue(state.isAway)
        state = Away.after(.acted, state)
        XCTAssertEqual(state, Away.State())
    }

    // MARK: One answer for several askers

    func testAnAnswerServesForAMomentOnly() {
        var memory = ShortMemory<CGRect?>()
        XCTAssertNil(memory.recall(at: 10, within: 0.14), "nothing asked yet")
        let rect = CGRect(x: 1, y: 2, width: 3, height: 4)
        memory.remember(rect, at: 10)
        XCTAssertEqual(memory.recall(at: 10.1, within: 0.14), .some(rect))
        XCTAssertNil(memory.recall(at: 10.2, within: 0.14), "too old: VoiceOver is asked again")
        // "No cursor" is an answer too, and serves the others as well.
        memory.remember(nil, at: 11)
        XCTAssertEqual(memory.recall(at: 11.05, within: 0.14), .some(nil))
        XCTAssertNil(memory.recall(at: 10.9, within: 0.14), "never from before it was given")
    }

    // MARK: Limits

    func testAnAnswerIsNotWaitedForBeyondItsLimit() async throws {
        let quick = try await TimeLimit.wait(seconds: 2) { 42 }
        XCTAssertEqual(quick, 42)
        // Work that takes no notice of being cancelled can't hold the caller.
        let began = Date()
        do {
            _ = try await TimeLimit.wait(seconds: 0.1) {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { done.resume() }
                }
                return 1
            }
            XCTFail("the limit should have passed")
        } catch is TimeLimit.Passed {
            XCTAssertLessThan(Date().timeIntervalSince(began), 1)
        }
        // A failure of the work itself comes through as it is.
        struct Failed: Error {}
        do {
            _ = try await TimeLimit.wait(seconds: 2) { () async throws -> Int in throw Failed() }
            XCTFail("the failure should have come through")
        } catch is Failed {}
    }

    func testCallCaptionsEndAfterFifteenQuietMinutes() {
        let spoke = Date(timeIntervalSinceReferenceDate: 1000)
        XCTAssertFalse(CallCaptions.hasGoneQuiet(since: spoke, now: spoke.addingTimeInterval(14 * 60)))
        XCTAssertTrue(CallCaptions.hasGoneQuiet(since: spoke, now: spoke.addingTimeInterval(15 * 60)))
        // A night asleep counts: the call is over.
        XCTAssertTrue(CallCaptions.hasGoneQuiet(since: spoke, now: spoke.addingTimeInterval(8 * 3600)))
    }

    func testVoiceOverRefusingIsToldOnlyAfterItWorkedAndOnlyAfterAMinute() {
        let start = Date(timeIntervalSinceReferenceDate: 5000)
        // Someone who never turned the setting on has the setup guide for that.
        var never = RefusalNotice()
        XCTAssertFalse(never.refused(at: start))
        XCTAssertFalse(never.refused(at: start.addingTimeInterval(3600)))

        var notice = RefusalNotice()
        notice.accepted()
        XCTAssertTrue(notice.everWorked)
        // One refusal can be a moment's trouble; a minute of them is not.
        XCTAssertFalse(notice.refused(at: start))
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(59)))
        XCTAssertTrue(notice.refused(at: start.addingTimeInterval(60)))
        XCTAssertEqual(notice.told, 1)
        // Not at every announcement after that: again a day later, three times in all.
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(61)))
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(23 * 3600)))
        XCTAssertTrue(notice.refused(at: start.addingTimeInterval(60 + 24 * 3600)))
        XCTAssertTrue(notice.refused(at: start.addingTimeInterval(60 + 48 * 3600)))
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(60 + 72 * 3600)), "three times is enough")
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(60 + 30 * 24 * 3600)))
    }

    func testVoiceOverRefusingAgainAfterItWasPutRightIsToldAgain() {
        // The morning of 1 December 2026: found off, turned on again, off once more an hour later.
        let start = Date(timeIntervalSinceReferenceDate: 5000)
        var notice = RefusalNotice(everWorked: true)
        XCTAssertFalse(notice.refused(at: start))
        XCTAssertTrue(notice.refused(at: start.addingTimeInterval(5 * 60)))
        notice.accepted()
        XCTAssertNil(notice.refusingSince)
        XCTAssertEqual(notice.told, 0)
        let later = start.addingTimeInterval(3600)
        XCTAssertFalse(notice.refused(at: later), "the minute starts afresh")
        XCTAssertTrue(notice.refused(at: later.addingTimeInterval(5 * 60)))
        // But a VoiceOver that takes one announcement and refuses the next isn't narrated.
        notice.accepted()
        XCTAssertFalse(notice.refused(at: later.addingTimeInterval(6 * 60)))
        XCTAssertFalse(notice.refused(at: later.addingTimeInterval(8 * 60)), "over a minute refused, but told three minutes ago")
        XCTAssertTrue(notice.refused(at: later.addingTimeInterval(16 * 60)))
        XCTAssertFalse(Announcer.refusalNotice.isEmpty)
        XCTAssertEqual(AppleScriptRunner.notUnderstood, -1708)
    }

    // The afternoon of 1 December 2026: "it randomly will use system voice when AppleScript
    // is checked". VoiceOver was switched off and on at the lock screen at 3:38:17 and the
    // password went in at 3:38:21; that VoiceOver refused every announcement. The one
    // started at 12:20:55, a second after the unlock at 12:20:54, took every one.

    func testAVoiceOverStartedWhileTheScreenWasLockedIsKnown() {
        func time(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }
        // Locked at 100, unlocked at 200.
        XCTAssertTrue(Away.wasLocked(at: time(196), lockedAt: time(100), unlockedAt: time(200)), "four seconds before the unlock")
        XCTAssertFalse(Away.wasLocked(at: time(201), lockedAt: time(100), unlockedAt: time(200)), "a second after it")
        XCTAssertFalse(Away.wasLocked(at: time(50), lockedAt: time(100), unlockedAt: time(200)), "before the lock")
        // Never locked while the app ran.
        XCTAssertFalse(Away.wasLocked(at: time(150), lockedAt: nil, unlockedAt: nil))
        XCTAssertFalse(Away.wasLocked(at: time(150), lockedAt: nil, unlockedAt: time(120)))
        // Locked and not unlocked yet.
        XCTAssertTrue(Away.wasLocked(at: time(150), lockedAt: time(100), unlockedAt: nil))
        // Locked again after an earlier unlock: the old unlock doesn't end the new lock.
        XCTAssertTrue(Away.wasLocked(at: time(350), lockedAt: time(300), unlockedAt: time(200)))
        XCTAssertFalse(Away.wasLocked(at: time(250), lockedAt: time(300), unlockedAt: time(200)), "between the two it was open")
        // The app started with the screen already locked: locked for as long as it knows.
        XCTAssertTrue(Away.wasLocked(at: time(10), lockedAt: .distantPast, unlockedAt: time(200)))
        XCTAssertFalse(Away.wasLocked(at: time(210), lockedAt: .distantPast, unlockedAt: time(200)))
    }

    func testAVoiceOverStartedWhileLockedIsToldAtOnceAndOnlyIfItEverWorked() {
        let start = Date(timeIntervalSinceReferenceDate: 9000)
        // Nothing to wait for: it refuses until it is started again.
        var notice = RefusalNotice(everWorked: true)
        XCTAssertTrue(notice.refused(at: start, patience: 0))
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(5), patience: 0), "once")
        XCTAssertFalse(notice.refused(at: start.addingTimeInterval(3600), patience: 0), "not again that day")
        // Started again, it takes announcements; the next time it happens is told too.
        notice.accepted()
        XCTAssertTrue(notice.refused(at: start.addingTimeInterval(4 * 3600), patience: 0))
        // Someone who never turned the setting on has the setup guide, not this.
        var never = RefusalNotice()
        XCTAssertFalse(never.refused(at: start, patience: 0))
        XCTAssertFalse(Announcer.lockedStartNotice.isEmpty)
        XCTAssertNotEqual(Announcer.lockedStartNotice, Announcer.refusalNotice)
    }

    // "It actually happens when VoiceOver Audio Split is running": VoiceOver slow in Mail's
    // message list. The tones asked the app in front about every notification it sent.

    func testAQuestionIsFollowedByARestInProportionToHowLongItTook() {
        var budget = AskBudget()
        XCTAssertTrue(budget.mayAsk(now: 100))
        // A slow answer, a twentieth of a second: the asking stays a twentieth of the time.
        budget.asked(from: 100, to: 100.05)
        XCTAssertFalse(budget.mayAsk(now: 100.5))
        XCTAssertFalse(budget.mayAsk(now: 100.99))
        XCTAssertTrue(budget.mayAsk(now: 101.0))
        XCTAssertEqual((0.05 + 0.95) * AskBudget.share, 0.05, accuracy: 1e-9)
    }

    func testQuickAnswersAreStillFewInASecond() {
        var budget = AskBudget()
        var now = 0.0, rounds = 0
        // An app that answers in a thousandth of a second, and a notification every hundredth.
        while now < 10 {
            if budget.mayAsk(now: now) {
                rounds += 1
                budget.asked(from: now, to: now + 0.001, least: 1 / AskBudget.mostASecond)
            }
            now += 0.01
        }
        XCTAssertLessThanOrEqual(rounds, Int(AskBudget.mostASecond * 10) + 1)
        XCTAssertGreaterThan(rounds, 60, "a progress bar is still heard several times a second")
    }

    func testAPollRestsOnlyAsLongAsItsShareNeeds() {
        // VoiceOver answering "what did you last say" in three thousandths of a second:
        // asked again well within the third of a second between polls.
        var budget = AskBudget()
        budget.asked(from: 10, to: 10.003)
        XCTAssertFalse(budget.mayAsk(now: 10.03))
        XCTAssertTrue(budget.mayAsk(now: 10.003 + 0.057 + 0.0001))
        // The same question taking a tenth of a second, because VoiceOver is busy: two seconds' rest.
        budget.asked(from: 20, to: 20.1)
        XCTAssertFalse(budget.mayAsk(now: 21.9))
        XCTAssertTrue(budget.mayAsk(now: 22.0001))
    }

    func testEveryFeatureSharesOneBudgetForAnApp() {
        Sparing.forgetAll()
        let mail = Sparing.key(4242), other = Sparing.key(4243)
        XCTAssertTrue(Sparing.mayAsk(mail))
        // The tones ask Mail something; for the next eighth of a second nobody asks Mail.
        Sparing.asked(mail, from: Sparing.clock, least: 1 / AskBudget.mostASecond)
        XCTAssertFalse(Sparing.mayAsk(mail), "the labels wait their turn")
        XCTAssertTrue(Sparing.mayAsk(other), "another app has its own budget")
        var asked = false
        XCTAssertFalse(Sparing.ask(mail) { asked = true })
        XCTAssertFalse(asked)
        XCTAssertTrue(Sparing.ask(other) { asked = true })
        XCTAssertTrue(asked)
        Sparing.forgetAll()
    }

    func testAnElementIsAskedWhatItIsOnlyOnce() {
        var roles = RoleMemory()
        let bar = AXUIElementCreateApplication(1), text = AXUIElementCreateApplication(2)
        XCTAssertNil(roles.role(of: bar))
        roles.remember(bar, role: kAXProgressIndicatorRole)
        roles.remember(text, role: kAXStaticTextRole)
        // Another reference to the same element is the same element.
        XCTAssertEqual(roles.role(of: AXUIElementCreateApplication(1)), kAXProgressIndicatorRole)
        XCTAssertEqual(roles.role(of: text), kAXStaticTextRole)
        roles.remember(bar, role: kAXProgressIndicatorRole)
        XCTAssertEqual(roles.count, 2, "remembered once")
        // The newest are kept, and no more than a few dozen.
        for pid in 100..<(100 + pid_t(RoleMemory.most)) { roles.remember(AXUIElementCreateApplication(pid), role: kAXButtonRole) }
        XCTAssertEqual(roles.count, RoleMemory.most)
        XCTAssertNil(roles.role(of: bar))
        roles.forget()
        XCTAssertEqual(roles.count, 0)
    }

    func testAnAppThatSendsNotificationsByTheDozenWithNothingForTheTonesIsLeftAlone() {
        // Mail's message list: dozens a second, none a progress bar.
        var chatty = ChattyApp()
        XCTAssertFalse(chatty.came(20, at: 100))
        XCTAssertFalse(chatty.came(20, at: 100.5), "forty exactly is not more than forty")
        XCTAssertTrue(chatty.came(5, at: 101))
        // Listened to again after the pause, it is judged afresh.
        XCTAssertFalse(chatty.came(30, at: 101 + ChattyApp.pause))
        XCTAssertTrue(chatty.came(30, at: 102 + ChattyApp.pause))
    }

    func testAFewNotificationsASecondAreNotTooMany() {
        // Typing, or a progress bar filling: a handful a second, for a long time.
        var chatty = ChattyApp()
        var now = 0.0
        while now < 600 {
            XCTAssertFalse(chatty.came(1, at: now))
            now += 0.125
        }
    }

    func testAnAppWithAProgressBarOrAMovingTextCursorIsNeverLeft() {
        var chatty = ChattyApp()
        chatty.heardWanted(at: 50)
        // A page scrolled while a download's bar fills: by the dozen, and still listened to.
        XCTAssertFalse(chatty.came(200, at: 51))
        XCTAssertFalse(chatty.came(200, at: 50 + ChattyApp.interestLasts - 1))
        // Half a minute after the last sign of the bar, it counts again.
        XCTAssertTrue(chatty.came(200, at: 50 + ChattyApp.interestLasts + 3))
    }

    func testOnlyTheElementsTheTonesReadAreAskedAbout() {
        XCTAssertEqual(FrontAppEvents.wanted(kAXValueChangedNotification), kAXProgressIndicatorRole)
        XCTAssertEqual(FrontAppEvents.wanted(kAXSelectedTextChangedNotification), kAXTextAreaRole)
        XCTAssertNil(FrontAppEvents.wanted(kAXTitleChangedNotification))
    }

    func testTheProcessStartTimeOfThisVeryProcessIsInThePast() {
        let started = Announcer.startDate(of: getpid())
        XCTAssertNotNil(started)
        XCTAssertLessThan(started ?? .distantFuture, Date())
        XCTAssertGreaterThan(started ?? .distantPast, Date().addingTimeInterval(-3600), "the tests don't run for an hour")
        XCTAssertNil(Announcer.startDate(of: 0x7fff_fff0), "no such process")
    }

    func testCallCaptionsStayOnWhileACallAppHasItsSoundRunning() {
        let spoke = Date(timeIntervalSinceReferenceDate: 1000)
        // The user presents for an hour and nobody else says a word: the call is still on.
        XCTAssertFalse(CallCaptions.shouldEnd(lastSign: spoke, callOn: true, now: spoke.addingTimeInterval(3600)))
        // The call app's sound has stopped: fifteen minutes later, captions end.
        XCTAssertFalse(CallCaptions.shouldEnd(lastSign: spoke, callOn: false, now: spoke.addingTimeInterval(14 * 60)))
        XCTAssertTrue(CallCaptions.shouldEnd(lastSign: spoke, callOn: false, now: spoke.addingTimeInterval(15 * 60)))
        // No call process at all is no call.
        XCTAssertFalse(CallCaptions.soundIsRunning(in: []))
    }

    func testARecordingIsRemindedOfHourlyAndStoppedBeforeTheDiskIsFull() {
        typealias Recorder = ScreenRecorder
        XCTAssertEqual(Recorder.look(free: 50_000_000_000, elapsed: 59 * 60, reminded: 0), .nothing)
        XCTAssertEqual(Recorder.look(free: 50_000_000_000, elapsed: 60 * 60 + 5, reminded: 0), .remind(minutes: 60))
        XCTAssertEqual(Recorder.look(free: 50_000_000_000, elapsed: 61 * 60, reminded: 1), .nothing, "said once")
        XCTAssertEqual(Recorder.look(free: 50_000_000_000, elapsed: 2 * 3600 + 5, reminded: 1), .remind(minutes: 120))
        XCTAssertEqual(Recorder.look(free: Recorder.lowDisk - 1, elapsed: 30, reminded: 0), .stopForDisk)
        XCTAssertEqual(Recorder.look(free: nil, elapsed: 30, reminded: 0), .nothing, "a disk that doesn't say isn't taken for full")
    }

    func testACameraIsTurnedOffAtItsLimitAndNotAfterBeingCancelled() {
        let ended = expectation(description: "ended")
        let limit = CameraLimit()
        limit.start(seconds: 0.1) { reason in
            XCTAssertEqual(reason, .time)
            ended.fulfill()
        }
        wait(for: [ended], timeout: 3)
        let cancelled = CameraLimit()
        var called = false
        cancelled.start(seconds: 0.1) { _ in called = true }
        cancelled.cancel()
        let later = expectation(description: "later")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { later.fulfill() }
        wait(for: [later], timeout: 3)
        XCTAssertFalse(called)
        XCTAssertFalse(CameraLimit.awayMessage.isEmpty)
    }

    // MARK: Big documents

    func testAShortTextShowsAtOnceAndALongOneOffTheMainThread() {
        let reader = DocReaderModel()
        reader.load("One paragraph.\nAnother one.")
        XCTAssertFalse(reader.loading)
        XCTAssertEqual(reader.layout.paragraphs.count, 2, "there when load returns, as before")

        let book = String(repeating: "A sentence in a long book. And another one.\n", count: 4000)
        XCTAssertGreaterThan(book.utf8.count, DocReaderModel.quickLength)
        let shown = expectation(description: "shown")
        reader.load(book) {
            XCTAssertTrue(Thread.isMainThread)
            shown.fulfill()
        }
        XCTAssertTrue(reader.loading, "laid out elsewhere: the main thread goes on")
        XCTAssertEqual(reader.layout.paragraphs.count, 2, "the old text stays until the new one is ready")
        wait(for: [shown], timeout: 20)
        XCTAssertFalse(reader.loading)
        XCTAssertEqual(reader.layout.paragraphs.count, 4000)
    }

    func testALoadOvertakenByANewerOneIsDropped() {
        let reader = DocReaderModel()
        let book = String(repeating: "A sentence in a long book. And another one.\n", count: 4000)
        var firstShown = false
        reader.load(book) { firstShown = true }
        reader.load("Short and newer.")
        // Until the long load has ended and been dropped, however long it takes. (A fixed
        // two seconds passed, on a slow machine, whether or not it was dropped.)
        let dropped = expectation(for: NSPredicate { _, _ in reader.droppedLoads == 1 }, evaluatedWith: nil)
        wait(for: [dropped], timeout: 60)
        XCTAssertFalse(firstShown)
        XCTAssertEqual(reader.text, "Short and newer.")
        XCTAssertFalse(reader.loading)
    }

    func testAShortTextIsCheckedAtOnceAndALongOneOffTheMainThread() {
        let checker = TextCheckerModel()
        let short = "This  is is a test."
        checker.check(short)
        XCTAssertFalse(checker.checking)
        XCTAssertFalse(checker.issues.isEmpty, "there when check returns, as before")
        XCTAssertEqual(checker.issues.count, TextAnalyzer.issues(in: short).count)
        let before = checker.issues.count

        let book = String(repeating: "A sentence in a long  book. And another one.\n", count: 4000)
        XCTAssertGreaterThan(book.utf8.count, TextCheckerModel.quickLength)
        let shown = expectation(description: "shown")
        checker.check(book) {
            XCTAssertTrue(Thread.isMainThread)
            shown.fulfill()
        }
        XCTAssertTrue(checker.checking, "gone through elsewhere: the main thread goes on")
        XCTAssertEqual(checker.issues.count, before, "the old findings stay until the new ones are ready")
        wait(for: [shown], timeout: 20)
        XCTAssertFalse(checker.checking)
        XCTAssertEqual(checker.issues.count, 4000, "one double space in each of 4,000 lines")
        XCTAssertGreaterThan(checker.issues.count, TextCheckerModel.listed, "more than the window lists: the keys reach the rest")
        XCTAssertTrue(checker.spoken.contains("4,000") || checker.spoken.contains("4000"))
    }

    func testACheckOvertakenByANewerOneIsDropped() {
        let checker = TextCheckerModel()
        let book = String(repeating: "A sentence in a long  book. And another one.\n", count: 4000)
        var firstShown = false
        checker.check(book) { firstShown = true }
        checker.check("Short and newer.")
        XCTAssertFalse(checker.checking)
        let dropped = expectation(for: NSPredicate { _, _ in checker.droppedChecks == 1 }, evaluatedWith: nil)
        wait(for: [dropped], timeout: 60)
        XCTAssertFalse(firstShown)
        XCTAssertTrue(checker.issues.isEmpty, "the short text's findings, not the book's")
        XCTAssertFalse(checker.checking)
    }
}
