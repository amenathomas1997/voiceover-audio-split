// HubSound.swift — one-ear mode, ear balance and the hearing profile for what the
// Audio Hub plays.
//
// The hub plays through this app, and the app's own sound never passes through the
// mixer (an app that captured itself would be heard twice). So a stereo station played
// with "Everything in the left ear" on kept its right half in the right ear, where
// someone who hears with one ear loses it, and the ear balance and the hearing profile
// did nothing to it.
//
// The player lets a small piece of code look at its sound on the way out (a processing
// tap). The shaper below is that code: the same steps as the end of the mixer's pass,
// with the same filters. Two limits, which the hub's window says when they apply:
//   * A track in mono stays the same in both ears: the tap can't make two channels of
//     one. Nothing is lost that way. The hearing profile then uses, for each band, the
//     smaller of the two ears' boosts, so the better ear is never over-boosted.
//   * A station sent in pieces (HLS) gives the player no sound track to take hold of,
//     and plays as it is sent.

import AVFoundation
import MediaToolbox
import os

/// What is asked of the hub's sound: plain values, worked out from the settings.
struct HubSoundSettings: Equatable {
    /// -1 off, 0 everything in the left ear, 1 everything in the right ear.
    var oneEar = -1
    var gainLeft: Float = 1
    var gainRight: Float = 1
    var hearingOn = false
    /// The hearing profile's boost in dB for each of HearingProfile.frequencies.
    var boostsLeft = Array(repeating: 0.0, count: HearingProfile.frequencies.count)
    var boostsRight = Array(repeating: 0.0, count: HearingProfile.frequencies.count)

    init() {}

    /// The same sums as the Controller makes for the mixer.
    init(oneEar: OneEar, earBalance: Int, hearingOn: Bool, lossesLeft: [Double], lossesRight: [Double]) {
        self.oneEar = switch oneEar { case .off: -1; case .left: 0; case .right: 1 }
        let ear = Float(earBalance)
        gainLeft = ear > 0 ? powf(10, -ear / 20) : 1
        gainRight = ear < 0 ? powf(10, ear / 20) : 1
        self.hearingOn = hearingOn
        boostsLeft = HearingProfile.gains(for: lossesLeft)
        boostsRight = HearingProfile.gains(for: lossesRight)
    }

    var boosts: Bool { hearingOn && (boostsLeft + boostsRight).contains { $0 > 0 } }
    /// Whether the two ears are asked to differ (what a mono track can't do).
    var movesBetweenEars: Bool { oneEar >= 0 || gainLeft != 1 || gainRight != 1 }
    /// Whether anything is asked at all: with nothing asked, the player is left alone.
    var changesSound: Bool { movesBetweenEars || boosts }

    /// For a mono track: for each band the smaller of the two ears' boosts.
    var boostsForBoth: [Double] {
        zip(boostsLeft, boostsRight).map { min($0, $1) }
    }
}

/// Where the hub's sound stands against what was asked, for the line in its window.
enum HubSoundState: Equatable {
    /// Nothing asked, or not looked at yet.
    case untouched
    /// The shaper is on the sound, which has this many channels: what the player handed
    /// over, not what the track's description says (a station can describe a mono core
    /// and play in stereo). 0 until the first sound has come through.
    case shaped(channels: Int)
    /// The player gave no sound track to take hold of.
    case outOfReach

    /// What the window says, nil when the settings reach the sound in full.
    func note(for settings: HubSoundSettings) -> String? {
        guard settings.changesSound else { return nil }
        switch self {
        case .untouched: return nil
        case .outOfReach:
            return String(localized: "One-ear mode, ear balance and the hearing profile can't reach this one. It plays as it is sent.")
        case .shaped(let channels):
            guard channels == 1, settings.movesBetweenEars else { return nil }
            return String(localized: "This one is in mono: it plays the same in both ears, so one-ear mode and ear balance do nothing to it.")
        }
    }
}

/// Changes the sound of one player item on its way out. Its settings are written on the
/// main thread and read on the sound thread, plain numbers each read once a pass, as
/// the mixer's are.
final class HubSoundShaper: @unchecked Sendable {
    private var oneEar = -1
    private var gainLeft: Float = 1
    private var gainRight: Float = 1
    private var hearingOn = false

