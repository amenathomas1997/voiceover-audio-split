// Mixer.swift — decides where each captured sound goes and processes it, in real time.
//
// Sources, one per process tap, in tap order:
//   speech  VoiceOver (and call apps set to go with speech), mono
//   others  everything not captured by another source, stereo
//   calls   call apps kept in both ears, stereo
//   app     one app with its own volume / mute / ear or position / bass and treble, stereo
//
// For each source and output channel there is a Route: how much of the
// source's left and right go to that channel. The main thread recomputes the
// routes whenever settings change; the audio thread only reads them.
//
// After mixing, each output pair (left and right of the main device, and of the
// speech device if used) goes through: one-ear mix, ear balance, volume limit.
// A hearing profile then shapes each ear's frequencies (all sound, after the mix).
// Before mixing, speech can get a clarity boost, and other sounds are lowered
// while VoiceOver speaks (ducking) and evened out when loud (leveler).

import CoreAudio
import Foundation
import os

enum Mixer {
    enum Source: Equatable {
        case speech, others, calls
        /// Call apps set to go with VoiceOver: placed like speech, but not silenced with it.
        case callsWithSpeech
        case app(String)
    }

    /// Everything the routes depend on, set by the Controller.
    struct State {
        /// nil when the split is off: speech and other sounds then play in both ears.
        var split: Side?
        var layout = Layout.opposite
        var stereoOthers = false
        var speechGain: Float = 1
        var othersGain: Float = 1
        /// Silence everything except VoiceOver.
        var quietAll = false
        /// Silence VoiceOver's voice (speech on demand).
        var speechMuted = false
        var appRules: [AppRule] = []
    }

    struct Route {
        var fromLeft: Float = 0
        var fromRight: Float = 0
    }

    static let maxSources = 12
    /// (Large audio interfaces have 32 or 64, and can play stereo on any pair of them.)
    static let maxChannels = 64
    private static let maxFrames = 16384

    // MARK: Shared with the audio thread
    // Plain Float/Int/Bool stores are effectively atomic on Apple hardware,
    // so the audio thread reads these lock-free.

    nonisolated(unsafe) private static let routes = allocate(Route(), maxSources * maxChannels)
    nonisolated(unsafe) private static let isSpeech = allocate(false, maxSources)
    nonisolated(unsafe) private static var routedSources = 0
    /// The left and the right channel of each output pair.
    nonisolated(unsafe) private static let pairs = allocate(0, 2)
    nonisolated(unsafe) private static let pairsRight = allocate(1, 2)
    /// Whether each pair is really one channel (a mono main device), even with another device after it.
    nonisolated(unsafe) private static let pairIsMono = allocate(false, 2)
    nonisolated(unsafe) private static var pairCount = 1

    nonisolated(unsafe) static var duckingEnabled = false
    nonisolated(unsafe) static var duckGain: Float = 0.3
    nonisolated(unsafe) static var clarityEnabled = false
    nonisolated(unsafe) static var levelerEnabled = false
    nonisolated(unsafe) static var limiterEnabled = false
    nonisolated(unsafe) static var limiterCeiling: Float = 0.5
    /// -1 off, 0 everything in the left ear, 1 everything in the right ear.
    nonisolated(unsafe) static var oneEar = -1
    nonisolated(unsafe) static var earGainLeft: Float = 1
    nonisolated(unsafe) static var earGainRight: Float = 1
    /// Hearing profile: a boost at each audiogram frequency, per ear. Two banks of filters
    /// (bank, pair, ear, band): the main thread fills the unused bank, then switches to it,
    /// so the audio thread never reads half-changed coefficients.
    nonisolated(unsafe) static var hearingEnabled = false
    nonisolated(unsafe) private static var hearingBank = 0
    nonisolated(unsafe) private static let hearingFilters = (0..<(2 * 2 * 2 * HearingProfile.frequencies.count)).map { _ in Biquad() }
    /// The boosts in use, in dB, per ear and band, so a sample-rate change can rebuild them.
    private static var hearingGains: (left: [Double], right: [Double]) = ([], [])
    private static var hearingRate: Double = 0
    /// Set by the audio thread when VoiceOver's speech is heard (even while silenced);
    /// cleared by whoever reads it. Used for beeps mode.
    nonisolated(unsafe) static var speechActivity = false

