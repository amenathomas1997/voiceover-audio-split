import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import VoiceOverAudioSplit

/// Tests for what the audit of 9 December 2026 found: seven reviewers read the whole app,
/// five for defects and two against WCAG 2.2 AA. Each test here names the fault it keeps out.
final class DecemberAuditPrivacyTests: XCTestCase {
    /// While VoiceOver refused scripts, every announcement was written to the log in full,
    /// because AppleScript's own message quotes the script. The log says the number only.
    func testAFailedScriptIsLoggedByItsNumberOnly() {
        let refused = AppleScriptRunner.logLine(forError: AppleScriptRunner.notUnderstood)
        XCTAssertTrue(refused.contains("-1708"))
        XCTAssertTrue(refused.contains("AppleScript setting"), "the common cause is named")
        XCTAssertEqual(AppleScriptRunner.logLine(forError: -1234), "AppleScript failed: error -1234.")
        XCTAssertEqual(AppleScriptRunner.logLine(forError: nil), "AppleScript failed, with no error number.")
        // Nothing the caller could pass reaches the line: it takes a number and nothing else.
        XCTAssertFalse(refused.contains("\""))
    }

    /// "Microphone muted" is said only when the microphone in use was muted.
    func testMutedIsOnlySaidWhenTheMicrophoneInUseWasMuted() {
        typealias Result = (inUse: Bool, done: Bool)
        func outcome(muting: Bool, _ results: [Result]) -> AudioSystem.MicResult { AudioSystem.micOutcome(muting: muting, results: results) }
        XCTAssertEqual(outcome(muting: true, [(true, true), (false, true)]), .muted)
        XCTAssertEqual(outcome(muting: true, [(false, true)]), .muted, "the one in use is a virtual device over a real one that was muted")
        // A USB microphone in use with no mute of its own, and the built-in one that took it.
        XCTAssertEqual(outcome(muting: true, [(true, false), (false, true)]), .unsupported)
        XCTAssertEqual(outcome(muting: true, [(true, false)]), .unsupported)
        XCTAssertEqual(outcome(muting: true, []), .unsupported)
        // Unmuting always ends the muted state, whatever is plugged in.
        XCTAssertEqual(outcome(muting: false, [(true, false)]), .unmuted)
        XCTAssertEqual(outcome(muting: false, []), .unmuted)
        XCTAssertEqual(outcome(muting: false, [(true, true)]), .unmuted)
    }

    /// A file need not write a yes as a true. "YES" and 2 are read as yes all the same.
    func testASettingsFileCannotGetPastTheGuardWithAnotherSpelling() throws {
        XCTAssertTrue(SettingsTransfer.isHeld("autoDescribeImages", "YES", current: false))
        XCTAssertTrue(SettingsTransfer.isHeld("announceClipboard", 2, current: nil))
        XCTAssertTrue(SettingsTransfer.isHeld("volumeLimit", "NO", current: true))
        XCTAssertTrue(SettingsTransfer.isHeld("volumeLimit", 0, current: true))
        XCTAssertFalse(SettingsTransfer.isHeld("volumeLimit", "YES", current: true))
        XCTAssertNil(SettingsTransfer.readAsBool(["a list"]))
        XCTAssertNil(SettingsTransfer.readAsBool(Data()))

        let suite = "test.december.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "volumeLimit")
        defaults.set(-12, forKey: "volumeLimitLevel")
        let presets = [
            Preset(name: "Loud", split: "off", balance: 0, layout: .opposite, stereoOthers: false, ducking: false, duckingAmount: 10,
                   callMode: .split, clarity: false, leveler: false, volumeLimit: false, volumeLimitLevel: -6, oneEar: .off, earBalance: 0),
            Preset(name: "Looser", split: "off", balance: 0, layout: .opposite, stereoOthers: false, ducking: false, duckingAmount: 10,
                   callMode: .split, clarity: false, leveler: false, volumeLimit: true, volumeLimitLevel: -3, oneEar: .off, earBalance: 0),
            Preset(name: "Stricter", split: "off", balance: 0, layout: .opposite, stereoOthers: false, ducking: false, duckingAmount: 10,
                   callMode: .split, clarity: false, leveler: false, volumeLimit: true, volumeLimitLevel: -20, oneEar: .off, earBalance: 0),
        ]
        let file: [String: Any] = [
            "formatVersion": 1, "autoDescribeImages": "YES", "meetingChatAnnounce": 2, "volumeLimit": "NO",
            "clipboardHistory": ["not a yes or a no"], "presets": try JSONEncoder().encode(presets), "balanceStep": 3,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
        let result = try SettingsTransfer.importData(data, into: defaults)
        XCTAssertEqual(result.held, 3, "image descriptions and chat reading on, the volume limit off")
        XCTAssertFalse(defaults.bool(forKey: "autoDescribeImages"))
        XCTAssertFalse(defaults.bool(forKey: "meetingChatAnnounce"))
        XCTAssertTrue(defaults.bool(forKey: "volumeLimit"))
        XCTAssertNil(defaults.object(forKey: "clipboardHistory"), "a value that is neither yes nor no is not written at all")
        XCTAssertEqual(defaults.integer(forKey: "balanceStep"), 3)
        // No preset from the file can take the limit away or set it louder than it is.
        let kept = try XCTUnwrap(defaults.data(forKey: "presets").flatMap { JSONDecoder().decodeList(Preset.self, from: $0) })
        XCTAssertEqual(kept.map(\.volumeLimit), [true, true, true])
        XCTAssertEqual(kept.map(\.volumeLimitLevel), [-12, -12, -20])
        XCTAssertEqual(kept.map(\.name), ["Loud", "Looser", "Stricter"])
        // With the limit off, a file's presets are taken as they are.
        let asWritten = try XCTUnwrap(SettingsTransfer.presetsKeepingLimit(try JSONEncoder().encode(presets), limitOn: false, level: -12))
        XCTAssertEqual(JSONDecoder().decodeList(Preset.self, from: asWritten)?.map(\.volumeLimit), [false, true, true])
        XCTAssertNil(SettingsTransfer.presetsKeepingLimit("not presets", limitOn: true, level: -12))
    }

    /// The report that says it holds nothing about you leaves out what tells of your hearing.
    func testTheDiagnosticsReportLeavesOutWhatTellsOfYourHearing() {
        for key in ["hearingLeft", "hearingRight", "hearingProfileOn", "oneEar", "earBalance"] {
            XCTAssertTrue(SettingsTransfer.personalKeys.contains(key), key)
        }
    }

    /// A picture that leaves the Mac is of the item under the VoiceOver cursor, or of nothing.
    func testNoPictureLeavesTheMacWhenTheCursorWasNotFound() {
        let item = CGRect(x: 100, y: 100, width: 300, height: 200)
        XCTAssertTrue(ScreenPicture.maySend(cursor: item, voiceOverOn: true))
        XCTAssertFalse(ScreenPicture.maySend(cursor: nil, voiceOverOn: true), "this used to send the whole display")
        XCTAssertFalse(ScreenPicture.maySend(cursor: CGRect(x: 0, y: 0, width: 2, height: 2), voiceOverOn: true), "and so did a cursor too small to be an item")
        // With VoiceOver off there is no cursor: the whole screen, as the consent text says.
        XCTAssertTrue(ScreenPicture.maySend(cursor: nil, voiceOverOn: false))
    }

    /// With a call on the loudspeakers, someone in the call could have the Mac read your
    /// screen, calendar or reminders into the call: these are not taken by voice alone then.
    func testCommandsThatReadYourThingsAloudAreGuarded() {
        let all = VoiceCommands.all
        for phrase in ["read the window", "read the screen", "screen ocr", "ocr the whole screen", "what's next", "my reminders",
                       "raise my hand", "lower my hand", "describe images automatically", "join my meeting"] {
            XCTAssertEqual(VoiceCommands.match(phrase, in: all)?.guarded, true, phrase)
        }
        // What only tells the time or changes the sound stays open.
        XCTAssertEqual(VoiceCommands.match("what time is it", in: all)?.guarded, false)
    }

    /// Bluetooth loudspeakers that don't say so in their names.
    func testWellKnownBluetoothSpeakersAreNotTakenForHeadphones() {
        let bluetooth = kAudioDeviceTransportTypeBluetooth
        for name in ["JBL Charge 5", "JBL Flip 6", "Bose SoundLink Mini II", "UE BOOM 3", "Sonos Roam", "SRS-XB13", "Soundcore 3", "Echo Dot"] {
            XCTAssertFalse(VoiceGuard.isHeadphones(name: name, transport: bluetooth, dataSource: 0), name)
        }
        XCTAssertTrue(VoiceGuard.isHeadphones(name: "WH-1000XM5", transport: bluetooth, dataSource: 0))
        XCTAssertTrue(VoiceGuard.isHeadphones(name: "AirPods Pro", transport: bluetooth, dataSource: 0))
    }
}

final class DecemberAuditSoundTests: XCTestCase {
    /// The six filters reach into each other's bands. Each set to its own band's boost,
    /// a profile asking for 25 dB everywhere gave 47 dB in the middle.
    func testTheHearingProfileGivesTheBoostAskedForAndNoMore() {
        func response(_ filters: [(frequency: Double, gain: Double)], at frequency: Double, rate: Double) -> Double {
            HearingProfile.response(at: frequency, of: filters, sampleRate: rate)
        }
        // What it used to do: each filter at its band's boost.
        let naive = HearingProfile.frequencies.map { (frequency: $0, gain: 25.0) }
        XCTAssertGreaterThan(response(naive, at: 2000, rate: 48000), 40, "the fault, for the record")

        for rate in [48000.0, 44100, 16000] {
            for boosts in [[25.0, 25, 25, 25, 25, 25], [20, 20, 20, 20, 20, 20], [0, 5, 10, 17.5, 22.5, 25], [0, 0, 0, 25, 25, 25], [0, 0, 5, 15, 25, 25]] {
                let filters = HearingProfile.filters(for: boosts, sampleRate: rate)
                XCTAssertEqual(filters.count, 6)
                for (band, filter) in filters.enumerated() {
                    XCTAssertEqual(response(filters, at: filter.frequency, rate: rate), boosts[band], accuracy: 0.3, "\(boosts) at \(filter.frequency) Hz, \(rate)")
                }
                // And nowhere between the bands is it louder than the most that was asked for.
                var frequency = 100.0
                while frequency < min(20000, rate * 0.49) {
                    XCTAssertLessThan(response(filters, at: frequency, rate: rate), (boosts.max() ?? 0) + 0.5, "\(boosts) at \(Int(frequency)) Hz")
                    frequency *= pow(2, 1.0 / 12)
                }
            }
        }
        // Nothing asked for: nothing done.
        XCTAssertEqual(HearingProfile.filters(for: [0, 0, 0, 0, 0, 0], sampleRate: 48000).map(\.gain), [0, 0, 0, 0, 0, 0])
        XCTAssertEqual(HearingProfile.filters(for: [], sampleRate: 48000).map(\.gain), [0, 0, 0, 0, 0, 0])
        // More than the limit is never asked of a band.
        let over = HearingProfile.filters(for: [90, 90, 90, 90, 90, 90], sampleRate: 48000)
        XCTAssertLessThan(response(over, at: 1000, rate: 48000), HearingProfile.maxGain + 0.5)
    }

