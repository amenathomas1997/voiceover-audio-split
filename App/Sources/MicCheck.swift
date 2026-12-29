// MicCheck.swift — a microphone check before a call: after a tone, the user says
// a sentence; the app measures how loud the voice is and how much background
// noise there is, and says what to fix. The sound is measured as it arrives and
// never recorded or saved.

import AVFoundation

enum MicCheck {
    struct Result: Equatable {
        /// Loudness of speech (the loud parts), in dB below full scale.
        let speechLevel: Float
        /// Loudness of the quiet parts between words: the background noise.
        let noiseLevel: Float
        let clipped: Bool
    }

    private static var running = false
    /// The microphone is opened and closed here, not on the main thread: setting up sound can
    /// block for a long time while a device is asleep, and the main thread carries the keys.
    private static let audio = DispatchQueue(label: "VoiceOverAudioSplit.mic-check", qos: .userInitiated)

    static func run() {
        guard !running else { return }
        if AudioSystem.isMicMuted { return Announcer.say(String(localized: "Your microphone is muted. Unmute it first, then check again.")) }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { granted ? start() : Announcer.say(String(localized: "Microphone access was not allowed")) }
            }
        default:
            Announcer.say(String(localized: "Microphone access is off. Turn on VoiceOver Audio Split in System Settings, Privacy and Security, Microphone."))
        }
    }

    private static func start() {
        running = true
        Announcer.say(String(localized: "Microphone check. After the tone, say a sentence in your normal voice."))
        // Once the announcement has been said: on loudspeakers the end of it was measured as
        // the voice of the person being tested.
        let spoken = max(4.5, Announcer.speakingUntil.timeIntervalSinceNow + 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + spoken) { audio.async { listen() } }
    }

    /// Says why it couldn't listen, on the main thread.
    private static func fail(_ message: String) {
        DispatchQueue.main.async {
            running = false
            Announcer.say(message)
        }
    }

    /// On the audio queue. A new engine for each check, so a microphone change since the
    /// last one is picked up.
    private static func listen() {
        let engine = AVAudioEngine()
        // Reaching for the input can itself throw an Objective-C exception while devices change.
        var found: (input: AVAudioInputNode, format: AVAudioFormat)?
        _ = VOACatchException({
            let input = engine.inputNode
            found = (input, input.outputFormat(forBus: 0))
        }, nil)
        guard let (input, format) = found, format.sampleRate > 0, format.channelCount > 0 else {
            return fail(String(localized: "No microphone found"))
        }
        var levels: [Float] = []
        var peak: Float = 0
        let lock = NSLock()
        let block: AVAudioNodeTapBlock = { buffer, _ in
            guard let samples = buffer.floatChannelData?[0] else { return }
            var sum: Float = 0, bufferPeak: Float = 0
            for i in 0..<Int(buffer.frameLength) {
                sum += samples[i] * samples[i]
                bufferPeak = max(bufferPeak, abs(samples[i]))
            }
            let rms = sqrt(sum / Float(max(buffer.frameLength, 1)))
            lock.lock()
            levels.append(20 * log10(max(rms, 1e-7)))
            peak = max(peak, bufferPeak)
            lock.unlock()
        }
        // The input can reject a format by throwing an Objective-C exception, which would
        // close the app: catch it, and try the input's own format if the first one is refused.
        let installed = VOACatchException({ input.installTap(onBus: 0, bufferSize: 2048, format: format, block: block) }, nil)
            || VOACatchException({ input.installTap(onBus: 0, bufferSize: 2048, format: nil, block: block) }, nil)
        guard installed else { return fail(String(localized: "The microphone couldn't start")) }
        var started = false
        let caught = VOACatchException({ started = (try? engine.start()) != nil }, nil)
        guard caught, started else {
            _ = VOACatchException({ input.removeTap(onBus: 0) }, nil)
            return fail(String(localized: "The microphone couldn't start"))
        }
        func finish() {
            // The microphone may have changed in those five seconds; removing the tap then
            // can throw an Objective-C exception.
            _ = VOACatchException({ input.removeTap(onBus: 0) }, nil)
            _ = VOACatchException({ engine.stop() }, nil)
            lock.lock()
            let measured = levels
            let maximum = peak
            lock.unlock()
            let result = measure(levels: measured, peak: maximum)
            DispatchQueue.main.async {
                running = false
                log("Mic check: speech \(result.speechLevel) dB, noise \(result.noiseLevel) dB, clipped \(result.clipped).")
                Announcer.say(advice(for: result) + " " + String(localized: "Using \(AudioSystem.inputDeviceName)."))
            }
        }
        // The tone is the cue to speak: only once the microphone is really listening, and with
        // feedback tones turned off as well: without it nobody knew when to speak. The five
        // seconds begin with it. An output that takes long to wake (a wireless headset) had
        // the tone left out, and what came was "I couldn't hear you"; then it is said in words.
        var begun = false
        let begin = { (played: Bool) in
            audio.async {
                guard !begun else { return }
                begun = true
                var wait: TimeInterval = 0
                if !played {
                    let words = String(localized: "Speak now.")
                    DispatchQueue.main.async { Announcer.say(words) }
                    // On loudspeakers its own words would be measured.
                    wait = Announcer.speakingSeconds(words)
                }
                audio.asyncAfter(deadline: .now() + wait) {
                    lock.lock()
                    levels = []
                    peak = 0
                    lock.unlock()
                    audio.asyncAfter(deadline: .now() + 5) { finish() }
                }
            }
        }
        DispatchQueue.main.async { Tones.playCue(.status, patience: 4) { begin($0) } }
        audio.asyncAfter(deadline: .now() + 4) { begin(false) }
    }

    /// Speech level is the loud end of the measurements, noise the quiet end.
    static func measure(levels: [Float], peak: Float) -> Result {
        let sorted = levels.sorted()
        guard !sorted.isEmpty else { return Result(speechLevel: -120, noiseLevel: -120, clipped: false) }
        func percentile(_ p: Double) -> Float { sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
        return Result(speechLevel: percentile(0.9), noiseLevel: percentile(0.15), clipped: peak >= 0.99)
    }

    static func advice(for result: Result) -> String {
        if result.speechLevel < -55 { return String(localized: "I couldn't hear you. Check that the right microphone is selected and not muted.") }
        var notes: [String] = []
        if result.clipped || result.speechLevel > -8 {
            notes.append(String(localized: "You're too loud and may sound distorted. Move back a little or lower the input volume."))
        } else if result.speechLevel < -38 {
            notes.append(String(localized: "You're too quiet. Move closer to the microphone or raise the input volume."))
        }
        if result.noiseLevel > -45 || result.speechLevel - result.noiseLevel < 15 {
            notes.append(String(localized: "There's a lot of background noise."))
        }
        return notes.isEmpty ? String(localized: "You sound clear, with little background noise.") : notes.joined(separator: " ")
    }
}
