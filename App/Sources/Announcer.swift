// Announcer.swift — speaks status changes. With VoiceOver running, the text is
// sent to VoiceOver itself (via Apple Events), so it uses the user's own voice
// and settings. VoiceOver ignores accessibility announcements from background
// apps like this one, so those can't be used. If VoiceOver refuses (it isn't
// running, "Allow VoiceOver to be controlled with AppleScript" is off, or the
// user declined the Automation prompt), the system voice is used instead.

import AppKit
import AVFoundation
import os

enum Announcer {
    private static let synthesizer = AVSpeechSynthesizer()
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.announcer")
    /// While VoiceOver is silenced its voice can't be heard, so use the system voice.
    nonisolated(unsafe) static var useSystemVoice = false

    /// Announcements are asked for from the main thread and from the queues that look at
    /// devices, other apps and the camera, so the two notes below sit behind a lock.
    private static let notes = OSAllocatedUnfairLock(initialState: (lastText: "", speakingUntil: Date.distantPast))

    /// The last thing announced, for "Audio Split, repeat that".
    static var lastText: String { notes.withLock { $0.lastText } }
    /// About when the current announcement will have been spoken, so the voice commands
    /// can ignore the microphone hearing the app's own speech.
    static var speakingUntil: Date { notes.withLock { $0.speakingUntil } }

    static let longestSpeaking: TimeInterval = 30

    /// Roughly how long `text` takes to say, up to `longestSpeaking`.
    static func speakingSeconds(_ text: String) -> TimeInterval {
        min(longestSpeaking, 1.0 + Double(text.split(separator: " ").count) * 0.4)
    }

    /// Notes that something is being said aloud, roughly how long it takes.
    static func markSpeaking(_ text: String) {
        // (Capped: a whole scanned page counted as minutes or hours of speaking, long after
        // it had been interrupted, and all that time the voice commands heard nothing.)
        let seconds = speakingSeconds(text)
        notes.withLock { $0.speakingUntil = max($0.speakingUntil, Date().addingTimeInterval(seconds)) }
    }

    static func say(_ text: String) {
        notes.withLock { $0.lastText = text }
        markSpeaking(text)
        queue.async {
            if !useSystemVoice && NSWorkspace.shared.isVoiceOverEnabled && sendToVoiceOver(text) { return }
            DispatchQueue.main.async {
                synthesizer.stopSpeaking(at: .immediate)
                synthesizer.speak(AVSpeechUtterance(string: text))
            }
        }
    }

    /// Speaks with the Mac's own voice, whatever VoiceOver is doing: for telling the user that
    /// the connection to VoiceOver itself isn't working.
    static func sayWithSystemVoice(_ text: String) {
        notes.withLock { $0.lastText = text }
        markSpeaking(text)
        DispatchQueue.main.async {
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(AVSpeechUtterance(string: text))
        }
    }

    /// For the setup guide: tries to speak through VoiceOver and reports whether it worked.
    static func testVoiceOver(completion: @escaping (Bool) -> Void) {
        queue.async {
            let ok = NSWorkspace.shared.isVoiceOverEnabled && sendToVoiceOver("VoiceOver announcements are working")
            DispatchQueue.main.async { completion(ok) }
        }
    }

    private static func sendToVoiceOver(_ text: String) -> Bool {
        VoiceOverText.run("output " + VoiceOverText.quoted(text)) != nil
    }
}

/// Says something if a piece of work is still going after a moment, so a long wait isn't
/// silent and a short one isn't chatty. Make it as the work starts and call `done()` when
/// it ends, both on the main thread.
final class StillWorking {
    private var notice: DispatchWorkItem?

    init(_ text: String, after seconds: TimeInterval = 1.5) {
        let notice = DispatchWorkItem { Announcer.say(text) }
        self.notice = notice
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: notice)
    }

    func done() {
        notice?.cancel()
        notice = nil
    }
}
