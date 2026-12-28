// HearingProfile.swift — shapes each ear's sound to a hearing loss, like a simple hearing
// aid fitting. The hearing loss at six frequencies, per ear, comes from an audiogram (typed
// in from a hearing test) or from the quick listening test here. Each band is then boosted
// by about half the loss (the "half-gain rule"), up to 25 dB. Everything is done on the Mac.
// This isn't a medical hearing test: the listening test measures your hearing through your
// own headphones, which shows how your ears and frequencies differ, not your hearing level.

import AVFoundation
import SwiftUI

enum HearingProfile {
    /// The audiogram frequencies, in Hz.
    static let frequencies: [Double] = [250, 500, 1000, 2000, 4000, 8000]
    static let maxGain = 25.0

    /// Six losses in dB (0 to 90), or six zeros when missing or malformed.
    static func valid(_ losses: [Double]?) -> [Double] {
        guard let losses, losses.count == frequencies.count else { return Array(repeating: 0, count: frequencies.count) }
        return losses.map { min(90, max(0, $0.isFinite ? $0 : 0)) }
    }

    /// The boost for each band: half the loss above 20 dB (normal hearing), up to 25 dB.
    static func gains(for losses: [Double]) -> [Double] {
        valid(losses).map { min(maxGain, max(0, ($0 - 20) / 2)) }
    }

    // MARK: The filters

    /// How wide each band's filter is.
    static let q = 1.2

    /// What a peaking filter set to `gainDB` at `centre` does at `frequency`, in dB (the
    /// same filter as `Biquad.setPeaking`, worked out instead of run).
    static func peakingResponse(at frequency: Double, centre: Double, gainDB: Double, sampleRate: Double) -> Double {
        guard gainDB != 0, sampleRate > 0 else { return 0 }
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * centre / sampleRate
        let alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha / a
        let b0 = (1 + alpha * a) / a0, b1 = -2 * cos(w0) / a0, b2 = (1 - alpha * a) / a0
        let a1 = -2 * cos(w0) / a0, a2 = (1 - alpha / a) / a0
        let w = 2 * Double.pi * frequency / sampleRate
        let above = b0 * b0 + b1 * b1 + b2 * b2 + 2 * (b0 * b1 + b1 * b2) * cos(w) + 2 * b0 * b2 * cos(2 * w)
        let below = 1 + a1 * a1 + a2 * a2 + 2 * (a1 + a1 * a2) * cos(w) + 2 * a2 * cos(2 * w)
        guard above > 0, below > 0 else { return 0 }
        return 10 * log10(above / below)
    }

    /// What all the filters together do at `frequency`, in dB.
    static func response(at frequency: Double, of filters: [(frequency: Double, gain: Double)], sampleRate: Double) -> Double {
        filters.reduce(0) { $0 + peakingResponse(at: frequency, centre: $1.frequency, gainDB: $1.gain, sampleRate: sampleRate) }
    }

    /// The filters to set so that together they give the boosts asked for, band by band.
    ///
    /// The six filters are an octave apart and each one reaches into its neighbours: a
    /// filter set to 25 dB still gives about 8 dB an octave away and nearly 3 dB two
    /// octaves away. Set each to its own band's boost, as was done until the audit of
    /// 9 December 2026, and a profile asking for 25 dB in every band gave about 47 dB in
    /// the middle, far past the limit that is there to protect what hearing is left. So
    /// each filter is set to less (or, beside a much louder neighbour, to a cut), worked
    /// out so that the sum at each band's own frequency is what was asked for.
    ///
    /// A device too slow for the upper bands (a headset in call mode carries nothing above
    /// 4 kHz) has them moved down to what it can carry; two bands that land on the same
    /// frequency there would simply add up, so only the first of them is kept.
    static func filters(for boosts: [Double], sampleRate: Double) -> [(frequency: Double, gain: Double)] {
        let centres = frequencies.map { min($0, sampleRate * 0.45) }
        let targets = frequencies.indices.map { $0 < boosts.count ? min(maxGain, max(0, boosts[$0])) : 0 }
        let kept = centres.indices.map { index in !centres[..<index].contains(centres[index]) }
        var gains = centres.indices.map { kept[$0] ? targets[$0] : 0 }
        guard sampleRate > 0, targets.contains(where: { $0 > 0 }) else { return Array(zip(centres, gains)).map { ($0, $1) } }
        // Each round sets every filter to what its band still lacks, with the others as
        // they stand; a few dozen rounds settle it.
        for _ in 0..<60 {
            for band in centres.indices where kept[band] {
                let now = response(at: centres[band], of: Array(zip(centres, gains)).map { ($0, $1) }, sampleRate: sampleRate)
                gains[band] = min(maxGain, max(-maxGain, gains[band] + (targets[band] - now)))
            }
        }
        return Array(zip(centres, gains)).map { ($0, $1) }
    }

    /// "500 Hz", "2 kHz".
    static func name(_ frequency: Double) -> String {
        frequency >= 1000 ? String(localized: "\(Int(frequency / 1000)) kHz") : String(localized: "\(Int(frequency)) Hz")
    }

