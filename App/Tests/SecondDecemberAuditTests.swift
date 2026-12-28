// SecondDecemberAuditTests.swift — what the audit of 28 December 2026 found, one test for each
// thing that was wrong. (Reminders have a file of their own, ReminderDaysTests.)

import XCTest
@testable import VoiceOverAudioSplit

final class SecondAuditVoiceTests: XCTestCase {
    private func phrases(_ said: String) -> [String] { VoiceCommands.match(said, in: VoiceCommands.all)?.phrases ?? [] }

    /// "Is my camera on?" turned the camera on, and "is the mic on?" unmuted the microphone.
    func testAQuestionChangesNothing() {
        for said in ["is my camera on", "Is the camera on?", "is my video on", "am I on camera"] {
            XCTAssertTrue(phrases(said).contains("camera status"), said)
        }
        for said in ["is the mic on", "is my mic on", "is my microphone muted", "am I muted"] {
            XCTAssertTrue(phrases(said).contains("mute status"), said)
        }
        for said in ["how do I turn my camera on", "did you mute my microphone", "is the zoom camera on", "why is my mic off", "are the call captions on"] {
            XCTAssertNil(VoiceCommands.match(said, in: VoiceCommands.all), said)
        }
        XCTAssertTrue(VoiceCommands.wasHeldBack("is the zoom camera on", in: VoiceCommands.all))
        XCTAssertFalse(VoiceCommands.wasHeldBack("blue monkey soup", in: VoiceCommands.all))
        // Asked for plainly or politely, it is done.
        for said in ["camera on", "please turn my camera on", "can you turn my camera on"] {
            XCTAssertTrue(phrases(said).contains("camera on"), said)
        }
    }

    /// The questions that commands are made of still work, in the words people use.
    func testQuestionsThatAreCommandsStillWork() {
        for (said, phrase) in ["what is next on my calendar": "what is next", "what time is it": "what time is it", "what's playing": "what s playing",
                               "what's on my calendar": "what s on my calendar", "how much memory is free": "memory usage", "where am I": "where am i",
                               "who is talking": "who is talking", "is there an update": "any updates", "what is my next meeting": "next meeting",
                               "how much disk space is left": "disk space", "can you see me": "can you see me"] {
            XCTAssertTrue(phrases(said).contains(phrase), "\(said): \(phrases(said))")
        }
    }

    func testADontChangesNothing() {
        for said in ["don't mute me", "do not turn my camera on", "don't leave the meeting", "never mute my microphone"] {
            XCTAssertNil(VoiceCommands.match(said, in: VoiceCommands.all), said)
            XCTAssertTrue(VoiceCommands.wasHeldBack(said, in: VoiceCommands.all), said)
        }
    }

    /// "Don't do it" holds "do it", and was taken as a yes to "Leave the meeting?".
    func testANotIsNeverAYes() {
        for said in ["don't do it", "do not do it", "Don't do it!", "not okay", "please don't do it", "not yet", "pas d'accord", "je ne confirme pas"] {
            XCTAssertNotEqual(VoiceCommand.answer(in: said), true, said)
        }
        XCTAssertEqual(VoiceCommand.answer(in: "don't do it"), false)
        XCTAssertEqual(VoiceCommand.answer(in: "do it"), true)
        XCTAssertEqual(VoiceCommand.answer(in: "yes please"), true)
        XCTAssertNil(VoiceCommand.answer(in: "kein Problem"))
        for said in ["mach das nicht", "nicht okay"] { XCTAssertEqual(VoiceCommand.answer(in: said), false, said) }
    }
}

final class SecondAuditSafetyTests: XCTestCase {
    /// "Microphone muted" was said while one that can't be muted went on being heard.
    func testAMicrophoneThatStaysLiveIsNamed() {
        XCTAssertEqual(AudioSystem.mutedWords(stillLive: []), "Microphone muted")
        let words = AudioSystem.mutedWords(stillLive: ["Podium USB"])
        XCTAssertTrue(words.contains("but not Podium USB"), words)
        XCTAssertTrue(AudioSystem.mutedWords(stillLive: ["A", "B"]).contains("A and B"))
    }