    // Inputs for render, filled by the Splitter's IO block.
    nonisolated(unsafe) static let sourceData = allocate(UnsafePointer<Float>?.none, maxSources)
    nonisolated(unsafe) static let sourceChannels = allocate(1, maxSources)

    // Processing state (audio thread only).
    nonisolated(unsafe) private static var currentDuck: Float = 1
    nonisolated(unsafe) private static var holdFrames = 0
    nonisolated(unsafe) private static var levelerGain: Float = 1
    nonisolated(unsafe) private static let limiterGain = allocate(Float(1), 2)
    nonisolated(unsafe) private static let clarityScratch = allocate(Float(0), maxFrames)
    nonisolated(unsafe) private static let highPass = Biquad()
    nonisolated(unsafe) private static let presence = Biquad()
    nonisolated(unsafe) private static var renderRate: Double = 48000
    nonisolated(unsafe) private static let channelBase = allocate(UnsafeMutablePointer<Float>?.none, maxChannels)
    nonisolated(unsafe) private static let channelStride = allocate(1, maxChannels)
    /// Bass and treble for each source: low shelf left and right, then high shelf left and right.
    nonisolated(unsafe) private static let toneFilters = (0..<maxSources * 4).map { _ in Biquad(takenBetweenPasses: true) }
    nonisolated(unsafe) private static let toneEnabled = allocate(false, maxSources)
    nonisolated(unsafe) private static let toneScratch = allocate(Float(0), maxFrames * 2)