    /// A headset in call mode carries nothing above 4 kHz: the two top bands land on one
    /// frequency there, and used to add up in full.
    func testTwoBandsOnOneFrequencyDoNotAddUp() {
        let filters = HearingProfile.filters(for: [0, 5, 10, 17.5, 22.5, 25], sampleRate: 8000)
        XCTAssertEqual(filters[4].frequency, filters[5].frequency)
        XCTAssertEqual(filters[5].gain, 0, "only the first of the two is kept")
        XCTAssertLessThan(HearingProfile.response(at: filters[4].frequency, of: filters, sampleRate: 8000), 23)
        // What the worked-out response is made from agrees with the filter that runs.
        XCTAssertEqual(HearingProfile.peakingResponse(at: 1000, centre: 1000, gainDB: 12, sampleRate: 48000), 12, accuracy: 0.01)
        XCTAssertEqual(HearingProfile.peakingResponse(at: 1000, centre: 1000, gainDB: 0, sampleRate: 48000), 0)
        XCTAssertGreaterThan(HearingProfile.peakingResponse(at: 2000, centre: 1000, gainDB: 25, sampleRate: 48000), 6, "an octave away it still reaches")
    }

    /// A rule as short as "com." matched nearly every app, this one and VoiceOver included.
    func testARuleMustNameSomething() {
        XCTAssertTrue(Splitter.isUsableRule("us.zoom.xos"))
        XCTAssertTrue(Splitter.isUsableRule("com.apple"))
        XCTAssertFalse(Splitter.isUsableRule(""))
        XCTAssertFalse(Splitter.isUsableRule("com."))
        XCTAssertFalse(Splitter.isUsableRule("com"))
        XCTAssertFalse(Splitter.isUsableRule("."))
    }
}

/// The second batch: what could end the app or hold it up, and answers that were wrong.
final class DecemberAuditSteadinessTests: XCTestCase {
    /// Processor ticks are unsigned and arrive as signed: after some 248 days awake the
    /// idle count reads as negative, and the app ended when the Resource Monitor opened.
    func testProcessorTicksPastTwoThousandMillionAreRead() {
        XCTAssertEqual(ResourceMonitor.unsigned(12), 12)
        XCTAssertEqual(ResourceMonitor.unsigned(Int32(bitPattern: 3_000_000_000)), 3_000_000_000)
        XCTAssertEqual(ResourceMonitor.unsigned(-1), 4_294_967_295)
        XCTAssertEqual(ResourceMonitor.unsigned(Int32.min), 2_147_483_648)
    }

    /// A settings file can put anything in a lesson's schedule.
    func testALessonScheduleWithNonsenseInItDoesNotEndTheApp() {
        let last = LessonSchedule.days.count
        XCTAssertEqual(LessonSchedule.box(nil), 0)
        XCTAssertEqual(LessonSchedule.box(.nan), 0)
        XCTAssertEqual(LessonSchedule.box(-.infinity), 0)
        XCTAssertEqual(LessonSchedule.box(-5), 0)
        XCTAssertEqual(LessonSchedule.box(2), 2)
        XCTAssertEqual(LessonSchedule.box(1e300), last)
        XCTAssertEqual(LessonSchedule.box(.infinity), 0)
        let now = Date(timeIntervalSince1970: 1_000_000)
        for nonsense in [Double.nan, -3, 1e300, .infinity] {
            let after = LessonSchedule.update(["key": [nonsense, 0]], id: "key", right: true, now: now)
            let box = Int(after["key"]?.first ?? -1)
            XCTAssertTrue((1...last).contains(box), "\(nonsense) became box \(box)")
        }
        // And what it did before, it still does.
        XCTAssertEqual(LessonSchedule.update([:], id: "key", right: true, now: now)["key"]?.first, 1)
        XCTAssertEqual(LessonSchedule.update(["key": [2, 0]], id: "key", right: true, now: now)["key"]?.first, 3)
        XCTAssertEqual(LessonSchedule.update(["key": [4, 0]], id: "key", right: false, now: now)["key"]?.first, 1)
    }

    /// A tool gets the clipboard's text, or learns there is none, or that it's a password.
    func testWhatAToolFindsOnTheClipboard() {
        XCTAssertEqual(Clipboard.Taken(types: ["public.utf8-plain-text"], text: "hello"), .text("hello"))
        XCTAssertEqual(Clipboard.Taken(types: ["public.utf8-plain-text"], text: ""), .nothing)
        XCTAssertEqual(Clipboard.Taken(types: ["public.tiff"], text: nil), .nothing)
        XCTAssertEqual(Clipboard.Taken(types: [], text: nil), .nothing)
        // Marked secret: never handed over, whatever text came with it.
        XCTAssertEqual(Clipboard.Taken(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], text: "hunter2"), .secret)
        XCTAssertEqual(Clipboard.Taken(types: ["com.agilebits.onepassword"], text: nil), .secret)
    }

    /// A repeat goes where the key's first press went, so a held key the app saw go down
    /// is never kept from seeing it come up.
    func testAHeldKeyStaysWhereItsFirstPressWent() {
        XCTAssertTrue(Hotkeys.takesRepeat(firstPressTaken: true))
        XCTAssertFalse(Hotkeys.takesRepeat(firstPressTaken: false))
    }

    /// Another app holding secure keyboard entry is said once it has lasted, and not over and over.
    func testSecureTypingIsSaidOnceItHasLasted() {
        var typing = Hotkeys.SecureTyping()
        // A password typed in twenty seconds: nothing.
        XCTAssertEqual(typing.look(secure: true, now: 0), .none)
        XCTAssertEqual(typing.look(secure: true, now: 10), .none)
        XCTAssertEqual(typing.look(secure: false, now: 20), .none)
        // Terminal's Secure Keyboard Entry, left on.
        XCTAssertEqual(typing.look(secure: true, now: 30), .none)
        XCTAssertEqual(typing.look(secure: true, now: 40), .none)
        XCTAssertEqual(typing.look(secure: true, now: 50), .paused(say: true))
        XCTAssertTrue(typing.paused)
        XCTAssertEqual(typing.look(secure: true, now: 60), .none, "said once")
        XCTAssertEqual(typing.look(secure: false, now: 70), .back)
        XCTAssertEqual(typing.look(secure: false, now: 80), .none)
        // Back in Terminal a minute later: noted, not said again within the hour.
        for time in [130.0, 140] { XCTAssertEqual(typing.look(secure: true, now: time), .none) }
        XCTAssertEqual(typing.look(secure: true, now: 150), .paused(say: false))
        XCTAssertEqual(typing.look(secure: false, now: 160), .back)
        // The next day it is said again.
        let later = 150 + Hotkeys.SecureTyping.quietFor
        for time in [later - 20, later - 10] { XCTAssertEqual(typing.look(secure: true, now: time), .none) }
        XCTAssertEqual(typing.look(secure: true, now: later + 1), .paused(say: true))
        XCTAssertTrue(Hotkeys.secureTypingMessage(holder: "Terminal").contains("Terminal"))
        XCTAssertFalse(Hotkeys.secureTypingMessage(holder: nil).isEmpty)
        XCTAssertEqual(Hotkeys.secureTypingMessage(holder: ""), Hotkeys.secureTypingMessage(holder: nil))
    }

    /// The watchdog's question is asked at every look now; its counting is as it was.
    func testAnOpenMenuIsStillNotAStuckApp() {
        var answers = Watchdog.AnswerTracker()
        for _ in 0..<100 { XCTAssertFalse(answers.look(answered: true, interval: 5, patience: 45)) }
        var stuck = false
        for _ in 0..<9 { stuck = answers.look(answered: false, interval: 5, patience: 45) }
        XCTAssertTrue(stuck)
    }

    /// A re-published version is tagged "v1.4.7-build202612071632": the offer says "1.4.7".
    func testAVersionPublishedAgainIsReadWithoutItsTagsTail() throws {
        XCTAssertTrue(UpdateCheck.version(fromTag: "v1.4.7") == ("1.4.7", nil))
        XCTAssertTrue(UpdateCheck.version(fromTag: "v1.4.7-build202612071632") == ("1.4.7", "202612071632"))
        XCTAssertTrue(UpdateCheck.version(fromTag: "1.5-beta") == ("1.5", nil))
        XCTAssertTrue(UpdateCheck.version(fromTag: "V2.0-rc2") == ("2.0", nil), "a short number is no build")
        let installer: [String: Any] = [
            "name": "VoiceOver-Audio-Split.pkg", "size": 10,
            "browser_download_url": "https://github.com/amenathomas1997/voiceover-audio-split/releases/download/v1.4.7-build202612071632/VoiceOver-Audio-Split.pkg",
        ]
        func release(notes: String) throws -> UpdateCheck.Release {
            let data = try JSONSerialization.data(withJSONObject: ["tag_name": "v1.4.7-build202612071632", "body": notes, "assets": [installer]])
            return try XCTUnwrap(UpdateCheck.parse(data))
        }
        let tagged = try release(notes: "Fixes.")
        XCTAssertEqual(tagged.version, "1.4.7")
        XCTAssertEqual(tagged.build, "202612071632", "from the tag when the notes don't say")
        XCTAssertEqual(try release(notes: "Fixes.\n\nBuild 202612080000").build, "202612080000", "the notes come first")
        // Newer than the same version's earlier build, and not than itself.
        XCTAssertTrue(UpdateCheck.isNewer(tagged, thanVersion: "1.4.7", build: "202612061200"))
        XCTAssertFalse(UpdateCheck.isNewer(tagged, thanVersion: "1.4.7", build: "202612071632"))
    }

    /// With every preset removed, the defaults don't come back by themselves.
    func testAnEmptyPresetListStaysEmpty() throws {
        XCTAssertEqual(Preferences.presets(saved: nil).map(\.name), Preset.defaults.map(\.name))
        XCTAssertEqual(Preferences.presets(saved: Data("nonsense".utf8)).map(\.name), Preset.defaults.map(\.name))
        XCTAssertTrue(Preferences.presets(saved: try JSONEncoder().encode([Preset]())).isEmpty)
        let one = Array(Preset.defaults.prefix(1))
        XCTAssertEqual(Preferences.presets(saved: try JSONEncoder().encode(one)).map(\.name), one.map(\.name))
    }
}

final class DecemberAuditMeetingTests: XCTestCase {
    /// An app's main and focused windows are added to its list, each once.
    func testWindowsOnAnotherSpaceAreAddedOnce() {
        let first = AXUIElementCreateApplication(1), second = AXUIElementCreateApplication(2), third = AXUIElementCreateApplication(3)
        XCTAssertEqual(AX.joined([], [nil, nil]).count, 0)
        XCTAssertEqual(AX.joined([], [first, first]).count, 1, "main and focused are usually the same window")
        XCTAssertEqual(AX.joined([first, second], [second, nil]).count, 2)
        let all = AX.joined([first], [second, third])
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(CFEqual(all[0], first), "the listed ones stay first")
        // The same window asked for twice is equal though it is another object.
        XCTAssertEqual(AX.joined([first], [AXUIElementCreateApplication(1)]).count, 1)
    }

