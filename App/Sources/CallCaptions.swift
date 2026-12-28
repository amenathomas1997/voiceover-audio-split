// CallCaptions.swift — live captions of what the other people in a call say: the
// call apps' sound (Zoom, Teams, FaceTime and the others in Settings) is captured with
// its own process tap, which doesn't change what you hear, and recognized on the Mac.
// Captions show in a large-print strip at the bottom of the screen, and "Read the last
// caption" speaks the newest one. Nothing is recorded or sent; the transcript is kept
// in memory while captions are on and for ten minutes after, and can be copied.

import AppKit
import AVFoundation
import CoreAudio
import Speech
import SwiftUI
import os

@MainActor
final class CallCaptions: ObservableObject {
    static let shared = CallCaptions()

    @Published private(set) var isRunning = false
    /// Finished lines, oldest first.
    @Published private(set) var lines: [String] = []
    /// What's being said now, still being recognized.
    @Published private(set) var partial = ""

    private var recognizer: SFSpeechRecognizer?
    private let currentRequest = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(initialState: nil)
    private var task: SFSpeechRecognitionTask?
    private var restartTimer: Timer?
    private var watchTimer: Timer?
    private lazy var sound = CallSound(request: currentRequest)
    private var tapped: Set<AudioObjectID> = []
    /// The output device and its rate when the capture was built: either changing (AirPods
    /// dropping to call mode, another device chosen mid-call) means building it again.
    private var builtOutput = AudioObjectID(kAudioObjectUnknown)
    private var builtRate: Float64 = 0
    private var panel: NSPanel?
    private static let maxLines = 200
    /// When the call last gave a sign of life: someone in it was heard to speak, or a call
    /// app had its sound running (or captions were turned on).
    private var lastSign = Date()
    /// Captions with no sign of a call for this long turn themselves off. Nothing else ended
    /// them: left on after a call, they kept a recognizer, a timer and the on-screen strip
    /// going until the app was quit.
    #if DEBUG
    // (Eight seconds for the self-check that waits for them to turn themselves off.)
    nonisolated static let quietLimit: TimeInterval = CommandLine.arguments.contains("--check-captions-quiet") ? 8 : 15 * 60
    #else
    nonisolated static let quietLimit: TimeInterval = 15 * 60
    #endif

    /// Whether captions have been quiet for long enough to end. By the clock on the wall,
    /// so a night asleep counts: the call is over by then.
    nonisolated static func hasGoneQuiet(since lastSign: Date, now: Date = Date(), limit: TimeInterval = quietLimit) -> Bool {
        now.timeIntervalSince(lastSign) >= limit
    }

    /// Whether to end. Never while a call app has its sound running: in 1.4.3 only speech
    /// counted, so fifteen minutes of the user presenting, with nobody else saying a word,
    /// would have ended captions in the middle of a call.
    nonisolated static func shouldEnd(lastSign: Date, callOn: Bool, now: Date = Date(), limit: TimeInterval = quietLimit) -> Bool {
        !callOn && hasGoneQuiet(since: lastSign, now: now, limit: limit)
    }

    /// Whether one of these call processes has its sound running: a call is going on, with
    /// or without anyone speaking. Asks the sound system, so not for the main thread.
    nonisolated static func soundIsRunning(in processes: Set<AudioObjectID>) -> Bool {
        processes.contains { readValue($0, kAudioProcessPropertyIsRunning, default: UInt32(0)) != 0 }
    }

    private var starting = false

    func toggle() { isRunning ? stop() : start() }

