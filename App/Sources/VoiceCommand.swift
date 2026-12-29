// VoiceCommand.swift — listening for voice commands: "Audio Split" and a command (see
// VoiceCommands.swift), or "Launch VoiceOver training" on its own. Always listening once
// turned on in Settings or the setup guide; otherwise the "Listen for a voice command"
// key listens for one command, without the wake word.
// Listening is done on the Mac (on-device speech recognition): nothing is recorded,
// saved or sent. It uses the Mac's built-in microphone, because using AirPods' or
// another Bluetooth headset's microphone would drop their sound to low quality; with
// only a Bluetooth microphone, it waits until another one is available. The microphone
// is opened by name (MicrophoneTap.swift), so a Bluetooth one is never even got ready.

import AppKit
import AVFoundation
import CoreAudio
import Speech
import os

final class VoiceCommand {
    static let shared = VoiceCommand()

    private var microphone: MicrophoneTap?
    private var recognizer: SFSpeechRecognizer?
    /// The audio thread appends to the current request while the main thread replaces it.
    private let currentRequest = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(initialState: nil)
    private var request: SFSpeechAudioBufferRecognitionRequest? {
        get { currentRequest.withLock { $0 } }
        set { currentRequest.withLock { $0 = newValue } }
    }
    private var task: SFSpeechRecognitionTask?
    private var restartTimer: Timer?
    private var lastHeard = Date.distantPast
    private(set) var isListening = false
    private var wanted = false
    /// Push-to-talk: until this time, the next thing said is a command, no wake word needed.
    private var oneShotUntil: Date?
    /// A command being said: it's acted on once the speaker pauses.
    private var pendingCommand = ""
    /// The same command as it was heard, for words that are kept (a reminder's text).
    private var pendingHeard = ""
    private var pauseTimer: Timer?
    /// The app (or VoiceOver for it) was speaking: what was heard then is dropped.
    private var heardOwnSpeech = false
    /// Waiting for the app to finish speaking, to start afresh then.
    private var ownSpeechTimer: Timer?

    /// A question waiting for yes or no. Answers count only in a recognition task started
    /// after the question was spoken, so the question itself ("Say yes or no") can't answer it.
    private struct Question {
        let id = UUID()
        let perform: () -> Void
        /// Run on a spoken no, or no answer: whatever was offered is withdrawn.
        let otherwise: (() -> Void)?
        let until: Date
        var request: SFSpeechAudioBufferRecognitionRequest?
    }
    private var awaitingAnswer: Question?
    /// An answer being said: it counts once the speaker has paused.
    private var answerTimer: Timer?
    /// Tries the microphone again after it couldn't be started.
    private var retryTimer: Timer?
    private var pacing = RecognitionPacing()
    /// The microphone is opened and closed here, never on the main thread.
    private static let audio = DispatchQueue(label: "VoiceOverAudioSplit.voice-command", qos: .userInitiated)
    /// The microphone is being opened.
    private var starting = false
    /// Counts stops, so a microphone that finishes opening after a stop is put away again.
    private var stops = 0
    /// Asked to listen again while the microphone was still opening for a start since stopped.
    private var startAgain = false
    /// Waiting to hear how the start in progress went.
    private var afterStart: [() -> Void] = []

    /// Starts or stops listening to match the setting.
    func update(enabled: Bool) {
        guard enabled != wanted else { return }
        wanted = enabled
        enabled ? requestThenStart() : stop()
    }