    /// "Done" is for when the state can't be read, not for a press that changed nothing.
    func testAPressThatChangedNothingIsNotCalledDone() {
        XCTAssertEqual(MeetingHelpers.outcome(before: false, after: true), .changed(true))
        XCTAssertEqual(MeetingHelpers.outcome(before: true, after: false), .changed(false))
        XCTAssertEqual(MeetingHelpers.outcome(before: nil, after: true), .changed(true), "pressed by its shortcut, read afterwards")
        XCTAssertEqual(MeetingHelpers.outcome(before: false, after: false), .unchanged(false))
        XCTAssertEqual(MeetingHelpers.outcome(before: true, after: true), .unchanged(true))
        XCTAssertEqual(MeetingHelpers.outcome(before: true, after: nil), .unknown)
        XCTAssertEqual(MeetingHelpers.outcome(before: nil, after: nil), .unknown)
        XCTAssertEqual(MeetingHelpers.unchanged(.mute, state: false, app: .zoom), "Zoom still shows you as unmuted. Nothing changed.")
        XCTAssertEqual(MeetingHelpers.unchanged(.mute, state: true, app: .teams)?.contains("muted"), true)
        for control in [MeetingControl.mute, .video, .hand] {
            XCTAssertNotEqual(MeetingHelpers.unchanged(control, state: true, app: .zoom), MeetingHelpers.unchanged(control, state: false, app: .zoom))
        }
        XCTAssertNil(MeetingHelpers.unchanged(.chat, state: true, app: .zoom))
        XCTAssertNil(MeetingHelpers.unchanged(.leave, state: true, app: .zoom))
    }

    /// A meeting app with no window in reach is not "no meeting is open".
    func testAnAppWithNoWindowInReachIsNotNoMeeting() {
        let said = MeetingHelpers.noWindow(in: .zoom)
        XCTAssertNotEqual(said, MeetingHelpers.noMeeting)
        XCTAssertTrue(said.contains("Zoom"))
        XCTAssertTrue(said.contains("If you're in a meeting"))
    }
}

final class DecemberAuditDocumentTests: XCTestCase {
    /// A zip of files stored without compression, as the app's reader takes them.
    /// (Built from lists of parts, not long sums: the compiler on the build machine gave
    /// up on a sum of a dozen arrays, and the tests never ran there.)
    static func zip(_ files: [(name: String, text: String)]) -> Data {
        func u16(_ value: Int) -> [UInt8] { [UInt8(value & 0xff), UInt8(value >> 8 & 0xff)] }
        func u32(_ value: Int) -> [UInt8] {
            var bytes = u16(value & 0xffff)
            bytes.append(contentsOf: u16(value >> 16 & 0xffff))
            return bytes
        }
        func joined(_ parts: [[UInt8]]) -> [UInt8] { Array(parts.joined()) }
        var body: [UInt8] = []
        var directory: [UInt8] = []
        for file in files {
            let name: [UInt8] = Array(file.name.utf8)
            let data: [UInt8] = Array(file.text.utf8)
            let offset = body.count
            let size: [UInt8] = u32(data.count)
            let zero16: [UInt8] = u16(0)
            let zero32: [UInt8] = u32(0)
            let local: [[UInt8]] = [[0x50, 0x4b, 0x03, 0x04], u16(10), zero16, zero16, zero16, zero16, zero32, size, size,
                                    u16(name.count), zero16, name, data]
            body.append(contentsOf: joined(local))
            let central: [[UInt8]] = [[0x50, 0x4b, 0x01, 0x02], u16(20), u16(10), zero16, zero16, zero16, zero16, zero32, size, size,
                                      u16(name.count), zero16, zero16, zero16, zero16, zero32, u32(offset), name]
            directory.append(contentsOf: joined(central))
        }
        let end: [[UInt8]] = [[0x50, 0x4b, 0x05, 0x06], u16(0), u16(0), u16(files.count), u16(files.count),
                              u32(directory.count), u32(body.count), u16(0)]
        var all = body
        all.append(contentsOf: directory)
        all.append(contentsOf: joined(end))
        return Data(all)
    }

    private let picture = #"<w:document xmlns:w="w"><w:body><w:p><w:r><w:drawing><wp:docPr id="1" name="Picture 1"/></w:drawing></w:r></w:p></w:body></w:document>"#
    private func relationships(_ target: String) -> String {
        let parts: [String] = [
            #"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#,
            #"<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>"#,
            #"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target=""#,
            target,
            #""/>"#,
            "</Relationships>",
        ]
        return parts.joined()
    }

    func testTheZipMadeHereIsReadByTheApp() throws {
        let files = try XCTUnwrap(Zip.entries(Self.zip([("a.txt", "hi"), ("b/c.txt", "there")])))
        XCTAssertEqual(files["a.txt"].map { String(decoding: $0, as: UTF8.self) }, "hi")
        XCTAssertEqual(files["b/c.txt"].map { String(decoding: $0, as: UTF8.self) }, "there")
    }

    func testTheMainPartIsFoundWhereThePackageSaysItIs() {
        XCTAssertEqual(DocumentCheck.mainPart(relationships: Data(relationships("word/document2.xml").utf8)), "word/document2.xml")
        XCTAssertEqual(DocumentCheck.mainPart(relationships: Data(relationships("/word/document.xml").utf8)), "word/document.xml")
        XCTAssertNil(DocumentCheck.mainPart(relationships: nil))
        XCTAssertNil(DocumentCheck.mainPart(relationships: Data("<Relationships/>".utf8)))
    }

    /// Word for the web and SharePoint call the main part document2.xml. It used to be
    /// checked as an empty document: "no accessibility problems found".
    func testAWordFileWithItsMainPartUnderAnotherNameIsChecked() throws {
        let web = Self.zip([("_rels/.rels", relationships("word/document2.xml")), ("word/document2.xml", picture)])
        let files = try XCTUnwrap(DocumentCheck.wordFiles(in: web))
        XCTAssertEqual(files["word/document.xml"].map { String(decoding: $0, as: UTF8.self) }, picture)
        XCTAssertFalse(DocumentCheck.checkWord(files).isEmpty, "the picture without a description is found")
        // The usual name, with and without the package saying so.
        XCTAssertNotNil(DocumentCheck.wordFiles(in: Self.zip([("_rels/.rels", relationships("word/document.xml")), ("word/document.xml", picture)])))
        XCTAssertNotNil(DocumentCheck.wordFiles(in: Self.zip([("word/document.xml", picture)])))
    }

    /// With no main part read, the answer is "couldn't be read", never "no problems".
    func testAWordFileWhoseTextWasNotReadIsNotCalledClean() {
        XCTAssertNil(DocumentCheck.wordFiles(in: Self.zip([("docProps/core.xml", "<dc:title>Report</dc:title>")])))
        XCTAssertNil(DocumentCheck.wordFiles(in: Self.zip([("_rels/.rels", relationships("word/document2.xml")), ("word/document.xml", picture)])),
                     "the part the package names isn't there")
        XCTAssertNil(DocumentCheck.wordFiles(in: Self.zip([("word/document.xml", "not a document")])))
        XCTAssertNil(DocumentCheck.wordFiles(in: Self.zip([("word/document.xml", "")])))
        XCTAssertNil(DocumentCheck.wordFiles(in: Data("not a zip at all".utf8)))
    }
}

final class DecemberAuditEngineTests: XCTestCase {
    override func tearDown() {
        Mixer.sources = []
        Mixer.state = Mixer.State()
    }

    /// A setup that couldn't be built: two quick tries, ten slow ones, then it waits to be asked.
    func testAFailedSplitIsTriedAgainForTenMinutes() {
        XCTAssertEqual(Splitter.Retries.wait(after: 0), 3)
        XCTAssertEqual(Splitter.Retries.wait(after: 1), 15)
        XCTAssertFalse(Splitter.Retries.isQuiet(after: 0))
        XCTAssertFalse(Splitter.Retries.isQuiet(after: 1))
        for tries in 2..<12 {
            XCTAssertEqual(Splitter.Retries.wait(after: tries), 60, "try \(tries)")
            XCTAssertTrue(Splitter.Retries.isQuiet(after: tries), "said once, at the first failure")
        }
        XCTAssertNil(Splitter.Retries.wait(after: 12))
        XCTAssertNil(Splitter.Retries.wait(after: 500))
    }

    /// With no VoiceOver speech process, the other sounds are captured all the same.
    func testOtherSoundsAreCapturedWithoutVoiceOver() {
        XCTAssertEqual(Splitter.sources(speech: true, calls: false, callsWithSpeech: false, apps: []), [.speech, .others])
        XCTAssertEqual(Splitter.sources(speech: false, calls: false, callsWithSpeech: false, apps: []), [.others])
        XCTAssertEqual(Splitter.sources(speech: true, calls: true, callsWithSpeech: false, apps: ["com.apple.Music", "org.videolan.vlc"]),
                       [.speech, .others, .calls, .app("com.apple.Music"), .app("org.videolan.vlc")])
        XCTAssertEqual(Splitter.sources(speech: false, calls: true, callsWithSpeech: true, apps: ["com.apple.Music"]),
                       [.others, .callsWithSpeech, .app("com.apple.Music")])
    }

    /// Quiet Everything leaves VoiceOver to be heard. While VoiceOver has no source of its
    /// own its first words arrive among the other sounds: they are not silenced with them.
    func testQuietEverythingWaitsForVoiceOverToHaveItsOwnSource() {
        func loudness(source: Int) -> Float { (0..<2).map { Mixer.route(source: source, channel: $0) }.reduce(0) { $0 + $1.fromLeft + $1.fromRight } }
        Mixer.sources = [.speech, .others]
        Mixer.state = Mixer.State(quietAll: true)
        XCTAssertGreaterThan(loudness(source: 0), 0, "speech is heard")
        XCTAssertEqual(loudness(source: 1), 0, "everything else is quiet")
        Mixer.sources = [.others]
        Mixer.state = Mixer.State(quietAll: true)
        XCTAssertGreaterThan(loudness(source: 0), 0, "nothing is quieted while VoiceOver has no source")
        // The volume limit and the rest don't depend on it: other sounds still go where the split puts them.
        Mixer.state = Mixer.State(split: .left)
        XCTAssertEqual(Mixer.route(source: 0, channel: 0).fromLeft, 0)
        XCTAssertGreaterThan(Mixer.route(source: 0, channel: 1).fromLeft + Mixer.route(source: 0, channel: 1).fromRight, 0)
    }
}

/// Lesson progress without the real Preferences.
private final class AuditMirror: LessonProgressMirror {
    var lessonsDone: [String] = []
    var lessonsMissed: [String] = []
    var lessonSchedule: [String: [Double]] = [:]
    var lessonChallengeBest = 0
    var typingBest: [String: Int] = [:]
}

final class DecemberAuditLessonTests: XCTestCase {
    /// Without the Accessibility permission no key reaches a lesson: it began all the
    /// same, said "press 1 or 2", and nothing the learner pressed was answered.
    func testNothingThatTakesKeysBeginsWhileKeysAreNotAllowed() {
        let before = Hotkeys.KeysPermission.isGranted
        defer { Hotkeys.KeysPermission.isGranted = before }
        Hotkeys.KeysPermission.isGranted = { false }
        XCTAssertFalse(Hotkeys.KeysPermission.check())
        XCTAssertEqual(Announcer.lastText, Hotkeys.KeysPermission.needed, "it says what to do")
        LessonRunner.shared.start(Lesson.all[0])
        XCTAssertTrue(LessonRunner.shared.isBetweenLessons, "the lesson didn't begin")
        Hotkeys.KeysPermission.isGranted = { true }
        XCTAssertTrue(Hotkeys.KeysPermission.check())
    }

    /// A first step waited twelve seconds at most, and an introduction can take twenty.
    func testAStepWaitsForWhatIsBeingSaid() {
        XCTAssertEqual(LessonRunner.wait(toSay: "Right!", atLeast: 3), 3)
        let long = Array(repeating: "word", count: 40).joined(separator: " ")
        XCTAssertEqual(LessonRunner.wait(toSay: long, atLeast: 3), Announcer.speakingSeconds(long))
        XCTAssertGreaterThan(LessonRunner.wait(toSay: long, atLeast: 3), 12)
    }

