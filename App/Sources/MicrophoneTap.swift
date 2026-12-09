// MicrophoneTap.swift — listens to one microphone, named from the start, and hands on what
// it hears. Voice commands listen through it.
//
// Why not AVAudioEngine, which did this until 1.4.5: an engine's input always begins as the
// Mac's own microphone setting, and merely asking the engine for its input gets that
// microphone ready, before another can be chosen. AirPods become the Mac's microphone the
// moment they connect, and getting a Bluetooth headset's microphone ready puts the headset
// into call mode: its sound stops, comes back in telephone quality, and stops again on the
// way back. So with AirPods on and voice commands on, every try at opening the built-in
// microphone cut VoiceOver's speech for two thirds of a second, and the engine then failed
// to start, so the app tried again: after 10, 20, 40 and 80 seconds, then every two
// minutes, for as long as it ran. (Found on the developer's Mac on 5 December 2026. The
// Mac's Bluetooth log showed call mode coming and going at exactly those moments, and a
// sample of the app showed it inside `-[AVAudioEngine inputNode]`, making an audio unit
// ready on the AirPods' microphone.)
//
// Here the audio unit is told which device to use before it is made ready, so no other
// microphone is touched.

import AVFoundation
import AudioToolbox
import CoreAudio
import os

final class MicrophoneTap {
    enum Failure: Error { case unit, device, format, start }

    let device: AudioDeviceID
    private let unit: AudioUnit
    private let format: AVAudioFormat
    private let deliver: (AVAudioPCMBuffer) -> Void
    private let closed = OSAllocatedUnfairLock(initialState: false)
    private var listeners: [(address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []
    private static let changes = DispatchQueue(label: "VoiceOverAudioSplit.microphone-changes", qos: .utility)

    /// What is handed on: one channel, at the microphone's own rate (the unit can't change
    /// the rate of what comes in). Nil for a description no microphone should give.
    static func heardFormat(for hardware: AudioStreamBasicDescription) -> AVAudioFormat? {
        guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0 else { return nil }
        return AVAudioFormat(standardFormatWithSampleRate: hardware.mSampleRate, channels: 1)
    }

    /// Opens `device` and starts listening. `deliver` is called on the sound thread with
    /// each piece heard; `changed` on a queue of its own when the microphone goes away or
    /// changes its rate. Not for the main thread: getting a device ready can take a while.
    static func open(_ device: AudioDeviceID, changed: @escaping (MicrophoneTap) -> Void,
                     deliver: @escaping (AVAudioPCMBuffer) -> Void) -> Result<MicrophoneTap, Failure> {
        MainThreadRule.check("opening the microphone")
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var made: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description),
              AudioComponentInstanceNew(component, &made) == noErr, let unit = made else { return .failure(.unit) }
        func set<Value: BitwiseCopyable>(_ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: Value) -> Bool {
            var value = value
            return AudioUnitSetProperty(unit, property, scope, element, &value, UInt32(MemoryLayout<Value>.size)) == noErr
        }
        // Listening on, playing off, and the device named: all before the unit is made
        // ready, which is the moment a device is first touched.
        guard set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1)),
              set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(0)),
              set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device) else {
            AudioComponentInstanceDispose(unit)
            return .failure(.device)
        }
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hardware, &size) == noErr,
              let format = heardFormat(for: hardware),
              set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, format.streamDescription.pointee),
              // Of a microphone with several channels, the first is listened to.
              hardware.mChannelsPerFrame == 1 || set(kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1, Int32(0)) else {
            AudioComponentInstanceDispose(unit)
            return .failure(.format)
        }
        let tap = MicrophoneTap(unit: unit, device: device, format: format, deliver: deliver)
        // The sound thread is handed the tap itself, kept until `close` has stopped that thread.
        var callback = AURenderCallbackStruct(inputProc: microphoneHeard, inputProcRefCon: Unmanaged.passRetained(tap).toOpaque())
        guard AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &callback,
                                   UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr,
              AudioUnitInitialize(unit) == noErr else {
            tap.close()
            return .failure(.format)
        }
        guard AudioOutputUnitStart(unit) == noErr else {
            tap.close()
            return .failure(.start)
        }
        tap.watch(changed)
        return .success(tap)
    }

    private init(unit: AudioUnit, device: AudioDeviceID, format: AVAudioFormat, deliver: @escaping (AVAudioPCMBuffer) -> Void) {
        self.unit = unit
        self.device = device
        self.format = format
        self.deliver = deliver
    }

    /// Whether sound is still being asked of the microphone.
    var isRunning: Bool {
        closed.withLock { closed in
            guard !closed else { return false }
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioUnitGetProperty(unit, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0, &running, &size) == noErr && running != 0
        }
    }

    /// Stops listening and lets the microphone go. Safe to call twice. Not for the main thread.
    func close() {
        let first = closed.withLock { closed -> Bool in
            defer { closed = true }
            return !closed
        }
        guard first else { return }
        for listener in listeners {
            var address = listener.address
            AudioObjectRemovePropertyListenerBlock(device, &address, Self.changes, listener.block)
        }
        listeners = []
        // Stopping waits for the sound thread to be out of `heard`.
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
        Unmanaged.passUnretained(self).release()
    }

    /// The microphone unplugged, or its rate changed: the unit stops being fed without saying so.
    private func watch(_ changed: @escaping (MicrophoneTap) -> Void) {
        for selector in [kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyNominalSampleRate] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self, !self.closed.withLock({ $0 }) else { return }
                changed(self)
            }
            if AudioObjectAddPropertyListenerBlock(device, &address, Self.changes, block) == noErr {
                listeners.append((address, block))
            }
        }
    }

    /// On the sound thread: takes what the microphone has and hands it on.
    fileprivate func heard(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>,
                           _ frames: UInt32) -> OSStatus {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return kAudio_MemFullError }
        buffer.frameLength = frames
        let status = AudioUnitRender(unit, flags, time, 1, frames, buffer.mutableAudioBufferList)
        guard status == noErr else { return status }
        deliver(buffer)
        return noErr
    }
}