    /// Push-to-talk: listen for one command, without the wake word.
    func listenOnce() {
        // Mute Microphone mutes every microphone, this one included: nothing would be heard.
        if AudioSystem.isMicMuted {
            return Announcer.say(String(localized: "Your microphone is muted, so I can't hear a command. Unmute it first."))
        }
        oneShotUntil = Date().addingTimeInterval(8)
        // A tone only: spoken words could be heard as the command.
        Tones.play(.status)
        if isListening { listen() } else { requestThenStart(oneShot: true) } // A fresh start: older talk doesn't count.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.5) { [weak self] in
            guard let self, let until = self.oneShotUntil, until <= Date() else { return }
            self.oneShotUntil = nil
            self.stopIfNotWanted()
        }
    }

    /// How long a question asked aloud waits for its answer, once it has been said. (It
    /// was eight seconds, and speech was the only answer: someone whose speech is slow or
    /// isn't recognized, or who was still reading the question in braille, heard "No
    /// answer, so I didn't do it".)
    static let answerTime: TimeInterval = 20
    /// The name the answer keys are taken under.
    private static let answerKeys = "voice question"

    /// Asks a question out loud and acts on a yes: spoken, or the shortcut key with Return.
    /// No (spoken, or the shortcut key with Escape), or nothing within `answerTime`, cancels.
    func askYesNo(_ question: String, otherwise: (() -> Void)? = nil, perform: @escaping () -> Void) {
        awaitingAnswer?.otherwise?()
        awaitingAnswer = Question(perform: perform, otherwise: otherwise, until: Date().addingTimeInterval(60 + Self.answerTime), request: nil)
        takeAnswerKeys()
        let key = Preferences.shared.modifier.title
        let words = question + " " + (Hotkeys.answerOwner == Self.answerKeys
            ? String(localized: "Say yes or no, or press \(key) Return for yes, \(key) Escape for no.")
            : String(localized: "Say yes or no."))
        Tones.play(.status)
        Announcer.say(words)
        if !isListening { requestThenStart(oneShot: true) }
        // Once the question has been said, listen afresh for the answer.
        let spoken = Announcer.speakingUntil.timeIntervalSinceNow
        DispatchQueue.main.asyncAfter(deadline: .now() + max(spoken, 1)) { [weak self] in
            guard let self, let asked = self.awaitingAnswer else { return }
            // The question itself may have been heard: that's over now, so the fresh
            // request below must not be thrown away as the app's own speech.
            self.heardOwnSpeech = false
            self.listen()
            self.awaitingAnswer?.request = self.request
            // Time for an answer, whether or not the microphone came up.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerTime) {
                guard self.awaitingAnswer?.id == asked.id else { return }
                self.endQuestion()
                asked.otherwise?()
                Announcer.say(String(localized: "No answer, so I didn't do it."))
                self.stopIfNotWanted()
            }
        }
    }

    /// The keys answer too, unless a sound change is waiting on them already.
    private func takeAnswerKeys() {
        guard Hotkeys.answerOwner.isEmpty || Hotkeys.answerOwner == Self.answerKeys else { return }
        Hotkeys.setAnswer(for: Self.answerKeys) { [weak self] yes in self?.answered(byKey: yes) }
    }

    /// The question is over, however it ended: nothing waits, and the keys are let go.
    private func endQuestion() {
        awaitingAnswer = nil
        answerTimer?.invalidate()
        Hotkeys.clearAnswer(of: Self.answerKeys)
    }

    /// The shortcut key with Return or Escape answered the question. A key is pressed by
    /// the person at the Mac, so this yes counts with a call on the loudspeakers too.
    private func answered(byKey yes: Bool) {
        guard let waiting = awaitingAnswer else { return Hotkeys.clearAnswer(of: Self.answerKeys) }
        endQuestion()
        if yes {
            Tones.play(.louder)
            waiting.perform()
        } else {
            waiting.otherwise?()
            Announcer.say(String(localized: "Cancelled"))
        }
        listen()
        stopIfNotWanted()
    }

    private func stopIfNotWanted() {
        guard !wanted, awaitingAnswer == nil, (oneShotUntil.map { $0 <= Date() } ?? true) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            // Looked at again: a press of the voice command key in this second got its
            // tone and was then closed without a word.
            guard let self, !self.stillWanted else { return }
            self.stop()
        }
    }

    /// Whether listening is still wanted: the setting is on, or a press of the voice command
    /// key or a spoken question is still waiting for its answer.
    private var stillWanted: Bool {
        wanted || awaitingAnswer != nil || (oneShotUntil.map { $0 > Date() } ?? false)
    }

    private func requestThenStart(oneShot: Bool = false) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                // Looked at afresh each time, not as it was when the key was pressed: the
                // first press shows two permission questions, and someone who took their
                // time over them had the microphone opened after the wait for a command was
                // over, with nothing left to close it again.
                guard self.stillWanted else { return }
                guard status == .authorized else {
                    return Announcer.say(String(localized: "Voice command needs Speech Recognition. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Speech Recognition."))
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard self.stillWanted else { return }
                        guard granted else {
                            return Announcer.say(String(localized: "Voice command needs the microphone. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Microphone."))
                        }
                        // At login the microphone may not be there yet: it said it waits, so it does.
                        self.start {
                            if self.wanted, !self.isListening { self.retryLater() }
                            // Opened for one command whose time ran out while it opened: closed again.
                            self.stopIfNotWanted()
                        }
                    }
                }
            }
        }
    }

    /// `quiet` is for another try after a failure that has already been announced. The
    /// microphone is opened off the main thread (setting up sound can block for a long time
    /// while a device is asleep, and the main thread carries the keys), so this returns
    /// before listening has begun: `done` is called, on the main thread, once it's known
    /// whether it did.
    private func start(quiet: Bool = false, then done: (() -> Void)? = nil) {
        if let done { afterStart.append(done) }
        guard !isListening else { return started() }
        // The microphone is already being opened: that answers for this start too, unless
        // it was stopped in between, in which case it's opened again afterwards.
        guard !starting else {
            startAgain = true
            return
        }
        func say(_ text: String) { if !quiet { Announcer.say(text) } }
        // On-device only: the language of the Mac if it can, otherwise English.
        let candidates = [SFSpeechRecognizer(locale: Locale.current), SFSpeechRecognizer(locale: Locale(identifier: "en-US"))]
        guard let recognizer = candidates.compactMap({ $0 }).first(where: \.supportsOnDeviceRecognition) else {
            say(String(localized: "Voice command isn't available: this Mac can't recognize speech on the device."))
            return started()
        }
        starting = true
        startAgain = false
        let mine = stops
        let current = currentRequest
        let began = Date()
        Self.audio.async {
            // Looking for the microphone asks the sound system about every device, a
            // sleeping headset included, so that is done here too, not on the main thread
            // (where it ran at launch, on every change of microphone, and every try after).
            let opened: Result<MicrophoneTap, MicrophoneFailure> = Self.builtInMicrophone()
                .map { device in
                    Self.openMicrophone(device, appendingTo: current) { tap in
                        DispatchQueue.main.async { self.microphoneChanged(tap) }
                    }
                } ?? .failure(.none)
            DispatchQueue.main.async {
                let took = Date().timeIntervalSince(began)
                if took > 2 { log("Voice command: the microphone took \(Int(took)) seconds to open.") }
                self.starting = false
                guard mine == self.stops else {
                    // Stopped while the microphone was opening: put it away. If listening
                    // has been asked for again since, open it afresh.
                    if case .success(let microphone) = opened { Self.closeMicrophone(microphone) }
                    return self.startAgain ? self.start(quiet: quiet) : self.started()
                }
                self.startAgain = false
                self.finishStart(opened, recognizer: recognizer, quiet: quiet)
                self.started()
            }
        }
    }

    /// Tells whoever asked for a start that it's over, whether or not listening began.
    private func started() {
        let waiting = afterStart
        afterStart = []
        waiting.forEach { $0() }
    }

    private enum MicrophoneFailure: Error { case none, device, format, start }

    /// Opens the built-in microphone, feeding whatever the current request is. On the audio queue.
    private static func openMicrophone(_ microphone: AudioDeviceID,
                                       appendingTo current: OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>,
                                       changed: @escaping (MicrophoneTap) -> Void) -> Result<MicrophoneTap, MicrophoneFailure> {
        // By name, never through the Mac's own microphone setting: see MicrophoneTap.swift.
        MicrophoneTap.open(microphone, changed: changed) { buffer in
            VoiceCommand.buffersHeard &+= 1
            VoiceCommand.loudness.withLock { $0.add(buffer) }
            current.withLock { $0 }?.append(buffer)
        }.mapError { failure in
            switch failure {
            case .unit, .device: .device
            case .format: .format
            case .start: .start
            }
        }
    }

    #if DEBUG
    /// For the self-check: opens the microphone as voice commands do, listens for a few
    /// seconds and closes it, saying and recognizing nothing. Read beside the system's
    /// Bluetooth log, it shows whether Bluetooth headphones were put into call mode. It also
    /// logs how loud what arrived was (two numbers; the sound itself is not kept), which
    /// shows a microphone that is open but delivers silence, or hears someone only faintly.
    /// `wired` opens the first USB microphone instead, such as a headset's on its USB
    /// receiver, to compare the two.
    static func checkOpening(seconds: TimeInterval = 4, wired: Bool = false, then done: @escaping () -> Void) {
        audio.async {
            let system = AudioObjectID(kAudioObjectSystemObject)
            let input = readValue(system, kAudioHardwarePropertyDefaultInputDevice, default: AudioDeviceID(0))
            let bluetooth = readValue(input, kAudioDevicePropertyTransportType, default: UInt32(0)) == kAudioDeviceTransportTypeBluetooth
            log("Check: microphone: the Mac's own microphone setting is \(readString(input, kAudioObjectPropertyName) ?? "none"), Bluetooth = \(bluetooth)")
            guard let device = wired ? microphone(transports: [kAudioDeviceTransportTypeUSB]) : builtInMicrophone() else {
                log("Check: microphone: no \(wired ? "USB" : "built-in or wired") microphone, so nothing was opened")
                return DispatchQueue.main.async(execute: done)
            }
            let heard = OSAllocatedUnfairLock(initialState: (pieces: 0, loudness: Loudness()))
            let began = Date()
            log("Check: microphone: opening \(readString(device, kAudioObjectPropertyName) ?? "?") now, its volume setting = \(inputVolume(device).map { "\(Int(($0 * 100).rounded())) percent" } ?? "none")")
            let opened = MicrophoneTap.open(device, changed: { _ in log("Check: microphone: it says it changed") }) { buffer in
                heard.withLock {
                    $0.pieces += 1
                    $0.loudness.add(buffer)
                }
            }
            switch opened {
            case .failure(let failure):
                log("Check: microphone: could not open: \(failure)")
            case .success(let tap):
                log("Check: microphone: open after \(Int(Date().timeIntervalSince(began) * 1000)) ms, running = \(tap.isRunning)")
                Thread.sleep(forTimeInterval: seconds)
                let (pieces, loudness) = heard.withLock { $0 }
                log("Check: microphone: pieces of sound heard in \(Int(seconds)) seconds = \(pieces), \(loudness.described), still running = \(tap.isRunning)")
                tap.close()
                log("Check: microphone: closed, running = \(tap.isRunning)")
            }
            DispatchQueue.main.async(execute: done)
        }
    }
    #endif

    /// A microphone's own volume setting, from 0 to 1; nil where it has none.
    static func inputVolume(_ device: AudioDeviceID) -> Float? {
        let volume = readValue(device, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeInput, default: Float(-1))
        return volume < 0 ? nil : volume
    }

    /// Letting a microphone go waits for its sound thread, so not on the main thread.
    private static func closeMicrophone(_ microphone: MicrophoneTap) {
        audio.async { microphone.close() }
    }

    private func finishStart(_ opened: Result<MicrophoneTap, MicrophoneFailure>, recognizer: SFSpeechRecognizer, quiet: Bool) {
        let microphone: MicrophoneTap
        switch opened {
        case .failure(.none):
            if !quiet {
                toldOff = wanted
                log("Voice command: no built-in microphone; not listening, to keep Bluetooth headsets at full quality.")
                Announcer.say(String(localized: "Voice command waits for a built-in or wired microphone, so your Bluetooth headphones keep their full sound quality."))
            }
            return
        case .failure(.device):
            if !quiet {
                toldOff = wanted
                log("Voice command: couldn't choose the built-in microphone.")
                Announcer.say(String(localized: "Voice command couldn't use the built-in microphone."))
            }
            return
        case .failure(.format):
            if !quiet { log("Voice command: the microphone's format wasn't accepted.") }
            return failedToListen(quiet: quiet)
        case .failure(.start):
            if !quiet { log("Voice command: microphone couldn't start.") }
            return failedToListen(quiet: quiet)
        case .success(let opened):
            microphone = opened
        }
        // (A microphone that goes away or changes, as when the lid is closed, says so
        // itself: see `microphoneChanged`.)
        self.microphone = microphone
        self.recognizer = recognizer
        isListening = true
        log("Voice command: listening on the device.")
        listen()
        // A question asked while the microphone was still opening is answered on this
        // request, as long as the question has finished being spoken.
        if awaitingAnswer != nil, awaitingAnswer?.request == nil, Date() >= Announcer.speakingUntil {
            awaitingAnswer?.request = request
        }
    }

    // MARK: When the microphone changes

    /// Counts what the microphone delivers, so it can be seen to be arriving. Written on the
    /// audio thread and only compared for change elsewhere, so an exact value doesn't matter.
    nonisolated(unsafe) private(set) static var buffersHeard: UInt64 = 0
    /// How long the changes are left to settle before looking at what they did.
    static let changeSettle: TimeInterval = 0.75
    private var changeCheck: Timer?
    private var changeRestarts = RestartLimit()

    /// The microphone says it went away or changed its rate. A notice of change is not
    /// proof that anything stopped. (With the sound engine this was built on until 1.4.5,
    /// opening the microphone set one off by itself, and the app answered every one by
    /// closing the microphone and opening it again, which set off the next: measured on
    /// the user's Mac, six times a second for as long as voice commands were on, hearing
    /// nothing.) So the changes are left to settle, and then it is the microphone that is
    /// asked: if sound is still arriving, there is nothing to do. Only if it has stopped
    /// is listening started afresh, and not over and over.
    private func microphoneChanged(_ changed: MicrophoneTap) {
        guard isListening, microphone === changed else { return }
        changeCheck?.invalidate()
        let before = Self.buffersHeard
        let check = Timer(timeInterval: Self.changeSettle, repeats: false) { [weak self] _ in
            guard let self, self.isListening, self.microphone === changed else { return }
            Self.audio.async {
                let arriving = changed.isRunning && Self.buffersHeard != before
                DispatchQueue.main.async {
                    guard self.isListening, self.microphone === changed, !arriving else { return }
                    self.startAfreshAfterChange()
                }
            }
        }
        RunLoop.main.add(check, forMode: .common)
        changeCheck = check
    }

    private func startAfreshAfterChange() {
        let allowed = changeRestarts.allow(now: Date())
        let keep = (wanted, oneShotUntil, awaitingAnswer)
        stop()
        (oneShotUntil, awaitingAnswer) = (keep.1, keep.2)
        // The question goes on waiting, so the keys it named must go on answering it.
        if awaitingAnswer != nil { takeAnswerKeys() }
        guard keep.0 || keep.1 != nil || keep.2 != nil else { return }
        guard allowed else {
            // It keeps stopping: not again at once. Always-on listening tries later, quietly.
            log("Voice command: the microphone keeps stopping; waiting before listening again.")
            if wanted { retryLater() }
            return
        }
        log("Voice command: the microphone changed; listening afresh.")
        start {
            // A question still waiting is answered on the new request.
            if self.awaitingAnswer?.request != nil { self.awaitingAnswer?.request = self.request }
            // Always-on listening that couldn't restart (no microphone yet) tries again.
            if self.wanted, !self.isListening { self.retryLater() }
        }
    }

    /// Told that the microphone couldn't be started, and not yet that it works again.
    private var toldOff = false

    /// Listening couldn't start: says so once. With voice commands turned on, it is tried
    /// again (see `retryLater`), and that is said: the app used to say they were off, and
    /// opened the microphone minutes later without a word.
    private func failedToListen(quiet: Bool = false) {
        microphone = nil
        isListening = false
        guard !quiet else { return }
        toldOff = wanted
        Announcer.say(wanted ? String(localized: "Voice commands couldn't start the microphone. The app keeps trying, and says so when they work again. The rest of the app works as usual.")
                             : String(localized: "The microphone couldn't be started, so I can't hear you. Try again in a moment."))
    }

    /// What the microphone had delivered when the present recognition task began.
    private var heardAtTask: UInt64 = 0
    private var quietRestarts = 0
    /// How loud what the microphone delivered has been since it was last looked at: two
    /// numbers, added to on the sound thread. The sound itself goes to the recognizer and
    /// nowhere else.
    private static let loudness = OSAllocatedUnfairLock(initialState: Loudness())
    private var loudnessLog = LoudnessLog()
    private var silences = 0
    /// For the diagnostics report: what the microphone last gave. Written on the main thread.
    nonisolated(unsafe) private(set) static var heardSummary = "not measured yet"

    /// Fifty seconds into a recognition task, it is time for a new one. If the microphone
    /// delivered nothing in all that time, it is the microphone that is opened afresh: a
    /// microphone can stop delivering without saying that anything changed, and voice commands
    /// then heard nothing until they were turned off and on again.
    ///
    /// A microphone can also deliver, on time, nothing but silence, or a voice too faint to
    /// make words of; counting what arrives shows neither. (On 8 December 2026 voice
    /// commands took nothing on the developer's Mac, with the microphone open and
    /// delivering, and nothing in the log could say what it was hearing.) So how loud the
    /// fifty seconds were goes into the log, now and then, and into the diagnostics report.
    private func taskTimeIsUp() {
        guard isListening else { return }
        // Not in the middle of a command or an answer: the new task had none of what was
        // said so far, and the pause timer then carried out the first half alone ("unmute"
        // out of "unmute me" is another command). The change waits for the pause.
        if pauseTimer?.isValid == true || answerTimer?.isValid == true {
            restartTimer?.invalidate()
            restartTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.taskTimeIsUp() }
            return
        }
        let heard = Self.loudness.withLock { loudness in
            defer { loudness = Loudness() }
            return loudness
        }
        guard Self.buffersHeard == heardAtTask else {
            quietRestarts = 0
            Self.heardSummary = heard.described
            if loudnessLog.takes(heard) { log("Voice command: in the last 50 seconds the microphone gave \(heard.described).") }
            // Every sample zero is a microphone that is muted or broken off, not a quiet
            // room. It is opened afresh, once: if that doesn't help, more of it won't.
            silences = heard.isSilence ? silences + 1 : 0
            if silences == 1 {
                log("Voice command: the microphone gave only silence; opening it afresh.")
                return startAfreshAfterChange()
            }
            return listen()
        }
        quietRestarts += 1
        Self.heardSummary = "nothing arrived"
        if quietRestarts == 1 || quietRestarts % 10 == 0 {
            log("Voice command: nothing came from the microphone for 50 seconds (\(quietRestarts) in a row); opening it afresh.")
        }
        startAfreshAfterChange()
    }

    /// A new recognition task, replacing the last one.
    private func listen() {
        guard isListening, let recognizer else { return }
        task?.cancel()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .search
        self.request = request
        // A question waiting for its answer goes on to the new task. Every fresh start
        // left it listening to the old one: after the voice command key, a task that
        // ended by itself, or the app's own speech, a spoken yes was ignored and "No
        // answer, so I didn't do it" followed. (While the question is still being said
        // it has no task yet, and gets none here.)
        if awaitingAnswer?.request != nil { awaitingAnswer?.request = request }
        heardAtTask = Self.buffersHeard
        // A task can only run for a minute or so; replace it before then (counted from now,
        // so a command being said isn't cut in two by an older timer).
        restartTimer?.invalidate()
        restartTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { [weak self] _ in self?.taskTimeIsUp() }
        let began = Date()
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let text = result?.bestTranscription.formattedString {
                let final = result?.isFinal == true
                // (A command may open the menu or a dialog: see MainRunLoop.)
                MainRunLoop.perform { if self.request === request { self.process(text, final: final, from: request) } }
            }
            if error != nil || result?.isFinal == true {
                // Ended (silence, a limit or an error): carry on listening.
                // (A task replaced by a newer one also ends here; leave that one be.)
                let lasted = Date().timeIntervalSince(began), failed = error != nil
                DispatchQueue.main.async {
                    guard self.isListening, self.request === request else { return }
                    let wait = self.pacing.delay(lasted: lasted, failed: failed, base: 1)
                    if self.pacing.quickEnds == 5 { log("Voice command: speech recognition keeps ending at once; trying less often.") }
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { if self.isListening && self.request === request { self.listen() } }
                }
            }
        }
    }

    /// Everything heard so far in this recognition task.
    private func process(_ text: String, final: Bool, from request: SFSpeechAudioBufferRecognitionRequest) {
        // While the app (or VoiceOver for it) is speaking, the microphone may hear it,
        // wake word and all. Drop that, and start afresh once it has finished.
        if Date() < Announcer.speakingUntil {
            heardOwnSpeech = true
            startAfreshAfterSpeaking()
            return
        }
        if heardOwnSpeech {
            heardOwnSpeech = false
            return listen()
        }
        if let waiting = awaitingAnswer, waiting.until > Date() {
            guard let asked = waiting.request, asked === request else { return }
            // Decided on everything said, once the speaker has paused. Acting on the words
            // as they arrived could take "say yes" out of the app's own "Say yes or no" when
            // that was spoken more slowly than expected, or the first half of "yes… no, wait".
            answerTimer?.invalidate()
            if final { return decide(text, for: waiting.id) }
            let pause = Timer(timeInterval: 0.8, repeats: false) { [weak self] _ in
                self?.decide(text, for: waiting.id)
            }
            RunLoop.main.add(pause, forMode: .common)
            answerTimer = pause
            return
        }
        if Self.isLaunchCommand(text) && VoiceCommands.command(after: text) == nil {
            return launchLessons()
        }
        let pushToTalk = oneShotUntil.map { $0 > Date() } ?? false
        guard let command = VoiceCommands.command(after: text) ?? (pushToTalk ? VoiceCommands.normalize(text) : nil),
              !command.isEmpty else { return }
        // Wait for a short pause, so "speech left" isn't taken as "speech".
        pendingCommand = command
        pendingHeard = VoiceCommands.heard(after: text) ?? text
        pauseTimer?.invalidate()
        if final { return perform(command) }
        // In every run loop mode, so a command heard while a dialog or menu is open still runs.
        let pause = Timer(timeInterval: 1.2, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.perform(self.pendingCommand)
        }
        RunLoop.main.add(pause, forMode: .common)
        pauseTimer = pause
    }

    /// Once the app has finished speaking, a fresh task, so what the microphone heard of
    /// it is gone before the next command begins. It used to be thrown away at the next
    /// result, which was the first word of that command: the wake word went with it, and
    /// the rest was no command. On loudspeakers that followed most answers.
    private func startAfreshAfterSpeaking() {
        guard ownSpeechTimer == nil else { return }
        let timer = Timer(timeInterval: max(0.1, Announcer.speakingUntil.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.ownSpeechTimer = nil
            // More was said meanwhile: wait for that as well.
            if Date() < Announcer.speakingUntil { return self.startAfreshAfterSpeaking() }
            guard self.heardOwnSpeech else { return }
            self.heardOwnSpeech = false
            self.listen()
        }
        RunLoop.main.add(timer, forMode: .common)
        ownSpeechTimer = timer
    }

    /// Whether a pause-complete phrase answers a question: true for yes, false for no, nil
    /// for anything else. A short, clear answer: "yes", "no", "yes please". Not both (the
    /// question's own "say yes or no"), and not a sentence. With a "not" in it, it is never
    /// a yes: "don't do it" holds "do it", and left the meeting.
    static func answer(in text: String) -> Bool? {
        let words = VoiceCommands.normalize(text).replacingOccurrences(of: "don t", with: "dont")
        guard words.split(separator: " ").count <= 4 else { return nil }
        let yes = VoiceCommands.says(words, any: VoiceCommands.yes), no = VoiceCommands.says(words, any: VoiceCommands.no)
        // "I can't confirm" holds "confirm".
        if VoiceCommands.says(words, any: VoiceCommands.not + ["can t", "cant", "cannot", "won t", "wont", "couldn t", "wouldn t", "shouldn t"]) {
            // "Kein Problem", "pas de problème": not a no either.
            return VoiceCommands.says(words, any: ["problem", "problems", "probleme", "problema"]) ? nil : false
        }
        return yes == no ? nil : yes
    }

    private func decide(_ text: String, for id: UUID) {
        guard let waiting = awaitingAnswer, waiting.id == id else { return }
        guard let yes = Self.answer(in: text) else {
            // Not an answer (other talk, or the question itself heard): listen afresh for one.
            listen()
            awaitingAnswer?.request = request
            return
        }
        guard yes else {
            endQuestion()
            waiting.otherwise?()
            Announcer.say(String(localized: "Cancelled"))
            listen()
            return stopIfNotWanted()
        }
        // Nothing more that is said counts while the call is looked at.
        awaitingAnswer?.request = nil
        VoiceGuard.check { [weak self] atRisk in
            // Answered with a key meanwhile, or timed out.
            guard let self, self.awaitingAnswer?.id == id else { return }
            if atRisk, Hotkeys.answerOwner == Self.answerKeys {
                // Someone in the call could have said it. The question stays for the keys:
                // "leave the meeting" and "next output device" could not be done by voice
                // at all with a call on the loudspeakers, since their yes was refused here.
                let key = Preferences.shared.modifier.title
                Tones.play(.quieter)
                return Announcer.say(String(localized: "A call is playing through the speakers, so I can't take a spoken yes: someone in the call could have said it. Press \(key) Return for yes, or \(key) Escape for no."))
            }
            self.endQuestion()
            if atRisk {
                waiting.otherwise?()
                Tones.play(.quieter)
                Announcer.say(String(localized: "A call is playing through the speakers, so I can't take a spoken yes: someone in the call could have said it. Nothing was done."))
            } else {
                Tones.play(.louder)
                waiting.perform()
            }
            self.listen()
            self.stopIfNotWanted()
        }
    }

    private func perform(_ command: String) {
        pauseTimer?.invalidate()
        let heard = pendingHeard
        pendingCommand = ""
        pendingHeard = ""
        // The voice command key was pressed for this one, so it comes from the person at the Mac.
        let byKey = oneShotUntil != nil
        oneShotUntil = nil
        // One phrase is heard several times as it's recognized; act once.
        guard Date().timeIntervalSince(lastHeard) > 2 else { return }
        lastHeard = Date()
        // With a call on the loudspeakers, the microphone hears the other people too.
        if byKey { return act(on: command, heard: heard, callCouldSayIt: false) }
        VoiceGuard.check { [weak self] atRisk in self?.act(on: command, heard: heard, callCouldSayIt: atRisk) }
    }

    private func act(on command: String, heard: String, callCouldSayIt: Bool) {
        defer {
            listen() // Start afresh, so the same words aren't heard again.
            stopIfNotWanted()
        }
        if Self.isLaunchCommand(command) { return launchLessons() }
        // "Set a timer for 10 minutes", "remind me at 3 to call the doctor".
        if VoiceCommands.isReminder(command), Reminders.shared.handle(heard.isEmpty ? command : heard) {
            log("Voice command: reminder")
            return
        }
        // "Switch student to Maria": whose lesson progress is used.
        if let name = VoiceCommands.studentName(in: command) {
            log("Voice command: switch student")
            // Not in the middle of a lesson: the rest of its answers, and its report, went
            // to the student switched to.
            guard LessonRunner.shared.isBetweenLessons else {
                return Announcer.say(String(localized: "A lesson is running. Finish or stop it first, then switch student."))
            }
            return Announcer.say(LessonProgress.shared.switchTo(named: name)
                ? String(localized: "Now learning: \(LessonProgress.shared.current.name).")
                : String(localized: "There's no student called \(name). Add students in the lessons window."))
        }
        // "Look for my cup", "where are my glasses", "look for the word exit": the camera finder.
        if let target = VoiceCommands.objectRequest(in: command) {
            log("Voice command: object finder")
            return ObjectFinder.start(target: target)
        }
        if Edition.readsOtherApps, let request = VoiceCommands.findRequest(in: command), !request.isEmpty {
            guard !callCouldSayIt else { return refuseOnSpeakers() }
            log("Voice command: find")
            let model = DoItModel.shared
            // The first one is still being looked for: it keeps its app and its question.
            guard !model.busy else {
                Tones.play(.quieter)
                return Announcer.say(String(localized: "Still working on the last request"))
            }
            Tones.play(.status)
            model.target = Controller.shared.lastUsedApp
            model.request = request
            model.fromVoice = true
            return model.run()
        }
        guard let action = VoiceCommands.match(command, in: VoiceCommands.all) else {
            Tones.play(.quieter)
            if VoiceCommands.wasHeldBack(command, in: VoiceCommands.all) {
                log("Voice command: a question or a don't, so nothing was changed.")
                return Announcer.say(String(localized: "That sounded like a question, or like a don't, so nothing was changed."))
            }
            return Announcer.say(String(localized: "Sorry, I didn't catch that."))
        }
        // Only which command ran is logged, never what was said.
        log("Voice command: \(action.name)")
        guard !(callCouldSayIt && action.guarded) else { return refuseOnSpeakers() }
        if let question = action.confirm { return askYesNo(question, perform: action.perform) }
        Tones.play(.status)
        action.perform()
    }

    private func refuseOnSpeakers() {
        log("Voice command: not taken while a call plays through the speakers.")
        Tones.play(.quieter)
        Announcer.say(String(localized: "A call is playing through the speakers, so I didn't do that: someone in the call could have said it. Press the Listen for a Voice Command key first, or use headphones."))
    }

    private func launchLessons() {
        guard Date().timeIntervalSince(lastHeard) > 5 else { return }
        lastHeard = Date()
        listen()
        // Already open: don't start the welcome over.
        if LessonRunner.shared.window?.isVisible == true { return }
        Tones.play(.status)
        NSApp.activate()
        (NSApp.delegate as? AppDelegate)?.showLessons()
    }

    func stop() {
        restartTimer?.invalidate()
        restartTimer = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
        pendingCommand = ""
        oneShotUntil = nil
        awaitingAnswer = nil
        answerTimer?.invalidate()
        answerTimer = nil
        Hotkeys.clearAnswer(of: Self.answerKeys)
        ownSpeechTimer?.invalidate()
        ownSpeechTimer = nil
        heardOwnSpeech = false
        retryTimer?.invalidate()
        retryTimer = nil
        changeCheck?.invalidate()
        changeCheck = nil
        task?.cancel()
        task = nil
        request = nil
        if let microphone { Self.closeMicrophone(microphone) }
        microphone = nil
        isListening = false
        // A microphone still being opened is put away when it arrives.
        stops += 1
        startAgain = false
    }

    /// The microphone couldn't be started (none built in yet after waking, the lid closed):
    /// try again quietly, less and less often, for as long as voice commands are wanted.
    /// Without this, always-on listening stayed off until the setting was switched off and on.
    private func retryLater(after seconds: TimeInterval = 10) {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self, self.wanted, !self.isListening else { return }
            self.start(quiet: true) {
                guard self.wanted else { return }
                if self.isListening {
                    log("Voice command: listening again.")
                    if self.toldOff { Announcer.say(String(localized: "Voice commands are listening again.")) }
                    self.toldOff = false
                } else {
                    self.retryLater(after: min(seconds * 2, 120))
                }
            }
        }
    }

    /// "Launch VoiceOver training", or the same in the Mac's language: a word to start, VoiceOver,
    /// and a word for training or lessons, said as a short phrase. Mentioning "VoiceOver lessons"
    /// in a sentence, or VoiceOver reading the lessons window's name, doesn't count.
    static func isLaunchCommand(_ text: String) -> Bool {
        let words = VoiceCommands.normalize(text.replacingOccurrences(of: "-", with: " "))
            .replacingOccurrences(of: "voice over", with: "voiceover").split(separator: " ").map(String.init)
        let recent = Array(words.suffix(7))
        let starts: Set<String> = ["launch", "open", "start", "begin", "abrir", "abre", "iniciar", "inicia", "empezar", "empieza",
                                   "lancer", "lance", "ouvrir", "ouvre", "demarrer", "demarre", "starten", "starte", "offnen", "offne", "beginnen"]
        let training: Set<String> = ["training", "trainer", "lesson", "lessons", "tutorial",
                                     "entrenamiento", "lecciones", "formation", "lecons", "entrainement", "schulung", "lektionen", "ubung"]
        guard words.count <= 12, recent.contains(where: starts.contains), recent.contains("voiceover") else { return false }
        return recent.contains { word in training.contains(word) || training.contains { word.hasSuffix($0) && word.hasPrefix("voiceover") } }
    }

    /// The Mac's built-in (or a wired USB) microphone, but never a Bluetooth one.
    static func builtInMicrophone() -> AudioDeviceID? {
        microphone(transports: [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB])
    }

    /// The first microphone connected in the first of these ways that any microphone is.
    static func microphone(transports: [UInt32]) -> AudioDeviceID? {
        MainThreadRule.check("reading the sound system")
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return nil }
        let inputs = devices.filter { channelCount($0, scope: kAudioObjectPropertyScopeInput) > 0 }
        func transport(_ device: AudioDeviceID) -> UInt32 { readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0)) }
        for wanted in transports {
            if let found = inputs.first(where: { transport($0) == wanted }) { return found }
        }
        return nil
    }
}