    /// "2.5 mg" was a repeat of a misread "25 mg": the right dose was never said nor copied.
    func testADoseWithADecimalPointIsAnotherDose() {
        XCTAssertFalse(LabelReader.isRepeat("Warfarin 2.5 mg tablets", of: ["Warfarin 25 mg tablets"]))
        XCTAssertFalse(LabelReader.isRepeat("Warfarin 25 mg tablets", of: ["Warfarin 2.5 mg tablets"]))
        XCTAssertFalse(LabelReader.isRepeat("Take 1-2 tablets daily", of: ["Take 12 tablets daily"]))
        XCTAssertFalse(LabelReader.isRepeat("Dose 1,25 mg pro Tag", of: ["Dose 12,5 mg pro Tag"]))
        XCTAssertTrue(LabelReader.isRepeat("Warfarin 2,5 mg tablets", of: ["Warfarin 2.5 mg tablets"]), "the same number, written the other way")
        XCTAssertTrue(LabelReader.isRepeat("WARFARIN 2.5mg tablets", of: ["Warfarin 2.5 mg tablets"]))
        // And the listener is told that the two readings are of one line.
        XCTAssertTrue(LabelReader.differsOnlyInNumbers("Warfarin 2.5 mg tablets", from: ["Warfarin 25 mg tablets"]))
        XCTAssertFalse(LabelReader.differsOnlyInNumbers("Warfarin 2.5 mg tablets", from: ["Take one daily"]))
        XCTAssertFalse(LabelReader.differsOnlyInNumbers("Warfarin 2.5 mg tablets", from: ["Warfarin 2.5 mg tablets"]))
    }

    /// With a video player kept on top, the window behind it was pictured, and could be sent.
    func testTheVideoIsNeverAnotherAppsWindow() {
        typealias Window = (owner: pid_t?, layer: Int)
        let mail: Window = (owner: 20, layer: 0), player: Window = (owner: 10, layer: 0), onTop: Window = (owner: 10, layer: 3)
        XCTAssertEqual(ScreenPicture.choice(among: [mail, player], front: 10, ofNoOther: true), 1)
        XCTAssertEqual(ScreenPicture.choice(among: [onTop, mail], front: 10, ofNoOther: true), 0)
        XCTAssertNil(ScreenPicture.choice(among: [mail], front: 10, ofNoOther: true), "this was described as the video")
        XCTAssertNil(ScreenPicture.choice(among: [mail], front: nil, ofNoOther: true))
        // Reading a window stays on the Mac, and may take the next one.
        XCTAssertEqual(ScreenPicture.choice(among: [mail], front: 10, ofNoOther: false), 0)
        XCTAssertEqual(ScreenPicture.choice(among: [onTop, player], front: 10, ofNoOther: false), 1, "the window before its panels")
    }
}

final class SecondAuditMeetingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func event(_ title: String, _ start: TimeInterval, _ end: TimeInterval, link: Bool = true, unanswered: Bool = false) -> AgendaEvent {
        AgendaEvent(title: title, start: now.addingTimeInterval(start * 60), end: now.addingTimeInterval(end * 60),
                    texts: link ? ["https://zoom.us/j/1"] : [], unanswered: unanswered)
    }
    private func joined(_ events: [AgendaEvent]) -> String? { AgendaLogic.toJoin(events, now: now)?.event.title }

    /// Two minutes into a meeting, the link of the one after it was opened.
    func testTheMeetingThatIsOnComesFirst() {
        XCTAssertEqual(joined([event("Now", -2, 28), event("Next", 28, 58)]), "Now")
        XCTAssertEqual(joined([event("Now", -26, 4), event("Next", 4, 34)]), "Next", "about to begin: that is the one to get into")
        XCTAssertEqual(joined([event("Next", 20, 50)]), "Next")
        XCTAssertNil(joined([event("Later", 40, 70)]))
        XCTAssertNil(joined([event("Over", -60, -1)]))
    }

    /// An entry without a link that started later hid the call, and "no meeting" was said.
    func testAMeetingWithALinkIsFoundBehindOneWithout() {
        XCTAssertEqual(joined([event("Call", -20, 40), event("Lunch order", -5, 25, link: false)]), "Call")
        XCTAssertEqual(joined([event("Room", 10, 40, link: false), event("Call", 10, 40)]), "Call")
        XCTAssertEqual(joined([event("Spam", -1, 30, unanswered: true), event("Accepted", -10, 40)]), "Accepted")
        XCTAssertEqual(joined([event("Spam", -1, 30, unanswered: true)]), "Spam")
    }

    /// Teams was open behind a Zoom call: "Leave the Microsoft Teams meeting?", and Zoom's was left.
    func testTheLeaveQuestionNamesAnAppOnlyWhenItCanBeNoOther() {
        XCTAssertEqual(MeetingHelpers.leaveQuestion(running: [.zoom, .teams]), "Leave the meeting?")
        XCTAssertEqual(MeetingHelpers.leaveQuestion(running: []), "Leave the meeting?")
        XCTAssertTrue(MeetingHelpers.leaveQuestion(running: [.zoom]).lowercased().contains("zoom"))
    }

    /// "yes" from the same person twice: the first was read again with the second.
    func testAMessageWithTheSameWordsIsReadOnce() {
        let before = ["Ana | yes", "Ben | what time?", "Ana | three"]
        XCTAssertEqual(MeetingHelpers.newRows(previous: before, current: before + ["Ana | yes"]), [3])
        XCTAssertEqual(MeetingHelpers.newRows(previous: [], current: ["Ana | yes", "Ana | yes"]), [0, 1])
        XCTAssertEqual(MeetingHelpers.newRows(previous: nil, current: before), [])
        XCTAssertEqual(MeetingHelpers.newMessages(previous: before, current: before + ["Ana | yes"]), ["Ana | yes"])
    }

    /// With the call on loudspeakers these read the screen to whoever asked for it.
    func testWhatReadsTheScreenAloudIsGuarded() {
        for said in ["where am I", "read the chat", "what did VoiceOver say", "repeat that"] {
            XCTAssertEqual(VoiceCommands.match(said, in: VoiceCommands.all)?.guarded, true, said)
        }
    }

    /// With rules for a site and a part of it, which one was used changed from start to start.
    func testTheClosestSiteWins() {
        let rules = ["youtube.com": "video", "music.youtube.com": "music"]
        XCTAssertEqual(SitePresets.match(host: "music.youtube.com", in: rules), "music")
        XCTAssertEqual(SitePresets.match(host: "www.music.youtube.com", in: rules), "music")
        XCTAssertEqual(SitePresets.match(host: "www.youtube.com", in: rules), "video")
    }
}