    /// In quiz mode a key that isn't known could never be learned: the keys were not said.
    func testTheQuizSaysTheKeysAfterTwoWrongTries() {
        XCTAssertTrue(PracticeModel.saysKeys(learnMode: true, wrongTries: 0))
        XCTAssertFalse(PracticeModel.saysKeys(learnMode: false, wrongTries: 1))
        XCTAssertTrue(PracticeModel.saysKeys(learnMode: false, wrongTries: 2))
    }

    /// Return in the Student pop-up started a lesson for the wrong student.
    func testAnOpenMenuKeepsItsKeys() {
        XCTAssertFalse(Hotkeys.observerSeesKey(needsThisApp: true, menuTracking: true))
        XCTAssertTrue(Hotkeys.observerSeesKey(needsThisApp: true, menuTracking: false))
        XCTAssertTrue(Hotkeys.observerSeesKey(needsThisApp: false, menuTracking: true), "Screen OCR's keys work over another app's menu")
    }

    private func lesson(titled title: String) throws -> Data {
        let text = LessonFile.sample.replacingOccurrences(of: "Our library's website", with: title)
        XCTAssertNotEqual(text, LessonFile.sample)
        return Data(text.utf8)
    }

    /// Two titles that agree in their first forty letters got one file name: the second
    /// was written over the first, and took its progress.
    func testLessonsWithSimilarTitlesAreKeptApart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("audit-lessons-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CustomLessons(directory: folder)
        let one = try store.importData(lesson(titled: "Introduction to the library's website, part 1"))
        let two = try store.importData(lesson(titled: "Introduction to the library's website, part 2"))
        XCTAssertFalse(two.replaced)
        XCTAssertNotEqual(one.lesson.id, two.lesson.id)
        XCTAssertEqual(store.lessons.map(\.lesson.title).sorted(), ["Introduction to the library's website, part 1", "Introduction to the library's website, part 2"])
        // The same title again still replaces its own lesson, and keeps its ID.
        let again = try store.importData(lesson(titled: "Introduction to the library's website, part 2"))
        XCTAssertTrue(again.replaced)
        XCTAssertEqual(again.lesson.id, two.lesson.id)
        XCTAssertEqual(store.lessons.count, 2)
        // Titles with no plain letters at all were both "lesson".
        let held = ["lesson": "日本語"]
        XCTAssertEqual(CustomLessons.place(for: "中文") { held[$0] }.name, "lesson-2")
        XCTAssertTrue(CustomLessons.place(for: "日本語") { held[$0] }.replaces)
        // A file that can't be read is not written over.
        XCTAssertEqual(CustomLessons.place(for: "Notes") { $0 == "notes" ? "" : nil }.name, "notes-2")
    }

    /// A trainer's settings file, imported on a Mac with students, replaced the current
    /// student's lessons done and practice dates with the trainer's.
    func testASettingsFileDoesNotOverwriteAStudentsProgress() throws {
        let file: [String: Any] = ["formatVersion": 1, "lessonsDone": ["start"], "typingBest": ["home": 30], "balanceStep": 4]
        let data = try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
        func suite() throws -> (UserDefaults, String) {
            let name = "test.december.lessons.\(UUID().uuidString)"
            return (try XCTUnwrap(UserDefaults(suiteName: name)), name)
        }
        // One learner: the file's progress is theirs, as before.
        let (alone, aloneName) = try suite()
        defer { alone.removePersistentDomain(forName: aloneName) }
        XCTAssertFalse(try SettingsTransfer.importData(data, into: alone).lessonsLeftOut)
        XCTAssertEqual(alone.stringArray(forKey: "lessonsDone"), ["start"])
        // A second student: the progress is left out, and the rest still arrives.
        let (shared, sharedName) = try suite()
        defer { shared.removePersistentDomain(forName: sharedName) }
        let progress = LessonProgress(defaults: shared, mirror: AuditMirror())
        XCTAssertNotNil(progress.add(name: "Sam"))
        XCTAssertEqual(LessonProgress.studentCount(in: shared), 2)
        let result = try SettingsTransfer.importData(data, into: shared)
        XCTAssertTrue(result.lessonsLeftOut)
        XCTAssertNil(shared.object(forKey: "lessonsDone"))
        XCTAssertNil(shared.object(forKey: "typingBest"))
        XCTAssertEqual(shared.integer(forKey: "balanceStep"), 4)
    }

    /// Typing bests were one list for the Mac: the second student saw the first one's.
    func testEachStudentHasTheirOwnTypingBests() throws {
        let name = "test.december.typing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        // The bests from before there were students, as Preferences saved them.
        defaults.set(["home": 20], forKey: "typingBest")
        let mirror = AuditMirror()
        mirror.typingBest = ["home": 20]
        let progress = LessonProgress(defaults: defaults, mirror: mirror)
        XCTAssertEqual(mirror.typingBest, ["home": 20], "the first student keeps them")
        let sam = try XCTUnwrap(progress.add(name: "Sam"))
        progress.switchTo(sam.id)
        XCTAssertEqual(mirror.typingBest, [:], "a new student starts with no best")
        mirror.typingBest = ["home": 9]
        progress.switchTo(LessonProgress.meID)
        XCTAssertEqual(mirror.typingBest, ["home": 20])
        progress.switchTo(sam.id)
        XCTAssertEqual(mirror.typingBest, ["home": 9])
    }

    /// On a French keyboard a period is Shift with another key: at "Command Period" the
    /// learner heard "Shift isn't needed", and no key was right.
    func testPunctuationIsJudgedByWhatWasTyped() {
        let period = KeyCombo(code: 47, vo: false, command: true)
        let french: CGEventFlags = [.maskCommand, .maskShift]
        XCTAssertTrue(period.matches(keyCode: 41, flags: french, letter: ".", capsLockHeld: false))
        XCTAssertEqual(LessonRunner.diagnose(expected: period, keyCode: 41, flags: french, letter: "."), "")
        XCTAssertTrue(period.matches(keyCode: 47, flags: .maskCommand, letter: ".", capsLockHeld: false))
        XCTAssertFalse(period.matches(keyCode: 47, flags: french, letter: ">", capsLockHeld: false), "Shift on a US keyboard types something else")
        // A letter is still judged with its Shift.
        let h = KeyCombo(code: 4)
        let vo: CGEventFlags = [.maskControl, .maskAlternate]
        XCTAssertTrue(h.matches(keyCode: 4, flags: vo, letter: "h", capsLockHeld: false))
        XCTAssertFalse(h.matches(keyCode: 4, flags: vo.union(.maskShift), letter: "h", capsLockHeld: false))
        // Leaving with Command Q or W goes by the letter: they are other keys on a French keyboard.
        XCTAssertTrue(KeyCombo.leaves(keyCode: 0, letter: "q"))
        XCTAssertFalse(KeyCombo.leaves(keyCode: 12, letter: "a"))
        XCTAssertTrue(KeyCombo.leaves(keyCode: 12, letter: nil))
        XCTAssertTrue(KeyCombo.leaves(keyCode: 48, letter: nil))
        // The welcome's 1 and 2 are taken with Shift, which a French keyboard needs for digits.
        XCTAssertTrue(LessonRunner.welcomeTakes(plain: false, isNumber: true, onlyShift: true))
        XCTAssertFalse(LessonRunner.welcomeTakes(plain: false, isNumber: false, onlyShift: true))
        XCTAssertFalse(LessonRunner.welcomeTakes(plain: false, isNumber: true, onlyShift: false))
    }

    /// Every key was named as a US keyboard has it: on a French one "press Right Option M"
    /// named the key that runs another command.
    func testKeysAreNamedAsTheKeyboardHasThem() throws {
        XCTAssertEqual(Key.name(typing: "a")?.name, "A")
        XCTAssertEqual(Key.name(typing: "a")?.equivalent, "a")
        XCTAssertEqual(Key.name(typing: ";")?.name, Key.punctuation[";"])
        XCTAssertEqual(Key.name(typing: "ß")?.name, "ß", "a letter with no single capital keeps its own shape")
        XCTAssertEqual(Key.name(typing: "$")?.name, "$")
        XCTAssertNil(Key.name(typing: ""))
        XCTAssertNil(Key.name(typing: "\u{10}"))
        XCTAssertNil(Key.name(typing: " "))
        let q = try XCTUnwrap(Key.us(12))
        XCTAssertEqual(q.onLayout(typing: "a").name, "A")
        XCTAssertEqual(q.onLayout(typing: nil), q)
        XCTAssertEqual(try XCTUnwrap(Key.us(29)).onLayout(typing: "à").name, "0", "the digits are printed on the key everywhere")
        XCTAssertEqual(try XCTUnwrap(Key.us(123)).onLayout(typing: "x"), Key.us(123))
        // A French keyboard: M is where a US keyboard has the semicolon.
        KeyboardLayout.set(plain: [41: "m", 46: ","], shifted: [47: "/"])
        defer { KeyboardLayout.set(plain: [:]) }
        XCTAssertEqual(Key.named(41)?.name, "M")
        XCTAssertEqual(Key.named(46)?.name, Key.punctuation[","])
        XCTAssertEqual(Key.named(0)?.name, "A", "a key the keyboard said nothing about keeps its name")
        XCTAssertEqual(Key.us(41)?.equivalent, ";", "the lessons keep VoiceOver's own names")
        XCTAssertEqual(Key.assignable.count, Key.usKeys.count)
        // The layer's help answers to a typed slash, wherever it is.
        XCTAssertTrue(KeyboardLayout.typesSlash(47, shift: true))
        XCTAssertFalse(KeyboardLayout.typesSlash(47, shift: false))
    }

    /// A practice step was remembered by its place in the lesson: one step added near the
    /// top, and every missed key after it belonged to the next step.
    func testPracticeStepsKeepTheirProgressWhenAStepIsAdded() throws {
        let steps: [LessonStep] = [.say("One."), .press("Heading", "VO H", KeyCombo(code: 4)), .press("Go", "VO G", KeyCombo(code: 5)),
                                   .press("Heading again", "VO H", KeyCombo(code: 4))]
        let before = Lesson(id: "x", title: "X", summary: "", steps: steps)
        let after = Lesson(id: "x", title: "X", summary: "", steps: [.say("New.")] + steps)
        XCTAssertEqual(before.practiceWithIDs.map(\.id), ["x.k4v", "x.k5v", "x.k4v-2"])
        XCTAssertEqual(after.practiceWithIDs.map(\.id), before.practiceWithIDs.map(\.id))
        XCTAssertEqual(before.stepIDs, ["", "x.k4v", "x.k5v", "x.k4v-2"])
        XCTAssertEqual(before.earlierPracticeIDs, ["x.1": "x.k4v", "x.2": "x.k5v", "x.3": "x.k4v-2"])
        XCTAssertEqual(KeyCombo(code: 47, vo: false, shift: true, command: true).signature, "k47sc")
        // A lesson of your own has a dot in its ID: the challenge took "custom" for all of them.
        XCTAssertEqual(Lesson.lessonID(ofPractice: "custom.my-lesson.k4v"), "custom.my-lesson")
        XCTAssertEqual(Lesson.lessonID(ofPractice: "start.k4v-2"), "start")
        // What was saved under the old IDs moves, for every student.
        let name = "test.december.ids.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let mirror = AuditMirror()
        mirror.lessonsMissed = ["x.1", "x.k4v", "y.9"]
        mirror.lessonSchedule = ["x.2": [1, 5], "x.1": [2, 6], "x.k4v": [3, 7]]
        defaults.set(mirror.lessonsMissed, forKey: "lessonsMissed")
        defaults.set(mirror.lessonSchedule, forKey: "lessonSchedule")
        let progress = LessonProgress(defaults: defaults, mirror: mirror)
        let sam = try XCTUnwrap(progress.add(name: "Sam"))
        progress.switchTo(sam.id)
        mirror.lessonsMissed = ["x.3"]
        progress.move(ids: before.earlierPracticeIDs)
        XCTAssertEqual(mirror.lessonsMissed, ["x.k4v-2"])
        progress.switchTo(LessonProgress.meID)
        XCTAssertEqual(mirror.lessonsMissed, ["x.k4v", "y.9"], "moved once, and what isn't known is left for the pruning")
        XCTAssertEqual(mirror.lessonSchedule, ["x.k5v": [1, 5], "x.k4v": [3, 7]], "an entry already under the present ID is kept")
        progress.move(ids: before.earlierPracticeIDs)
        XCTAssertEqual(mirror.lessonsMissed, ["x.k4v", "y.9"], "nothing changes the second time")
    }