// MARK: - Calls on loudspeakers

/// With a call on the loudspeakers, the microphone hears the other people too, so one of
/// them could say "Audio Split, unmute me" or "camera on". While that can happen, commands
/// that reveal you or act for you aren't taken by voice alone: the voice command key (which
/// only the person at the Mac can press) still works, and so do headphones.
enum VoiceGuard {
    /// Whether someone in a call could be heard by the microphone. Finding out asks the
    /// sound system about the output and every app making sound, so it is done on the
    /// devices queue; `done` hears the answer on the main thread. Call on the main thread.
    static func check(then done: @escaping (Bool) -> Void) {
        guard Preferences.shared.voiceCommandGuard else { return done(false) }
        let prefixes = Preferences.shared.callApps.map(\.bundleID)
        AudioSystem.queue.async {
            let atRisk = !outputIsHeadphones() && callIsOn(prefixes: prefixes)
            // What follows may open the menu or a dialog: see MainRunLoop.
            MainRunLoop.perform { done(atRisk) }
        }
    }

    static func outputIsHeadphones() -> Bool {
        MainThreadRule.check("reading the sound system")
        let device = defaultOutputDevice()
        var addr = address(kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput)
        var source: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &source) != noErr { source = 0 }
        return isHeadphones(name: readString(device, kAudioObjectPropertyName) ?? "",
                            transport: readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0)),
                            dataSource: source)
    }

    /// Whether sound from this output stays in your ears. Anything that isn't clearly
    /// headphones counts as loudspeakers, which is the careful way to be wrong.
    static func isHeadphones(name: String, transport: UInt32, dataSource: UInt32) -> Bool {
        let name = name.lowercased()
        // Loudspeakers that don't say so: the lines of Bluetooth speakers most often met.
        // (Everything else on Bluetooth is taken for headphones, further down.)
        if ["speak", "lautsprecher", "altavo", "haut-parleur", "soundbar", "homepod",
            "flip", "charge", "xtreme", "boombox", "partybox", "soundlink", "boom", "sonos", "srs-", "soundcore",
            "emberton", "stanmore", "kilburn", "acton", "woburn", "echo"].contains(where: name.contains) { return false }
        if ["headphone", "headset", "airpods", "earbud", "earpods", "earphone", "buds",
            "kopfhörer", "auricular", "casque", "écouteur"].contains(where: name.contains) { return true }
        switch transport {
        // The Mac's own socket says what's plugged in: 'hdpn' is headphones.
        case kAudioDeviceTransportTypeBuiltIn: return dataSource == 0x6864_706E
        // Mostly headsets; a Bluetooth speaker usually says so in its name.
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return true
        default: return false
        }
    }

    private static let browsers = ["com.apple.Safari", "com.apple.WebKit", "com.google.Chrome", "org.mozilla.firefox",
                                   "com.microsoft.edgemac", "company.thebrowser.Browser", "com.brave.Browser"]

    /// Whether a call is going: a call app with sound running, or a web browser using the
    /// microphone (a meeting in a web page).
    static func callIsOn(prefixes: [String]) -> Bool {
        func running(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
            readValue(object, selector, default: UInt32(0)) != 0
        }
        let calls = CallCaptions.callProcesses(prefixes: prefixes)
        if calls.contains(where: { running($0, kAudioProcessPropertyIsRunning) }) { return true }
        return audioProcesses().contains { process in
            browsers.contains(where: process.bundleID.hasPrefix) && running(process.object, kAudioProcessPropertyIsRunningInput)
        }
    }
}

