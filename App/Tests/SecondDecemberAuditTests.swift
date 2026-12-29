// SecondDecemberAuditTests.swift — what the audit of 28 December 2026 found, one test for each
// thing that was wrong. (Reminders have a file of their own, ReminderDaysTests.)

import CoreText
import PDFKit
import SwiftUI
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
        for said in ["don't do it", "do not do it", "Don't do it!", "not okay", "please don't do it", "not yet", "pas d'accord", "je ne confirme pas",
                     "I can't confirm", "can't do it", "I won't confirm"] {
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
        XCTAssertEqual(joined([event("Unanswered", -1, 30, unanswered: true), event("Accepted", 28, 58)]), "Unanswered", "that is the one that is on")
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
        if getxattr(file.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) < 0 { XCTAssertNil(SystemEvents.downloadMark(of: file)) }
        XCTAssertNil(SystemEvents.downloadMark(of: file.appendingPathExtension("gone")))
        XCTAssertFalse(SystemEvents.isNewDownload(mark: nil, known: []))
        XCTAssertTrue(SystemEvents.isNewDownload(mark: "one", known: ["two"]))
        XCTAssertFalse(SystemEvents.isNewDownload(mark: "one", known: ["one"]), "unpacked from a download that was announced already")
    }

    /// "Command S" with the layer open silenced VoiceOver, and saved nothing.
    func testAnotherAppsShortcutLeavesTheLayer() {
        func leaves(_ flags: CGEventFlags, _ own: ShortcutModifier) -> Bool { Hotkeys.leavesLayer(flags, own: own, capsLockHeld: false) }
        XCTAssertTrue(leaves(.maskCommand, .option))
        XCTAssertTrue(leaves([.maskControl, .maskAlternate], .option), "the VO keys")
        XCTAssertTrue(leaves(.maskAlternate, .command))
        XCTAssertFalse(leaves([], .option))
        XCTAssertFalse(leaves(.maskShift, .option))
        XCTAssertFalse(leaves(.maskAlternate, .option), "the app's own modifier may still be held")
        XCTAssertFalse(leaves(.maskCommand, .command))
        XCTAssertTrue(Hotkeys.leavesLayer(.maskAlphaShift, own: .option, capsLockHeld: true), "Caps Lock as the VO key")
        XCTAssertFalse(Hotkeys.leavesLayer(.maskAlphaShift, own: .option, capsLockHeld: false), "Caps Lock only switched on")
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

    /// Written again before the restart, a file with the volume limit in it put the limit
    /// into every preset: by then it was on.
    func testImportedSettingsWrittenAgainStayTheSame() throws {
        let name = "SecondAudit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "volumeLimit")
        defaults.set(5, forKey: "balanceStep")
        let presets = try JSONEncoder().encode([Preset]())
        let movies = Preset(name: "Movies", split: "off", balance: 0, layout: .opposite, stereoOthers: false, ducking: false, duckingAmount: 10,
                            callMode: .split, clarity: false, leveler: false, volumeLimit: false, volumeLimitLevel: -6, oneEar: .off, earBalance: 0)
        let file = try PropertyListSerialization.data(fromPropertyList: ["formatVersion": 1, "volumeLimit": true, "balanceStep": 3,
                                                                         "presets": JSONEncoder().encode([movies])], format: .xml, options: 0)
        let result = try SettingsTransfer.importData(file, into: defaults)
        XCTAssertTrue(defaults.bool(forKey: "volumeLimit"))
        // The app writes its old ones over them while the message waits.
        defaults.set(5, forKey: "balanceStep")
        defaults.set(presets, forKey: "presets")
        SettingsTransfer.write(result.values, into: defaults)
        XCTAssertEqual(defaults.integer(forKey: "balanceStep"), 3)
        let kept = try XCTUnwrap(defaults.data(forKey: "presets").flatMap { JSONDecoder().decodeList(Preset.self, from: $0) })
        XCTAssertEqual(kept.map(\.volumeLimit), [false])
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

/// Pictures, money, scans and documents (findings 5 to 27 of 4-pictures.md).
final class SecondAuditPictureTests: XCTestCase {
    private func line(_ text: String, sure: Double = 1) -> PictureWords.Line { .init(text: text, height: 26, letterWidth: 12, confidence: sure) }

    func testWordsTheRecognitionIsNotSureOfAreNotSaid() {
        XCTAssertTrue(line("Magic").isClear)
        XCTAssertFalse(line("Prosl", sure: 0.5).isClear)
        let said = PictureWords.said(scene: "A sign.", hasWriting: true, lines: [line("SPRING FAIR"), line("Speen 0f to 1", sure: 0.3)])
        XCTAssertTrue(said.contains("SPRING FAIR") && !said.contains("Speen"), said)
        XCTAssertNotEqual(said, PictureWords.said(scene: "A sign.", hasWriting: true, lines: [line("SPRING FAIR")]), "says that there is more")
    }

    func testAPhotoIsNeverReadByTheModelHoweverClearItsTitle() async {
        let poster = [line("SPRING FAIR")]
        func way(_ isDescription: Bool, _ asked: PictureTalk.Asked) async -> PictureTalk.Way {
            await PictureTalk.way(isDescription: isDescription, isPhoto: true, lines: poster) { asked }
        }
        let first = await way(true, .reading), color = await way(false, .seeing), below = await way(false, .reading)
        XCTAssertEqual(first, .look)
        XCTAssertEqual(color, .withoutWriting)
        guard case .say(let words) = below else { return XCTFail("\(below)") }
        XCTAssertTrue(words.contains("SPRING FAIR"), words)
    }

    /// In a long talk the oldest text goes first; the words from the picture mustn't.
    func testTheWordsOfAPictureStayInALongTalk() {
        var talk: [[String: Any]] = [["role": "user", "content": "Describe this."]]
        for number in 1...40 {
            talk.append(["role": "assistant", "content": "Answer \(number). " + String(repeating: "word ", count: 80)])
            talk.append(["role": "user", "content": "Question \(number)?"])
        }
        let texts = PictureTalk.parts(of: talk, with: "Total 45.00").compactMap { part -> String? in
            if case .text(let text) = part { text } else { nil }
        }
        XCTAssertEqual(texts.last, "Question 40?")
        XCTAssertTrue(texts.dropLast().last?.contains("Total 45.00") == true)
        XCTAssertTrue(texts.dropLast().last?.hasPrefix("When you say what is written") == true, "the rule before the words, so that it isn't cut")
    }

    func testAValueThatCannotBeReadOnTheMoneyIsDoubted() {
        let english = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")
        func borneOut(_ answer: String, _ read: [String], _ locale: Locale = english) -> Bool { MoneyReader.isBorneOut(answer, by: read, locale: locale) }
        XCTAssertTrue(borneOut("This is a 20 euro note.", ["20", "EURO", "S1234567890"]))
        XCTAssertFalse(borneOut("This is a 50 euro note.", ["20", "EURO"]))
        XCTAssertFalse(borneOut("This is a 20 dollar bill.", []))
        XCTAssertTrue(borneOut("This is a twenty dollar bill.", ["TWENTY DOLLARS"]))
        XCTAssertFalse(borneOut("Das ist ein Zwanzig-Euro-Schein.", ["10 EURO"], german))
        XCTAssertTrue(borneOut("Das ist ein 20-Euro-Schein.", ["20"], german))
        XCTAssertFalse(borneOut("One hundred dollars.", ["20"]))
        // How many there are, and what they come to, stand on no note.
        XCTAssertTrue(borneOut("Two 20 euro notes, 40 euros in total.", ["20", "EURO", "20"]))
        XCTAssertTrue(borneOut("A 20 euro note and a 10 euro note, 30 euros in total.", ["20", "10"]))
        XCTAssertFalse(borneOut("A 20 euro note and a 10 euro note, 50 euros in total.", ["20", "10"]))
        XCTAssertFalse(borneOut("Two 50 euro notes.", ["20", "EURO"]))
        XCTAssertTrue(borneOut("Zwei 20-Euro-Scheine.", ["20"], german))
        XCTAssertTrue(borneOut("This is a 1,000 yen note.", ["1000", "YEN"]))
        XCTAssertFalse(borneOut("This is a 1,000 yen note.", ["10000", "YEN"]))
        XCTAssertTrue(borneOut("No money is visible. Hold it about 20 centimeters from the camera.", []), "how to hold it is no value")
    }

    func testWatchingAWindowKeepsNewLinesUntilTheyAreSaid() {
        var memory = ScreenWatchLogic.Memory(["Installing", "Time left: 60"])
        var time = Date(timeIntervalSince1970: 1_000_000), said: [[String]] = []
        for look in 1...12 {
            time += 4
            var now = ["Installing", "Time left: \(60 - look)"]
            if look >= 5 { now.append("Installation complete") }
            said.append(memory.toSay(now: now, at: time))
        }
        XCTAssertEqual(said[0], ["Time left: 59"])
        XCTAssertTrue(said[4].isEmpty, "a clock that runs is said now and then")
        XCTAssertEqual(said.filter { $0.contains("Installation complete") }.count, 1, "once, and not lost")
        XCTAssertTrue(memory.toSay(now: memory.lines, at: time + 4).isEmpty)
    }

    func testATitleIsNotAHeading() throws {
        let paragraph = "<w:p><w:r><w:t>Text.</w:t></w:r></w:p>"
        let document = "<w:p><w:pPr><w:pStyle w:val=\"Title\"/></w:pPr><w:r><w:t>Report</w:t></w:r></w:p>" + String(repeating: paragraph, count: 20)
        let findings = DocumentCheck.checkWord(["word/document.xml": Data("<w:document><w:body>\(document)</w:body></w:document>".utf8)])
        XCTAssertTrue(findings.contains { $0.problem == String(localized: "There are no headings.") }, "\(findings.map(\.problem))")
    }

    func testTwoThatAskTheSameAppTakeTurns() {
        var turns = AskTurns()
        turns.asked("speech history")
        XCTAssertFalse(turns.givesWay("speech history", now: 10), "nobody else is waiting")
        turns.wasRefused("cursor", now: 10)
        XCTAssertTrue(turns.givesWay("speech history", now: 10.2))
        XCTAssertFalse(turns.givesWay("cursor", now: 10.2))
        XCTAssertFalse(turns.givesWay("speech history", now: 20), "one that no longer asks isn't waited for")
        turns.asked("cursor")
        XCTAssertFalse(turns.givesWay("speech history", now: 10.4))
    }

    /// Both ask three times a second, the cursor always just after the history, and each
    /// answer is followed by a rest longer than the time between them.
    func testTheCursorIsAskedForBesideTheSpeechHistory() {
        var budget = AskBudget(), turns = AskTurns(), asked: [String: Int] = [:]
        for look in 0..<200 {
            for (asker, offset) in [("speech history", 0.0), ("cursor", 0.15)] {
                let now = Double(look) * 0.35 + offset
                if turns.givesWay(asker, now: now) { continue }
                guard budget.mayAsk(now: now) else { turns.wasRefused(asker, now: now); continue }
                turns.asked(asker)
                budget.asked(from: now, to: now + 0.012)
                asked[asker, default: 0] += 1
            }
        }
        XCTAssertGreaterThan(asked["cursor"] ?? 0, 60, "\(asked)")
        XCTAssertGreaterThan(asked["speech history"] ?? 0, 60, "\(asked)")
    }

    func testNotKnowingTheCursorIsNotThereBeingNone() {
        XCTAssertEqual(VoiceOverText.Cursor(nil), .nowhere)
        XCTAssertNotEqual(VoiceOverText.Cursor(nil), .notKnown)
        XCTAssertEqual(VoiceOverText.Cursor(CGRect(x: 1, y: 2, width: 3, height: 4)), .at(CGRect(x: 1, y: 2, width: 3, height: 4)))
    }

    func testWhatIsComparedOfAPicturesWriting() {
        XCTAssertNotEqual(AutoDescribe.writing(of: [line("Revenue up 4 percent")]), AutoDescribe.writing(of: [line("Revenue down 9 percent")]))
        XCTAssertEqual(AutoDescribe.writing(of: [line("Title"), line("blur", sure: 0.3)]), AutoDescribe.writing(of: [line("Title")]))
    }

    func testAFailedDescriptionIsTold() {
        let picture: [String: Any] = ["role": "user", "content": [["type": "image", "source": [:] as [String: Any]], ["type": "text", "text": "Describe this."]]]
        let kept = AssistantModel.afterFailure(of: picture)
        XCTAssertEqual(kept.map { $0["role"] as? String }, ["user", "assistant"])
        XCTAssertTrue(Claude.hasImage(kept[0]), "a further question is about the picture")
        let none = AssistantModel.afterFailure(of: ["role": "user", "content": [["type": "text", "text": "Describe this."]]])
        let said = ((none[1]["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(said.contains("not seen anything"), said)
    }

    // MARK: Files

    /// A PDF of one page, drawn by `draw` in a space of `width` by `height` points.
    private func pdf(width: CGFloat = 600, height: CGFloat = 800, _ draw: (CGContext) -> Void) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: data)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        draw(context)
        context.endPDFPage()
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: data as Data))
    }

    private func put(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, in context: CGContext) {
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont(name: "Helvetica", size: size)!])), context)
    }

    private func page(_ lines: [String], width: Int = 1200, height: Int = 1600, x: CGFloat = 100, size: CGFloat = 40) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (number, line) in lines.enumerated() { put(line, x: x, y: CGFloat(height) - size * 2 * CGFloat(number + 2), size: size, in: context) }
        return try XCTUnwrap(context.makeImage())
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("audit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testAScanWithAStampIsReadFromItsPicture() throws {
        let scan = try page(["Dear reader", "The library opens at nine", "and closes at five", "on every working day"])
        let document = try pdf { context in
            context.draw(scan, in: CGRect(x: 0, y: 0, width: 600, height: 800))
            put("Scanned with PhoneScan", x: 20, y: 10, size: 9, in: context)
        }
        let url = try folder().appendingPathComponent("scan.pdf")
        XCTAssertTrue(document.write(to: url))
        let done = expectation(description: "read")
        DispatchQueue.global().async { [self] in
            let text = ScanReader.text(in: url), lines = AccessiblePDF.lines(in: url).joined().map(\.text).joined(separator: " ")
            for found in [text, lines] { XCTAssertTrue(found.contains("The library opens at nine"), found) }
            XCTAssertTrue(DocReaderModel.hasScannedPages(url))
            XCTAssertTrue(ScanReader.text(in: url, while: { false }).isEmpty, "stopped when the window is closed")
            _ = self
            done.fulfill()
        }
        wait(for: [done], timeout: 60)
    }

    func testAPageOfTextWithALogoIsNotAScan() {
        XCTAssertFalse(PDFPages.isLikelyScan(letters: 900, pictures: [(2000, 2600)], page: CGSize(width: 600, height: 800)))
        XCTAssertFalse(PDFPages.isLikelyScan(letters: 40, pictures: [(200, 100)], page: CGSize(width: 600, height: 800)))
        XCTAssertTrue(PDFPages.isLikelyScan(letters: 40, pictures: Array(repeating: (width: 1700, height: 200), count: 11), page: CGSize(width: 600, height: 800)), "in strips")
        XCTAssertTrue(PDFPages.isLikelyScan(letters: 0, pictures: [], page: CGSize(width: 600, height: 800)))
    }

    /// Drawn sideways, as a page that is turned a quarter to be read.
    func testLinesOnATurnedPageLieAsTheyAreRead() throws {
        for turn in [90, 180, 270] {
            let document = try pdf(width: turn == 180 ? 600 : 800, height: turn == 180 ? 800 : 600) { context in
                switch turn {
                case 90: context.translateBy(x: 800, y: 0)
                case 180: context.translateBy(x: 600, y: 800)
                default: context.translateBy(x: 0, y: 600)
                }
                context.rotate(by: CGFloat(turn) * .pi / 180)
                put("A large title", x: 50, y: 700, size: 30, in: context)
                put("The first line of the text runs along here for a while.", x: 50, y: 600, size: 12, in: context)
                put("The second one is short.", x: 50, y: 560, size: 12, in: context)
            }
            let page = try XCTUnwrap(document.page(at: 0))
            page.rotation = turn
            let lines = AccessiblePDF.ownLines(of: page)
            XCTAssertEqual(AccessiblePDF.readingOrder(lines).map { String($0.text.prefix(8)) }, ["A large ", "The firs", "The seco"], "turned by \(turn)")
            XCTAssertTrue(lines.allSatisfy { $0.box.width > $0.box.height }, "turned by \(turn): \(lines.map(\.box))")
            guard case .heading(_, let title)? = AccessiblePDF.blocks(from: lines).first else { return XCTFail("turned by \(turn)") }
            XCTAssertEqual(title, "A large title")
        }
    }

    func testEveryPageOfATIFFIsRead() throws {
        let url = try folder().appendingPathComponent("fax.tiff")
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.tiff" as CFString, 3, nil))
        for name in ["Page one", "Page two", "Page three"] { CGImageDestinationAddImage(file, try page([name], width: 600, height: 300), nil) }
        XCTAssertTrue(CGImageDestinationFinalize(file))
        XCTAssertEqual(PictureFile.each(in: url) { TextRecognition.text(in: $0) }, ["Page one", "Page two", "Page three"])
        var asked = 0
        XCTAssertEqual(PictureFile.each(in: url, while: { asked += 1; return asked == 1 }) { $0.width }.count, 1)
    }

    /// A till receipt after a letter was left out as a smaller copy of it, without a word.
    func testOnlyASmallerCopyOfTheSamePageIsLeftOut() throws {
        let letter = try page(["Dear Amena", "this is a letter"], width: 1200, height: 600)
        let receipt = try page(["Milk 2.10"], width: 400, height: 600), small = try page(["Dear Amena", "this is a letter"], width: 600, height: 300, x: 50, size: 20)
        XCTAssertFalse(PictureFile.isSmallerCopy(receipt, of: letter))
        let context = try XCTUnwrap(CGContext(data: nil, width: 600, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.interpolationQuality = .high
        context.draw(letter, in: CGRect(x: 0, y: 0, width: 600, height: 300))
        XCTAssertTrue(PictureFile.isSmallerCopy(try XCTUnwrap(context.makeImage()), of: letter))
        XCTAssertEqual(small.width, 600)
    }

    /// Some programs put a page's picture inside a drawing, and what all pages draw with into
    /// the group they belong to: such a scan was taken for an empty page.
    func testAPictureInsideADrawingOfTheGroupIsFound() throws {
        let objects = ["<< /Type /Catalog /Pages 2 0 R >>",
                       "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 600 800] /Resources << /XObject << /F1 5 0 R >> >> >>",
                       "<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>",
                       "<< /Length 6 >>\nstream\n/F1 Do\nendstream",
                       "<< /Type /XObject /Subtype /Form /BBox [0 0 600 800] /Resources << /XObject << /I1 6 0 R >> >> /Length 6 >>\nstream\n/I1 Do\nendstream",
                       "<< /Type /XObject /Subtype /Image /Width 1700 /Height 2200 /ColorSpace /DeviceGray /BitsPerComponent 8 /Length 1 >>\nstream\n0\nendstream"]
        var file = "%PDF-1.4\n", places: [Int] = []
        for (index, object) in objects.enumerated() {
            places.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let table = file.utf8.count
        file += "xref\n0 7\n0000000000 65535 f \n" + places.map { String(format: "%010d 00000 n \n", $0) }.joined()
            + "trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF\n"
        let page = try XCTUnwrap(PDFDocument(data: Data(file.utf8))?.page(at: 0))
        let found = PDFPages.pictures(on: page)
        XCTAssertEqual(found.map(\.width), [1700])
        XCTAssertTrue(PDFPages.isCovered(by: found, page: CGSize(width: 600, height: 800)))
        XCTAssertFalse(PDFPages.isCovered(by: [(200, 100)], page: CGSize(width: 600, height: 800)), "a drawing on an empty page")
    }

    /// Two slides that differ in one line look alike from afar, and not up close.
    func testAChangedLineIsSeenInTheDetail() throws {
        let one = try page(["Sales in 2025", "Up by ten percent"]), same = try page(["Sales in 2025", "Up by ten percent"])
        let other = try page(["Sales in 2025", "Down a bit in May"])
        XCTAssertTrue(Pictures.sameInDetail(Pictures.detail(of: one), Pictures.detail(of: same)))
        XCTAssertFalse(Pictures.sameInDetail(Pictures.detail(of: one), Pictures.detail(of: other)))
        XCTAssertFalse(Pictures.sameInDetail(nil, Pictures.detail(of: other)))
    }

    /// "What is it doing?" went to the model without a word of what "it" is.
    func testAFollowUpQuestionKnowsWhatWasSaid() {
        let picture: [String: Any] = ["role": "user", "content": [["type": "image"], ["type": "text", "text": "Describe this picture."]]]
        XCTAssertEqual(PictureTalk.before(last: [picture]), "", "nothing was said yet")
        let words = PictureTalk.before(last: [picture, ["role": "assistant", "content": "A brown dog."], ["role": "user", "content": "What is it doing?"]])
        XCTAssertTrue(words.contains("You told them: \"A brown dog.\""), words)
        XCTAssertFalse(words.contains("What is it doing?"), "that is the question itself")
    }

    func testTwoColumnsAreReadOneAfterTheOther() throws {
        let left = ["The harbor was quiet", "when the first boats", "came back with their", "nets full of herring", "and the gulls behind"]
        let right = ["In the town above it", "the bakers had begun", "to carry out the new", "loaves in tall white", "baskets to the shops"]
        let both = try page(left, width: 1400, height: 700)
        let context = try XCTUnwrap(CGContext(data: nil, width: 1400, height: 700, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.draw(both, in: CGRect(x: 0, y: 0, width: 1400, height: 700))
        for (number, line) in right.enumerated() { put(line, x: 800, y: 700 - 80 * CGFloat(number + 2), size: 40, in: context) }
        let text = TextRecognition.text(in: try XCTUnwrap(context.makeImage()))
        let first = try XCTUnwrap(text.range(of: "and the gulls")), second = try XCTUnwrap(text.range(of: "In the town"))
        XCTAssertLessThan(first.lowerBound, second.lowerBound, text)
    }

    func testPagesLeftOutAreNamed() {
        XCTAssertTrue(AccessiblePDF.notes(columns: false, pictures: false).isEmpty)
        XCTAssertTrue(AccessiblePDF.notes(columns: false, pictures: false, empty: [3]).first?.contains("3") == true)
        let several = AccessiblePDF.notes(columns: false, pictures: false, empty: [3, 7, 9]).first ?? ""
        XCTAssertTrue(["3", "7", "9"].allSatisfy(several.contains), several)
    }

    func testALockedPDFSaysSo() throws {
        let document = try pdf { put("Statement", x: 50, y: 700, size: 20, in: $0) }
        let url = try folder().appendingPathComponent("locked.pdf")
        XCTAssertTrue(document.write(to: url, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]))
        XCTAssertTrue(PDFPages.isLocked(url))
        let open = url.deletingLastPathComponent().appendingPathComponent("open.pdf")
        XCTAssertTrue(document.write(to: open))
        XCTAssertFalse(PDFPages.isLocked(open))
    }
}

/// Lessons run from beginning to end with keys pressed by the test: nothing drove the
/// steering, the tasks or the ending before.
final class SecondAuditLessonTests: XCTestCase {
    private var runner = LessonRunner()
    /// What the lesson has asked to do later; the test does it when it likes.
    private var waiting: [(seconds: TimeInterval, work: () -> Void)] = []
    private var putBack: [() -> Void] = []
    private let vo: CGEventFlags = [.maskControl, .maskAlternate]

    override func setUp() {
        super.setUp()
        let progress = LessonProgress.shared, preferences = Preferences.shared
        let before = (progress.done, progress.missed, progress.schedule, preferences.lessonMode, preferences.lessonLetterKeys, Hotkeys.KeysPermission.isGranted)
        putBack = [{
            progress.done = before.0
            progress.missed = before.1
            progress.schedule = before.2
            preferences.lessonMode = before.3
            preferences.lessonLetterKeys = before.4
            Hotkeys.KeysPermission.isGranted = before.5
            Hotkeys.keyObserver = nil
        }]
        Hotkeys.KeysPermission.isGranted = { true }
        preferences.lessonMode = LessonMode.onYourOwn.rawValue
        preferences.lessonLetterKeys = true
        waiting = []
        runner = LessonRunner()
        runner.isInFront = { true }
        runner.isInApp = { true }
        runner.later = { [unowned self] in self.waiting.append(($0, $1)) }
    }

    override func tearDown() {
        runner.stop()
        putBack.forEach { $0() }
        super.tearDown()
    }

    /// Lets what was put on the main queue happen.
    private func settle() {
        let done = expectation(description: "settled")
        DispatchQueue.main.async { DispatchQueue.main.async { done.fulfill() } }
        wait(for: [done], timeout: 5)
    }

    /// Time goes by: everything asked for so far is done.
    private func timeGoesBy() {
        let now = waiting
        waiting = []
        now.forEach { $0.work() }
        settle()
    }

    @discardableResult
    private func press(_ code: Int64, _ flags: CGEventFlags = [], _ letter: Character? = nil) -> Bool {
        let taken = runner.handle(code, flags, letter: letter)
        settle()
        return taken
    }

    private func lesson(_ steps: [LessonStep]) -> Lesson { Lesson(id: "test.whole", title: "A test", summary: "", steps: steps) }
    private let question = LessonStep(kind: .question(prompt: "Which?", options: ["Yes", "No"], answer: 0, why: "Because."))

    // MARK: From beginning to end

    func testALessonIsDoneFromBeginningToEnd() {
        runner.start(lesson([.say("Listen."), .press("Go on", "VO Right Arrow", KeyCombo(code: 124))]))
        timeGoesBy()
        XCTAssertEqual(runner.stepNumber, 1)
        XCTAssertTrue(press(36), "Return goes on")
        XCTAssertEqual(runner.stepNumber, 2)
        XCTAssertTrue(press(123, vo))
        XCTAssertTrue(runner.text.contains("Not yet"), runner.text)
        XCTAssertTrue(press(124, vo))
        timeGoesBy()
        XCTAssertEqual(runner.phase, .checking)
        timeGoesBy()
        XCTAssertTrue(press(124, vo))
        timeGoesBy()
        XCTAssertEqual(runner.phase, .done)
        XCTAssertTrue(runner.score.hasPrefix("1 of 1"), runner.score)
        XCTAssertNil(Hotkeys.keyObserver, "the keys are given back")
        XCTAssertTrue(LessonProgress.shared.done.contains("test.whole"))
    }

    /// Four questions answered right were "0 of 0 right first time".
    func testALessonWithoutKeysHasNoScoreOfNothing() {
        runner.start(lesson([.say("Listen."), question]))
        timeGoesBy()
        press(36)
        XCTAssertFalse(runner.questionOptions.isEmpty)
        // Return and Go On at a question: said, not silence.
        XCTAssertTrue(press(36))
        XCTAssertTrue(runner.text.hasPrefix("Nothing to go on to yet"), runner.text)
        // A number with VO or Control isn't an answer.
        XCTAssertFalse(press(18, vo))
        XCTAssertFalse(press(18, .maskControl))
        XCTAssertFalse(runner.questionOptions.isEmpty)
        XCTAssertTrue(press(18, .maskShift), "a French keyboard types its digits with Shift")
        timeGoesBy()
        XCTAssertEqual(runner.phase, .done)
        XCTAssertEqual(runner.score, "")
        XCTAssertTrue(runner.text.hasPrefix("Lesson finished."), runner.text)
        XCTAssertFalse(runner.text.contains("0 of 0"), runner.text)
    }

    /// Play was pressed in the lessons window, and "Come back with Command Tab, then press
    /// Return" was said to someone who had never left. That Return skipped the next step.
    func testATaskInTheWindowDoesNotAskToComeBack() {
        runner.start(lesson([.doIt("Press Play.", .pressedPlay), .say("Next.")]))
        timeGoesBy()
        runner.pressedPlay = true
        wait(for: [expectation(for: NSPredicate { _, _ in self.runner.text.hasPrefix("Done!") }, evaluatedWith: nil)], timeout: 10)
        XCTAssertFalse(runner.text.contains("Command Tab"), runner.text)
        press(36)
        XCTAssertEqual(runner.stepNumber, 1, "Return while the praise is said doesn't skip anything")
        timeGoesBy()
        XCTAssertEqual(runner.stepNumber, 2)
    }

    func testATaskInAnotherAppWaitsForReturn() {
        runner.isInApp = { false }
        runner.start(lesson([.doIt("Press Play.", .pressedPlay), .say("Next.")]))
        timeGoesBy()
        runner.pressedPlay = true
        wait(for: [expectation(for: NSPredicate { _, _ in self.runner.text.hasPrefix("Done!") }, evaluatedWith: nil)], timeout: 10)
        XCTAssertTrue(runner.text.contains("Command Tab"), runner.text)
        timeGoesBy()
        XCTAssertEqual(runner.stepNumber, 1)
        press(36)
        timeGoesBy()
        XCTAssertEqual(runner.stepNumber, 2)
    }

    /// Return after typing a few words means "done", not "skip".
    func testReturnEndsTheTypingTask() {
        runner.start(lesson([.doIt("Type.", .typedInField), .say("Next.")]))
        timeGoesBy()
        runner.notes = "hello there"
        press(36)
        XCTAssertTrue(runner.text.hasPrefix("Done!"), runner.text)
    }

    // MARK: Stopping

    /// The second Escape counted for a second and a half, less than the sentence that asks
    /// for it takes to say.
    func testThereIsTimeForTheSecondEscape() {
        let ask = "Press Escape again to stop the lesson."
        XCTAssertGreaterThanOrEqual(LessonRunner.escapeCounts(for: ask), Announcer.speakingSeconds(ask) + 5)
        runner.start(lesson([.say("Listen."), .say("Next.")]))
        timeGoesBy()
        XCTAssertFalse(press(53), "the first goes through, to close what VoiceOver has open")
        timeGoesBy()
        XCTAssertEqual(runner.text, ask)
        XCTAssertTrue(press(53))
        XCTAssertEqual(runner.phase, .idle)
        XCTAssertNil(Hotkeys.keyObserver, "the keys are given back")
    }

    func testPracticeAndTypingGiveTheKeysBack() {
        PracticeModel.shared.start()
        XCTAssertNotNil(Hotkeys.keyObserver)
        PracticeModel.shared.stop()
        XCTAssertNil(Hotkeys.keyObserver)
        TypingTrainer.shared.startSpeedTest()
        XCTAssertNotNil(Hotkeys.keyObserver)
        TypingTrainer.shared.stop()
        XCTAssertNil(Hotkeys.keyObserver)
    }

    // MARK: VoiceOver's own menus

    /// What VoiceOver opens has its keys to itself until it closes, in every one of them.
    func testVoiceOversMenusKeepTheirKeys() {
        for (code, letter) in [(32, "u"), (46, "m"), (34, "i"), (3, "f"), (4, "h"), (9, "v")] as [(Int64, Character)] {
            runner.start(lesson([.say("Listen."), .say("Next."), .say("Last.")]))
            timeGoesBy()
            XCTAssertFalse(press(code, vo, letter))
            XCTAssertFalse(press(1, [], "s"), "\(letter): a letter narrows the list")
            XCTAssertFalse(press(36), "\(letter): Return chooses in it")
            XCTAssertEqual(runner.stepNumber, 1, String(letter))
            XCTAssertTrue(press(36), "\(letter): closed again")
            XCTAssertEqual(runner.stepNumber, 2, String(letter))
            runner.stop()
        }
    }

    func testKeyboardHelpKeepsEveryKeyUntilItEnds() {
        runner.start(lesson([.say("Listen."), .say("Next."), .say("Last.")]))
        timeGoesBy()
        XCTAssertFalse(press(40, vo, "k"))
        XCTAssertFalse(press(36))
        XCTAssertFalse(press(1, [], "s"))
        XCTAssertFalse(press(36), "Return doesn't end it")
        XCTAssertFalse(press(53), "Escape does, and doesn't count toward stopping the lesson")
        XCTAssertTrue(press(36))
        XCTAssertEqual(runner.stepNumber, 2)
        press(40, vo, "k")
        press(40, vo, "k")
        XCTAssertTrue(press(36), "VO K ends it as well")
        XCTAssertEqual(runner.stepNumber, 3)
    }

    /// Return on an item in the rotor chose the way of learning, and Escape ended the welcome.
    func testTheWelcomeLeavesTheRotorItsKeys() {
        runner.welcome()
        XCTAssertEqual(runner.phase, .choosingMode)
        XCTAssertFalse(runner.handleWelcome(32, vo, letter: "u"))
        XCTAssertFalse(runner.handleWelcome(36, [], letter: nil))
        settle()
        XCTAssertEqual(runner.phase, .choosingMode)
        XCTAssertTrue(runner.handleWelcome(36, [], letter: nil))
        settle()
        XCTAssertEqual(runner.phase, .ready)
        runner.stop()
        XCTAssertNil(Hotkeys.keyObserver)
    }

    // MARK: Without the letter keys

    func testWithLetterKeysOffTheButtonsAreNamedAndReachable() {
        Preferences.shared.lessonLetterKeys = false
        runner.start(lesson([.press("Read all", "VO A", KeyCombo(code: 0)), question]))
        timeGoesBy()
        XCTAssertFalse(press(124, vo), "VO Right Arrow goes to the buttons")
        XCTAssertFalse(press(48), "Tab too")
        XCTAssertFalse(press(49, vo), "and VO Space presses one")
        XCTAssertTrue(press(11, vo, "b"), "other keys are still judged")
        XCTAssertTrue(runner.text.contains("Not yet"), runner.text)
        runner.skipStep()
        XCTAssertTrue(runner.text.contains("Practice What I Missed"), runner.text)
        timeGoesBy()
        XCTAssertFalse(runner.text.contains("Press the number"), runner.text)
        XCTAssertTrue(runner.text.contains("button"), runner.text)
        // A question that is skipped doesn't come back in practice, and isn't said to.
        runner.skipStep()
        XCTAssertEqual(runner.text, "Skipped.")
    }

    /// Practice What I Missed was run as the review, and marked it as done.
    func testPracticingWhatWasMissedIsNotTheReview() {
        LessonProgress.shared.done = []
        LessonProgress.shared.missed = [Lesson.allPractice[0].id]
        runner.start(Lesson.missed)
        XCTAssertEqual(runner.lesson?.title, "Practice What I Missed")
        XCTAssertEqual(runner.stepCount, 1)
        timeGoesBy()
        runner.skipStep()
        for _ in 0..<4 where runner.phase != .done { timeGoesBy(); runner.skipStep() }
        XCTAssertEqual(runner.phase, .done)
        XCTAssertEqual(LessonProgress.shared.done, [])
    }

    // MARK: Keys

    /// There is no "[" of its own on a German keyboard, and there is no "`" key: neither step could be
    /// answered, whatever was pressed.
    func testBracketAndGraveAccentCanBePressedOnEveryKeyboard() {
        let back = KeyCombo(code: 33, vo: false, command: true), windows = KeyCombo(code: 50, vo: false, command: true)
        XCTAssertTrue(back.matches(keyCode: 33, flags: .maskCommand, letter: "[", capsLockHeld: false))
        XCTAssertTrue(back.matches(keyCode: 33, flags: .maskCommand, letter: nil, capsLockHeld: false), "ü on a German keyboard")
        XCTAssertTrue(back.matches(keyCode: 33, flags: .maskCommand, letter: "^", capsLockHeld: false), "a French one")
        XCTAssertFalse(back.matches(keyCode: 23, flags: [.maskCommand, .maskAlternate], letter: "[", capsLockHeld: false),
                       "Option 5 is another shortcut in the Mac's apps: the key beside P is taught")
        XCTAssertTrue(windows.matches(keyCode: 50, flags: .maskCommand, letter: "<", capsLockHeld: false))
        XCTAssertFalse(windows.matches(keyCode: 12, flags: .maskCommand, letter: "q", capsLockHeld: false))
        XCTAssertFalse(back.matches(keyCode: 33, flags: [], letter: "[", capsLockHeld: false), "Command is still asked for")
        XCTAssertEqual(KeyCombo.whereItIs(50, named: Key.us(50)), "")
        XCTAssertTrue(KeyCombo.whereItIs(50, named: Key(code: 50, name: "<", equivalent: "<")).contains("<"))
    }

    /// An app's ID is the same app in any capitals.
    func testAppIDsAreComparedWithoutCapitals() {
        XCTAssertTrue(Mission.isApp("com.apple.mail", any: ["com.apple.Mail"]))
        XCTAssertFalse(Mission.isApp("com.apple.mail", any: ["com.apple.Notes"]))
        XCTAssertFalse(Mission.isApp(nil, any: ["com.apple.mail"]))
    }

    /// In all four languages, the keys that are said are the keys that are checked.
    func testTheKeysSaidAreTheKeysCheckedInEveryLanguage() throws {
        var said: [(words: String, combo: KeyCombo)] = Drill.all.map { ($0.keys, KeyCombo(code: $0.keyCode, shift: $0.shift, command: $0.command)) }
        for lesson in Lesson.all {
            for step in lesson.steps { if case .practice(_, let keys, let combo, _, _) = step.kind { said.append((keys, combo)) } }
        }
        XCTAssertGreaterThan(said.count, 120)
        for language in ["en", "es", "fr", "de"] {
            let folder = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let words = try XCTUnwrap(Bundle(path: folder))
            func word(_ english: String) -> String { words.localizedString(forKey: english, value: english, table: nil) }
            for (english, combo) in said {
                // "VO Home, or VO Fn Left Arrow": the first of the two is the one that is checked.
                let choices = word(english).replacingOccurrences(of: " oder ", with: ",").replacingOccurrences(of: " ou ", with: ",").replacingOccurrences(of: " o ", with: ",")
                let first = choices.components(separatedBy: CharacterSet(charactersIn: ",(")).first ?? ""
                let parts = first.split(separator: " ").map(String.init)
                func holds(_ modifier: String) -> Bool {
                    let name = word(modifier).split(separator: " ").map(String.init)
                    return parts.count > name.count && (0...(parts.count - name.count)).contains { Array(parts[$0..<($0 + name.count)]) == name }
                }
                let note = "\(language): \(english): \(first)"
                XCTAssertEqual(parts.first == "VO", combo.vo, note)
                XCTAssertEqual(holds("Shift"), combo.shift, note)
                XCTAssertEqual(holds("Command"), combo.command, note)
                if !combo.vo {
                    XCTAssertEqual(holds("Option"), combo.option, note)
                    XCTAssertEqual(holds("Control"), combo.control, note)
                }
                let name = Key.us(combo.code).map { $0.name } ?? KeyCombo.name(of: combo.code)
                XCTAssertTrue(first.lowercased().hasSuffix(word(name).lowercased()), "\(note) should end with \(word(name))")
            }
        }
    }

    /// Return after a right answer goes on at once: it repeated the step, and there was no
    /// way past the praise.
    func testReturnAfterARightAnswerGoesOn() {
        runner.start(lesson([question, .say("The next step.")]))
        timeGoesBy()
        XCTAssertTrue(press(18))
        XCTAssertEqual(runner.stepNumber, 1)
        XCTAssertTrue(press(36))
        XCTAssertEqual(runner.stepNumber, 2)
        timeGoesBy()
        XCTAssertEqual(runner.stepNumber, 2, "the wait that was under way doesn't go on once more")
    }

    // MARK: Lessons of one's own

    /// A name before the lesson's own had become free, and the corrected lesson was taken
    /// in as a second copy beside the first.
    func testACorrectedLessonReplacesItsOwnFile() {
        let taken = ["my-lesson-2": "My lesson"]
        let base = CustomLessons.place(for: "My lesson") { _ in nil }.name
        let place = CustomLessons.place(for: "My lesson") { $0 == "\(base)-2" ? taken["my-lesson-2"] : nil }
        XCTAssertEqual(place.name, "\(base)-2")
        XCTAssertTrue(place.replaces)
        XCTAssertEqual(CustomLessons.place(for: "My lesson") { _ in nil }.replaces, false)
    }

    /// The next lesson to get a removed one's name isn't done yet, for any student.
    func testARemovedLessonIsForgottenForEveryStudent() throws {
        let name = "second-audit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let progress = LessonProgress(defaults: defaults, mirror: Mirror())
        progress.done = ["custom.a", "moving"]
        let maria = try XCTUnwrap(progress.add(name: "Maria"))
        progress.switchTo(maria.id)
        progress.done = ["custom.a"]
        progress.forget(lessonID: "custom.a")
        XCTAssertEqual(progress.done, [])
        progress.switchTo(LessonProgress.meID)
        XCTAssertEqual(progress.done, ["moving"])
    }

    private final class Mirror: LessonProgressMirror {
        var lessonsDone: [String] = []
        var lessonsMissed: [String] = []
        var lessonSchedule: [String: [Double]] = [:]
        var lessonChallengeBest = 0
        var typingBest: [String: Int] = [:]
    }
}

/// What the check against WCAG 2.2, up to level AAA, found in the windows and in what is said.
@MainActor
final class SecondAuditAccessTests: XCTestCase {
    // MARK: Keys

    /// Every command has one place in the lists, or it could be given no key in Settings.
    func testEveryCommandIsInOneGroup() {
        let listed = CommandGroup.allCases.flatMap(\.commands)
        XCTAssertEqual(listed.count, Set(listed).count, "none twice")
        XCTAssertEqual(Set(listed), Set(Command.allCases))
    }

    /// The setup guide names the keys that are set, not the ones on a US keyboard.
    func testTheGuideNamesTheKeysThatAreSet() throws {
        let line = try XCTUnwrap(CommandGroup.speech.keyLine { $0 == .silence ? Key.named(46) : nil })
        let name = try XCTUnwrap(Key.named(46)).name
        XCTAssertEqual(line, "\(CommandGroup.speech.title). \(name): \(Command.silence.title).")
        XCTAssertNil(CommandGroup.speech.keyLine { _ in nil }, "a group without keys has no line")
    }

    func testTheLayerKeyGivesTime() {
        let now = Date()
        XCTAssertEqual(Hotkeys.layerEnds(waits: false, from: now).timeIntervalSince(now), 20, accuracy: 0.01)
        XCTAssertEqual(Hotkeys.layerEnds(waits: true, from: now), .distantFuture)
    }

    func testVoiceOverCommandsAreGroupedInOrder() {
        let groups = VoiceOverCommands.grouped(VoiceOverCommands.all)
        XCTAssertEqual(groups.map(\.group).count, Set(groups.map(\.group)).count)
        XCTAssertEqual(groups.reduce(0) { $0 + $1.commands.count }, VoiceOverCommands.all.count)
        XCTAssertEqual(groups.first?.commands.first, VoiceOverCommands.all.first)
    }

    // MARK: Doc Reader

    /// Read from beginning to end, whatever the size, the line being read is in the window.
    func testTheLineBeingReadStaysInTheWindow() {
        for (lines, line, view) in [(40, 48.0, 440.0), (40, 144.0, 440.0), (3, 48.0, 440.0), (9, 48.0, 440.0), (200, 30.0, 900.0)] {
            let height = Double(lines) * line, last = max(0, height - view)
            var top: CGFloat?, moves = 0
            for number in 0..<lines {
                let y = Double(number) * line
                if let new = ReaderLines.top(for: y, line: line, height: height, view: view, from: top) {
                    top = new
                    moves += 1
                }
                let began = Double(top ?? -1)
                XCTAssertTrue((0...last).contains(began), "\(lines) lines, line \(number): \(began)")
                XCTAssertTrue(y >= began && y + line <= began + view, "\(lines) lines, line \(number)")
            }
            XCTAssertLessThan(moves, max(2, lines), "not at every line")
        }
        // Scrolled by hand meanwhile: left alone while the line is where it was put.
        XCTAssertNil(ReaderLines.top(for: 100, line: 48, height: 2000, view: 440, from: 50))
    }

    func testLinesBeginWhereTheTextWraps() {
        let text = String(repeating: "word ", count: 200)
        let starts = ReaderLines.starts(of: text, size: 32, width: 592)
        XCTAssertGreaterThan(starts.count, 10)
        XCTAssertEqual(starts, starts.sorted())
        XCTAssertEqual(starts.first, 0)
        XCTAssertLessThan(starts.count, ReaderLines.starts(of: text, size: 64, width: 592).count)
        XCTAssertEqual(ReaderLines.starts(of: "", size: 32, width: 592), [0])
    }

    /// One and a half lines apart at every size, and paragraphs one and a half times that.
    func testLineSpacingFollowsTheSize() {
        for size in [14.0, 32, 64, 96] as [CGFloat] {
            let pitch = ReaderLines.pitch(size: size, percent: 150)
            XCTAssertEqual(pitch, size * 1.5, accuracy: 0.01)
            XCTAssertEqual(ReaderLines.paragraphGap(size: size, percent: 150) + ReaderLines.natural(size), pitch * 1.5, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(ReaderLines.pitch(size: size, percent: 100), ReaderLines.natural(size), "lines never overlap")
        }
        // What was chosen in points becomes the nearest share.
        XCTAssertEqual(Preferences.linePercent(points: 10, size: 32), 150)
        XCTAssertEqual(Preferences.linePercent(points: 0, size: 32), 125)
        XCTAssertEqual(Preferences.linePercent(points: 40, size: 14), 250)
        XCTAssertEqual(Preferences.linePercent(points: 10, size: 0), 150, "a damaged file")
    }

    /// Next Sentence moved the place without a word when nothing was being read.
    func testSteppingWithoutReadingSaysWhereItLands() {
        let reader = DocReaderModel()
        reader.load("The first sentence is here. The second one follows it.\n\nAnother paragraph begins now. And it ends.")
        reader.step(sentences: 1)
        XCTAssertEqual(Announcer.lastText, "The second one follows it.")
        XCTAssertGreaterThan(reader.highlight?.length ?? 0, 10, "and it is marked")
        reader.step(paragraphs: 1)
        XCTAssertEqual(Announcer.lastText, "Another paragraph begins now.")
        reader.step(paragraphs: 1)
        XCTAssertEqual(Announcer.lastText, String(localized: "No more"))
    }

    func testATextInAnotherLanguageIsKnown() {
        let reader = DocReaderModel()
        let french = "Le petit chat dort sur le canapé pendant que la pluie tombe doucement dehors. Il rêve de souris et de poissons."
        reader.load(french)
        XCTAssertEqual(reader.language, DocReaderModel.otherLanguage(of: french, system: Locale.preferredLanguages.first ?? "en"))
        XCTAssertEqual(DocReaderModel.otherLanguage(of: french, system: "en-US"), "fr")
    }

    // MARK: For the eye

    /// Seven to one, in every appearance of the Mac: with Increase Contrast the yellow turned brown.
    func testReadingThemesKeepTheirContrast() throws {
        func brightness(_ color: Color, _ appearance: NSAppearance) throws -> Double {
            var parts: [Double] = []
            appearance.performAsCurrentDrawingAppearance {
                if let color = NSColor(color).usingColorSpace(.sRGB) { parts = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init) }
            }
            XCTAssertEqual(parts.count, 3)
            let linear = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            for theme in ReadingTheme.allCases {
                let two = try [brightness(theme.foreground, appearance), brightness(theme.background, appearance)].sorted()
                XCTAssertGreaterThan((two[1] + 0.05) / (two[0] + 0.05), 7, "\(theme) in \(name.rawValue)")
            }
        }
    }

    /// The strips of words never lie on each other, at the bottom or the top.
    func testStripsDoNotCoverEachOther() {
        let screen = NSRect(x: 0, y: 40, width: 1512, height: 900)
        for (captions, call) in [(74.0, 74.0), (264.0, 264.0), (430.0, 340.0)] as [(CGFloat, CGFloat)] {
            let heights: [Strips.Strip: CGFloat] = [.captions: captions, .call: call]
            for atTop in [false, true] {
                let callFrame = Strips.frame(of: .call, in: screen, atTop: atTop, heights: heights)
                let words = Strips.frame(of: .words, in: screen, atTop: atTop, heights: heights)
                if atTop {
                    XCTAssertLessThan(callFrame.maxY, screen.maxY - 20 - captions)
                    XCTAssertLessThan(words.maxY, callFrame.maxY - call)
                } else {
                    XCTAssertGreaterThan(callFrame.minY, screen.minY + 20 + captions)
                    XCTAssertGreaterThan(words.minY, callFrame.minY + call)
                }
                XCTAssertGreaterThanOrEqual(words.height, 120, "room for a line")
            }
        }
        // Alone, each is at the edge.
        XCTAssertEqual(Strips.frame(of: .words, in: screen, atTop: false, heights: [:]).minY, 60)
    }

    func testTheFocusFrameFlashesAtMostTwiceASecond() {
        let now = Date()
        XCTAssertFalse(FocusFrame.mayFlash(last: now.addingTimeInterval(-0.3), now: now))
        XCTAssertTrue(FocusFrame.mayFlash(last: now.addingTimeInterval(-0.6), now: now))
        XCTAssertTrue(FocusFrame.mayFlash(last: .distantPast, now: now))
    }

    // MARK: Nothing lost at one press

    func testDescribingAPictureKeepsWhatWasSaid() {
        let assistant = AssistantModel()
        assistant.turns = [AssistantTurn(fromUser: true, text: "How do I open the Dock?")]
        assistant.newConversation(keepingWhatIsShown: true)
        XCTAssertEqual(assistant.turns.count, 1)
        assistant.newConversation()
        XCTAssertTrue(assistant.turns.isEmpty)
    }

    func testAPresetInUseIsKnown() throws {
        let preferences = Preferences.shared
        let before = (preferences.presets, preferences.appPresets, preferences.sitePresets, preferences.otherAppsPreset)
        defer { (preferences.presets, preferences.appPresets, preferences.sitePresets, preferences.otherAppsPreset) = before }
        preferences.presets = Preset.defaults
        (preferences.appPresets, preferences.sitePresets, preferences.otherAppsPreset) = ([:], [:], "")
        let preset = try XCTUnwrap(preferences.presets.first)
        XCTAssertFalse(preferences.isUsed(preset))
        preferences.sitePresets = ["example.com": preset.id.uuidString]
        XCTAssertTrue(preferences.isUsed(preset))
        preferences.sitePresets = [:]
        preferences.otherAppsPreset = preset.id.uuidString
        XCTAssertTrue(preferences.isUsed(preset))
    }

    // MARK: Practice and the tutorial

    func testPracticeSaysTheTaskAgain() throws {
        let granted = Hotkeys.KeysPermission.isGranted
        Hotkeys.KeysPermission.isGranted = { true }
        let practice = PracticeModel.shared
        defer {
            practice.stop()
            Hotkeys.KeysPermission.isGranted = granted
        }
        practice.start()
        practice.current = try XCTUnwrap(Drill.all.first)
        Announcer.say("Something else")
        practice.sayAgain()
        XCTAssertTrue(Announcer.lastText.contains(Drill.all[0].task), Announcer.lastText)
    }

    /// VoiceOver's own words are waited for, however long they are, and the praise after them.
    func testPraiseWaitsForWhatVoiceOverSays() {
        let praise = "Good."
        XCTAssertEqual(LessonRunner.stillToSay(phrase: nil, praise: praise, after: 3.5), 0)
        XCTAssertEqual(LessonRunner.stillToSay(phrase: praise, praise: praise, after: 3.5), 0, "the last thing said was the praise")
        XCTAssertEqual(LessonRunner.stillToSay(phrase: "Close, button", praise: praise, after: 30), 0)
        let long = String(repeating: "Subscribe to the newsletter, checkbox, not checked. ", count: 4)
        XCTAssertGreaterThan(LessonRunner.stillToSay(phrase: long, praise: praise, after: 3.5), 3)
        XCTAssertEqual(LessonRunner.stillToSay(phrase: String(repeating: long, count: 20), praise: praise, after: 3.5), 12)
    }

    /// Quitting in the middle of the tutorial, which has the split off, left it off for good.
    func testQuittingDuringTheTutorialKeepsTheSplit() {
        let before = Controller.shared.activeSide, tutorial = Tutorial()
        defer { UserDefaults.standard.set(before?.rawValue, forKey: "activeSide") }
        Controller.shared.rememberSide(.right)
        tutorial.start()
        XCTAssertNil(Controller.shared.activeSide)
        tutorial.skip()
        XCTAssertEqual(tutorial.index, 1)
        tutorial.putSplitBackForQuit()
        XCTAssertEqual(Controller.shared.activeSide, .right)
        UserDefaults.standard.removeObject(forKey: "activeSide")
        tutorial.stop()
    }

    /// What speaks on a clock of its own waits until the last words have been said.
    func testAnAnnouncementIsKnownToBeUnderWay() {
        Announcer.say("These are quite a few words that take some seconds to say.")
        XCTAssertTrue(Announcer.isStillSpeaking)
        Announcer.stop()
        XCTAssertFalse(Announcer.isStillSpeaking)
    }
}
