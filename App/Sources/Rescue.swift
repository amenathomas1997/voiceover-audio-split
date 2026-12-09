// Rescue.swift — fixes for two everyday VoiceOver problems AppleVis users report:
//   * Keep audio awake: headphones and Bluetooth devices go to sleep between
//     phrases, so the first word VoiceOver says can be clipped. Playing silence
//     keeps the output awake.
//   * VoiceOver rescue: when Quick Nav stops working or focus gets stuck, the
//     usual fix is restarting VoiceOver. One key does it, with spoken progress
//     in the system voice while VoiceOver is off.

import AppKit
import CoreAudio

/// Keeps the output device running by sending it silence, so a headset doesn't fall asleep
/// between phrases.
///
/// The silence is written straight to the device, with nothing in between. It used to be
/// a one-second silent recording looped by an audio player, and on the user's Mac that
/// player's own audio thread got stuck copying, at full speed, for a whole day: it used a
/// processor core, kept the Mac from sleeping, and held a lock that the rest of the app's
/// sound (and its main thread) then waited on for good. With no player there is nothing
/// left here that can loop.
enum KeepAudioAwake {
    /// Off the main thread: starting sound on a sleeping wireless headset can block for most
    /// of a minute, and nothing else should wait for that. Everything below is used on this
    /// queue only.
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.keep-awake")
    nonisolated(unsafe) private static var wanted = false
    nonisolated(unsafe) private static var device = AudioDeviceID(kAudioObjectUnknown)
    nonisolated(unsafe) private static var proc: AudioDeviceIOProcID?
    nonisolated(unsafe) private static var listening = false
    nonisolated(unsafe) private static var pending: DispatchWorkItem?
    /// Tries left on an output that wouldn't start (just woken, still connecting).
    nonisolated(unsafe) private static var triesLeft = 0
    static let tries = 6

    /// With nobody at the Mac for this long, the silence rests. It flowed all night behind
    /// a locked screen: the headset never slept, and macOS holds off its own sleep while
    /// any sound is going out, so a MacBook left open on battery stayed awake. Not at
    /// once: someone back within minutes should not find the first words cut off, and
    /// the lock screen is itself read by VoiceOver.
    static let restsAfter: TimeInterval = 600
    nonisolated(unsafe) private static var awaySince: Date?

    /// Whether the silence rests now.
    static func rests(awaySince: Date?, now: Date = Date()) -> Bool {
        awaySince.map { now.timeIntervalSince($0) >= restsAfter } ?? false
    }

    static func update(enabled: Bool) {
        queue.async {
            wanted = enabled
            if enabled { listen() }
            triesLeft = tries
            follow()
        }
    }

    /// Whether silence is being sent now. For the self-check.
    static func isRunning() -> Bool { queue.sync { proc != nil } }

    /// Counts every pass of silence, so the self-check can see it running. Written on the
    /// audio thread and only compared for change elsewhere, so an exact value doesn't matter.
    nonisolated(unsafe) private(set) static var passes: UInt64 = 0