    /// Automation said "Allowed" as soon as one browser was, with the other one refused.
    func testAnOpenBrowserThatWasRefusedIsNotCalledAllowed() {
        XCTAssertEqual(Permission.browsers([.allowed, .notAllowed]), .notAllowed)
        XCTAssertEqual(Permission.browsers([.allowed, .unknown]), .allowed)
        XCTAssertEqual(Permission.browsers([.unknown, .unknown]), .unknown, "neither browser is open")
        XCTAssertEqual(Permission.browsers([.notAsked, .unknown]), .notAsked)
    }

    /// With speech set to AirPods that are in their case, the pop-up had no value to read.
    func testAChosenDeviceThatIsNotConnectedStillHasARow() {
        XCTAssertTrue(SettingsView.needsRow(saved: "airpods", connected: ["built-in"]))
        XCTAssertFalse(SettingsView.needsRow(saved: "airpods", connected: ["built-in", "airpods"]))
        XCTAssertFalse(SettingsView.needsRow(saved: "", connected: ["built-in"]), "the same device as other sounds")
    }
}

final class DecemberAuditVoiceTests: XCTestCase {
    /// A reminder set by voice was handed the flattened command: "appeler l'école" was
    /// kept and later said as "appeler l ecole", and "1.5 hours" was not understood.
    func testAReminderGetsTheWordsAsTheyWereHeard() throws {
        XCTAssertEqual(VoiceCommands.heard(after: "Audio Split, rappelle-moi dans 1.5 heures d'appeler l'école"),
                       "rappelle-moi dans 1.5 heures d'appeler l'école")
        // What follows the last "Audio Split" is the command, as with `command(after:)`.
        XCTAssertEqual(VoiceCommands.heard(after: "audio split what time is it. Audio Split: set a timer for 10 minutes"),
                       "set a timer for 10 minutes")
        XCTAssertEqual(VoiceCommands.heard(after: "Audio Split"), "")
        XCTAssertNil(VoiceCommands.heard(after: "set a timer for 10 minutes"))

        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let heard = try XCTUnwrap(VoiceCommands.heard(after: "Audio Split, remind me in 1.5 hours to call l'école"))
        let reminder = try XCTUnwrap(ReminderParser.parse(heard, now: now, calendar: .current))
        XCTAssertEqual(reminder.due.timeIntervalSince(now), 5400, accuracy: 1)
        XCTAssertEqual(reminder.message, "call l'école")
    }

    /// The voice commands kept a list of their own of the words a timer or reminder starts
    /// with, shorter than the parser's: "alarm" and "countdown" never reached the parser.
    func testEveryWordTheReminderParserKnowsReachesIt() {
        for said in ["set an alarm for 7", "start a countdown of 5 minutes", "pon una alarma a las 7", "recordarme en 10 minutos llamar",
                     "erinner mich in 5 minuten", "rappelle moi dans 5 minutes", "mets un minuteur de 5 minutes", "stell den wecker auf 7"] {
            XCTAssertTrue(VoiceCommands.isReminder(said), said)
        }
        for said in ["what time is it", "mute me", "read the window", "speech left"] {
            XCTAssertFalse(VoiceCommands.isReminder(said), said)
        }
    }

    /// "Mute me" belonged to the microphone and to the meeting; "stop watching" was a way
    /// to say "watch this window". The first in the list won, whatever was meant.
    func testNoPhraseBelongsToTwoCommands() {
        var owner: [String: Int] = [:]
        let all = VoiceCommands.all
        for (index, action) in all.enumerated() {
            for phrase in Set(action.phrases) {
                if let other = owner[phrase] {
                    XCTFail("\"\(phrase)\" is a phrase of \"\(all[other].name)\" and of \"\(action.name)\"")
                }
                owner[phrase] = index
            }
        }
        XCTAssertGreaterThan(owner.count, 150)
    }

    /// On, off and stop go to the state asked for. As phrases of a switch, "turn off call
    /// captions" said with captions off turned them on, and "stop watching" began a watch.
    func testOnOffAndStopAreCommandsOfTheirOwn() {
        let all = VoiceCommands.all
        func phrases(_ said: String) -> [String] { VoiceCommands.match(said, in: all)?.phrases ?? [] }
        XCTAssertTrue(phrases("turn off call captions").contains("turn off call captions"))
        XCTAssertFalse(phrases("turn off call captions").contains("call captions"))
        XCTAssertTrue(phrases("please turn on call captions").contains("turn on call captions"))
        XCTAssertFalse(phrases("turn on call captions").contains("turn off call captions"))
        XCTAssertTrue(phrases("call captions").contains("call captions"), "said alone, it still switches")
        XCTAssertTrue(phrases("stop watching").contains("stop watching"))
        XCTAssertFalse(phrases("stop watching").contains("watch this window"))
        XCTAssertTrue(phrases("watch this window").contains("watch this window"))
        XCTAssertEqual(VoiceCommands.match("stop watching", in: all)?.listed, false, "one name in What Can I Say")
        // The meeting's mute and the microphone's are told apart by their words.
        XCTAssertTrue(phrases("mute me").contains("mute the meeting"))
        XCTAssertFalse(phrases("unmute my microphone").contains("unmute me"))
    }

    /// A question asked aloud can be answered with the shortcut key and Return or Escape.
    /// The keys belong to one question at a time: another one ending leaves them alone.
    func testTheAnswerKeysBelongToOneQuestion() throws {
        try XCTSkipIf(!Hotkeys.answerOwner.isEmpty, "a question is open")
        defer { Hotkeys.clearAnswer(of: "audit one"); Hotkeys.clearAnswer(of: "audit two") }
        var answers: [Bool] = []
        Hotkeys.setAnswer(for: "audit one") { answers.append($0) }
        XCTAssertEqual(Hotkeys.answerOwner, "audit one")
        Hotkeys.clearAnswer(of: "audit two")
        XCTAssertNotNil(Hotkeys.answer, "the keys were taken from a question that is still open")
        Hotkeys.answer?(true)
        XCTAssertEqual(answers, [true])
        Hotkeys.clearAnswer(of: "audit one")
        XCTAssertNil(Hotkeys.answer)
        XCTAssertEqual(Hotkeys.answerOwner, "")
        XCTAssertGreaterThanOrEqual(VoiceCommand.answerTime, 20, "time to answer, WCAG 2.2.1")
    }
}

final class DecemberAuditAwayTests: XCTestCase {
    private let suite = "DecemberAuditTests.away"
    private var defaults: UserDefaults!
    private var clock = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var away = true
    private var spoken: [String] = []
    private var delivered = 0

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        away = true
        spoken = []
        delivered = 0
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeModel() -> Reminders {
        Reminders(defaults: defaults, now: { [unowned self] in clock }, calendar: .current,
                  announce: { [unowned self] in spoken.append($0) }, sound: { _ in },
                  deliver: { [unowned self] _, _ in delivered += 1 }, isAway: { [unowned self] in away })
    }

    /// A reminder that came due behind a locked screen was said to nobody and was gone.
    func testAReminderSaidToNobodyIsSaidAgainOnReturn() {
        let model = makeModel()
        model.handle("remind me in 1 minute to take the bread out")
        clock += 61
        model.checkDue()
        XCTAssertEqual(delivered, 1, "it is still said and posted at its time: someone may be near")
        XCTAssertEqual(model.saidWhileAway.map(\.message), ["take the bread out"])
        spoken = []
        model.sayHeld()
        XCTAssertTrue(spoken.isEmpty, "nobody is back yet")

        // The app ended in the meantime (a restart, an update): the next copy still has it.
        let next = makeModel()
        XCTAssertEqual(next.saidWhileAway.map(\.message), ["take the bread out"])
        away = false
        next.sayHeld()
        XCTAssertEqual(spoken.count, 1)
        XCTAssertTrue(spoken.first?.contains("take the bread out") == true, spoken.first ?? "")
        XCTAssertTrue(next.saidWhileAway.isEmpty)
        XCTAssertNil(defaults.data(forKey: Reminders.awayKey))
        next.sayHeld()
        XCTAssertEqual(spoken.count, 1, "said once")
    }

    func testAReminderHeardAtTheMacIsNotKept() {
        away = false
        let model = makeModel()
        model.handle("set a timer for 1 minute")
        clock += 61
        model.checkDue()
        XCTAssertEqual(delivered, 1)
        XCTAssertTrue(model.saidWhileAway.isEmpty)
    }

    /// Keep Audio Awake played its silence all night behind a locked screen, which also
    /// keeps a MacBook from sleeping. It rests after ten minutes with nobody there.
    func testKeepAudioAwakeRestsWhenNobodyHasBeenThereForTenMinutes() {
        let now = Date()
        XCTAssertFalse(KeepAudioAwake.rests(awaySince: nil, now: now), "someone is there")
        XCTAssertFalse(KeepAudioAwake.rests(awaySince: now.addingTimeInterval(-60), now: now), "back in a minute: no first words cut off")
        XCTAssertFalse(KeepAudioAwake.rests(awaySince: now.addingTimeInterval(-599), now: now))
        XCTAssertTrue(KeepAudioAwake.rests(awaySince: now.addingTimeInterval(-600), now: now))
        XCTAssertTrue(KeepAudioAwake.rests(awaySince: now.addingTimeInterval(-8 * 3600), now: now))
    }

    /// After the watchdog started the app again, a report had none of the lines that
    /// could say why: the log is read from the running copy alone.
    func testACopyThatIsStartedAgainLeavesItsLastLines() {
        let at = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let left = Diagnostics.lastWords(reason: "the main thread did not answer", at: at, slowCalls: "none", log: "line one\nline two")
        XCTAssertTrue(left.contains("the main thread did not answer"))
        XCTAssertTrue(left.hasSuffix("line one\nline two"))
        // Shown for a week, then not: an old restart explains nothing about today.
        XCTAssertEqual(Diagnostics.previous(text: left, written: at, now: at.addingTimeInterval(6 * 86_400)), left)
        XCTAssertEqual(Diagnostics.previous(text: left, written: at, now: at.addingTimeInterval(8 * 86_400)), "(none)")
        XCTAssertEqual(Diagnostics.previous(text: nil, written: nil), "(none)")
        XCTAssertEqual(Diagnostics.previous(text: "", written: at, now: at), "(none)")
        XCTAssertTrue(Diagnostics.report(log: "x").contains("From the copy of the app that its watchdog last started again"))
        XCTAssertTrue(Diagnostics.lastWordsFile.path.contains("Application Support"))
    }
}

