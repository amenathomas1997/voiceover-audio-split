import CoreAudio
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
    static func zip(_ files: [(name: String, text: String)]) -> Data {
        func u16(_ value: Int) -> [UInt8] { [UInt8(value & 0xff), UInt8(value >> 8 & 0xff)] }
        func u32(_ value: Int) -> [UInt8] { u16(value & 0xffff) + u16(value >> 16 & 0xffff) }
        var body: [UInt8] = [], directory: [UInt8] = []
        for file in files {
            let name = Array(file.name.utf8), data = Array(file.text.utf8)
            let offset = body.count
            body += [0x50, 0x4b, 0x03, 0x04] + u16(10) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(data.count) + u32(data.count)
                + u16(name.count) + u16(0) + name + data
            directory += [0x50, 0x4b, 0x01, 0x02] + u16(20) + u16(10) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(data.count) + u32(data.count)
                + u16(name.count) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0) + u32(offset) + name
        }
        let end: [UInt8] = [0x50, 0x4b, 0x05, 0x06] + u16(0) + u16(0) + u16(files.count) + u16(files.count)
            + u32(directory.count) + u32(body.count) + u16(0)
        return Data(body + directory + end)
    }

    private let picture = #"<w:document xmlns:w="w"><w:body><w:p><w:r><w:drawing><wp:docPr id="1" name="Picture 1"/></w:drawing></w:r></w:p></w:body></w:document>"#
    private func relationships(_ target: String) -> String {
        #"<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
            + #"<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>"#
            + #"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target=""# + target + #""/>"#
            + "</Relationships>"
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
