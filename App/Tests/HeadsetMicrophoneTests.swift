// HeadsetMicrophoneTests.swift — the split and a headset whose own microphone is in use
// (16 December 2026, a Logitech Zone Vibe Wireless in a Zoom meeting). The numbers are the
// ones read from that Mac. No microphone is opened here: the rules are given what macOS said.

import CoreAudio
import XCTest
@testable import VoiceOverAudioSplit

final class HeadsetMicrophoneTests: XCTestCase {
    private let zoneVibeSound: AudioDeviceID = 95, zoneVibeMicrophone: AudioDeviceID = 100, macMicrophone: AudioDeviceID = 81
    private let headsetTerminal = kAudioStreamTerminalTypeHeadsetMicrophone

    private func use(microphones: [AudioDeviceID]? = nil, output: AudioDeviceID? = nil, isOpen: Bool = true,
                     _ holders: [HeadsetMicrophone.Holder]) -> HeadsetMicrophone.Use? {
        HeadsetMicrophone.use(output: output ?? zoneVibeSound, microphones: microphones ?? [zoneVibeMicrophone],
                              isOpen: isOpen, otherMicrophones: [macMicrophone], holders: holders)
    }

    private var ownVoiceCommands: HeadsetMicrophone.Holder { .init(name: "VoiceOver Audio Split", isThisApp: true, devices: [macMicrophone]) }

    // MARK: Which devices it is about

    func testAUSBHeadsetIsKnownByItsMicrophoneThoughItSaysTwoChannels() {
        XCTAssertTrue(HeadsetMicrophone.isHeadset(transport: kAudioDeviceTransportTypeUSB, outputChannels: 2, terminals: [headsetTerminal]))
        XCTAssertTrue(HeadsetMicrophone.isHeadset(transport: kAudioDeviceTransportTypeUSB, outputChannels: 2, terminals: [0x0402]))
        // An ordinary microphone on a USB sound box takes nothing from what is heard.
        XCTAssertFalse(HeadsetMicrophone.isHeadset(transport: kAudioDeviceTransportTypeUSB, outputChannels: 2, terminals: [0x0201]))
    }

    /// Over Bluetooth the Mac knows how many channels are left, so nothing is said of
    /// headphones that keep both.
    func testBluetoothHeadphonesCountOnlyWithOneChannelLeft() {
        for transport in [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE] {
            XCTAssertTrue(HeadsetMicrophone.isHeadset(transport: transport, outputChannels: 1, terminals: []))
            XCTAssertFalse(HeadsetMicrophone.isHeadset(transport: transport, outputChannels: 2, terminals: [headsetTerminal]))
        }
    }

    func testTheMacsOwnSpeakersAndOtherOutputsAreLeftAlone() {
        for transport in [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeAirPlay,
                          kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate] {
            XCTAssertFalse(HeadsetMicrophone.mayLoseTheSplit(transport))
        }
        XCTAssertTrue(HeadsetMicrophone.mayLoseTheSplit(kAudioDeviceTransportTypeUSB))
        XCTAssertTrue(HeadsetMicrophone.mayLoseTheSplit(kAudioDeviceTransportTypeBluetooth))
    }

    // MARK: Who has it open

    /// What the Mac said during the meeting: Zoom on the headset's microphone, this app's
    /// voice commands on the Mac's own.
    func testAMeetingOnTheHeadsetsMicrophoneIsNoticed() {
        let zoom = HeadsetMicrophone.Holder(name: "zoom.us", devices: [zoneVibeMicrophone])
        XCTAssertEqual(use([zoom, ownVoiceCommands]), .init(apps: ["zoom.us"]))
    }

    /// The remedy: Zoom on the Mac's microphone, and the meeting over.
    func testAMeetingOnAnotherMicrophoneIsNot() {
        let zoom = HeadsetMicrophone.Holder(name: "zoom.us", devices: [macMicrophone])
        XCTAssertNil(use(isOpen: false, [zoom, ownVoiceCommands]))
        XCTAssertNil(use(isOpen: false, [ownVoiceCommands]))
        XCTAssertNil(use(isOpen: false, []))
    }

    /// An app that listens through a device it made for itself is found by leaving out the
    /// ones known to be on another microphone, and only while the headset's is open at all.
    func testAnAppOnADeviceOfItsOwnIsFound() {
        let hidden = HeadsetMicrophone.Holder(name: "FaceTime", devices: [777])
        let none = HeadsetMicrophone.Holder(name: "Safari", devices: [])
        let elsewhere = HeadsetMicrophone.Holder(name: "Voice Memos", devices: [macMicrophone])
        XCTAssertEqual(use([hidden, none, elsewhere, ownVoiceCommands]), .init(apps: ["FaceTime", "Safari"]))
        XCTAssertNil(use(isOpen: false, [hidden, none, elsewhere]))
        XCTAssertNil(use([elsewhere, ownVoiceCommands]))
    }

    /// Voice commands on a Mac with no microphone but the headset's.
    func testThisAppsOwnListeningCounts() {
        let own = HeadsetMicrophone.Holder(name: "VoiceOver Audio Split", isThisApp: true, devices: [zoneVibeMicrophone])
        XCTAssertEqual(use([own]), .init(apps: [], thisApp: true))
    }

