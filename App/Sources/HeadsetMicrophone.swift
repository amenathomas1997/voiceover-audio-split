// HeadsetMicrophone.swift — notices that the headset in use has had its own microphone
// opened, which on many wireless headsets ends the split.
//
// Found on 16 December 2026 with a Logitech Zone Vibe Wireless: "the split never works".
// Every try had been made in a Zoom meeting. The app's side ran all the while, and the
// headset went on telling the Mac it was playing two channels, because what the Mac sees
// is its USB receiver. But with its microphone open such a headset changes to a mode for
// talking, and plays the same sound in both ears. The moment Zoom let go of the microphone
// the split was heard, with nothing started afresh. From the Mac's side it can't be put
// right, so the app says what is wrong and what helps: another microphone for the call.
//
// Nothing here opens a microphone. It reads who has one open, which macOS tells any app.

import CoreAudio
import Foundation

enum HeadsetMicrophone {
    /// The headset in use has its own microphone open.
    struct Use: Equatable {
        /// The other apps holding it, by name.
        var apps: [String]
        /// This app holds it: voice commands, on a Mac with no microphone but the headset's.
        var thisApp = false
    }

    /// An app with a microphone open.
    struct Holder {
        var name: String
        var isThisApp = false
        /// The devices it listens on, as macOS gives them.
        var devices: [AudioDeviceID]
    }

    // MARK: Reading the sound system

    /// The headset's own microphones, when `output` is a headset that may stop playing two
    /// different sides while one of them is open, and who has them open. On the devices queue.
    static func look(at output: AudioDeviceID) -> (microphones: [AudioDeviceID], use: Use?) {
        let transport = readValue(output, kAudioDevicePropertyTransportType, default: UInt32(0))
        guard mayLoseTheSplit(transport) else { return ([], nil) }
        // A headset's sound and its microphone are one device or two; two know of each other.
        let microphones = Set([output] + readArray(output, kAudioDevicePropertyRelatedDevices, of: AudioDeviceID.self))
            .filter { channelCount($0, scope: kAudioObjectPropertyScopeInput) > 0 }.sorted()
        guard !microphones.isEmpty else { return ([], nil) }
        let terminals = microphones.flatMap { microphone in
            readArray(microphone, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput, of: AudioStreamID.self)
                .map { readValue($0, kAudioStreamPropertyTerminalType, default: UInt32(0)) }
        }
        guard isHeadset(transport: transport, outputChannels: outputChannelCount(output), terminals: terminals) else {
            // Bluetooth headphones playing two sides: their microphones are still worth
            // listening to, since opening one is what changes that.
            return (transport == kAudioDeviceTransportTypeUSB ? [] : microphones, nil)
        }
        let holders = audioProcesses()
            .filter { readValue($0.object, kAudioProcessPropertyIsRunningInput, default: UInt32(0)) != 0 }
            .map { process in
                Holder(name: SensorWatch.appName(pid: process.pid, bundleID: process.bundleID.isEmpty ? nil : process.bundleID),
                       isThisApp: process.pid == getpid(),
                       devices: readArray(process.object, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput, of: AudioDeviceID.self))
            }
        let isOpen = microphones.contains {
            $0 != output && readValue($0, kAudioDevicePropertyDeviceIsRunningSomewhere, default: UInt32(0)) != 0
        }
        let others = readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioDeviceID.self)
            .filter { !microphones.contains($0) && channelCount($0, scope: kAudioObjectPropertyScopeInput) > 0 }
        return (microphones, use(output: output, microphones: microphones, isOpen: isOpen, otherMicrophones: others, holders: holders))
    }

    // MARK: The rules

    /// Only headsets with a radio between them and the Mac change how they play: Bluetooth
    /// ones, and those with a USB receiver. (A USB headset on a wire can't be told from the
    /// latter, which is why what is said says "may".)
    static func mayLoseTheSplit(_ transport: UInt32) -> Bool {
        transport == kAudioDeviceTransportTypeUSB || transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Whether it is a headset playing, or that may be playing, one sound in both ears.
    ///
    /// Over Bluetooth the Mac plays the sound itself and knows how many channels are left.
    /// A USB receiver goes on saying two whatever the headset does, so there it is enough
    /// that the microphone says it belongs to a headset: a microphone on a USB sound box
    /// doesn't, and takes nothing away from what is heard.
    static func isHeadset(transport: UInt32, outputChannels: Int, terminals: [UInt32]) -> Bool {
        guard transport == kAudioDeviceTransportTypeUSB else { return outputChannels == 1 }
        // (0x0402 is the same thing in the USB standard's own numbers.)
        return terminals.contains(kAudioStreamTerminalTypeHeadsetMicrophone) || terminals.contains(0x0402)
    }

    /// Who has one of the headset's microphones open.
    /// - Parameter isOpen: whether the Mac says that one of them, apart from the output, is running.
    static func use(output: AudioDeviceID, microphones: [AudioDeviceID], isOpen: Bool,
                    otherMicrophones: [AudioDeviceID], holders: [Holder]) -> Use? {
        var found = holders.filter { holder in
            // The split itself runs on the output, so this app's own use of a device that is
            // sound and microphone in one says nothing.
            holder.devices.contains { microphones.contains($0) && !(holder.isThisApp && $0 == output) }
        }
        // One may be open through a device an app made for itself, which other apps can't
        // look into: then it is whoever has a microphone open and isn't on one of the others.
        if found.isEmpty, isOpen {
            found = holders.filter { !$0.isThisApp && Set($0.devices).isDisjoint(with: otherMicrophones) }
        }
        guard !found.isEmpty else { return nil }
        return Use(apps: Set(found.filter { !$0.isThisApp }.map(\.name)).sorted(), thisApp: found.contains(where: \.isThisApp))
    }

    /// Whether another app has only now opened it.
    static func isNews(before: Use?, now: Use?) -> Bool {
        guard let now, !now.apps.isEmpty else { return false }
        return before?.apps.isEmpty ?? true
    }

    // MARK: The words

    /// What is said of it, or nil when there is nothing to say: this app has it open for
    /// something other than voice commands, which passes by itself (the microphone check).
    static func explanation(of use: Use, voiceCommandsOn: Bool) -> String? {
        if !use.apps.isEmpty {
            let apps = ListFormatter.localizedString(byJoining: use.apps)
            return String(localized: "Your headset's microphone is in use by \(apps). Many wireless headsets then play the same sound in both ears, so you may not hear the split. To hear it, choose another microphone in that app.")
        }
        guard use.thisApp, voiceCommandsOn else { return nil }
        return String(localized: "Voice commands are listening on your headset's microphone. Many wireless headsets then play the same sound in both ears, so you may not hear the split. To hear it, turn voice commands off in Settings.")
    }

    /// How often it is said. Someone who presses the split's keys back and forth in a
    /// meeting, as one does when nothing seems to happen, hears it the first time and not at
    /// every press. Pressing a key is a question, though, so it is answered even when the
    /// same was said without being asked a moment before, at the start of the call, where it
    /// is easily lost among what VoiceOver says then.
    struct Notices {
        static let gap: TimeInterval = 30 * 60
        private var lastAnswered = Date.distantPast
        private var lastSaid = Date.distantPast

        /// Whether to say it now; if so, it is counted as said.
        mutating func allow(asked: Bool, now: Date = Date()) -> Bool {
            guard now.timeIntervalSince(asked ? lastAnswered : lastSaid) >= Self.gap else { return false }
            lastSaid = now
            if asked { lastAnswered = now }
            return true
        }
    }
}