final class DecemberAuditOwnSoundTests: XCTestCase {
    /// The app's own sound never passes through the limiter. With the limit at 24 decibels
    /// down, a station in the Audio Hub played about 20 decibels louder than all else.
    func testTheAudioHubStaysUnderTheVolumeLimit() {
        XCTAssertEqual(AudioHub.playerVolume(volume: 0.8, mixGain: 1, limit: nil), 0.8)
        let low = powf(10, -24.0 / 20)
        XCTAssertEqual(AudioHub.playerVolume(volume: 0.8, mixGain: 1, limit: low), low)
        XCTAssertEqual(AudioHub.playerVolume(volume: 1, mixGain: 1, limit: 0.5), 0.5)
        // Already under it: left as set.
        XCTAssertEqual(AudioHub.playerVolume(volume: 0.8, mixGain: 0.5, limit: 0.5), 0.4)
        XCTAssertEqual(AudioHub.playerVolume(volume: 0.8, mixGain: 0, limit: 0.5), 0, "quiet everything")
    }

    func testTonesAndTheMacsOwnVoiceStayUnderTheVolumeLimit() {
        XCTAssertEqual(Tones.volume(limit: nil), 1)
        XCTAssertEqual(Tones.volume(limit: 0.5), 1, "a tone is quieter than this limit as it is")
        for decibels in stride(from: -24, through: -1, by: 1) {
            let limit = powf(10, Float(decibels) / 20)
            XCTAssertLessThanOrEqual(Tones.peak * Tones.volume(limit: limit), limit + 0.0001, "\(decibels)")
            XCTAssertLessThanOrEqual(Announcer.voiceVolume(limit: limit), limit)
        }
        XCTAssertEqual(Announcer.voiceVolume(limit: nil), 1)
    }

    /// An app's bass and treble were written into the running filter one number at a time.
    /// New numbers wait, and the sound thread takes all five together between passes.
    func testBassAndTrebleAreTakenBetweenPasses() {
        let filter = Biquad(takenBetweenPasses: true)
        filter.setLowShelf(frequency: 250, gainDB: 12, sampleRate: 48000)
        let before = (0..<64).map { _ in filter.process(0.5) }
        XCTAssertEqual(before, [Float](repeating: 0.5, count: 64), "nothing changes in the middle of a pass")
        filter.takeWaiting()
        let after = (0..<4800).map { _ in filter.process(0.5) }
        XCTAssertEqual(after.last ?? 0, 0.5 * powf(10, 12.0 / 20), accuracy: 0.02, "a steady level is a low sound: the full bass boost")
        filter.takeWaiting() // Nothing waits: nothing changes.
        XCTAssertEqual(filter.process(0.5), after.last ?? 0, accuracy: 0.001)

        // The other filters are set before they are heard, and change at once as before.
        let plain = Biquad()
        plain.setHighPass(frequency: 2000, sampleRate: 48000)
        XCTAssertNotEqual(plain.process(0.5), 0.5)
    }

    /// Captions stayed on and showed nothing when their capture stopped across sleep.
    func testCallCaptionsSeeACaptureThatStoppedDelivering() {
        func stalled(works: Bool = true, callOn: Bool = true, passes: UInt64, before: UInt64, rebuilds: Int = 0) -> Bool {
            CallCaptions.hasStalled(works: works, callOn: callOn, passes: passes, before: before, rebuilds: rebuilds)
        }
        XCTAssertTrue(stalled(passes: 900, before: 900))
        XCTAssertFalse(stalled(passes: 1040, before: 900), "sound is coming")
        XCTAssertFalse(stalled(passes: 0, before: .max), "the first look after building compares with nothing")
        XCTAssertFalse(stalled(callOn: false, passes: 900, before: 900), "no call: nothing to hear")
        XCTAssertFalse(stalled(works: false, passes: 900, before: 900), "a capture that was refused is not built over and over")
        XCTAssertFalse(stalled(passes: 900, before: 900, rebuilds: 3), "three tries, then no more")
    }
}

final class DecemberAuditDocumentAndCameraTests: XCTestCase {
    private func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat) -> AccessiblePDF.Line {
        AccessiblePDF.Line(text: text, box: CGRect(x: x, y: y, width: width, height: 0.02))
    }

    private func twoColumns() -> [AccessiblePDF.Line] {
        var lines: [AccessiblePDF.Line] = []
        for row in 0..<6 {
            let y = 0.8 - CGFloat(row) * 0.03
            lines.append(line("left column line \(row + 1)", x: 0.1, y: y, width: 0.36))
            lines.append(line("right column line \(row + 1)", x: 0.54, y: y, width: 0.36))
        }
        return lines
    }

    /// A two-column letter came out as left line 1, right line 1, left line 2, right
    /// line 2, tagged as one paragraph, and the check afterwards found no fault.
    func testTwoColumnsAreReadOneAfterTheOther() {
        let left = (1...6).map { "left column line \($0)" }, right = (1...6).map { "right column line \($0)" }
        let columns = twoColumns()
        XCTAssertEqual(AccessiblePDF.readingOrder(columns.reversed()).map(\.text), left + right)
        XCTAssertTrue(AccessiblePDF.hasColumns(columns))

        // A title over both columns, and a line across the page under them, keep their places.
        let title = line("A title across both columns of the page", x: 0.1, y: 0.9, width: 0.8)
        let foot = line("A closing line that runs across the whole page", x: 0.1, y: 0.5, width: 0.8)
        XCTAssertEqual(AccessiblePDF.readingOrder(columns + [foot, title]).map(\.text), [title.text] + left + right + [foot.text])
        XCTAssertEqual(AccessiblePDF.notes(columns: true, pictures: false).count, 1, "and the save says the order is a guess")
        XCTAssertEqual(AccessiblePDF.notes(columns: true, pictures: true).count, 2)
        XCTAssertTrue(AccessiblePDF.notes(columns: false, pictures: false).isEmpty)
    }

    /// A form or a table has two sides too, and is still read row by row.
    func testAFormIsStillReadRowByRow() {
        let labels = ["Name:", "Date of birth:", "Phone:", "City:", "Member since:", "Plan:"]
        let values = ["Amena Thomas", "4 May", "555 0100", "Springfield", "2019", "Family"]
        var lines: [AccessiblePDF.Line] = []
        for row in 0..<6 {
            let y = 0.8 - CGFloat(row) * 0.03
            lines.append(line(labels[row], x: 0.1, y: y, width: 0.05 + 0.02 * CGFloat(row % 3)))
            lines.append(line(values[row], x: 0.5, y: y, width: 0.08 + 0.03 * CGFloat(row % 2)))
        }
        XCTAssertFalse(AccessiblePDF.hasColumns(lines))
        XCTAssertEqual(AccessiblePDF.readingOrder(lines.reversed()).map(\.text), zip(labels, values).flatMap { [$0, $1] })
    }

    /// One column, with short lines at the ends of paragraphs and an address set to the right.
    func testAPageInOneColumnStaysAsItWas() {
        var lines = [line("12 Hill Road", x: 0.6, y: 0.95, width: 0.2), line("Springfield", x: 0.6, y: 0.92, width: 0.2)]
        for row in 0..<12 {
            let ends = row % 4 == 3
            lines.append(line("a line of the letter number \(row + 1)", x: 0.1, y: 0.85 - CGFloat(row) * 0.03, width: ends ? 0.3 : 0.8))
        }
        XCTAssertFalse(AccessiblePDF.hasColumns(lines))
        XCTAssertEqual(AccessiblePDF.readingOrder(lines.reversed()).map(\.text), lines.map(\.text))
        XCTAssertTrue(AccessiblePDF.isPicture(width: 640, height: 480))
        XCTAssertFalse(AccessiblePDF.isPicture(width: 600, height: 2), "a rule is not a picture")
    }

    /// A 200-page scan was said in one announcement, after minutes of silence.
    func testAVeryLongTextIsNotSaidAtOnce() {
        XCTAssertEqual(ScanReader.spoken(found: "A short page.", name: "page.pdf"), "A short page.")
        XCTAssertEqual(ScanReader.spoken(found: "", name: "page.pdf"), "No text found in page.pdf")
        let long = String(repeating: "word ", count: 6000)
        let said = ScanReader.spoken(found: long, name: "book.pdf")
        XCTAssertTrue(said.hasPrefix("Text found: about 6,000 words."), said)
        XCTAssertLessThan(said.count, 300)
        XCTAssertEqual(ScanReader.shown("A short page."), "A short page.")
        XCTAssertLessThan(ScanReader.shown(long).count, long.count)
        XCTAssertTrue(ScanReader.shown(long).hasPrefix(String(long.prefix(1000))))
    }

    /// Work that takes minutes says so more than once, and stops saying so when done.
    func testStillWorkingIsSaidAgainUntilTheWorkIsDone() {
        let notice = StillWorking("Still reading…", after: 0.05, every: 0.05)
        let said = expectation(description: "said")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { said.fulfill() }
        wait(for: [said], timeout: 2)
        XCTAssertEqual(Announcer.lastText, "Still reading…")
        notice.done()
        Announcer.say("Something else")
        let quiet = expectation(description: "quiet")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { quiet.fulfill() }
        wait(for: [quiet], timeout: 2)
        XCTAssertEqual(Announcer.lastText, "Something else")
    }

    /// A camera that was unplugged, or an iPhone that locked, went unnoticed.
    func testACameraThatStopsIsNoticed() {
        XCTAssertFalse(CameraFeed.hasStalled(frames: 0, lastFrame: 0, now: 100), "no first picture yet: that has its own check")
        XCTAssertFalse(CameraFeed.hasStalled(frames: 90, lastFrame: 98, now: 100))
        XCTAssertTrue(CameraFeed.hasStalled(frames: 90, lastFrame: 90, now: 100))
        XCTAssertEqual(CameraLimit.message(for: .stopped, timeUp: "time"), CameraLimit.stoppedMessage)
        XCTAssertEqual(CameraLimit.message(for: .time, timeUp: "time"), "time")
        XCTAssertEqual(CameraLimit.message(for: .away, timeUp: "time"), CameraLimit.awayMessage)
        XCTAssertEqual(CameraLimit.message(for: .time, timeUp: nil), CameraLimit.awayMessage)
        XCTAssertNotEqual(CameraChoice.Problem.noCamera.message, CameraChoice.Problem.busy.message)
    }

    /// An answer that ran into the length limit was read out as if it were whole.
    func testACutOffAnswerSaysSo() {
        XCTAssertEqual(Claude.answer("All of it.", stopReason: "end_turn"), "All of it.")
        let cut = Claude.answer("First, open the", stopReason: "max_tokens")
        XCTAssertTrue(cut.hasPrefix("First, open the\n\n"))
        XCTAssertTrue(cut.contains("stops here"))
        XCTAssertEqual(Claude.answer("", stopReason: "end_turn"), "No answer was returned.")
        XCTAssertNotEqual(APIKey.savedMessage(true), APIKey.savedMessage(false))
    }

    /// With no network, the barcode reader said the product wasn't in the database.
    func testAProductThatCouldNotBeLookedUpIsNotCalledUnknown() throws {
        let known = try JSONSerialization.data(withJSONObject: ["status": 1, "product": ["product_name": "Tomato soup", "brands": "Hill"]])
        let unknown = try JSONSerialization.data(withJSONObject: ["status": 0, "status_verbose": "product not found"])
        guard case .found(let text) = CodeReader.lookedUp(status: 200, data: known) else { return XCTFail("a known product") }
        XCTAssertTrue(text.contains("Tomato soup"))
        XCTAssertEqual(CodeReader.lookedUp(status: 404, data: unknown), .unknown)
        XCTAssertEqual(CodeReader.lookedUp(status: 200, data: unknown), .unknown)
        XCTAssertEqual(CodeReader.lookedUp(status: nil, data: nil), .unreachable, "no connection, or a timeout")
        XCTAssertEqual(CodeReader.lookedUp(status: 503, data: Data("<html>".utf8)), .unreachable)
        XCTAssertEqual(CodeReader.lookedUp(status: 200, data: Data("<html>".utf8)), .unreachable, "a sign-in page of a hotel network")
        XCTAssertNotEqual(CodeReader.spoken(.unreachable), CodeReader.spoken(.unknown))
    }

    /// A description that failed was only logged: it could not be told from no picture.
    func testAFailedDescriptionIsSaidOncePerPicture() {
        AutoDescribe.forgetFailures()
        defer { AutoDescribe.forgetFailures() }
        XCTAssertEqual(AutoDescribe.failureText(reason: "The model isn't ready.", for: "one"), "Couldn't describe this picture. The model isn't ready.")
        XCTAssertNil(AutoDescribe.failureText(reason: "The model isn't ready.", for: "one"), "not again for the same picture")
        XCTAssertEqual(AutoDescribe.failureText(reason: "The model isn't ready.", for: "two"), "Couldn't describe this picture.", "the reason is given once")
        XCTAssertEqual(AutoDescribe.failureText(reason: nil, for: "three"), "Couldn't describe this picture.")
    }

    /// Accents were folded away before the text was put in braille: "año" was embossed as
    /// "ano", and the save said nothing had been left out.
    func testAccentsAreWrittenInUncontractedBraille() throws {
        XCTAssertEqual(Braille.translate("año"), "a^]no")
        XCTAssertEqual(Braille.translate("café"), "caf^/e")
        XCTAssertEqual(Braille.translate("Él"), ",^/el", "capital sign, accent sign, letter")
        XCTAssertEqual(Braille.translate("über"), "^3uber")
        XCTAssertEqual(Braille.translate("garçon"), "gar^&con")
        XCTAssertEqual(Braille.translate("Straße"), ",stra.!e")
        XCTAssertEqual(Braille.unsupported(in: "año, café, über, garçon, Straße"), 0)
        XCTAssertEqual(Braille.unsupported(in: "Ω and 中"), 2)
        // A letter with an accent that has no sign here keeps its letter and is counted.
        XCTAssertEqual(Braille.translate("ő"), "o")
        XCTAssertEqual(Braille.unsupported(in: "ő"), 1)
        // The bundled table for uncontracted braille writes the same.
        for word in ["año", "café", "über", "garçon", "naïve", "crème", "brûlée", "Dvořák", "São", "Él", "Ångström", "smørrebrød", "Straße"] {
            let table = try XCTUnwrap(Braille.byTable(uncontracted: word), "the bundled tables")
            XCTAssertEqual(Braille.translate(word), table, word)
        }
    }

    /// Contracted braille follows English rules, and was applied to any language in silence.
    func testContractedBrailleSaysWhenTheTextIsNotEnglish() {
        let spanish = "Mañana por la mañana vamos a la escuela con los niños y después compramos pan en la panadería de la esquina."
        let english = "Tomorrow morning we are taking the children to school, and afterwards we will buy bread at the bakery on the corner."
        XCTAssertNotNil(Braille.languageNote(for: spanish, grade: .contracted))
        XCTAssertNil(Braille.languageNote(for: spanish, grade: .uncontracted))
        XCTAssertNil(Braille.languageNote(for: english, grade: .contracted))
        XCTAssertNil(Braille.languageNote(for: "Hola", grade: .contracted), "too short to tell")
    }
}