    private static func allocate<T>(_ value: T, _ count: Int) -> UnsafeMutablePointer<T> {
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: count)
        pointer.initialize(repeating: value, count: count)
        return pointer
    }

    // MARK: Main thread

    static var state = State() { didSet { recompute() } }
    /// Set by the Splitter: output channels of the main device. A mono device (AirPods in
    /// a call, a USB speaker) gets everything on its one channel instead of losing an ear.
    static var mainChannels = 2 { didSet { recompute() } }
    /// Set by the Splitter: the channels the main device plays stereo on, counted from 0.
    /// Usually the first two; an audio interface can be set to another pair.
    static var mainStereo: (left: Int, right: Int) = (0, 1) { didSet { recompute() } }
    /// Set by the Splitter: the same for the speech device, counted from its own first channel.
    static var speechStereo: (left: Int, right: Int) = (0, 1) { didSet { recompute() } }
    /// Set by the Splitter: one entry per tap, in tap order.
    static var sources: [Source] = [] { didSet { recompute() } }
    /// Set by the Splitter: the first output channel of the speech device when
    /// speech plays on its own device, otherwise nil.
    static var speechDeviceChannel: Int? { didSet { recompute() } }
    /// Set by the Splitter when it starts.
    static var sampleRate: Double = 48000 {
        didSet {
            renderRate = sampleRate
            highPass.setHighPass(frequency: 150, sampleRate: sampleRate)
            presence.setPeaking(frequency: 3000, gainDB: 6, q: 1, sampleRate: sampleRate)
            setHearing(left: hearingGains.left, right: hearingGains.right)
        }
    }

    private enum Ear { case left, right, both }

    /// Sets the hearing profile's boosts (dB per band, for each ear). Main thread only.
    static func setHearing(left: [Double], right: [Double]) {
        // Unchanged: keep the filters (and their state), so other settings changes don't click.
        if hearingGains.left == left && hearingGains.right == right && hearingRate == sampleRate { return }
        hearingGains = (left, right)
        hearingRate = sampleRate
        let bands = HearingProfile.frequencies.count
        let next = 1 - hearingBank
        // The filters reach into each other's bands, so each is set to less than its
        // band's boost: see HearingProfile.filters.
        let filters = [left, right].map { HearingProfile.filters(for: $0, sampleRate: sampleRate) }
        for pair in 0..<2 {
            for ear in 0..<2 {
                for (band, filter) in filters[ear].enumerated() {
                    hearingFilters[((next * 2 + pair) * 2 + ear) * bands + band]
                        .setPeaking(frequency: filter.frequency, gainDB: filter.gain, q: HearingProfile.q, sampleRate: sampleRate)
                }
            }
        }
        hearingBank = next
    }

    /// One sample through one ear's hearing filters (audio thread).
    @inline(__always)
    private static func hearing(_ sample: Float, bank: Int, pair: Int, ear: Int) -> Float {
        let bands = HearingProfile.frequencies.count
        let start = ((bank * 2 + pair) * 2 + ear) * bands
        var x = sample
        for band in 0..<bands { x = hearingFilters[start + band].process(x) }
        return x
    }

    private static func recompute() {
        let s = state
        let separateSpeech = speechDeviceChannel.map { $0 + 1 < maxChannels } == true && s.split != nil

        /// Routes a source to one ear or both, on the main device or at `base`.
        func place(_ ear: Ear, stereo: Bool, lean: Bool = false, base: Int = 0) -> [Int: Route] {
            switch ear {
            case .both:
                return stereo
                    ? [base: Route(fromLeft: 1), base + 1: Route(fromRight: 1)]
                    : [base: Route(fromLeft: 0.5, fromRight: 0.5), base + 1: Route(fromLeft: 0.5, fromRight: 0.5)]
            case .left, .right:
                let near = base + (ear == .left ? 0 : 1)
                let far = base + (ear == .left ? 1 : 0)
                guard lean else { return [near: Route(fromLeft: 0.5, fromRight: 0.5)] }
                // Keep the stereo image but push it toward its ear: that ear gets its
                // own channel in full, the other ear a little of its own.
                let own = ear == .left ? Route(fromLeft: 1) : Route(fromRight: 1)
                let other = ear == .left ? Route(fromRight: 0.3) : Route(fromLeft: 0.3)
                return [near: own, far: other]
            }
        }

        let speechEar: Ear = s.split.map { $0 == .left ? Ear.left : .right } ?? .both
        let othersEar: Ear = s.split.map { $0 == .left ? Ear.right : .left } ?? .both

        /// Where other sounds (and apps that follow them) go.
        func placeOthers() -> [Int: Route] {
            if s.split == nil || separateSpeech { return place(.both, stereo: true) }
            switch s.layout {
            case .opposite, .speechBoth: return place(othersEar, stereo: false, lean: s.stereoOthers)
            case .othersBoth: return place(.both, stereo: s.stereoOthers)
            }
        }

        var table = [Route](repeating: Route(), count: maxSources * maxChannels)
        var speechFlags = [Bool](repeating: false, count: maxSources)
        var toneFlags = [Bool](repeating: false, count: maxSources)
        // Quiet Everything leaves VoiceOver to be heard. With no speech source (VoiceOver
        // off, or starting again: see `Splitter.build`) VoiceOver's first words arrive
        // among the other sounds, so nothing is quieted until it has its own source.
        let othersGain = s.quietAll && sources.contains(.speech) ? 0 : s.othersGain

        for (index, source) in sources.prefix(maxSources).enumerated() {
            var placement: [Int: Route]
            var gain: Float
            /// Routed to speech's own device, not the main one.
            var onSpeechDevice = false
            switch source {
            case .speech:
                speechFlags[index] = true
                gain = s.speechMuted ? 0 : s.speechGain
                if separateSpeech, let base = speechDeviceChannel {
                    placement = place(.both, stereo: false, base: base)
                    onSpeechDevice = true
                } else if s.split == nil || s.layout == .speechBoth {
                    placement = place(.both, stereo: false)
                } else {
                    placement = place(speechEar, stereo: false)
                }
            case .others:
                placement = placeOthers()
                gain = othersGain
            case .calls:
                placement = place(.both, stereo: true)
                gain = othersGain
            case .callsWithSpeech:
                if separateSpeech, let base = speechDeviceChannel {
                    placement = place(.both, stereo: false, base: base)
                    onSpeechDevice = true
                } else if s.split == nil || s.layout == .speechBoth {
                    placement = place(.both, stereo: true)
                } else {
                    placement = place(speechEar, stereo: false)
                }
                gain = s.quietAll ? 1 : s.speechGain
            case .app(let bundleID):
                let rule = s.appRules.first { $0.bundleID == bundleID } ?? AppRule(name: "", bundleID: bundleID)
                switch rule.ear {
                case .follow: placement = placeOthers()
                case .left: placement = place(.left, stereo: false)
                case .right: placement = place(.right, stereo: false)
                case .both: placement = place(.both, stereo: true)
                case .position: placement = pan(rule.position)
                }
                gain = rule.muted ? 0 : othersGain * powf(10, Float(rule.volume) / 20)
                if rule.bass != 0 || rule.treble != 0 {
                    toneFlags[index] = true
                    for side in 0..<2 {
                        toneFilters[index * 4 + side].setLowShelf(frequency: 250, gainDB: Double(rule.bass), sampleRate: sampleRate)
                        toneFilters[index * 4 + 2 + side].setHighShelf(frequency: 4000, gainDB: Double(rule.treble), sampleRate: sampleRate)
                    }
                }
            }
            if mainChannels == 1 && !onSpeechDevice {
                // One speaker: both ears' routes play on it, at the level of one.
                // (Channel 1 may then be speech's own device, which this leaves alone.)
                let left = placement[0], right = placement[1]
                if let left, let right {
                    placement[0] = Route(fromLeft: (left.fromLeft + right.fromLeft) / 2, fromRight: (left.fromRight + right.fromRight) / 2)
                } else if let right {
                    placement[0] = right
                }
                placement[1] = nil
            }
            for (channel, route) in placement {
                // A placement is in ears: the left one is the device's first channel, the
                // right one the next. The device may play stereo on another pair.
                let target: Int
                if onSpeechDevice, let base = speechDeviceChannel {
                    target = base + (channel == base ? speechStereo.left : speechStereo.right)
                } else {
                    target = channel == 0 ? mainStereo.left : mainStereo.right
                }
                guard target < maxChannels else { continue }
                table[index * maxChannels + target] = Route(fromLeft: route.fromLeft * gain,
                                                            fromRight: route.fromRight * gain)
            }
        }

        for i in 0..<table.count { routes[i] = table[i] }
        for i in 0..<maxSources { isSpeech[i] = speechFlags[i]; toneEnabled[i] = toneFlags[i] }
        pairs[0] = mainStereo.left
        pairsRight[0] = mainStereo.right
        pairs[1] = (speechDeviceChannel ?? 0) + speechStereo.left
        pairsRight[1] = (speechDeviceChannel ?? 0) + speechStereo.right
        pairIsMono[0] = mainChannels == 1
        pairIsMono[1] = false
        pairCount = speechDeviceChannel == nil ? 1 : 2
        routedSources = min(sources.count, maxSources)
    }

    /// A mono mix placed between the ears with equal loudness at every position:
    /// -100 is fully left, 100 fully right. Fully left matches the left-ear choice.
    static func pan(_ position: Int) -> [Int: Route] {
        let angle = Float(max(-100, min(100, position)) + 100) / 200 * .pi / 2
        let left = cosf(angle), right = sinf(angle)
        return [0: Route(fromLeft: 0.5 * left, fromRight: 0.5 * left), 1: Route(fromLeft: 0.5 * right, fromRight: 0.5 * right)]
    }

    /// The current route from one source to one output channel (for tests).
    static func route(source: Int, channel: Int) -> Route {
        routes[source * maxChannels + channel]
    }

    /// Positive balance makes speech louder than other sounds, negative the reverse.
    /// The quieter side is attenuated and the louder side stays at full volume, so nothing clips.
    static func gains(balance: Int) -> (speech: Float, others: Float) {
        let db = Float(balance)
        return (db < 0 ? powf(10, db / 20) : 1, db > 0 ? powf(10, -db / 20) : 1)
    }

    // MARK: Real time

    /// The hard safety clamp: never louder than full scale, and never something that isn't
    /// a number (which `max` and `min` would have turned into full scale).
    @inline(__always) static func safe(_ sample: Float) -> Float {
        sample.isFinite ? max(-1, min(1, sample)) : 0
    }

    /// Mixes one buffer from `sourceData` (filled for `count` sources) into `output`.
    static func render(count: Int, tapFrames: Int, output: UnsafeMutableAudioBufferListPointer) {
        var frames = min(tapFrames, maxFrames)
        let sources = min(count, routedSources)

        // Map every output channel to its memory, interleaved or not, and clear it.
        var totalChannels = 0
        var outputFrames = Int.max
        for buffer in output {
            guard let data = buffer.mData else { continue }
            let channels = max(Int(buffer.mNumberChannels), 1)
            let samples = data.assumingMemoryBound(to: Float.self)
            let bufferFrames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            outputFrames = min(outputFrames, bufferFrames)
            for i in 0..<(bufferFrames * channels) { samples[i] = 0 }
            for c in 0..<channels where totalChannels < maxChannels {
                channelBase[totalChannels] = samples + c
                channelStride[totalChannels] = channels
                totalChannels += 1
            }
        }
        // Never write past the end of the smallest output buffer.
        frames = min(frames, outputFrames == .max ? 0 : outputFrames)
        guard frames > 0 else { return }

        // Speech: detect it (for ducking) and apply the clarity boost.
        var peak: Float = 0
        var clarityFor = -1
        for s in 0..<sources where isSpeech[s] {
            guard let data = sourceData[s] else { continue }
            let stride = sourceChannels[s]
            for f in 0..<frames { peak = max(peak, abs(data[f * stride])) }
            if clarityEnabled && clarityFor < 0 {
                clarityFor = s
                for f in 0..<frames { clarityScratch[f] = presence.process(highPass.process(data[f * stride])) }
            }
        }

        // Ducking: lower other sounds while speech plays, hold briefly after it stops.
        if peak > 0.002 {
            holdFrames = Int(renderRate * 0.4)
            speechActivity = true
        } else {
            holdFrames = max(0, holdFrames - frames)
        }
        let duckTarget: Float = duckingEnabled && holdFrames > 0 ? duckGain : 1
        let duckStart = currentDuck
        currentDuck = smooth(currentDuck, toward: duckTarget, frames: frames,
                             seconds: duckTarget < currentDuck ? 0.05 : 0.3)

        // Leveler: turn loud other sounds down (3:1 above -26 dBFS), recover slowly.
        let levelStart = levelerGain
        if levelerEnabled {
            var sum: Float = 0
            var count = 0
            for s in 0..<sources where !isSpeech[s] {
                guard let data = sourceData[s] else { continue }
                let stride = sourceChannels[s]
                for f in 0..<frames { let x = data[f * stride]; sum += x * x }
                count += frames
            }
            let level = 10 * log10f(max(sum / Float(max(count, 1)), 1e-10))
            let threshold: Float = -26
            let target = level > threshold ? powf(10, -(level - threshold) * (2.0 / 3.0) / 20) : 1
            levelerGain = smooth(levelerGain, toward: target, frames: frames,
                                 seconds: target < levelerGain ? 0.2 : 1.5)
        } else {
            levelerGain = 1
        }
        let levelEnd = levelerGain
        let duckEnd = currentDuck

        // Mix.
        for s in 0..<sources {
            guard var data = sourceData[s] else { continue }
            var stride = sourceChannels[s]
            let speech = isSpeech[s]
            if toneEnabled[s] {
                // Bass and treble, into a stereo copy.
                for f in 0..<frames {
                    let left = data[f * stride], right = stride > 1 ? data[f * stride + 1] : left
                    if f == 0 { for filter in 0..<4 { toneFilters[s * 4 + filter].takeWaiting() } }
                    toneScratch[f * 2] = toneFilters[s * 4 + 2].process(toneFilters[s * 4].process(left))
                    toneScratch[f * 2 + 1] = toneFilters[s * 4 + 3].process(toneFilters[s * 4 + 1].process(right))
                }
                data = UnsafePointer(toneScratch)
                stride = 2
            }
            for channel in 0..<totalChannels {
                let route = routes[s * maxChannels + channel]
                guard route.fromLeft != 0 || route.fromRight != 0, let out = channelBase[channel] else { continue }
                let outStride = channelStride[channel]
                for f in 0..<frames {
                    let left = s == clarityFor ? clarityScratch[f] : data[f * stride]
                    let right = stride > 1 ? data[f * stride + 1] : left
                    var sample = route.fromLeft * left + route.fromRight * right
                    if !speech {
                        let t = Float(f) / Float(frames)
                        sample *= (duckStart + (duckEnd - duckStart) * t) * (levelStart + (levelEnd - levelStart) * t)
                    }
                    out[f * outStride] += sample
                }
            }
        }

        // Per ear pair: one-ear mix, ear balance, volume limit, and a hard safety clamp.
        let release = 1 - expf(-1 / Float(renderRate * 0.15))
        let hearingOn = hearingEnabled, bank = hearingBank
        for p in 0..<pairCount {
            let l = pairs[p], r = pairsRight[p]
            if pairIsMono[p] || r >= totalChannels, l < totalChannels, let mono = channelBase[l] {
                // A one-channel device: still apply the volume limit and the safety clamp.
                let stride = channelStride[l]
                var gain = limiterGain[p]
                for f in 0..<frames {
                    var a = mono[f * stride] * max(earGainLeft, earGainRight)
                    if hearingOn { a = hearing(a, bank: bank, pair: p, ear: 0) }
                    if limiterEnabled {
                        let target = abs(a) > limiterCeiling ? limiterCeiling / abs(a) : 1
                        gain = min(target, gain + (1 - gain) * release)
                        a *= gain
                    }
                    mono[f * stride] = Mixer.safe(a)
                }
                limiterGain[p] = gain
                continue
            }
            guard r < totalChannels, let left = channelBase[l], let right = channelBase[r] else { continue }
            let ls = channelStride[l], rs = channelStride[r]
            var gain = limiterGain[p]
            for f in 0..<frames {
                var a = left[f * ls], b = right[f * rs]
                if oneEar >= 0 {
                    let mono = (a + b) * 0.7
                    a = oneEar == 0 ? mono : 0
                    b = oneEar == 1 ? mono : 0
                }
                a *= earGainLeft
                b *= earGainRight
                if hearingOn {
                    a = hearing(a, bank: bank, pair: p, ear: 0)
                    b = hearing(b, bank: bank, pair: p, ear: 1)
                }
                if limiterEnabled {
                    let level = max(abs(a), abs(b))
                    let target = level > limiterCeiling ? limiterCeiling / level : 1
                    gain = min(target, gain + (1 - gain) * release)
                    a *= gain
                    b *= gain
                }
                left[f * ls] = Mixer.safe(a)
                right[f * rs] = Mixer.safe(b)
            }
            limiterGain[p] = gain
        }
    }

    /// Moves `value` toward `target` over roughly `seconds`, for one buffer of `frames`.
    private static func smooth(_ value: Float, toward target: Float, frames: Int, seconds: Double) -> Float {
        value + (target - value) * min(1, Float(Double(frames) / (renderRate * seconds)))
    }
}