    /// One chain of filters for each ear, and one for a mono track. New numbers wait in
    /// each filter and are taken together at the start of a pass.
    private let left = HearingProfile.frequencies.map { _ in Biquad(takenBetweenPasses: true) }
    private let right = HearingProfile.frequencies.map { _ in Biquad(takenBetweenPasses: true) }
    private let both = HearingProfile.frequencies.map { _ in Biquad(takenBetweenPasses: true) }

    /// The track's sample rate is only known once the player is about to play, and the
    /// boosts can change while it plays: whoever comes second sets the filters.
    private struct Plan {
        var rate = 0.0
        var left: [Double] = []
        var right: [Double] = []
        var forBoth: [Double] = []
    }
    private let plan = OSAllocatedUnfairLock(initialState: Plan())

    // The sound's form, set before the first pass.
    private(set) var channels = 0
    private var interleaved = false
    private var isFloat = false

    // The limiter (sound thread): how far the sound is turned down now, and how fast it
    // is let back up (over about 150 milliseconds, as in the mixer).
    private var limiterGain: Float = 1
    private var limiterRelease: Float = 1 - expf(-1 / Float(44_100 * 0.15))

    /// How many passes of sound this has worked on (written on the sound thread). Some
    /// streams name a sound track and then play past the tap: the hub looks at this
    /// while it plays, and says so when it stays at nothing.
    private(set) var passes = 0

    /// What one look says about whether the sound comes through the shaper: true once a
    /// pass was worked on; false when the player was playing and moved on by three to
    /// eight seconds since the last look without one; nil when it is too early to say
    /// (paused, still loading, or the listener skipped forward or back).
    static func reached(passes: Int, playing: Bool, moved: Double) -> Bool? {
        if passes > 0 { return true }
        return playing && moved.isFinite && moved >= 3 && moved <= 8 ? false : nil
    }

    /// The mixer's limiter with full scale as its ceiling. A peak that would be cut off
    /// (both halves of loud music added into one ear, a boosted band) is turned down at
    /// once and let back up over a moment; cut off, it crackles. Sound within full scale
    /// passes untouched, to the last bit.
    @inline(__always)
    static func limited(_ level: Float, gain: Float, release: Float) -> Float {
        guard level.isFinite else { return gain }
        let target = level > 1 ? 1 / level : 1
        return min(target, gain + (1 - gain) * release)
    }

    /// Main thread: what is asked now.
    func apply(_ settings: HubSoundSettings) {
        oneEar = settings.oneEar
        gainLeft = settings.gainLeft
        gainRight = settings.gainRight
        hearingOn = settings.boosts
        let filters = (left, right, both)
        plan.withLock { plan in
            plan.left = settings.boostsLeft
            plan.right = settings.boostsRight
            plan.forBoth = settings.boostsForBoth
            Self.set(filters, to: plan)
        }
    }

    /// Before the first pass: the form of the sound that will come.
    func prepare(_ format: AudioStreamBasicDescription) {
        channels = Int(format.mChannelsPerFrame)
        interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        isFloat = format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
            && format.mBitsPerChannel == 32
        let filters = (left, right, both)
        if format.mSampleRate > 0 { limiterRelease = 1 - expf(-1 / Float(format.mSampleRate * 0.15)) }
        plan.withLock { plan in
            plan.rate = format.mSampleRate
            Self.set(filters, to: plan)
        }
    }

    private static func set(_ filters: (left: [Biquad], right: [Biquad], both: [Biquad]), to plan: Plan) {
        guard plan.rate > 0 else { return }
        for (chain, boosts) in [(filters.left, plan.left), (filters.right, plan.right), (filters.both, plan.forBoth)] {
            for (filter, wanted) in zip(chain, HearingProfile.filters(for: boosts, sampleRate: plan.rate)) {
                filter.setPeaking(frequency: wanted.frequency, gainDB: wanted.gain, q: HearingProfile.q, sampleRate: plan.rate)
            }
        }
    }