final class SecondAuditSoundTests: XCTestCase {
    /// AirPods chosen for speech are the Mac's output once connected: one device, not two.
    func testTheSpeechDeviceIsOnlyAnotherOne() {
        let devices = [OutputDevice(id: 1, uid: "pods", name: "AirPods"), OutputDevice(id: 2, uid: "speakers", name: "Speakers")]
        XCTAssertEqual(Controller.speechDevice(chosen: "pods", output: "speakers", among: devices), "AirPods")
        XCTAssertNil(Controller.speechDevice(chosen: "pods", output: "pods", among: devices))
        XCTAssertNil(Controller.speechDevice(chosen: "", output: "speakers", among: devices))
        XCTAssertNil(Controller.speechDevice(chosen: "gone", output: "speakers", among: devices))
    }

    /// From the tenth on, in alphabetical order, rules were ignored, and "Zoom muted" was said.
    func testRulesThatChangeSomethingGetTheirPlacesFirst() {
        var rules = (1...10).map { AppRule(name: "App \($0)", bundleID: "com.example.app\($0)") }
        rules.append(AppRule(name: "Zoom", bundleID: "us.zoom.xos", muted: true))
        XCTAssertEqual(Controller.ruleOrder(rules).first, "us.zoom.xos")
        XCTAssertEqual(Controller.ruleOrder(rules).count, 11)
        // With room for all, nothing is moved: a new order means a gap in the sound.
        XCTAssertEqual(Controller.ruleOrder(Array(rules.suffix(3))), rules.suffix(3).map(\.bundleID))
        XCTAssertEqual(Splitter.mostAppRules, 9)
    }

    /// The light detector and the listening test went over a low volume limit.
    func testTonesMadeAsTheyPlayKeepToTheLimit() {
        let limit = Float(pow(10, -24.0 / 20))
        XCTAssertLessThanOrEqual(Tones.volume(limit: limit, peak: 0.12) * 0.12, limit * 1.001)
        XCTAssertEqual(Tones.volume(limit: nil, peak: 0.12), 1)
        XCTAssertEqual(HearingTest.loudest(limit: nil), -10)
        XCTAssertEqual(HearingTest.loudest(limit: -24), -24)
        XCTAssertEqual(HearingTest.loudest(limit: -3), -10)
    }

    /// At 16 kHz the 8000 hertz tone is silence, and was saved as a hearing loss.
    func testTheListeningTestNeedsAnOutputThatCanPlayItsTones() {
        XCTAssertFalse(HearingTest.canTest(atRate: 8000))
        XCTAssertFalse(HearingTest.canTest(atRate: 16000))
        XCTAssertTrue(HearingTest.canTest(atRate: 24000))
        XCTAssertTrue(HearingTest.canTest(atRate: 44100))
    }

    /// The Mac's time asleep counts too.
    func testTheTimeSinceTheStartIsByTheClock() {
        XCTAssertGreaterThanOrEqual(ResourceMonitor.timeSinceStart(), ProcessInfo.processInfo.systemUptime - 5)
    }

    func testAFullBatteryIsNotCharging() {
        XCTAssertEqual(SystemEvents.powerWords(percent: 80, onPower: true, charging: true), "Charging, 80 percent")
        XCTAssertEqual(SystemEvents.powerWords(percent: 80, onPower: true, charging: false), "On power, 80 percent")
        XCTAssertEqual(SystemEvents.powerWords(percent: 80, onPower: false, charging: false), "Not charging, 80 percent")
    }