/// A standard second-order filter (RBJ audio EQ cookbook).
final class Biquad {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    struct Coefficients: Equatable {
        var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    }

    /// For a filter whose settings change while it is playing (an app's bass and treble).
    /// Its five numbers were stored one at a time under the running filter, so for a few
    /// samples it ran with a mixed set and could click. With this, new numbers wait, and
    /// the sound thread takes all five together at the start of a pass (`takeWaiting`).
    /// The lock is only ever tried on the sound thread, never waited for.
    private let lock: OSAllocatedUnfairLock<Void>?
    private var waiting: Coefficients?
    private var hasWaiting = false
    /// What was last asked for (main thread): asking for the same again changes nothing.
    private var asked: Coefficients?

    init(takenBetweenPasses: Bool = false) {
        lock = takenBetweenPasses ? OSAllocatedUnfairLock() : nil
    }

    /// On the sound thread, at the start of a pass: takes new coefficients if any wait.
    func takeWaiting() {
        guard hasWaiting, let lock, lock.lockIfAvailable() else { return }
        let taken = waiting
        waiting = nil
        hasWaiting = false
        lock.unlock()
        guard let taken else { return }
        b0 = taken.b0; b1 = taken.b1; b2 = taken.b2; a1 = taken.a1; a2 = taken.a2
    }