private let microphoneHeard: AURenderCallback = { context, flags, time, _, frames, _ in
    Unmanaged<MicrophoneTap>.fromOpaque(context).takeUnretainedValue().heard(flags, time, frames)
}

/// How loud what a microphone delivered was: its loudest moment and its average, in
/// decibels below the loudest a microphone can deliver (0 is that loudest; a quiet room is
/// around minus 60). Only these two numbers are kept, never the sound. A microphone that
/// is open and delivering can still be delivering nothing but silence, and counting the
/// pieces of sound that arrive does not show it.
struct Loudness: Equatable {
    private(set) var loudest: Float = 0
    private var squares: Double = 0
    private(set) var samples = 0

    mutating func add(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        add(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    mutating func add(_ heard: UnsafeBufferPointer<Float>) {
        for sample in heard {
            let size = abs(sample)
            if size > loudest { loudest = size }
            squares += Double(sample) * Double(sample)
        }
        samples += heard.count
    }

    /// Nothing but silence arrived: every sample was exactly zero. False until something has arrived.
    var isSilence: Bool { samples > 0 && loudest == 0 }

    /// Nil for silence, which has no decibels.
    static func decibels(_ level: Double) -> Double? { level > 0 ? 20 * log10(level) : nil }
    var loudestDecibels: Double? { Self.decibels(Double(loudest)) }
    var averageDecibels: Double? { samples > 0 ? Self.decibels((squares / Double(samples)).squareRoot()) : nil }

    /// For the log: "loudest -23 dB, average -51 dB", or "silence".
    var described: String {
        guard samples > 0 else { return "nothing arrived" }
        guard let loudest = loudestDecibels, let average = averageDecibels else { return "silence (every sample zero)" }
        return "loudest \(Int(loudest.rounded())) dB, average \(Int(average.rounded())) dB"
    }
}

/// Which of the measures of loudness go into the log. Voice commands take one every fifty
/// seconds, all day: the log gets the first, any that turns from sound to silence or back,
/// and otherwise one in twelve, which is one every ten minutes.
struct LoudnessLog: Equatable {
    static let oneIn = 12
    private var measures = 0
    private var wasSilence: Bool?

    mutating func takes(_ loudness: Loudness) -> Bool {
        defer {
            measures += 1
            wasSilence = loudness.isSilence
        }
        return measures % Self.oneIn == 0 || wasSilence != loudness.isSilence
    }
}
