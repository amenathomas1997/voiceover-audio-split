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