    /// Losses from the listening test's quietest levels heard (dBFS), relative to the best
    /// band: the band heard best counts as normal hearing, and each band heard only louder
    /// counts as that much loss.
    static func losses(fromThresholds thresholds: [Double], best: Double) -> [Double] {
        valid(thresholds.map { $0 - best })
    }

    /// A short spoken summary of a profile.
    static func summary(left: [Double], right: [Double]) -> String {
        func describe(_ losses: [Double]) -> String {
            let worst = zip(frequencies, losses).filter { $0.1 > 20 }.map { name($0.0) }
            return worst.isEmpty ? String(localized: "no boost needed")
                                 : String(localized: "boosted at \(ListFormatter.localizedString(byJoining: worst))")
        }
        return String(localized: "Left ear: \(describe(left)). Right ear: \(describe(right)).")
    }
}

/// The quick listening test: a tone in one ear grows louder until you say you hear it.
@MainActor
final class HearingTest: ObservableObject {
    static let shared = HearingTest()

    @Published private(set) var running = false
    @Published private(set) var step = ""
    @Published private(set) var progress = 0
    /// The instructions are being heard: the first tone waits for Return.
    @Published private(set) var waitsToBegin = false
    var total: Int { HearingProfile.frequencies.count * 2 }

    private let player = LiveTone("listening-test")
    private var queue: [(ear: Int, frequency: Double)] = []
    private var current: (ear: Int, frequency: Double)?
    private var level = -80.0
    private var results: [Int: [Double: Double]] = [:]
    private var timer: Timer?
    private var run = 0
    /// Read on the audio thread: what to play now.
    nonisolated(unsafe) private static var tone: (frequency: Double, amplitude: Float, ear: Int) = (1000, 0, 0)

    func start() {
        guard !running else { return }
        queue = [0, 1].flatMap { ear in HearingProfile.frequencies.map { (ear, $0) } }
        results = [:]
        progress = 0
        running = true
        run += 1
        let run = run
        Self.tone.amplitude = 0
        // The output's rate, asked of the device itself (asking the engine's output node
        // before anything is connected can deadlock inside the audio framework), and asked
        // on the devices queue, not here on the main thread.
        AudioSystem.queue.async {
            let rate = readValue(defaultOutputDevice(), kAudioDevicePropertyNominalSampleRate, default: Float64(0))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, self.running, self.run == run else { return }
                    // An unreadable rate is told as "couldn't play", not as a rate too low.
                    guard rate <= 0 || Self.canTest(atRate: rate) else {
                        return self.stop(saying: String(localized: "Your headphones are in call quality now, because their microphone is in use, so they can't play the highest tones. End the call, or let it use another microphone, then start the test again."))
                    }
                    self.play(rate: rate, run: run)
                }
            }
        }
    }

    /// A tone can only be played at more than twice its pitch. At 16 kHz the one of 8000 hertz
    /// is silence, counted as not heard, and was then boosted on every output.
    nonisolated static func canTest(atRate rate: Double) -> Bool {
        rate > 2 * (HearingProfile.frequencies.max() ?? 8000) * 1.05
    }

    /// The loudest a tone gets: ten decibels under full, or the volume limit when that is
    /// lower. The app's own sound never passes the limiter, so it has to keep to it here.
    nonisolated static func loudest(limit: Double?) -> Double { min(-10, limit ?? -10) }

    private func play(rate: Float64, run: Int) {
        // The sound starts off the main thread; the test begins once it's known to be playing.
        player.start(sampleRate: rate, channels: 2, render: Self.render(rate: rate), outputChanged: { [weak self] in
            // Headphones connected or changed mid-test stop the tones. Carrying on in silence,
            // every tone counted as not heard, and the test then saved a profile that boosted
            // everything: stop instead, saving nothing.
            MainActor.assumeIsolated {
                guard let self, self.running, self.run == run else { return }
                self.stop(saying: String(localized: "The sound output changed, so the listening test stopped and nothing was saved. Start it again when your headphones are connected."))
            }
        }, done: { [weak self] playing in
            MainActor.assumeIsolated {
                guard let self, self.running, self.run == run else { return }
                guard playing else { return self.stop(saying: String(localized: "The listening test couldn't play sound.")) }
                Announcer.say(String(localized: "Listening test. Put on headphones and turn the volume to a comfortable level. You'll hear tones in one ear at a time, getting louder. Press Return as soon as you hear each one. Press Escape to stop. Press Return now to begin."))
                // Not after a fixed time: nine seconds in, the first tone's name cut these
                // words off just before how to answer and how to stop.
                self.waitsToBegin = true
            }
        })
    }

    func heard() {
        if running, waitsToBegin {
            waitsToBegin = false
            return next()
        }
        // Only while a tone is playing. In the pause before it starts the level is still at
        // its quietest, so an early or doubled Return recorded perfect hearing for that tone,
        // and every other tone was then boosted against it.
        guard running, let current, timer != nil else { return }
        results[current.ear, default: [:]][current.frequency] = level
        Tones.play(.status)
        next()
    }

    func stop(saying text: String? = String(localized: "Listening test stopped.")) {
        timer?.invalidate()
        timer = nil
        Self.tone.amplitude = 0
        player.stop()
        running = false
        waitsToBegin = false
        current = nil
        step = ""
        if let text { Announcer.say(text) }
    }

    private func next() {
        guard running else { return }
        timer?.invalidate()
        timer = nil
        Self.tone.amplitude = 0
        guard !queue.isEmpty else { return finish() }
        let item = queue.removeFirst()
        current = item
        progress = total - queue.count
        level = -80
        let ear = item.ear == 0 ? String(localized: "Left ear") : String(localized: "Right ear")
        step = "\(ear), \(HearingProfile.name(item.frequency))"
        Announcer.say(step)
        // A pause first, so the tone isn't masked by the spoken step.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.running, self.current?.frequency == item.frequency, self.current?.ear == item.ear else { return }
            Self.tone = (item.frequency, Float(pow(10, self.level / 20)), item.ear)
            // Louder by 5 dB a second, up to the loudest safe level.
            self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.running else { return }
                    self.level += 5
                    let preferences = Preferences.shared
                    let loudest = Self.loudest(limit: preferences.volumeLimit ? Double(preferences.volumeLimitLevel) : nil)
                    // Not heard even loud: count it as loud.
                    if self.level > loudest {
                        self.level = loudest
                        return self.heard()
                    }
                    Self.tone.amplitude = Float(pow(10, self.level / 20))
                }
            }
        }
    }

    private func finish() {
        let all = results.values.flatMap(\.values)
        let best = all.min() ?? -80
        let frequencies = HearingProfile.frequencies
        let left = HearingProfile.losses(fromThresholds: frequencies.map { results[0]?[$0] ?? best }, best: best)
        let right = HearingProfile.losses(fromThresholds: frequencies.map { results[1]?[$0] ?? best }, best: best)
        let preferences = Preferences.shared
        preferences.hearingLeft = left
        preferences.hearingRight = right
        preferences.hearingProfileOn = true
        Tones.play(.device)
        stop(saying: String(localized: "Listening test done. Your hearing profile is on. \(HearingProfile.summary(left: left, right: right))"))
    }

    /// The tone itself: whatever `tone` asks for, in one ear.
    private nonisolated static func render(rate: Double) -> AVAudioSourceNodeRenderBlock {
        nonisolated(unsafe) var phase = 0.0
        return { _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let tone = HearingTest.tone
            let step = 2 * Double.pi * tone.frequency / rate
            for frame in 0..<Int(frameCount) {
                let sample = Float(sin(phase)) * tone.amplitude
                phase += step
                if phase > 2 * Double.pi { phase -= 2 * Double.pi }
                for (channel, buffer) in buffers.enumerated() {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = channel == tone.ear ? sample : 0
                }
            }
            return noErr
        }
    }
}