    func setHighPass(frequency: Double, sampleRate: Double, q: Double = 0.707) {
        let w = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha
        set(b0: (1 + cos(w)) / 2 / a0, b1: -(1 + cos(w)) / a0, b2: (1 + cos(w)) / 2 / a0,
            a1: -2 * cos(w) / a0, a2: (1 - alpha) / a0)
    }

    func setPeaking(frequency: Double, gainDB: Double, q: Double, sampleRate: Double) {
        let a = pow(10, gainDB / 40)
        let w = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha / a
        set(b0: (1 + alpha * a) / a0, b1: -2 * cos(w) / a0, b2: (1 - alpha * a) / a0,
            a1: -2 * cos(w) / a0, a2: (1 - alpha / a) / a0)
    }

    func setLowShelf(frequency: Double, gainDB: Double, sampleRate: Double) {
        let (a, cosw, beta) = shelf(frequency, gainDB, sampleRate)
        let a0 = (a + 1) + (a - 1) * cosw + beta
        set(b0: a * ((a + 1) - (a - 1) * cosw + beta) / a0, b1: 2 * a * ((a - 1) - (a + 1) * cosw) / a0,
            b2: a * ((a + 1) - (a - 1) * cosw - beta) / a0,
            a1: -2 * ((a - 1) + (a + 1) * cosw) / a0, a2: ((a + 1) + (a - 1) * cosw - beta) / a0)
    }