    /// A file made on this Mac is no download; one that macOS marked is.
    func testOnlyWhatCameFromElsewhereIsADownload() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("x".utf8).write(to: file)
        // (A sandboxed app's own files get the mark from macOS: taken off first.)
        removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        if getxattr(file.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) < 0 { XCTAssertFalse(SystemEvents.isDownload(file)) }
        XCTAssertFalse(SystemEvents.isDownload(file.appendingPathExtension("gone")))
    }

    /// "Everything is back as it was" was said of a device that had been switched off.
    func testUndoingSaysWhatCouldNotBePutBack() {
        let safety = SoundSafety()
        safety.runsInTests = true
        let asks = Preferences.shared.confirmSoundChanges
        Preferences.shared.confirmSoundChanges = true
        defer { Preferences.shared.confirmSoundChanges = asks }
        var answer: ((Bool) -> Void)?
        safety.note("outputDevice", "the output device", restoreThen: { answer = $0 })
        safety.undo()
        let before = Announcer.lastText
        XCTAssertFalse(safety.isWaiting)
        answer?(false)
        XCTAssertNotEqual(Announcer.lastText, before, "said once the device has answered")
        XCTAssertTrue(Announcer.lastText.contains("isn't there any more"), Announcer.lastText)
        safety.note("x", "x") {}
        safety.undo()
        XCTAssertEqual(Announcer.lastText, "Sound setting undone. Everything is back as it was.")
    }
}

final class SecondAuditSettingsTests: XCTestCase {
    /// A caption size of 0 in a settings file ended the app at every start.
    func testACaptionSizeOfNothingIsSurvived() {
        XCTAssertEqual(Captions.lines(textSize: 0, height: 200), 1)
        XCTAssertEqual(Captions.lines(textSize: -5, height: 200), 1)
        XCTAssertGreaterThan(Captions.lines(textSize: 40, height: 200), 1)
    }

    func testAFileCannotLoosenTheLimitOrTurnTheHistoryOn() throws {
        let name = "SecondAudit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "volumeLimit")
        defaults.set(-20, forKey: "volumeLimitLevel")
        defaults.set(false, forKey: "speechHistory")
        func file(_ settings: [String: Any]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: settings.merging(["formatVersion": 1]) { a, _ in a }, format: .xml, options: 0)
        }
        try SettingsTransfer.importData(file(["volumeLimitLevel": -1, "speechHistory": true]), into: defaults)
        XCTAssertEqual(defaults.integer(forKey: "volumeLimitLevel"), -20)
        XCTAssertFalse(defaults.bool(forKey: "speechHistory"))
        try SettingsTransfer.importData(file(["volumeLimitLevel": -24]), into: defaults)
        XCTAssertEqual(defaults.integer(forKey: "volumeLimitLevel"), -24, "a file may make it stricter")
    }

    /// With the split on the left already, the first step's key turned it off, and
    /// "VoiceOver is in your left ear" was said.
    func testATutorialStepIsDoneOnlyWhenItWorked() {
        let last = Tutorial.lessons.count - 1
        XCTAssertTrue(Tutorial.isDone(step: 0, side: .left))
        XCTAssertFalse(Tutorial.isDone(step: 0, side: nil))
        XCTAssertTrue(Tutorial.isDone(step: last, side: nil))
        XCTAssertFalse(Tutorial.isDone(step: last, side: .left))
        XCTAssertTrue(Tutorial.isDone(step: 2, side: nil))
        XCTAssertEqual(Tutorial.lessons[0].command, .speechLeft)
        XCTAssertEqual(Tutorial.lessons[last].command, .speechLeft)
    }

    /// A built-in command took the key of one of the user's own, and nobody was told.
    func testATakenKeyIsFound() throws {
        let key = try XCTUnwrap(Command.allCases.compactMap(\.defaultKey).first)
        let mine = UserCommand(name: "Mine", kind: .shortcut, target: "Mine", key: key)
        XCTAssertEqual(KeyMap.taken(custom: [:], from: [mine]).map(\.name), ["Mine"])
        let free = UserCommand(name: "Free", kind: .shortcut, target: "Free", key: nil)
        XCTAssertTrue(KeyMap.taken(custom: [:], from: [free]).isEmpty)
    }

    func testAKeyThatWasNotRemovedIsNotCalledRemoved() {
        XCTAssertTrue(APIKey.isGone(errSecSuccess))
        XCTAssertTrue(APIKey.isGone(errSecItemNotFound))
        XCTAssertFalse(APIKey.isGone(errSecAuthFailed))
        XCTAssertFalse(APIKey.isGone(errSecInteractionNotAllowed))
    }
}