// MARK: - The WCAG 2.2 findings: what is said is also shown, and what is shown is also said

final class DecemberAuditAccessTests: XCTestCase {
    /// With VoiceOver silenced, every announcement went to the Mac's own voice alone: a
    /// braille reader who had silenced speech got none of the app's answers. The words now
    /// go to VoiceOver as well (its sound is muted, its braille is not).
    func testSilencedAnnouncementsStillGoToVoiceOver() {
        XCTAssertTrue(Announcer.asksVoiceOver(voiceOverOn: true, macVoiceWanted: true, silentCopy: true))
        XCTAssertFalse(Announcer.asksVoiceOver(voiceOverOn: true, macVoiceWanted: true, silentCopy: false),
                       "while VoiceOver is being started again it is left alone")
        XCTAssertTrue(Announcer.asksVoiceOver(voiceOverOn: true, macVoiceWanted: false, silentCopy: false))
        XCTAssertFalse(Announcer.asksVoiceOver(voiceOverOn: false, macVoiceWanted: true, silentCopy: true))
        // The Mac's voice speaks when it is the one wanted, or when VoiceOver did not take the words.
        XCTAssertTrue(Announcer.speaksItself(macVoiceWanted: true, voiceOverTook: true))
        XCTAssertTrue(Announcer.speaksItself(macVoiceWanted: false, voiceOverTook: false))
        XCTAssertFalse(Announcer.speaksItself(macVoiceWanted: false, voiceOverTook: true))
    }

    /// Words that only the Mac's voice said were nowhere to be seen. They are shown when
    /// VoiceOver did not take them, unless the user turned that off, and a reminder's
    /// banner is no longer hidden when VoiceOver refuses the app's announcements.
    func testWordsOnlyTheMacsVoiceSaidAreShown() {
        XCTAssertTrue(Announcer.showsWords(voiceOverTook: false, wanted: true))
        XCTAssertFalse(Announcer.showsWords(voiceOverTook: true, wanted: true))
        XCTAssertFalse(Announcer.showsWords(voiceOverTook: false, wanted: false))
        XCTAssertTrue(Announcer.reaches(voiceOverOn: true, refusing: false))
        XCTAssertFalse(Announcer.reaches(voiceOverOn: true, refusing: true), "the banner is the only place the reminder appears")
        XCTAssertFalse(Announcer.reaches(voiceOverOn: false, refusing: false))
        // They stay long enough to be read, and longer for more words.
        XCTAssertGreaterThanOrEqual(SpokenWords.seconds(for: "Done"), 5)
        let long = Array(repeating: "word", count: 40).joined(separator: " ")
        XCTAssertGreaterThan(SpokenWords.seconds(for: long), SpokenWords.seconds(for: "Done"))
    }

    /// The Mac's own voice could only be stopped by having the app say something else.
    func testTheMacsOwnVoiceCanBeStopped() {
        Announcer.say(Array(repeating: "word", count: 60).joined(separator: " "))
        XCTAssertGreaterThan(Announcer.speakingUntil, Date().addingTimeInterval(10))
        Announcer.stop()
        XCTAssertLessThanOrEqual(Announcer.speakingUntil, Date().addingTimeInterval(0.5), "voice commands listen again at once")
        XCTAssertNil(Command.stopSpeaking.defaultKey, "in the menu and the palette; a key can be given in Settings")
        XCTAssertFalse(Command.stopSpeaking.title.isEmpty)
    }

    /// The line under a search box changed without a word, and Return ran a command, or
    /// switched to a window, that the user had not heard named.
    func testSearchBoxesSayWhatReturnWillDo() {
        XCTAssertEqual(SearchWords.commands(count: 0, first: nil), String(localized: "No matching commands"))
        XCTAssertEqual(SearchWords.windows(count: 0, first: nil), String(localized: "No matching windows"))
        let commands = SearchWords.commands(count: 3, first: "Scan and read")
        XCTAssertTrue(commands.contains("3") && commands.contains("Scan and read"), commands)
        XCTAssertTrue(SearchWords.commands(count: 1, first: "Mute").contains("Mute"))
        let windows = SearchWords.windows(count: 2, first: "Safari: Apple")
        XCTAssertTrue(windows.contains("2") && windows.contains("Safari: Apple"), windows)
    }

    /// Choosing a key another command had took it from that command in silence.
    func testAKeyTakenFromAnotherCommandIsSaid() {
        XCTAssertTrue(SettingsView.keyMoved(other: "Open the menu", to: "J").contains("Open the menu"))
        XCTAssertTrue(SettingsView.keyMoved(other: "Open the menu", to: "J").contains("J"))
        XCTAssertNotEqual(SettingsView.keyMoved(other: "Open the menu", to: nil), SettingsView.keyMoved(other: "Open the menu", to: "J"))
    }

    /// Each Restore button asks first, says what will be lost, and says when it is done.
    func testEveryRestoreAsksFirst() {
        for choice in RestoreChoice.allCases {
            XCTAssertTrue(choice.question.hasSuffix("?"), choice.question)
            XCTAssertFalse(choice.consequence.isEmpty)
            XCTAssertFalse(choice.done.isEmpty)
        }
        XCTAssertEqual(Set(RestoreChoice.allCases.map(\.question)).count, RestoreChoice.allCases.count)
        XCTAssertEqual(Set(RestoreChoice.allCases.map(\.done)).count, RestoreChoice.allCases.count)
    }

    /// Scanned pages were dropped as soon as the save panel opened: Escape in it, or a
    /// file that could not be written, and every page was gone without a word.
    func testScannedPagesAreKeptUntilTheFileIsWritten() {
        XCTAssertTrue(PDFScanModel.clearsPages(after: .saved))
        for outcome in [AccessiblePDF.SaveOutcome.cancelled, .failed, .nothingToSave] {
            XCTAssertFalse(PDFScanModel.clearsPages(after: outcome), "\(outcome)")
        }
        XCTAssertEqual(PDFScanModel.words(after: .saved, spoken: "Saved Bill.pdf."), "Saved Bill.pdf.")
        XCTAssertFalse(PDFScanModel.words(after: .cancelled, spoken: "").isEmpty, "the window and the voice both say the pages are kept")
        XCTAssertTrue(PDFScanModel.words(after: .failed, spoken: "Couldn't save the file").hasPrefix("Couldn't save the file"))
        XCTAssertGreaterThan(PDFScanModel.words(after: .failed, spoken: "Couldn't save the file").count, "Couldn't save the file".count)
        // A file that cannot be written is reported as not saved.
        let nowhere = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/Bill.pdf")
        let written = expectation(description: "written")
        DispatchQueue.global().async {
            let result = AccessiblePDF.wrote([[.heading(level: 1, text: "Bill"), .paragraph("The amount due is 42 dollars.")]], title: "Bill", to: nowhere)
            XCTAssertFalse(result.saved)
            XCTAssertFalse(result.spoken.isEmpty)
            written.fulfill()
        }
        wait(for: [written], timeout: 30)
    }

    /// Do It for Me's offer ran out a minute after it was made, before it had been read
    /// out, and the late Return heard only "Cancelled".
    func testAnOfferedPressLastsAndSaysWhenItHasRunOut() {
        let now = Date()
        XCTAssertGreaterThanOrEqual(DoItModel.offerSeconds, 300)
        XCTAssertTrue(DoItModel.offerIsGood(since: now.addingTimeInterval(-DoItModel.offerSeconds + 1), now: now))
        XCTAssertFalse(DoItModel.offerIsGood(since: now.addingTimeInterval(-DoItModel.offerSeconds - 1), now: now))
        XCTAssertTrue(DoItModel.expiredMessage.contains("\(Int(DoItModel.offerSeconds / 60))"), DoItModel.expiredMessage)
    }

