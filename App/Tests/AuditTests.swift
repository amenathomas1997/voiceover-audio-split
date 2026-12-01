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
}

final class AudioHubTests: XCTestCase {
    /// The Audio Hub is set up with the rest of the app at every launch; its player isn't
    /// made until something is played, and the controls are harmless before that.
    func testTheHubsControlsAreHarmlessBeforeAnythingIsPlayed() {
        let hub = AudioHub.shared
        guard hub.nowPlaying == nil else { return }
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