// MARK: - Starting recognition again

/// How long to wait before speech recognition is started again after it ends. A task that
/// ends on its own (a pause, the one-minute limit) is followed by the next after the usual
/// short wait. One that fails the moment it starts (speech recognition switched off or being
/// updated, its service not answering) would otherwise be started again every second, all
/// day, with the microphone open: each such failure in a row doubles the wait, up to half a
/// minute, and the first task that runs properly puts it back.
struct RecognitionPacing {
    private(set) var quickEnds = 0

    mutating func delay(lasted: TimeInterval, failed: Bool, base: TimeInterval) -> TimeInterval {
        guard failed, lasted < 0.5 else {
            quickEnds = 0
            return base
        }
        quickEnds += 1
        return min(30, base * pow(2, Double(min(quickEnds, 8))))
    }
}

/// Lets something be started afresh a few times in a short while, and no more: for a
/// restart that could set off the very thing it answers.
struct RestartLimit {
    var most = 3
    var within: TimeInterval = 30
    private var recent: [Date] = []

    /// Whether another restart is allowed now; if so, it is counted.
    mutating func allow(now: Date) -> Bool {
        recent.removeAll { now.timeIntervalSince($0) >= within }
        guard recent.count < most else { return false }
        recent.append(now)
        return true
    }
}