    /// On a headset that is sound and microphone in one device, the split itself is this
    /// app running on that device: no reason to say a microphone is in use.
    func testTheSplitItselfIsNotTakenForListening() {
        let oneDevice: AudioDeviceID = 50
        let split = HeadsetMicrophone.Holder(name: "VoiceOver Audio Split", isThisApp: true, devices: [oneDevice])
        XCTAssertNil(use(microphones: [oneDevice], output: oneDevice, isOpen: false, [split]))
        let zoom = HeadsetMicrophone.Holder(name: "zoom.us", devices: [oneDevice])
        XCTAssertEqual(use(microphones: [oneDevice], output: oneDevice, isOpen: false, [split, zoom]), .init(apps: ["zoom.us"]))
    }

    func testOnlyAnotherAppOpeningItIsNews() {
        let zoom = HeadsetMicrophone.Use(apps: ["zoom.us"]), own = HeadsetMicrophone.Use(apps: [], thisApp: true)
        XCTAssertTrue(HeadsetMicrophone.isNews(before: nil, now: zoom))
        XCTAssertTrue(HeadsetMicrophone.isNews(before: own, now: zoom))
        XCTAssertFalse(HeadsetMicrophone.isNews(before: zoom, now: zoom))
        XCTAssertFalse(HeadsetMicrophone.isNews(before: zoom, now: .init(apps: ["Safari", "zoom.us"])))
        XCTAssertFalse(HeadsetMicrophone.isNews(before: nil, now: own))
        XCTAssertFalse(HeadsetMicrophone.isNews(before: zoom, now: nil))
    }

    // MARK: What is said, and how often

    func testTheWordsNameTheAppAndTheRemedy() throws {
        let zoom = try XCTUnwrap(HeadsetMicrophone.explanation(of: .init(apps: ["zoom.us"]), voiceCommandsOn: true))
        XCTAssertTrue(zoom.contains("zoom.us"), zoom)
        let own = try XCTUnwrap(HeadsetMicrophone.explanation(of: .init(apps: [], thisApp: true), voiceCommandsOn: true))
        XCTAssertNotEqual(own, zoom)
        XCTAssertFalse(own.contains("%"), own)
        // This app's microphone check, say: over in a few seconds, and voice commands are off.
        XCTAssertNil(HeadsetMicrophone.explanation(of: .init(apps: [], thisApp: true), voiceCommandsOn: false))
    }

    /// Ten presses in nine minutes, as on that day: explained once.
    func testPressingTheSplitsKeysBackAndForthExplainsItOnce() {
        var notices = HeadsetMicrophone.Notices()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let said = (0..<10).filter { notices.allow(asked: true, now: start.addingTimeInterval(Double($0) * 55)) }
        XCTAssertEqual(said, [0])
        XCTAssertTrue(notices.allow(asked: true, now: start.addingTimeInterval(31 * 60)), "the next call, later on")
    }

    /// What was said by itself as the call began is said again to someone who asks, and not
    /// the other way round.
    func testAQuestionIsAnsweredEvenAfterTheNoticeAtTheStartOfTheCall() {
        var notices = HeadsetMicrophone.Notices()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        XCTAssertTrue(notices.allow(asked: false, now: start))
        XCTAssertFalse(notices.allow(asked: false, now: start.addingTimeInterval(60)))
        XCTAssertTrue(notices.allow(asked: true, now: start.addingTimeInterval(120)))
        XCTAssertFalse(notices.allow(asked: true, now: start.addingTimeInterval(180)))
        XCTAssertFalse(notices.allow(asked: false, now: start.addingTimeInterval(31 * 60)), "said two minutes after the start")
        XCTAssertTrue(notices.allow(asked: false, now: start.addingTimeInterval(33 * 60)))
    }

    // MARK: This Mac

    /// Reading the sound system for it works from inside the sandbox, whatever is plugged
    /// in, and stays off the main thread.
    func testLookingAtThisMacsOutputBreaksNoRule() throws {
        MainThreadRule.forget()
        let done = expectation(description: "looked")
        var microphones = 0
        AudioSystem.queue.async {
            let output = defaultOutputDevice()
            let found = HeadsetMicrophone.look(at: output)
            microphones = found.microphones.count
            if found.microphones.isEmpty { XCTAssertNil(found.use) }
            for microphone in found.microphones {
                XCTAssertGreaterThan(channelCount(microphone, scope: kAudioObjectPropertyScopeInput), 0)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        XCTAssertNil(MainThreadRule.broken["reading the sound system"])
        try XCTSkipIf(microphones == 0, "no headset with a microphone here: only the thread rule was checked")
    }

    /// The switch is on until it is turned off, and goes along in an exported settings file.
    func testTheSwitchIsOnAtFirstAndTravels() {
        XCTAssertTrue(SettingsTransfer.portableKeys.contains("announceHeadsetMicrophone"))
        XCTAssertEqual(UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)["announceHeadsetMicrophone"] as? Bool, true)
    }
}