    func start() {
        guard !isRunning, !starting else { return }
        starting = true
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                self.starting = false
                guard !self.isRunning else { return }
                guard status == .authorized else {
                    return Announcer.say(String(localized: "Call captions need Speech Recognition. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Speech Recognition."))
                }
                self.begin()
            }
        }
    }

    private func begin() {
        let candidates = [SFSpeechRecognizer(locale: Locale.current), SFSpeechRecognizer(locale: Locale(identifier: "en-US"))]
        guard let recognizer = candidates.compactMap({ $0 }).first(where: \.supportsOnDeviceRecognition) else {
            return Announcer.say(String(localized: "Call captions aren't available: this Mac can't recognize speech on the device."))
        }
        self.recognizer = recognizer
        forgetting?.cancel()
        isRunning = true
        lines = []
        partial = ""
        lastSign = Date()
        showPanel()
        Tones.play(.status)
        Announcer.say(String(localized: "Call captions on. They appear when someone in the call speaks."))
        // Call apps start and stop their sound processes: check every few seconds.
        watchTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { CallCaptions.shared.capture() }
        }
        capture()
        listen()
    }

    func stop(saying message: String = String(localized: "Call captions off.")) {
        guard isRunning else { return }
        watchTimer?.invalidate()
        watchTimer = nil
        restartTimer?.invalidate()
        restartTimer = nil
        task?.cancel()
        task = nil
        currentRequest.withLock { $0 = nil }
        sound.stop()
        tapped = []
        panel?.orderOut(nil)
        panel = nil
        isRunning = false
        forgetLater()
        Announcer.say(lines.isEmpty && partial.isEmpty ? message
                      : message + " " + String(localized: "The transcript can be copied for ten more minutes."))
    }

    /// How long what others said is kept once captions are off: long enough to copy it, and
    /// no longer. (It was kept until the app quit, and "What did they say?" read out the end
    /// of a private call hours later.)
    static let keptAfter: TimeInterval = 600
    private var forgetting: DispatchWorkItem?

    private func forgetLater() {
        forgetting?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isRunning else { return }
            self.lines = []
            self.partial = ""
        }
        forgetting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.keptAfter, execute: work)
    }

    /// Speaks the newest caption.
    func readLast() {
        let last = partial.isEmpty ? lines.last : partial
        guard let last else {
            return Announcer.say(isRunning ? String(localized: "No captions yet.") : String(localized: "Call captions are off."))
        }
        Announcer.say(last)
    }

    /// Copies everything captioned since captions were turned on.
    func copyTranscript() {
        let text = (lines + (partial.isEmpty ? [] : [partial])).joined(separator: "\n")
        guard !text.isEmpty else { return Announcer.say(String(localized: "No captions yet.")) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Announcer.say(String(localized: "Call transcript copied."))
    }

    // MARK: Capturing call sound

    /// The audio processes of the call apps set in Settings.
    nonisolated static func callProcesses(prefixes: [String]) -> Set<AudioObjectID> {
        let callPIDs = Set(NSWorkspace.shared.runningApplications.filter { app in
            prefixes.contains { app.bundleIdentifier?.hasPrefix($0) == true }
        }.map(\.processIdentifier))
        var testPIDs = Set<pid_t>()
        #if DEBUG
        // Self-check: caption a test process given by its process ID.
        testPIDs = Set((ProcessInfo.processInfo.environment["VOAS_CAPTION_PIDS"] ?? "").split(separator: ",").compactMap { pid_t($0) })
        #endif
        return Set(audioProcesses().filter { process in
            testPIDs.contains(process.pid) || (!isSpeechProcess(process) && process.pid != getpid()
                && prefixes.contains { belongs(process, to: $0, appPIDs: callPIDs) })
        }.map(\.object))
    }

    /// One look at the call apps at a time.
    private var looking = false
    private var pacing = RecognitionPacing()

    /// Taps the call apps' sound, again whenever their processes change. The look at which
    /// apps are making sound, and at the output, asks the sound system, so it is made on the
    /// devices queue: it happens every three seconds for as long as captions are on, and on
    /// the main thread one slow answer (a headset asleep) would have held up the whole app.
    private func capture() {
        guard isRunning, !looking else { return }
        looking = true
        let prefixes = Preferences.shared.callApps.map(\.bundleID)
        AudioSystem.queue.async {
            let processes = Self.callProcesses(prefixes: prefixes)
            let callOn = Self.soundIsRunning(in: processes)
            let output = defaultOutputDevice()
            let rate = readValue(output, kAudioDevicePropertyNominalSampleRate, default: Float64(0))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { CallCaptions.shared.captured(processes, callOn: callOn, output: output, rate: rate) }
            }
        }
    }

    /// Whether the capture built last worked, what it had delivered at the last look, and
    /// how often in a row it was built again for delivering nothing.
    private var captureWorks = false
    private var passesAtLook = UInt64.max
    private var stalledRebuilds = 0

    /// A capture that worked, with a call going on, and not one pass since the last look:
    /// it has stopped delivering. That can happen across sleep with nothing else changed
    /// (the sound split checks for the same), and captions then stayed on and showed
    /// nothing for the next call, without a word.
    nonisolated static func hasStalled(works: Bool, callOn: Bool, passes: UInt64, before: UInt64, rebuilds: Int) -> Bool {
        works && callOn && passes == before && rebuilds < 3
    }

    private func captured(_ processes: Set<AudioObjectID>, callOn: Bool, output: AudioObjectID, rate: Float64) {
        looking = false
        guard isRunning else { return }
        let passes = sound.passes.withLock { $0 }
        let stalled = Self.hasStalled(works: captureWorks, callOn: callOn, passes: passes, before: passesAtLook, rebuilds: stalledRebuilds)
        // Sound came since the last look (and there was a last look): it works again.
        if passesAtLook != .max, passes != passesAtLook { stalledRebuilds = 0 }
        passesAtLook = passes
        if callOn { lastSign = Date() }
        if Self.shouldEnd(lastSign: lastSign, callOn: callOn) {
            log("Call captions: no call app has had its sound running, and nobody has spoken, for \(Int(Self.quietLimit / 60)) minutes; turning off.")
            return stop(saying: String(localized: "Call captions turned themselves off: there has been no call for fifteen minutes."))
        }
        // The capture is tied to the output device and its rate. Checked only against the
        // processes, captions went garbled or stopped when either changed mid-call, and a
        // capture that had failed was never tried again.
        guard stalled || processes != tapped || (!processes.isEmpty && (output != builtOutput || rate != builtRate)) else { return }
        if stalled {
            stalledRebuilds += 1
            log("Call captions: the capture has stopped delivering; building it again (\(stalledRebuilds)).")
        }
        // Remembered whether or not it works, so the same set isn't retried every few seconds.
        tapped = processes
        builtOutput = output
        builtRate = rate
        captureWorks = false
        guard !processes.isEmpty else { return sound.stop() }
        let count = processes.count
        // Built off the main thread; the answer comes back here.
        sound.capture(processes) { [weak self] worked in
            MainActor.assumeIsolated {
                guard let self, self.isRunning, self.tapped == processes else { return }
                if worked {
                    self.captureWorks = true
                    self.passesAtLook = .max // Its first look compares with nothing.
                    log("Call captions: listening to \(count) call process(es).")
                } else {
                    Announcer.say(String(localized: "Call captions couldn't hear the call. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording."))
                }
            }
        }
    }

    // MARK: Recognizing

    /// A new recognition task; a task runs for about a minute, so it's replaced before then.
    private func listen() {
        guard isRunning, let recognizer else { return }
        task?.cancel()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        currentRequest.withLock { $0 = request }
        restartTimer?.invalidate()
        restartTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { _ in
            MainActor.assumeIsolated { CallCaptions.shared.finishLine(); CallCaptions.shared.listen() }
        }
        let began = Date()
        task = recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let lasted = Date().timeIntervalSince(began), failed = error != nil
            DispatchQueue.main.async {
                let captions = CallCaptions.shared
                guard captions.isRunning, captions.currentRequest.withLock({ $0 }) === request else { return }
                if let text {
                    captions.partial = text
                    if !text.isEmpty { captions.lastSign = Date() }
                }
                if final || error != nil {
                    captions.finishLine()
                    // Recognition that fails the moment it starts is tried less and less often.
                    let wait = captions.pacing.delay(lasted: lasted, failed: failed, base: 0.5)
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                        if captions.isRunning, captions.currentRequest.withLock({ $0 }) === request { captions.listen() }
                    }
                }
            }
        }
    }

    private func finishLine() {
        let line = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        guard !line.isEmpty else { return }
        lines = Array((lines + [line]).suffix(Self.maxLines))
    }

    // MARK: Showing

    /// What the strip shows: the sentence being spoken, else the last finished one.
    var shown: String { Self.shown(partial: partial, last: lines.last) }

    nonisolated static func shown(partial: String, last: String?) -> String {
        partial.isEmpty ? (last ?? String(localized: "Call captions are on")) : partial
    }

    private func showPanel() {
        guard panel == nil, let screen = NSScreen.main else { return }
        let width = screen.visibleFrame.width * 0.9
        // Above the VoiceOver captions strip, if that's on too. Up to two fifths of the
        // screen tall: the words keep their size and take the room they need.
        let frame = NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 280,
                           width: width, height: max(220, screen.visibleFrame.height * 0.4))
        let panel = overlayWindow(frame, nameForVoiceOver: String(localized: "Call captions"))
        panel.contentView = NSHostingView(rootView: CallCaptionView())
        panel.putOnScreen(takingKeyboard: false)
        self.panel = panel
    }
}

