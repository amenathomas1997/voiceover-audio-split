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