struct HearingProfileView: View {
    @ObservedObject var preferences = Preferences.shared
    @ObservedObject var test = HearingTest.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Use my hearing profile"), isOn: $preferences.hearingProfileOn)
                Text(String(localized: "Boosts the frequencies you hear less well, separately for each ear, for VoiceOver and all other sound. It isn't a medical hearing test or a hearing aid."))
                    .helpText()
            }
            Section(String(localized: "Listening test")) {
                if test.running {
                    Text(test.waitsToBegin ? String(localized: "Put on your headphones, then begin.")
                                           : String(localized: "Tone \(test.progress) of \(test.total): \(test.step)"))
                    Button(test.waitsToBegin ? String(localized: "Begin") : String(localized: "I Hear It")) { test.heard() }
                        .keyboardShortcut(.defaultAction)
                    Button(String(localized: "Stop the Test")) { test.stop() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(String(localized: "Start the Listening Test")) { test.start() }
                    Text(String(localized: "Takes about two minutes with headphones on. It replaces the numbers below."))
                        .helpText()
                }
            }
            Section(String(localized: "Hearing loss in dB, from an audiogram")) {
                ForEach(Array(HearingProfile.frequencies.enumerated()), id: \.offset) { index, frequency in
                    Stepper(String(localized: "Left ear, \(HearingProfile.name(frequency)): \(Int(preferences.hearingLeft[index])) dB"),
                            value: $preferences.hearingLeft[index], in: 0...90, step: 5)
                    Stepper(String(localized: "Right ear, \(HearingProfile.name(frequency)): \(Int(preferences.hearingRight[index])) dB"),
                            value: $preferences.hearingRight[index], in: 0...90, step: 5)
                }
                Button(String(localized: "Reset to No Loss")) {
                    preferences.hearingLeft = HearingProfile.valid(nil)
                    preferences.hearingRight = HearingProfile.valid(nil)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
        .onDisappear { if test.running { test.stop() } }
    }
}
