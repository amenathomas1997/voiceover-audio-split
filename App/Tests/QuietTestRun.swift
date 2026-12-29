// QuietTestRun.swift — keeps the tests off the screen and out of the ear. The tests run
// inside the app on the developer's own Mac, often while it is in use in another app with
// VoiceOver on. Under tests the app says nothing aloud, plays its sounds silently and shows
// no window (`UnderTests`, in Helpers.swift). This file holds the app to the part of that
// which a test can see: any test during which one of the app's windows is on the screen fails.

import XCTest
import AppKit
@testable import VoiceOverAudioSplit

/// XCTest makes one of these when the test bundle loads, before any test runs: it is the
/// bundle's principal class, named in project.yml.
@objc(QuietTestRun)
final class QuietTestRun: NSObject, XCTestObservation {
    /// Kept for the whole run.
    private static var watcher: QuietTestRun?
    /// The app's windows that came into view during the current test. Main thread only.
    private var shown: [String] = []

    override init() {
        super.init()
        Self.watcher = self
        XCTestObservationCenter.shared.addTestObserver(self)
        // The window system tells when a window comes into view. That also catches one that
        // is closed again before its test ends, as the "Keep This Sound Setting?" window is.
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: nil) { [weak self] note in
            guard Thread.isMainThread, let window = note.object as? NSWindow, window.isVisible else { return }
            self?.shown.append(Self.name(window))
        }
    }

    func testCaseWillStart(_ testCase: XCTestCase) {
        shown = []
        // Run as part of the test, after its own tearDown, so the failure is that test's.
        testCase.addTeardownBlock { [weak self] in
            let check = {
                let windows = Set((self?.shown ?? []) + NSApp.windows.filter(\.isVisible).map(Self.name))
                if !windows.isEmpty {
                    XCTFail("A test put a window on the developer's screen: \(windows.sorted().joined(separator: ", ")). Show windows with putOnScreen(takingKeyboard:), which shows nothing under tests.")
                }
            }
            if Thread.isMainThread { check() } else { DispatchQueue.main.sync(execute: check) }
        }
    }

    private static func name(_ window: NSWindow) -> String {
        window.title.isEmpty ? String(describing: type(of: window)) : window.title
    }

    // MARK: The development copy's settings are put back

    /// Some tests change saved settings of the copy they run in (one-ear mode, the volume
    /// limit, ear balance, presets, lessons done) and put them back as they end. A run
    /// stopped in between left the development build with, for example, all sound in one
    /// ear. The settings are copied to a file when the run starts and written back when it
    /// ends; a copy still there is from a run that was stopped, and is written back at the
    /// next start, of the tests or of the development copy itself (`putSettingsBack`).
    static let keptSettings = UnderTests.keptSettings

    static func write(_ settings: [String: Any], to url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return NSDictionary(dictionary: settings).write(to: url, atomically: true)
    }

    static func read(_ url: URL) -> [String: Any]? {
        NSDictionary(contentsOf: url) as? [String: Any]
    }

    func testBundleWillStart(_ testBundle: Bundle) {
        guard let name = Bundle.main.bundleIdentifier else { return }
        UnderTests.putSettingsBack()
        _ = Self.write(UserDefaults.standard.persistentDomain(forName: name) ?? [:], to: Self.keptSettings)
    }

    func testBundleDidFinish(_ testBundle: Bundle) {
        UnderTests.putSettingsBack()
    }
}

final class QuietUnderTestsTests: XCTestCase {
    /// The settings of the copy the tests run in were copied when the run began, and a
    /// copy written to a file comes back as it was.
    func testTheSettingsWereCopiedBeforeTheRun() throws {
        XCTAssertNotNil(QuietTestRun.read(QuietTestRun.keptSettings), "written when the test bundle started")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kept-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(QuietTestRun.write(["oneEar": true, "balance": 25, "name": "Meeting"], to: file))
        let back = try XCTUnwrap(QuietTestRun.read(file))
        XCTAssertEqual(back["oneEar"] as? Bool, true)
        XCTAssertEqual(back["balance"] as? Int, 25)
        XCTAssertEqual(back["name"] as? String, "Meeting")
    }