private struct CallCaptionView: View {
    @ObservedObject var captions = CallCaptions.shared
    @ObservedObject var preferences = Preferences.shared

    var body: some View {
        GeometryReader { space in
            VStack {
                Spacer(minLength: 0)
                Text(captions.shown)
                    .font(.system(size: CGFloat(preferences.captionSize), weight: .semibold))
                    .foregroundStyle(preferences.readingTheme.foreground)
                    // At the size the user chose, with the newest words kept when it is too long.
                    .lineLimit(Captions.lines(textSize: CGFloat(preferences.captionSize), height: space.size.height))
                    .truncationMode(.head)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(preferences.readingTheme.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityLabel(String(localized: "Call captions"))
                    // The words on screen. (It was the last finished sentence, which was
                    // empty at first and behind the sentence being spoken after that.)
                    .accessibilityValue(captions.shown)
            }
        }
    }
}

// MARK: - Capturing the call's sound

/// The Core Audio side of call captions: a tap on the call apps, read through a private
/// device, feeding the current recognition request. Built and taken apart on a queue of its
/// own, never the main thread: setting up sound can block for a long time while the output
/// device is asleep, and the main thread carries the keyboard shortcuts.
private final class CallSound: @unchecked Sendable {
    private let control = DispatchQueue(label: "VoiceOverAudioSplit.call-captions.control", qos: .userInitiated)
    private let io = DispatchQueue(label: "VoiceOverAudioSplit.call-captions", qos: .userInteractive)
    private let request: OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>
    // Used on the control queue only.
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    /// Counts every pass of sound delivered, so a capture that has stopped can be seen.
    let passes = OSAllocatedUnfairLock(initialState: UInt64(0))