    /// Sound thread: one pass over the player's buffers, changed where they lie. Sound in
    /// a form this doesn't know (not 32-bit floating point, or more than two channels) is
    /// left as it is.
    func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard isFloat, frames > 0, let first = buffers.first, let data = first.mData else { return }
        for filter in left { filter.takeWaiting() }
        for filter in right { filter.takeWaiting() }
        for filter in both { filter.takeWaiting() }
        let size = MemoryLayout<Float>.size
        let base = data.assumingMemoryBound(to: Float.self)
        if channels == 1 {
            mono(base, frames: min(frames, Int(first.mDataByteSize) / size))
        } else if channels == 2, interleaved {
            stereo(base, base + 1, stride: 2, frames: min(frames, Int(first.mDataByteSize) / (2 * size)))
        } else if channels == 2, buffers.count >= 2, let other = buffers[1].mData {
            let held = min(Int(first.mDataByteSize), Int(buffers[1].mDataByteSize)) / size
            stereo(base, other.assumingMemoryBound(to: Float.self), stride: 1, frames: min(frames, held))
        } else {
            return
        }
        passes &+= 1
    }

    /// The end of the mixer's pass: everything into one ear if asked, the ear balance,
    /// each ear's hearing filters, the limiter, and never more than full scale.
    private func stereo(_ a: UnsafeMutablePointer<Float>, _ b: UnsafeMutablePointer<Float>, stride: Int, frames: Int) {
        let ear = oneEar, gainLeft = gainLeft, gainRight = gainRight, hearing = hearingOn
        let release = limiterRelease
        var gain = limiterGain
        defer { limiterGain = gain }
        for frame in 0..<frames {
            var l = a[frame * stride], r = b[frame * stride]
            if ear >= 0 {
                let mono = (l + r) * 0.7
                l = ear == 0 ? mono : 0
                r = ear == 1 ? mono : 0
            }
            l *= gainLeft
            r *= gainRight
            if hearing {
                for filter in left { l = filter.process(l) }
                for filter in right { r = filter.process(r) }
            }
            gain = Self.limited(max(abs(l), abs(r)), gain: gain, release: release)
            l *= gain
            r *= gain
            a[frame * stride] = Mixer.safe(l)
            b[frame * stride] = Mixer.safe(r)
        }
    }

    private func mono(_ a: UnsafeMutablePointer<Float>, frames: Int) {
        guard hearingOn else { return }
        let release = limiterRelease
        var gain = limiterGain
        defer { limiterGain = gain }
        for frame in 0..<frames {
            var x = a[frame]
            for filter in both { x = filter.process(x) }
            gain = Self.limited(abs(x), gain: gain, release: release)
            x *= gain
            a[frame] = Mixer.safe(x)
        }
    }

    // MARK: On a player item

    enum TrackLookup {
        case found(AVAssetTrack)
        /// It loaded, and has no sound track to give (a station sent in pieces).
        case none
        /// It could not be loaded: there may be nothing to play at all, which the player
        /// says itself.
        case failed
    }

    /// The sound track of what is to be played.
    static func soundTrack(of asset: AVAsset) async -> TrackLookup {
        do {
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return .none }
            return .found(track)
        } catch {
            return .failed
        }
    }

    /// A mix for a player item or a file reader that sends the track's sound through
    /// this shaper; nil if the system refuses the tap.
    func mix(for track: AVAssetTrack) -> AVAudioMix? {
        guard let tap = makeTap() else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }

    private func makeTap() -> MTAudioProcessingTap? {
        // The tap keeps the shaper alive until it is finished with (`finalize`).
        let held = Unmanaged.passRetained(self)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: held.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<HubSoundShaper>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                Unmanaged<HubSoundShaper>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: { _ in },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else {
                    framesOut.pointee = 0
                    return
                }
                Unmanaged<HubSoundShaper>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    .process(UnsafeMutableAudioBufferListPointer(buffers), frames: framesOut.pointee)
            })
        // (Written so that it builds whether the system hands the tap back held or not:
        // that differs between versions of Xcode.)
        let made = Self.made { MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, $0) }
        guard let tap = Self.tap(from: made) else {
            held.release()
            return nil
        }
        return tap
    }

    private static func made<Made>(_ create: (UnsafeMutablePointer<Made?>) -> OSStatus) -> Made? {
        var out: Made?
        return create(&out) == noErr ? out : nil
    }

    private static func tap(from made: Unmanaged<MTAudioProcessingTap>?) -> MTAudioProcessingTap? { made?.takeRetainedValue() }
    private static func tap(from made: MTAudioProcessingTap?) -> MTAudioProcessingTap? { made }
}