    /// Runs on the audio thread: nothing but clearing what is about to be played.
    private static let silence: AudioDeviceIOBlock = { _, _, _, output, _ in
        passes &+= 1
        for buffer in UnsafeMutableAudioBufferListPointer(output) {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }

    /// The output changes when headphones are plugged in, a headset wakes or the Mac does:
    /// each time, look again, once the burst of changes has settled.
    private static func listen() {
        guard !listening else { return }
        listening = true
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var addr = address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue) { _, _ in
                triesLeft = tries
                followSoon(after: 0.5)
            }
        }
        NotificationCenter.default.addObserver(forName: Away.wentAway, object: nil, queue: nil) { _ in
            queue.async {
                awaySince = Date()
                queue.asyncAfter(deadline: .now() + restsAfter + 1) { follow() }
            }
        }
        NotificationCenter.default.addObserver(forName: Away.cameBack, object: nil, queue: nil) { _ in
            queue.async {
                awaySince = nil
                triesLeft = tries
                followSoon(after: 0.5)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { _ in
            queue.async {
                // Woken behind the lock screen: someone is probably about to unlock it,
                // with VoiceOver reading the password field. The silence has its time again.
                if awaySince != nil {
                    awaySince = Date()
                    queue.asyncAfter(deadline: .now() + restsAfter + 1) { follow() }
                }
                triesLeft = tries
                followSoon(after: 3)
                // A few seconds on, note in the log whether the silence is flowing again.
                // (Only noted: when it isn't, the usual reason is a headset that is still
                // asleep, and it starts flowing by itself when the headset wakes. Taking it
                // apart to start afresh could leave it off until the output next changed.)
                queue.asyncAfter(deadline: .now() + 6) {
                    guard wanted, proc != nil else { return }
                    let before = passes
                    queue.asyncAfter(deadline: .now() + 1.5) {
                        guard wanted, proc != nil, passes == before else { return }
                        log("Keep audio awake: no silence is passing a few seconds after waking (the output may still be asleep).")
                    }
                }
            }
        }
    }

    private static func followSoon(after seconds: TimeInterval) {
        pending?.cancel()
        let work = DispatchWorkItem { follow() }
        pending = work
        queue.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Sends silence to the output in use now; moves when the output does; stops when it's
    /// no longer wanted.
    private static func follow() {
        pending?.cancel()
        pending = nil
        guard wanted else { return stop() }
        if rests(awaySince: awaySince) {
            if proc != nil { log("Keep audio awake: resting, nobody has been at the Mac for ten minutes.") }
            return stop()
        }
        let output = defaultOutputDevice()
        if proc != nil, output == device, readValue(device, kAudioDevicePropertyDeviceIsAlive, default: UInt32(0)) != 0 { return }
        stop()
        var status = kAudioHardwareBadDeviceError
        if output != kAudioObjectUnknown {
            var made: AudioDeviceIOProcID?
            status = AudioDeviceCreateIOProcIDWithBlock(&made, output, nil, silence)
            if status == noErr, let made {
                status = AudioDeviceStart(output, made)
                if status == noErr {
                    device = output
                    proc = made
                    log("Keeping audio awake.")
                    return
                }
                AudioDeviceDestroyIOProcID(output, made)
            }
        }
        // The output may not be ready yet: a few more tries, then wait for it to change.
        triesLeft -= 1
        if triesLeft > 0 {
            followSoon(after: 5)
        } else {
            log("Keep audio awake could not start (OSStatus \(status)); waiting for the output to change.")
        }
    }

    private static func stop() {
        if let proc, device != kAudioObjectUnknown {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
        device = AudioDeviceID(kAudioObjectUnknown)
    }
}

enum VoiceOverRescue {
    private static let voiceOverApp = URL(fileURLWithPath: "/System/Library/CoreServices/VoiceOver.app")

    /// Quits VoiceOver and starts it again, speaking progress with the system voice.
    @MainActor private static var restarting = false

    @MainActor
    static func restart() {
        guard !restarting else { return }
        restarting = true
        defer { DispatchQueue.main.asyncAfter(deadline: .now() + 15) { restarting = false } }
        let wasRunning = NSWorkspace.shared.isVoiceOverEnabled
        Announcer.useSystemVoice = true
        Announcer.sendsSilentCopy = false // VoiceOver is about to quit: nothing is sent to it.
        Announcer.say(wasRunning ? String(localized: "Restarting VoiceOver") : String(localized: "Starting VoiceOver"))
        log("VoiceOver rescue.")
        Task {
            if wasRunning {
                _ = await Task.detached { VoiceOverText.run("quit", logErrors: true) }.value
                // Wait for VoiceOver to finish quitting.
                for _ in 0..<20 where NSWorkspace.shared.isVoiceOverEnabled {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                if NSWorkspace.shared.isVoiceOverEnabled {
                    // VoiceOver didn't quit, usually because AppleScript control is off.
                    await MainActor.run {
                        Announcer.useSystemVoice = Controller.shared.speechSilenced
                        Announcer.sendsSilentCopy = Controller.shared.speechSilenced
                        Announcer.say(String(localized: "VoiceOver couldn't be restarted. In VoiceOver Utility, turn on Allow VoiceOver to be controlled with AppleScript, or press Command F5 twice."))
                    }
                    return
                }
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            do {
                try await NSWorkspace.shared.openApplication(at: voiceOverApp, configuration: configuration)
            } catch {
                log("Could not start VoiceOver: \(error)")
            }
            for _ in 0..<20 where !NSWorkspace.shared.isVoiceOverEnabled {
                try? await Task.sleep(for: .milliseconds(250))
            }
            await MainActor.run {
                Announcer.useSystemVoice = Controller.shared.speechSilenced
                Announcer.sendsSilentCopy = Controller.shared.speechSilenced
                if !NSWorkspace.shared.isVoiceOverEnabled {
                    Announcer.say(String(localized: "VoiceOver didn't start. Press Command F5 to turn it on."))
                }
            }
        }
    }
}