    /// A run that was stopped leaves the settings as a test had them. The next start of the
    /// development copy puts them back, once.
    func testSettingsLeftByAStoppedRunArePutBackOnce() throws {
        let name = "quiet-test-\(UUID().uuidString)"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).plist")
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        UserDefaults.standard.setPersistentDomain(["oneEar": true], forName: name)
        XCTAssertTrue(QuietTestRun.write(["oneEar": false], to: file))
        UnderTests.putSettingsBack(from: file, into: name)
        XCTAssertEqual(UserDefaults.standard.persistentDomain(forName: name)?["oneEar"] as? Bool, false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        UserDefaults.standard.setPersistentDomain(["oneEar": true], forName: name)
        UnderTests.putSettingsBack(from: file, into: name)
        XCTAssertEqual(UserDefaults.standard.persistentDomain(forName: name)?["oneEar"] as? Bool, true, "what was chosen since is kept")
    }

    func testAWindowStaysOffTheScreen() {
        XCTAssertTrue(UnderTests.isOn)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.putOnScreen(takingKeyboard: true)
        XCTAssertFalse(window.isVisible)
        window.putOnScreen(takingKeyboard: false)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    /// What was to be said is still noted (other tests, and "repeat that", read it); the
    /// saying itself is skipped.
    func testAnAnnouncementIsNotedAndNotSaid() {
        Announcer.say("Noted, not said")
        XCTAssertEqual(Announcer.lastText, "Noted, not said")
        Announcer.sayWithSystemVoice("Noted too")
        XCTAssertEqual(Announcer.lastText, "Noted too")
        let answered = expectation(description: "answered")
        Announcer.testVoiceOver { worked in
            XCTAssertFalse(worked, "VoiceOver isn't asked to speak under tests")
            answered.fulfill()
        }
        wait(for: [answered], timeout: 10)
    }

    /// A sound goes the whole way to the player, with the output turned all the way down.
    func testASoundIsPlayedSilently() throws {
        Tones.beep(frequency: 440)
        var volume: Float?
        let told = expectation(description: "told")
        Tones.outputVolume {
            volume = $0
            told.fulfill()
        }
        // An output that isn't answering (a wireless headset asleep) can hold the sound up
        // for minutes; then there is nothing to check, and nothing to hear either.
        try XCTSkipUnless(XCTWaiter().wait(for: [told], timeout: 10) == .completed, "the output didn't answer, so nothing was checked")
        // Nil where there is nothing to play on, as in CI.
        guard let heard = volume else { throw XCTSkip("there is nothing to play on, so nothing was checked") }
        XCTAssertEqual(heard, 0)
    }

    /// The sound-change question is still asked under tests, without its window showing.
    func testTheSoundQuestionIsAskedWithoutAWindow() {
        let preferences = Preferences.shared
        let saved = (preferences.confirmSoundChanges, preferences.earBalance)
        SoundSafety.shared.discard()
        SoundSafety.shared.runsInTests = true
        defer {
            SoundSafety.shared.runsInTests = false
            SoundSafety.shared.discard()
            preferences.confirmSoundChanges = saved.0
            SoundSafety.shared.withoutAsking { preferences.earBalance = saved.1 }
        }
        preferences.confirmSoundChanges = true
        SoundSafety.shared.withoutAsking { preferences.earBalance = 0 }
        preferences.earBalance = 2
        let asked = expectation(description: "asked")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { asked.fulfill() }
        wait(for: [asked], timeout: 10)
        XCTAssertNotNil(Hotkeys.answer, "the question is waiting for its answer")
        XCTAssertTrue(Announcer.lastText.contains("Keep this sound setting?"))
        XCTAssertTrue(NSApp.windows.filter(\.isVisible).isEmpty)
    }
}
