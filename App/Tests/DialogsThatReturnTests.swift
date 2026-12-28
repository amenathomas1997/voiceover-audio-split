// DialogsThatReturnTests.swift — the two dialogs that came back by themselves, reported on
// 22 December 2026 ("a user keeps getting random system dialogs"): macOS's question about
// the Accessibility permission, at every start, and the offer of an update, every day.
// macOS is never asked here: what would ask it is replaced.
//
// And the one the tester meant (28 December 2026): "system dialog" is what VoiceOver calls
// the kind of panel the captions, the focus frame and the words on the screen are drawn in.

import AppKit
import XCTest
@testable import VoiceOverAudioSplit

final class DialogsThatReturnTests: XCTestCase {
    private typealias Keys = Hotkeys.KeysPermission
    private let day: TimeInterval = 24 * 3600
    private let now: TimeInterval = 1_800_000_000

    private func atLaunch(granted: Bool = false, copy: String = "store", asked: String = "store",
                          finishedSetup: Bool = true, reminded: TimeInterval = 0) -> Keys.AtLaunch {
        Keys.atLaunch(granted: granted, copy: copy, asked: asked, finishedSetup: finishedSetup, reminded: reminded, now: now)
    }

    // MARK: The Accessibility question

    func testNothingIsAskedOrSaidWhileTheKeysAreAllowed() {
        XCTAssertEqual(atLaunch(granted: true, asked: ""), .nothing)
        XCTAssertEqual(atLaunch(granted: true), .nothing)
    }

    func testMacOSAsksOnceForACopyAndNotAtTheNextStart() {
        XCTAssertEqual(atLaunch(asked: ""), .ask, "the first start")
        XCTAssertEqual(atLaunch(asked: "", finishedSetup: false), .ask)
        XCTAssertNotEqual(atLaunch(), .ask, "every start after it")
    }

    /// What was allowed for a TestFlight copy may not count for one from the App Store.
    func testAnotherKindOfCopyIsAskedAboutAgain() {
        XCTAssertEqual(atLaunch(copy: "store", asked: "testflight", reminded: now - 60), .ask)
    }

    func testAfterThatItIsSaidAtMostOnceADay() {
        XCTAssertEqual(atLaunch(reminded: now - day), .remind)
        XCTAssertEqual(atLaunch(reminded: now - 3600), .nothing)
        XCTAssertEqual(atLaunch(reminded: now + 30 * day), .remind, "noted by a clock that was wrong")
    }

    func testTheSetupGuideSpeaksForItself() {
        XCTAssertEqual(atLaunch(finishedSetup: false), .nothing)
    }

    /// The real thing, several starts in a row, with macOS's question replaced.
    func testStartingAgainAndAgainAsksOnceAndSaysItOnce() {
        let preferences = Preferences.shared
        let before = (preferences.keysAskedFor, preferences.keysReminded, preferences.finishedSetup, Keys.isGranted, Keys.askMacOS)
        defer { (preferences.keysAskedFor, preferences.keysReminded, preferences.finishedSetup, Keys.isGranted, Keys.askMacOS) = before }
        nonisolated(unsafe) var questions = 0
        Keys.isGranted = { false }
        Keys.askMacOS = { questions += 1 }
        preferences.keysAskedFor = ""
        preferences.finishedSetup = true
        for _ in 0..<3 { Keys.atLaunch(copy: "one", sayAfter: 0) }
        XCTAssertEqual(questions, 1)

        // The next day it is said, and macOS isn't asked.
        preferences.keysReminded = Date().timeIntervalSince1970 - day
        Announcer.say("something else")
        Announcer.stop()
        Keys.atLaunch(copy: "one", sayAfter: 0)
        let said = expectation(for: NSPredicate { _, _ in Announcer.lastText == Keys.reminder }, evaluatedWith: nil)
        wait(for: [said], timeout: 15)
        XCTAssertEqual(questions, 1)
        XCTAssertLessThan(Date().timeIntervalSince1970 - preferences.keysReminded, 60, "noted, so not said again today")
    }

    func testACopyKnowsHowItIsSigned() {
        XCTAssertFalse(Keys.signedAs.isEmpty)
        XCTAssertEqual(Keys.signedAs, Keys.signedAs)
    }

    // MARK: The panels VoiceOver called system dialogs

    /// What macOS makes of such a panel unless it is told otherwise. If this ever changes,
    /// the reason for `OverlayPanel` has gone.
    @MainActor
    func testAPlainFloatingPanelIsASystemDialogToVoiceOver() {
        let plain = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        XCTAssertEqual(plain.accessibilitySubrole(), .systemDialog)
        XCTAssertTrue(plain.isAccessibilityElement())
    }

    @MainActor
    func testThePanelsForTheEyeAreNotThereForVoiceOver() {
        let panel = overlayWindow(NSRect(x: 0, y: 0, width: 300, height: 100))
        panel.contentView = NSTextField(labelWithString: "words")
        XCTAssertFalse(panel.isAccessibilityElement())
        XCTAssertTrue(panel.isAccessibilityHidden())
        XCTAssertEqual(panel.accessibilityChildren()?.count, 0)
    }

    /// The words of a call can be read there, on a braille display for one: that panel
    /// stays, with a name, and is no system dialog either.
    @MainActor
    func testTheCallCaptionsAreAWindowWithAName() {
        let panel = overlayWindow(NSRect(x: 0, y: 0, width: 300, height: 100), nameForVoiceOver: "Call captions")
        XCTAssertTrue(panel.isAccessibilityElement())
        XCTAssertFalse(panel.isAccessibilityHidden())
        XCTAssertEqual(panel.accessibilitySubrole(), .standardWindow)
        XCTAssertEqual(panel.accessibilityTitle(), "Call captions")
    }

    /// Every floating panel is made by `overlayWindow`, so none can be forgotten.
    func testNoOtherPanelIsMadeThatWay() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50)
        let makers = try files.filter { try String(contentsOf: $0, encoding: .utf8).contains(".nonactivatingPanel") }
        XCTAssertEqual(makers.map(\.lastPathComponent), ["LowVision.swift"])
    }

    // MARK: The offer of an update

    func testLaterPutsUpdatesOffForAWeek() {
        XCTAssertFalse(UpdateCheck.isPutOff(at: 0, now: now), "never chosen")
        XCTAssertTrue(UpdateCheck.isPutOff(at: now, now: now))
        XCTAssertTrue(UpdateCheck.isPutOff(at: now - day, now: now), "the next day: this is when it was back")
        XCTAssertTrue(UpdateCheck.isPutOff(at: now - 6.9 * day, now: now))
        XCTAssertFalse(UpdateCheck.isPutOff(at: now - 7 * day, now: now))
        XCTAssertFalse(UpdateCheck.isPutOff(at: now + 30 * day, now: now), "noted by a clock that was wrong")
    }

    /// Notes about this Mac: they mean nothing on another one.
    func testNoneOfThisIsInAnExport() {
        for key in ["updateLater", "keysAskedFor", "keysReminded"] {
            XCTAssertFalse(SettingsTransfer.portableKeys.contains(key), key)
        }
    }
}
