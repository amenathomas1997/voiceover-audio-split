import AVFoundation
import XCTest
@testable import VoiceOverAudioSplit

/// One-ear mode, ear balance and the hearing profile for what the Audio Hub plays. The
/// audit of 9 December 2026 found that none of the three reached the hub's own sound: a
/// stereo station kept its right half in the right ear with "Everything in the left ear"
/// on. Nothing here makes a sound: buffers are worked on in memory, and one file is read
/// through the same tap the player uses, without a player.
final class HubSoundTests: XCTestCase {
    private let rate = 44_100.0

    private func format(channels: UInt32, interleaved: Bool, float: Bool = true) -> AudioStreamBasicDescription {
        var flags: AudioFormatFlags = float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger
        if !interleaved { flags |= kAudioFormatFlagIsNonInterleaved }
        let bytes: UInt32 = float ? 4 : 2
        return AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags,
                                           mBytesPerPacket: bytes * (interleaved ? channels : 1), mFramesPerPacket: 1,
                                           mBytesPerFrame: bytes * (interleaved ? channels : 1), mChannelsPerFrame: channels,
                                           mBitsPerChannel: bytes * 8, mReserved: 0)
    }

    /// Two channels, each in its own buffer (the form the player hands over), through the shaper.
    private func shaped(_ settings: HubSoundSettings, left: [Float], right: [Float]) -> (left: [Float], right: [Float]) {
        let shaper = HubSoundShaper()
        shaper.apply(settings)
        shaper.prepare(format(channels: 2, interleaved: false))
        var left = left, right = right
        let frames = left.count
        left.withUnsafeMutableBytes { l in
            right.withUnsafeMutableBytes { r in
                let list = AudioBufferList.allocate(maximumBuffers: 2)
                defer { free(list.unsafeMutablePointer) }
                list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(l.count), mData: l.baseAddress)
                list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(r.count), mData: r.baseAddress)
                shaper.process(list, frames: frames)
            }
        }
        return (left, right)
    }

    /// One channel, or two side by side, in one buffer.
    private func shapedInOne(_ settings: HubSoundSettings, _ samples: [Float], channels: UInt32, float: Bool = true) -> [Float] {
        let shaper = HubSoundShaper()
        shaper.apply(settings)
        shaper.prepare(format(channels: channels, interleaved: true, float: float))
        var samples = samples
        let frames = samples.count / Int(channels)
        samples.withUnsafeMutableBytes { bytes in
            let list = AudioBufferList.allocate(maximumBuffers: 1)
            defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: channels, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            shaper.process(list, frames: frames)
        }
        return samples
    }

    private func tone(_ frequency: Double, level: Float, seconds: Double = 0.5) -> [Float] {
        (0..<Int(rate * seconds)).map { level * Float(sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }

    private func loudness(_ samples: [Float]) -> Double {
        let later = samples.dropFirst(samples.count / 4)
        return sqrt(later.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(later.count))
    }

    // MARK: What is asked

    /// The same sums as the mixer gets, and nothing asked when the settings are at rest:
    /// the player is then left alone.
    func testSettingsAreWorkedOutAsForTheMixer() {
        let rest = HubSoundSettings(oneEar: .off, earBalance: 0, hearingOn: false, lossesLeft: [], lossesRight: [])
        XCTAssertFalse(rest.changesSound)
        XCTAssertEqual(rest, HubSoundSettings())

        let right = HubSoundSettings(oneEar: .right, earBalance: 0, hearingOn: false, lossesLeft: [], lossesRight: [])
        XCTAssertEqual(right.oneEar, 1)
        XCTAssertTrue(right.changesSound)
        XCTAssertTrue(right.movesBetweenEars)

        // The balance turns one ear down, never the other up.
        let towardLeft = HubSoundSettings(oneEar: .off, earBalance: -6, hearingOn: false, lossesLeft: [], lossesRight: [])
        XCTAssertEqual(towardLeft.gainLeft, 1)
        XCTAssertEqual(towardLeft.gainRight, powf(10, -6 / 20), accuracy: 0.0001)
        let towardRight = HubSoundSettings(oneEar: .off, earBalance: 6, hearingOn: false, lossesLeft: [], lossesRight: [])
        XCTAssertEqual(towardRight.gainRight, 1)
        XCTAssertEqual(towardRight.gainLeft, powf(10, -6 / 20), accuracy: 0.0001)

        // A profile with nothing to boost asks nothing; one that is off asks nothing.
        let normal = HubSoundSettings(oneEar: .off, earBalance: 0, hearingOn: true,
                                      lossesLeft: [10, 10, 10, 10, 10, 10], lossesRight: [0, 0, 0, 0, 0, 0])
        XCTAssertFalse(normal.changesSound)
        let off = HubSoundSettings(oneEar: .off, earBalance: 0, hearingOn: false,
                                   lossesLeft: [60, 60, 60, 60, 60, 60], lossesRight: [0, 0, 0, 0, 0, 0])
        XCTAssertFalse(off.changesSound)
        let loss = HubSoundSettings(oneEar: .off, earBalance: 0, hearingOn: true,
                                    lossesLeft: [20, 20, 60, 20, 20, 20], lossesRight: [20, 20, 40, 20, 20, 20])
        XCTAssertTrue(loss.changesSound)
        XCTAssertFalse(loss.movesBetweenEars)
        XCTAssertEqual(loss.boostsLeft, [0, 0, 20, 0, 0, 0])
        XCTAssertEqual(loss.boostsForBoth, [0, 0, 10, 0, 0, 0], "a mono track gets the smaller boost of the two ears")
    }

    // MARK: What is done to the sound

    /// A station in stereo with "Everything in the right ear": both halves are heard in
    /// the right ear and the left is silent. Before, the left half stayed in the left ear.
    func testAStereoStationGoesIntoOneEar() {
        var settings = HubSoundSettings()
        settings.oneEar = 1
        let out = shaped(settings, left: [0.5, -0.5, 0.2, 0], right: [0, 0, 0.2, 0.4])
        XCTAssertEqual(out.left, [0, 0, 0, 0])
        for (got, wanted) in zip(out.right, [Float](arrayLiteral: 0.35, -0.35, 0.28, 0.28)) {
            XCTAssertEqual(got, wanted, accuracy: 0.0001)
        }
        settings.oneEar = 0
        let other = shaped(settings, left: [0.5, 0], right: [0, 0.4])
        XCTAssertEqual(other.right, [0, 0])
        XCTAssertEqual(other.left[0], 0.35, accuracy: 0.0001)
        XCTAssertEqual(other.left[1], 0.28, accuracy: 0.0001)
    }

    func testTheEarBalanceTurnsOneEarDown() {
        var settings = HubSoundSettings()
        settings.gainLeft = 0.5
        let out = shaped(settings, left: [0.8, -0.4], right: [0.8, -0.4])
        XCTAssertEqual(out.left[0], 0.4, accuracy: 0.0001)
        XCTAssertEqual(out.left[1], -0.2, accuracy: 0.0001)
        XCTAssertEqual(out.right, [0.8, -0.4])
    }

    /// Two channels side by side in one buffer are the same two channels.
    func testChannelsSideBySideAreTakenApart() {
        var settings = HubSoundSettings()
        settings.oneEar = 0
        let out = shapedInOne(settings, [0.5, 0, 0, 0.4, 0.1, 0.1], channels: 2)
        XCTAssertEqual(out[0], 0.35, accuracy: 0.0001)
        XCTAssertEqual(out[2], 0.28, accuracy: 0.0001)
        XCTAssertEqual(out[4], 0.14, accuracy: 0.0001)
        XCTAssertEqual([out[1], out[3], out[5]], [0, 0, 0])
    }

    /// With nothing asked the sound comes out as it went in, to the last bit.
    func testNothingAskedChangesNothing() {
        let left = tone(440, level: 0.3, seconds: 0.05), right = tone(660, level: 0.2, seconds: 0.05)
        let out = shaped(HubSoundSettings(), left: left, right: right)
        XCTAssertEqual(out.left, left)
        XCTAssertEqual(out.right, right)
    }

    /// Nothing leaves louder than full scale, and what is not a number leaves as silence.
    func testTheSoundStaysWithinFullScale() {
        var settings = HubSoundSettings()
        settings.oneEar = 0
        let out = shaped(settings, left: [1, -1, .nan, .infinity], right: [1, -1, 0.5, 0])
        XCTAssertEqual(out.left[0], 1, accuracy: 0.0001)
        XCTAssertEqual(out.left[1], -1, accuracy: 0.0001)
        XCTAssertEqual(Array(out.left[2...]), [0, 0])
        XCTAssertEqual(out.right, [0, 0, 0, 0])
        XCTAssertTrue(out.left.allSatisfy { abs($0) <= 1 })
    }

    /// Loud music with both halves added into one ear would pass full scale. Cut off
    /// there it crackles: a 440 hertz tone that large would sit flat at the top for four
    /// tenths of the time. The limiter turns it down, so it only touches the top.
    func testLoudMusicInOneEarIsTurnedDownNotCutOff() {
        var settings = HubSoundSettings()
        settings.oneEar = 0
        let loud = tone(440, level: 0.9)
        let out = shaped(settings, left: loud, right: loud)
        XCTAssertTrue(out.left.allSatisfy { abs($0) <= 1 })
        let later = out.left.dropFirst(out.left.count / 4)
        let atTheTop = later.filter { abs($0) > 0.999 }.count
        XCTAssertLessThan(Double(atTheTop) / Double(later.count), 0.1, "flat at the top for a tenth of the time or more is clipping")
        XCTAssertGreaterThan(later.map { abs($0) }.max() ?? 0, 0.95, "and it is not turned down further than it must be")
        // A boosted band in a mono track is held the same way.
        var profile = HubSoundSettings()
        profile.hearingOn = true
        profile.boostsLeft = [0, 0, 20, 0, 0, 0]
        profile.boostsRight = [0, 0, 20, 0, 0, 0]
        let mono = shapedInOne(profile, tone(1000, level: 0.5), channels: 1)
        XCTAssertTrue(mono.allSatisfy { abs($0) <= 1 })
        let monoLater = mono.dropFirst(mono.count / 4)
        XCTAssertLessThan(Double(monoLater.filter { abs($0) > 0.999 }.count) / Double(monoLater.count), 0.1)

        // Sound within full scale is not touched by the limiter, and what is not a number
        // doesn't upset it.
        XCTAssertEqual(HubSoundShaper.limited(0.8, gain: 1, release: 0.001), 1)
        XCTAssertEqual(HubSoundShaper.limited(2, gain: 1, release: 0.001), 0.5)
        XCTAssertEqual(HubSoundShaper.limited(.nan, gain: 0.7, release: 0.001), 0.7)
        XCTAssertEqual(HubSoundShaper.limited(.infinity, gain: 0.7, release: 0.001), 0.7)
        XCTAssertGreaterThan(HubSoundShaper.limited(0.1, gain: 0.5, release: 0.001), 0.5, "it comes back up")
    }

    /// A mono track can't be moved to one ear by this (there is one channel, and it goes
    /// to both ears after this): it is left as it is, not turned down or emptied.
    func testAMonoTrackIsLeftWhereItIs() {
        var settings = HubSoundSettings()
        settings.oneEar = 1
        settings.gainLeft = 0.25
        let samples: [Float] = [0.5, -0.5, 0.25, 0]
        XCTAssertEqual(shapedInOne(settings, samples, channels: 1), samples)
    }

    /// Sound in a form this doesn't know is not touched: read as floating point, whole
    /// numbers would come out as noise.
    func testSoundInAnotherFormIsNotTouched() {
        var settings = HubSoundSettings()
        settings.oneEar = 1
        let samples: [Float] = [0.5, 0.1, -0.5, 0.2]
        XCTAssertEqual(shapedInOne(settings, samples, channels: 2, float: false), samples)
        // Six channels (a film's sound): left alone too.
        let six: [Float] = [0.1, 0.2, 0.3, 0.4, 0.5, 0.6]
        XCTAssertEqual(shapedInOne(settings, six, channels: 6), six)
    }

    /// The hearing profile lifts the band that is hard to hear, in the ear that has the
    /// loss, and leaves the other ear and the other bands close to where they were.
    func testTheHearingProfileLiftsItsBandInItsEar() {
        var settings = HubSoundSettings()
        settings.hearingOn = true
        settings.boostsLeft = [0, 0, 12, 0, 0, 0]
        settings.boostsRight = [0, 0, 0, 0, 0, 0]
        let middle = tone(1000, level: 0.1)
        let out = shaped(settings, left: middle, right: middle)
        let lift = 20 * log10(loudness(out.left) / loudness(middle))
        XCTAssertEqual(lift, 12, accuracy: 1.5, "1,000 hertz in the left ear, in decibels")
        XCTAssertEqual(20 * log10(loudness(out.right) / loudness(middle)), 0, accuracy: 0.1, "the right ear has no loss")

        let low = tone(250, level: 0.1)
        let lowOut = shaped(settings, left: low, right: low)
        XCTAssertEqual(20 * log10(loudness(lowOut.left) / loudness(low)), 0, accuracy: 2.5, "250 hertz is two bands away")
    }

    /// A mono track with the profile on gets the smaller boost of the two ears: the
    /// better ear, which hears the same sound, is not over-boosted.
    func testAMonoTrackGetsTheSmallerBoost() {
        var settings = HubSoundSettings()
        settings.hearingOn = true
        settings.boostsLeft = [0, 0, 18, 0, 0, 0]
        settings.boostsRight = [0, 0, 6, 0, 0, 0]
        let middle = tone(1000, level: 0.1)
        let out = shapedInOne(settings, middle, channels: 1)
        XCTAssertEqual(20 * log10(loudness(out) / loudness(middle)), 6, accuracy: 1.5)
    }

    /// A boost set after the sound was made ready, as when the profile is changed while
    /// something plays, is taken at the next pass.
    func testABoostSetWhilePlayingIsTaken() {
        let shaper = HubSoundShaper()
        shaper.prepare(format(channels: 1, interleaved: true))
        var settings = HubSoundSettings()
        settings.hearingOn = true
        settings.boostsLeft = [0, 0, 12, 0, 0, 0]
        settings.boostsRight = [0, 0, 12, 0, 0, 0]
        shaper.apply(settings)
        var samples = tone(1000, level: 0.1)
        let before = loudness(samples)
        samples.withUnsafeMutableBytes { bytes in
            let list = AudioBufferList.allocate(maximumBuffers: 1)
            defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            shaper.process(list, frames: bytes.count / 4)
        }
        XCTAssertEqual(20 * log10(loudness(samples) / before), 12, accuracy: 1.5)
    }

    // MARK: What the window says

    func testTheWindowSaysWhatCannotBeReached() {
        var oneEar = HubSoundSettings()
        oneEar.oneEar = 0
        var profile = HubSoundSettings()
        profile.hearingOn = true
        profile.boostsLeft = [0, 0, 12, 0, 0, 0]
        profile.boostsRight = [0, 0, 12, 0, 0, 0]

        // Until the first sound has come through, the channels are not known: nothing is
        // said from the track's own description, which can be wrong about them.
        XCTAssertNil(HubSoundState.shaped(channels: 0).note(for: oneEar))
        // In stereo, everything reaches it: nothing to say.
        XCTAssertNil(HubSoundState.shaped(channels: 2).note(for: oneEar))
        XCTAssertNil(HubSoundState.shaped(channels: 2).note(for: profile))
        // In mono the two ears can't differ, and that is said; the profile works in mono.
        XCTAssertNotNil(HubSoundState.shaped(channels: 1).note(for: oneEar))
        XCTAssertNil(HubSoundState.shaped(channels: 1).note(for: profile))
        // A station that gives no sound track: said for any of the three.
        XCTAssertNotNil(HubSoundState.outOfReach.note(for: oneEar))
        XCTAssertNotNil(HubSoundState.outOfReach.note(for: profile))
        XCTAssertNotEqual(HubSoundState.outOfReach.note(for: oneEar), HubSoundState.shaped(channels: 1).note(for: oneEar))
        // With nothing asked there is nothing to say, whatever is playing.
        XCTAssertNil(HubSoundState.outOfReach.note(for: HubSoundSettings()))
        XCTAssertNil(HubSoundState.untouched.note(for: oneEar))
    }

    /// With nothing playing, a change of these settings says nothing and shows nothing:
    /// the hub is not touched until something is played.
    func testAChangeWithNothingPlayingSaysNothing() {
        let hub = AudioHub.shared
        hub.stop()
        defer { hub.applySound(HubSoundSettings()) }
        let saidBefore = Announcer.lastText
        var settings = HubSoundSettings()
        settings.oneEar = 0
        hub.applySound(settings)
        XCTAssertNil(hub.soundNote)
        XCTAssertEqual(Announcer.lastText, saidBefore)
    }

    /// Some streams name a sound track and then play past the tap. The hub knows the
    /// sound is reached once a pass was worked on, knows it is not after two seconds of
    /// playing without one, and says nothing while it is too early (paused, loading).
    func testTheHubKnowsWhetherTheSoundCameThrough() {
        XCTAssertEqual(HubSoundShaper.reached(passes: 1, playing: false, moved: 0), true)
        XCTAssertEqual(HubSoundShaper.reached(passes: 400, playing: true, moved: 30), true)
        XCTAssertEqual(HubSoundShaper.reached(passes: 0, playing: true, moved: 5), false)
        // Too early to say: paused, still loading, or not a time at all.
        XCTAssertNil(HubSoundShaper.reached(passes: 0, playing: false, moved: 5))
        XCTAssertNil(HubSoundShaper.reached(passes: 0, playing: true, moved: 0.5))
        XCTAssertNil(HubSoundShaper.reached(passes: 0, playing: true, moved: .nan))
        // Forward 30 Seconds pressed before the first sound: the player's place moved, but
        // it has not played. Back 30 Seconds: the same. Neither says "out of reach".
        XCTAssertNil(HubSoundShaper.reached(passes: 0, playing: true, moved: 34))
        XCTAssertNil(HubSoundShaper.reached(passes: 0, playing: true, moved: -25))

        // A pass is counted when sound was worked on, and not when its form was unknown.
        let shaper = HubSoundShaper()
        shaper.prepare(format(channels: 2, interleaved: true))
        var samples: [Float] = [0.1, 0.2, 0.3, 0.4]
        samples.withUnsafeMutableBytes { bytes in
            let list = AudioBufferList.allocate(maximumBuffers: 1)
            defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            shaper.process(list, frames: 2)
        }
        XCTAssertEqual(shaper.passes, 1)
        let other = HubSoundShaper()
        other.prepare(format(channels: 2, interleaved: true, float: false))
        samples.withUnsafeMutableBytes { bytes in
            let list = AudioBufferList.allocate(maximumBuffers: 1)
            defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            other.process(list, frames: 2)
        }
        XCTAssertEqual(other.passes, 0)
    }

    // MARK: Through the player's own tap

    /// A stereo file read through the tap the player uses (by a file reader, so nothing
    /// is played): with "Everything in the right ear" the left channel comes out silent
    /// and the right carries both. This is the test that the tap is really called, with
    /// sound in the form the shaper expects.
    func testAFileReadThroughTheTapComesOutInOneEar() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hub-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeStereoFile(to: url, left: tone(440, level: 0.5), right: tone(440, level: 0))

        let asset = AVURLAsset(url: url)
        guard case .found(let track) = await HubSoundShaper.soundTrack(of: asset) else {
            return XCTFail("the file's sound track was not found")
        }

        var settings = HubSoundSettings()
        settings.oneEar = 1
        let shaper = HubSoundShaper()
        shaper.apply(settings)
        let mix = try XCTUnwrap(shaper.mix(for: track))

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
        ])
        output.audioMix = mix
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var left: Float = 0, right: Float = 0, frames = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var samples = [Float](repeating: 0, count: length / 4)
            let status = samples.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            XCTAssertEqual(status, noErr)
            for index in stride(from: 0, to: samples.count - 1, by: 2) {
                left = max(left, abs(samples[index]))
                right = max(right, abs(samples[index + 1]))
            }
            frames += samples.count / 2
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertGreaterThan(frames, Int(rate * 0.4), "the whole file came through")
        XCTAssertGreaterThan(shaper.passes, 0, "the tap handed the sound to the shaper")
        XCTAssertEqual(shaper.channels, 2, "and told it how many channels came")
        XCTAssertEqual(left, 0, accuracy: 0.001, "nothing is left in the left ear")
        XCTAssertEqual(right, 0.35, accuracy: 0.02, "the left half is heard in the right ear")
    }

    /// What can't be loaded at all is told apart from what loads without a sound track:
    /// for the first the player itself says it can't be played, and the hub adds nothing
    /// about hearing settings. (Both were "out of reach" before, said on top of the other.)
    func testWhatCannotBeLoadedIsNotCalledOutOfReach() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("hub-missing-\(UUID().uuidString).mp3")
        guard case .failed = await HubSoundShaper.soundTrack(of: AVURLAsset(url: missing)) else {
            return XCTFail("a file that isn't there can't be loaded")
        }
    }

    private func writeStereoFile(to url: URL, left: [Float], right: [Float]) throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count)))
        buffer.frameLength = AVAudioFrameCount(left.count)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for index in left.indices {
            channels[0][index] = left[index]
            channels[1][index] = right[index]
        }
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ])
        try file.write(from: buffer)
    }
}