    init(request: OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>) { self.request = request }

    /// Listens to these processes instead of whatever it listened to before. `done` hears on
    /// the main thread whether that worked.
    func capture(_ processes: Set<AudioObjectID>, done: @escaping (Bool) -> Void) {
        control.async {
            self.teardown()
            var worked = true
            do {
                try self.build(processes)
            } catch {
                log("Call captions: couldn't capture call sound: \(error)")
                self.teardown()
                worked = false
            }
            DispatchQueue.main.async { done(worked) }
        }
    }

    func stop() {
        control.async { self.teardown() }
    }

    private func build(_ processes: Set<AudioObjectID>) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: Array(processes))
        description.name = "VOAudioSplit call captions"
        description.isPrivate = true
        // Only listening: what you hear doesn't change.
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "create captions tap")
        guard let outputUID = readString(defaultOutputDevice(), kAudioDevicePropertyDeviceUID) else {
            throw SplitError("no output device")
        }
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "VOAudioSplit captions",
            kAudioAggregateDeviceUIDKey: "VOAudioSplit-captions-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregate), "create captions device")
        let rate = readValue(aggregate, kAudioDevicePropertyNominalSampleRate, default: Float64(48000))
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false) else {
            throw SplitError("no audio format")
        }
        let current = request
        let counter = passes
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, io) { _, input, _, output, _ in
            counter.withLock { $0 &+= 1 }
            // Leave the speakers alone: this device only listens.
            for buffer in UnsafeMutableAudioBufferListPointer(output) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let tapBuffer = inputs.last, let data = tapBuffer.mData,
                  let request = current.withLock({ $0 }) else { return }
            let channels = max(Int(tapBuffer.mNumberChannels), 1)
            let frames = Int(tapBuffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
                  let mono = pcm.floatChannelData?[0] else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels { sum += samples[frame * channels + channel] }
                mono[frame] = sum / Float(channels)
            }
            pcm.frameLength = AVAudioFrameCount(frames)
            request.append(pcm)
        }, "create captions IO proc")
        try check(AudioDeviceStart(aggregate, ioProc), "start captions")
    }

    private func teardown() {
        if aggregate != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(aggregate, ioProc)
                AudioDeviceDestroyIOProcID(aggregate, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        ioProc = nil
        aggregate = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }
}
