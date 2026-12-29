import XCTest
@testable import VoiceOverAudioSplit

/// The App Store copy is signed without the exception that lets the app ask other apps
/// about their controls. What needs it is left out there, everywhere, and nothing else is.
@MainActor
final class EditionTests: XCTestCase {
    func testWhatTheCopyIsSignedForDecides() {
        func may(_ signed: [String: Any]) -> Bool { Edition.mayReadOtherApps { signed[$0] } }
        let sandbox = "com.apple.security.app-sandbox"
        XCTAssertTrue(may([:]), "no sandbox, nothing in the way")
        XCTAssertFalse(may([sandbox: true]), "the App Store copy")
        XCTAssertTrue(may([sandbox: true, Edition.exception: ["com.apple.axserver"]]))
        XCTAssertFalse(may([sandbox: true, Edition.exception: ["com.example.other"]]))
        XCTAssertTrue(Edition.readsOtherApps, "the tests run in the full copy")
        XCTAssertEqual(Command.offered, Command.allCases)
    }

    func testTheAppStoreCopyLeavesOutOnlyWhatNeedsOtherApps() {
        let offered = Command.offered(readsOtherApps: false)
        XCTAssertEqual(Set(Command.allCases).subtracting(offered), Set(Command.allCases.filter(\.needsOtherApps)))
        XCTAssertEqual(Command.allCases.count - offered.count, 18)
        // What the app is for, and what stands on a permission of its own, stays.
        for command in [Command.speechLeft, .quiet, .callCaptions, .describeImage, .describeVideo, .screenOCR, .readWindow,
                        .watchWindow, .openDownload, .whatsNext, .screenRecording, .voiceOverLessons] {
            XCTAssertTrue(offered.contains(command), "\(command)")
        }
        let grouped = CommandGroup.allCases.flatMap { $0.commands(readsOtherApps: false) }
        XCTAssertEqual(Set(grouped), Set(offered), "the groups in Settings and the guide list the same")
        for group in CommandGroup.allCases {
            XCTAssertFalse(group.commands(readsOtherApps: false).isEmpty, "\(group) has no empty heading")
        }
    }

    /// Settings move between copies: a key chosen for a command that isn't here is free.
    func testAKeyOfACommandThatIsLeftOutIsFree() {
        let custom = [Command.windowSwitcher.rawValue: Int64(13)]
        XCTAssertEqual(KeyMap.build(custom)[13], .windowSwitcher)
        let store = KeyMap.build(custom, from: Command.offered(readsOtherApps: false))
        XCTAssertEqual(store[13], .playing, "the command it belongs to by default has it again")
        XCTAssertEqual(store[123], .speechLeft)
        // As Settings saves it: choosing the key took it from the command that had it.
        let swapped = [Command.windowSwitcher.rawValue: Int64(13), Command.playing.rawValue: Key.none]
        XCTAssertEqual(KeyMap.build(swapped)[13], .windowSwitcher)
        XCTAssertEqual(KeyMap.build(swapped, from: Command.offered(readsOtherApps: false))[13], .playing)
        // A command whose key was taken away on purpose stays without one.
        XCTAssertNil(KeyMap.build([Command.playing.rawValue: Key.none], from: Command.offered(readsOtherApps: false))[13])
    }

    /// Without the question what is under the cursor, a photo counted as a dialog, and the
    /// model was free to make up the writing in it.
    func testWhatIsAsBigAsAPictureCountsAsOne() {
        func photo(_ width: CGFloat, _ height: CGFloat) -> Bool {
            AutoDescribe.isPicture(under: CGRect(x: 0, y: 0, width: width, height: height), readsOtherApps: false)
        }
        XCTAssertTrue(photo(203, 305))
        XCTAssertFalse(photo(120, 30), "a button")
    }

    /// The message sends you to Settings for these: not for a switch that isn't there.
    func testAnImportNamesOnlySwitchesThatAreThere() throws {
        XCTAssertTrue(SettingsTransfer.needsOtherApps.isSubset(of: SettingsTransfer.notByFile.keys))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "EditionTests"))
        defer { defaults.removePersistentDomain(forName: "EditionTests") }
        let file = try PropertyListSerialization.data(fromPropertyList: ["formatVersion": 1, "autoDescribeImages": true, "meetingChatAnnounce": true,
                                                                        "clipboardHistory": true], format: .xml, options: 0)
        XCTAssertEqual(try SettingsTransfer.importData(file, into: defaults, readsOtherApps: true).held, 3)
        XCTAssertEqual(try SettingsTransfer.importData(file, into: defaults, readsOtherApps: false).held, 1)
        XCTAssertNil(defaults.object(forKey: "autoDescribeImages"), "never switched on by a file")
    }

    func testVoiceCommandsOfTheAppStoreCopy() {
        let all = VoiceCommands.actions(readsOtherApps: true), store = VoiceCommands.actions(readsOtherApps: false)
        XCTAssertEqual(all.filter(\.needsOtherApps).count, 19)
        XCTAssertFalse(store.contains(where: \.needsOtherApps))
        XCTAssertEqual(all.count - 19 + 1, store.count, "one more, for the Mac's own microphone")
        func name(_ words: String, _ actions: [VoiceAction]) -> String? { VoiceCommands.match(words, in: actions)?.name }
        XCTAssertEqual(name("quiet everything", store), name("quiet everything", all))
        XCTAssertEqual(name("is my mic on", store), "Microphone")
        XCTAssertNil(name("leave the meeting", store))
        XCTAssertNil(name("camera off", store))
        XCTAssertNil(name("raise my hand", store))
        XCTAssertNil(name("switch window", store))
        // Nothing that is left out may be taken for something else that changes the sound.
        XCTAssertNil(name("mute me", store))
    }

    /// A task noticed by another app's window title is done when the learner says so.
    func testLessonTasksThatCannotBeSeen() {
        func task(_ check: Mission, _ reads: Bool) -> (String, Mission)? {
            guard case .mission(let task, let check, _) = LessonStep.doIt("Save it.", check, readsOtherApps: reads).kind else { return nil }
            return (task, check)
        }
        for check in [Mission.finderShowing(.downloads), .finderWindowTitled("X"), .documentSaved(app: "a", name: "b"), .settingsPage("VoiceOver")] {
            XCTAssertEqual(task(check, true)?.1, check)
            XCTAssertEqual(task(check, true)?.0, "Save it.")
            XCTAssertEqual(task(check, false)?.1, .yourWord)
            XCTAssertEqual(task(check, false)?.0, "Save it. Press Return here when you've done it.")
        }
        for check in [Mission.frontApp("com.apple.finder"), .safariMoreTabs, .safariAt(["apple.com"]), .typedInField, .yourWord] {
            XCTAssertEqual(task(check, false)?.1, check)
            XCTAssertEqual(task(check, false)?.0, "Save it.")
        }
    }

    func testMenuLinesThatSeparateNothingGo() {
        func menu(_ titles: String) -> NSMenu {
            let menu = NSMenu()
            for title in titles { menu.addItem(title == "-" ? .separator() : NSMenuItem(title: String(title), action: nil, keyEquivalent: "")) }
            menu.dropIdleSeparators()
            return menu
        }
        func text(_ menu: NSMenu) -> String { menu.items.map { $0.isSeparatorItem ? "-" : $0.title }.joined() }
        XCTAssertEqual(text(menu("a-b")), "a-b")
        XCTAssertEqual(text(menu("-a--b-")), "a-b")
        XCTAssertEqual(text(menu("ab---")), "ab")
        XCTAssertEqual(text(menu("--")), "")
        XCTAssertEqual(text(menu("")), "")
    }
}