    func setHighShelf(frequency: Double, gainDB: Double, sampleRate: Double) {
        let (a, cosw, beta) = shelf(frequency, gainDB, sampleRate)
        let a0 = (a + 1) - (a - 1) * cosw + beta
        set(b0: a * ((a + 1) + (a - 1) * cosw + beta) / a0, b1: -2 * a * ((a - 1) + (a + 1) * cosw) / a0,
            b2: a * ((a + 1) + (a - 1) * cosw - beta) / a0,
            a1: 2 * ((a - 1) - (a + 1) * cosw) / a0, a2: ((a + 1) - (a - 1) * cosw - beta) / a0)
    }

    /// Shared terms of the shelf filters, with a slope of 1.
    private func shelf(_ frequency: Double, _ gainDB: Double, _ sampleRate: Double) -> (Double, Double, Double) {
        let a = pow(10, gainDB / 40)
        let w = 2 * Double.pi * frequency / sampleRate
        return (a, cos(w), 2 * sqrt(a) * sin(w) / 2 * sqrt(2))
    }

    private func set(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        guard let lock else {
            self.b0 = Float(b0); self.b1 = Float(b1); self.b2 = Float(b2); self.a1 = Float(a1); self.a2 = Float(a2)
            return
        }
        let new = Coefficients(b0: Float(b0), b1: Float(b1), b2: Float(b2), a1: Float(a1), a2: Float(a2))
        guard new != asked else { return }
        asked = new
        lock.lock()
        waiting = new
        hasWaiting = true
        lock.unlock()
    }

    func process(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        // A filter remembers its last samples. One that isn't a number (from any app's sound)
        // would stay in that memory and turn everything after it, VoiceOver included, into a
        // pop and then silence until the app was restarted: forget it and start clean.
        guard y.isFinite else {
            x1 = 0; x2 = 0; y1 = 0; y2 = 0
            return 0
        }
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}