    /// Captions were drawn at as little as half the size the user chose, to fit three
    /// lines into a fixed strip, and could only sit at the bottom of the screen.
    func testCaptionsKeepTheChosenSizeAndCanSitAtTheTop() {
        XCTAssertEqual(Captions.lines(textSize: 40, height: 450), 8)
        XCTAssertEqual(Captions.lines(textSize: 96, height: 372), 2)
        XCTAssertEqual(Captions.lines(textSize: 96, height: 50), 1, "never none")
        let screen = NSRect(x: 0, y: 40, width: 1440, height: 800)
        let bottom = Captions.frame(in: screen, atTop: false), top = Captions.frame(in: screen, atTop: true)
        XCTAssertEqual(bottom.width, 1296, accuracy: 0.5)
        XCTAssertEqual(bottom.minY, 60, accuracy: 0.5)
        XCTAssertEqual(top.maxY, screen.maxY - 20, accuracy: 0.5)
        XCTAssertTrue(screen.contains(top) && screen.contains(bottom))
    }

    /// The call-caption strip told assistive technology the last finished sentence, not
    /// the words on screen.
    func testTheCallCaptionValueIsWhatIsShown() {
        XCTAssertEqual(CallCaptions.shown(partial: "and then we", last: "Good morning."), "and then we")
        XCTAssertEqual(CallCaptions.shown(partial: "", last: "Good morning."), "Good morning.")
        XCTAssertFalse(CallCaptions.shown(partial: "", last: nil).isEmpty)
    }

    /// The light detector answered with a pitch and nothing else.
    func testTheLightLevelIsSaidInWords() {
        XCTAssertEqual(LightDetector.level(forBrightness: 0), .dark)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.2), .dim)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.5), .bright)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.9), .veryBright)
        // A light at the edge of two levels keeps the level it had.
        XCTAssertEqual(LightDetector.level(forBrightness: 0.09, was: .dark), .dark)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.07, was: .dim), .dim)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.2, was: .dark), .dim)
        XCTAssertEqual(LightDetector.level(forBrightness: 0.9, was: .dark), .veryBright)
        XCTAssertEqual(Set(LightDetector.Level.allCases.map(\.name)).count, 4)
    }

    /// A permission's row changed to "allowed" without a word.
    func testAPermissionThatChangesIsSaid() {
        XCTAssertTrue(PermissionsModel.changes(from: [:], to: [.microphone: .allowed]).isEmpty, "the first look says nothing")
        let changed = PermissionsModel.changes(from: [.microphone: .notAsked, .camera: .allowed], to: [.microphone: .allowed, .camera: .allowed])
        XCTAssertEqual(changed.count, 1)
        XCTAssertTrue(changed[0].contains(Permission.microphone.title), changed[0])
        XCTAssertTrue(PermissionsModel.changes(from: [.camera: .allowed], to: [.camera: .allowed]).isEmpty)
    }

    /// Settings, Lessons and the setup guide were taller than a display set to larger text.
    func testAWindowOpensNoLargerThanTheScreen() {
        XCTAssertEqual(ReusableWindow.fitted(NSSize(width: 830, height: 748), into: NSSize(width: 1147, height: 665)), NSSize(width: 830, height: 665))
        XCTAssertEqual(ReusableWindow.fitted(NSSize(width: 520, height: 420), into: NSSize(width: 1147, height: 665)), NSSize(width: 520, height: 420))
    }

    /// A failed translation was spoken once and left no trace in the window; the result
    /// carried no language for VoiceOver or braille.
    func testTranslateKeepsItsProblemsAndMarksItsLanguage() {
        let model = TranslateModel()
        model.report("Couldn't translate that.")
        XCTAssertEqual(model.status, "Couldn't translate that.")
        XCTAssertEqual(Announcer.lastText, "Couldn't translate that.")
        XCTAssertEqual(TranslateModel.marked("Guten Tag", language: "de").languageIdentifier, "de")
    }

    /// Doc Reader read a French document with the system's voice.
    func testADocumentInAnotherLanguageGetsAVoiceForIt() {
        let french = "Demain matin nous emmenons les enfants à l'école, puis nous achèterons du pain à la boulangerie du coin de la rue."
        let english = "Tomorrow morning we are taking the children to school, and afterwards we will buy bread at the bakery on the corner."
        XCTAssertEqual(DocReaderModel.otherLanguage(of: french, system: "en-US"), "fr")
        XCTAssertNil(DocReaderModel.otherLanguage(of: french, system: "fr-CA"), "the user's own voice is left alone")
        XCTAssertNil(DocReaderModel.otherLanguage(of: english, system: "en-GB"))
        XCTAssertNil(DocReaderModel.otherLanguage(of: "", system: "en-US"))
    }

    /// Colour names were English in every language, and the typing words still are: the
    /// window says so when the app is in another language.
    func testNamesAndWordsInAnotherLanguageAreOwnedUpTo() {
        XCTAssertEqual(Set(FrameColor.allCases.map(\.title)).count, FrameColor.allCases.count)
        XCTAssertTrue(TypingTrainer.wordsAreInAnotherLanguage(app: "de"))
        XCTAssertFalse(TypingTrainer.wordsAreInAnotherLanguage(app: "en"))
    }
}

/// What pictures of the windows showed on 9 December 2026 (`PicturesForTheEye`): names cut
/// short on the screen that VoiceOver read in full, so that only looking could find them.
final class DecemberAuditByEyeTests: XCTestCase {
    /// A row of controls goes on to a further row before any name is squeezed.
    func testARowOfControlsGoesOnToAFurtherRow() {
        XCTAssertEqual(WrappingRow.rows(widths: [100, 100, 100], available: 316, spacing: 8), [[0, 1, 2]])
        // One point short: the last one goes below.
        XCTAssertEqual(WrappingRow.rows(widths: [100, 100, 100], available: 315, spacing: 8), [[0, 1], [2]])
        // A control wider than the room there is still has a row.
        XCTAssertEqual(WrappingRow.rows(widths: [400, 50, 50], available: 300, spacing: 8), [[0], [1, 2]])
        XCTAssertEqual(WrappingRow.rows(widths: [], available: 300, spacing: 8), [])
        // Asked what width it would like, with no limit: one row.
        XCTAssertEqual(WrappingRow.rows(widths: [100, 100], available: .infinity, spacing: 8), [[0, 1]])
    }

    /// Laid out for real, off the screen: the German names of the three student buttons,
    /// which were each cut to "Lernende Person hinzufü…" in a row 540 points wide.
    func testButtonsWithLongNamesStandOnTwoRowsAtTheirFullWidth() {
        let names = ["Lernende Person hinzufügen …", "Lernende Person umbenennen …", "Lernende Person entfernen …"]
        func height(in width: CGFloat) -> CGFloat {
            NSHostingView(rootView: WrappingRow { ForEach(names, id: \.self) { name in Button(name) {} } }
                .frame(width: width, alignment: .leading)).fittingSize.height
        }
        let one = NSHostingView(rootView: Button(names[0]) {}.fixedSize()).fittingSize
        XCTAssertGreaterThan(one.width, 150)
        // Room for all three: one row.
        XCTAssertEqual(height(in: one.width * 3 + 60), one.height, accuracy: 1)
        // Room for two: two rows, and for one: three.
        XCTAssertEqual(height(in: one.width * 2 + 30), one.height * 2 + 8, accuracy: 2)
        XCTAssertEqual(height(in: one.width + 10), one.height * 3 + 16, accuracy: 3)
    }

    /// The example shown under the timer field can be typed as it stands, in each language.
    /// (German showed the English example inside a German sentence.)
    func testTheExampleUnderTheTimerFieldIsUnderstoodInEachLanguage() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let examples = ["remind me in 20 minutes to check the oven": "check the oven",
                        "recuérdame en 20 minutos revisar el horno": "revisar el horno",
                        "rappelle-moi dans 20 minutes de vérifier le four": "vérifier le four",
                        "erinnere mich in 20 Minuten an den Ofen": "den Ofen"]
        for (example, message) in examples {
            let reminder = ReminderParser.parse(example, now: now, calendar: calendar)
            XCTAssertEqual(reminder?.due, now.addingTimeInterval(1200), example)
            XCTAssertEqual(reminder?.message, message, example)
        }
    }

    /// "Search radio" in English, "Radio durchsuchen" in German: a German noun keeps its capital.
    func testASourcesNameKeepsItsCapitalInGerman() {
        XCTAssertEqual(AudioHubView.withinAPhrase("Radio", language: "en"), "radio")
        XCTAssertEqual(AudioHubView.withinAPhrase("Livres audio", language: "fr"), "livres audio")
        XCTAssertEqual(AudioHubView.withinAPhrase("Hörbücher", language: "de"), "Hörbücher")
    }

    /// The call entry that is words, "FaceTime and phone calls", is given in the app's
    /// language even from a list that was kept in English; a name the user chose is kept.
    func testTheCallEntryThatIsWordsIsNotKeptInEnglish() {
        let kept = [CallApp(name: "FaceTime and phone calls", bundleID: "com.apple.avconferenced"),
                    CallApp(name: "Zoom", bundleID: "us.zoom")]
        let shown = CallApp.inTheAppsLanguage(kept)
        XCTAssertEqual(shown.map(\.bundleID), kept.map(\.bundleID))
        XCTAssertEqual(shown[0].name, String(localized: "FaceTime and phone calls"))
        XCTAssertEqual(shown[1].name, "Zoom")
        let renamed = [CallApp(name: "Phone", bundleID: "com.apple.avconferenced")]
        XCTAssertEqual(CallApp.inTheAppsLanguage(renamed), renamed)
        XCTAssertTrue(CallApp.defaults.contains { $0.bundleID == "com.apple.avconferenced" })
    }

    /// A slider has the same length whatever its name: the name's width is added to it.
    func testASlidersLengthDoesNotDependOnItsName() {
        let short = NamedSliderWidth.of(name: "Volume", length: 110)
        let long = NamedSliderWidth.of(name: "Velocidad de lectura", length: 110)
        XCTAssertGreaterThan(long, short + 40)
        XCTAssertGreaterThan(short, 110 + 8 + 30)
        XCTAssertEqual(NamedSliderWidth.of(name: "", length: 110), 118)
    }

    /// The timer field's name for VoiceOver still holds the example, and the example that
    /// stands under the field for the eye is not read a second time. Only where VoiceOver
    /// is on, as it is on the developer's Mac: SwiftUI builds what VoiceOver reads only
    /// once something asks for it (see `SettingsSidebarTests`).
    func testTheTimerFieldStillSaysItsExampleAndOnlyOnce() throws {
        try XCTSkipUnless(NSWorkspace.shared.isVoiceOverEnabled, "VoiceOver is off, so the view says nothing about itself")
        let said = spoken(by: RemindersView())
        let name = String(localized: "New timer or reminder, for example: remind me in 20 minutes to check the oven")
        XCTAssertEqual(said.filter { $0.role == .textField }.map(\.label), [name])
        let example = String(localized: "For example: remind me in 20 minutes to check the oven.")
        XCTAssertFalse(said.contains { $0.role == .staticText && $0.value == example })
    }

    /// What VoiceOver would find in a view: each thing's kind, name and words. The view is
    /// in a window that is never shown. (Text fields and texts are found this way; buttons
    /// and sliders are not, in a view that is off the screen.)
    private func spoken(by view: some View) -> [(role: NSAccessibility.Role?, label: String, value: String)] {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        var found: [(role: NSAccessibility.Role?, label: String, value: String)] = []
        func collect(_ element: Any, depth: Int) {
            guard depth < 14, let item = element as? NSAccessibilityProtocol else { return }
            found.append((item.accessibilityRole(), item.accessibilityLabel() ?? "", item.accessibilityValue() as? String ?? ""))
            for child in item.accessibilityChildren() ?? [] { collect(child, depth: depth + 1) }
        }
        // Asked twice: the first question is what makes SwiftUI build its answer.
        collect(host, depth: 0)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        found = []
        collect(host, depth: 0)
        return found
    }
}
