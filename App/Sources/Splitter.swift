// Splitter.swift — captures VoiceOver speech, other sounds, call apps and apps
// with their own settings separately, and plays them back through the Mixer.
//
// Uses Core Audio process taps (macOS 14.2+), one per Mixer source:
//   * speech: mono mixdown of VoiceOver + speech synth (plus call apps when
//             they are set to go with speech)
//   * other sounds: stereo mixdown of everything not captured by another tap
//   * calls: call apps kept in both ears
//   * one tap per app with its own volume, mute or ear
// The taps mute the original audio while tapped, and the mix is played through
// a private aggregate device: the default output, plus the speech device when
// speech plays on its own device. When capture stops (or the app quits), the
// taps go away and audio returns to normal.

import AppKit
import CoreAudio
import Foundation
import os

// MARK: - Core Audio property helpers

/// Core Audio property listeners that can really be taken away again.
///
/// The block form (`AudioObjectAddPropertyListenerBlock`) can't be removed from Swift:
/// every call wraps the closure in a new block, so `AudioObjectRemovePropertyListenerBlock`
/// matches nothing, and still reports success. Each rebuild of the split then left its
/// device listeners behind, still firing, for as long as the app ran. This uses the
/// function form, which removes by function and context; the context is a number, not a
/// pointer, so a call that arrives late finds nothing rather than freed memory.
enum AudioListeners {
    struct Token {
        fileprivate let id: Int
        fileprivate let object: AudioObjectID
        fileprivate let address: AudioObjectPropertyAddress
    }

    private static let handlers = OSAllocatedUnfairLock(initialState: (next: 1, byID: [Int: () -> Void]()))

    private static let proc: AudioObjectPropertyListenerProc = { _, _, _, context in
        let id = Int(bitPattern: context)
        // Run on the main thread, and only if it's still wanted by then.
        DispatchQueue.main.async {
            handlers.withLockUnchecked { $0.byID[id] }?()
        }
        return noErr
    }

    /// Calls `handler` on the main thread when the property changes, until the token is removed.
    static func add(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, handler: @escaping () -> Void) -> Token? {
        let id = handlers.withLockUnchecked { state -> Int in
            let id = state.next
            state.next += 1
            state.byID[id] = handler
            return id
        }
        var address = address
        guard AudioObjectAddPropertyListener(object, &address, proc, UnsafeMutableRawPointer(bitPattern: id)) == noErr else {
            handlers.withLockUnchecked { $0.byID[id] = nil }
            return nil
        }
        return Token(id: id, object: object, address: address)
    }

    static func remove(_ token: Token) {
        var address = token.address
        AudioObjectRemovePropertyListener(token.object, &address, proc, UnsafeMutableRawPointer(bitPattern: token.id))
        handlers.withLockUnchecked { $0.byID[token.id] = nil }
    }

    /// How many are in place (for the tests).
    static var count: Int { handlers.withLockUnchecked { $0.byID.count } }
}

func address(_ selector: AudioObjectPropertySelector,
             scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func readValue<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                   scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                   default value: T) -> T {
    MainThreadRule.check("reading the sound system")
    var addr = address(selector, scope: scope)
    var result = value
    var size = UInt32(MemoryLayout<T>.size)
    let status = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &result)
    return status == noErr ? result : value
}

func readArray<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                   scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                   of _: T.Type) -> [T] {
    MainThreadRule.check("reading the sound system")
    var addr = address(selector, scope: scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
    let count = Int(size) / MemoryLayout<T>.stride
    let pointer = UnsafeMutablePointer<T>.allocate(capacity: count)
    defer { pointer.deallocate() }
    guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, pointer) == noErr else { return [] }
    return Array(UnsafeBufferPointer(start: pointer, count: count))
}

func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    MainThreadRule.check("reading the sound system")
    var addr = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
}

let logger = Logger(subsystem: "com.fullcircleat.VoiceOverAudioSplit", category: "audio")

func log(_ message: String) {
    logger.notice("\(message, privacy: .public)")
}

// MARK: - Processes

struct AudioProcess {
    let object: AudioObjectID
    let pid: pid_t
    let bundleID: String
}

func audioProcesses() -> [AudioProcess] {
    readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList, of: AudioObjectID.self)
        .map { object in
            AudioProcess(object: object,
                         pid: readValue(object, kAudioProcessPropertyPID, default: pid_t(-1)),
                         bundleID: readString(object, kAudioProcessPropertyBundleID) ?? "")
        }
}

/// Processes whose audio counts as "screen reader speech".
func isSpeechProcess(_ process: AudioProcess) -> Bool {
    process.bundleID == "com.apple.VoiceOver"
        || process.bundleID.hasPrefix("com.apple.speech.")
        || process.bundleID.contains("SpeechSynthesis")
}

// MARK: - Devices

struct OutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

func defaultOutputDevice() -> AudioDeviceID {
    readValue(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
              default: AudioDeviceID(kAudioObjectUnknown))
}

func outputChannelCount(_ device: AudioDeviceID) -> Int {
    channelCount(device, scope: kAudioObjectPropertyScopeOutput)
}

func channelCount(_ device: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
    MainThreadRule.check("reading the sound system")
    var addr = address(kAudioDevicePropertyStreamConfiguration, scope: scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, raw) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
}

/// Real output devices (speakers, headphones, AirPods…). Virtual devices such as
/// ZoomAudioDevice and aggregate devices (including our own) are left out: nothing
/// you can hear plays through them, so switching to one would make the Mac go silent.
func outputDevices() -> [OutputDevice] {
    readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioDeviceID.self)
        .compactMap { device in
            let transport = readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0))
            guard transport != kAudioDeviceTransportTypeVirtual, transport != kAudioDeviceTransportTypeAggregate,
                  outputChannelCount(device) > 0,
                  let uid = readString(device, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("VOAudioSplit"),
                  let name = readString(device, kAudioObjectPropertyName) else { return nil }
            return OutputDevice(id: device, uid: uid, name: name)
        }
}

/// The two channels a device plays stereo on, counted from 0. Usually its first two; an
/// audio interface with more outputs can be set to another pair in Audio MIDI Setup.
func stereoChannels(_ device: AudioDeviceID) -> (left: Int, right: Int) {
    MainThreadRule.check("reading the sound system")
    var addr = address(kAudioDevicePropertyPreferredChannelsForStereo, scope: kAudioObjectPropertyScopeOutput)
    var pair: [UInt32] = [1, 2]
    var size = UInt32(MemoryLayout<UInt32>.size * 2)
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &pair) == noErr else { return (0, 1) }
    return validStereo(left: Int(pair[0]), right: Int(pair[1]), channels: outputChannelCount(device))
}

/// Core Audio counts channels from 1; anything odd falls back to the first two.
func validStereo(left: Int, right: Int, channels: Int) -> (left: Int, right: Int) {
    guard left >= 1, right >= 1, left != right, left <= channels, right <= channels else { return (0, 1) }
    return (left - 1, right - 1)
}

// MARK: - Splitter

struct SplitConfiguration: Equatable {
    /// Output device UID for speech; nil plays speech on the same device as other sounds.
    var speechDeviceUID: String?
    var callMode: CallMode
    var callAppPrefixes: [String]
    /// Bundle IDs of apps with their own volume, mute or ear; each gets its own tap.
    var appRuleIDs: [String]
}

/// Whether an audio process belongs to the app with this bundle ID. Helper
/// processes often share the app's prefix (com.google.Chrome.helper), or were
/// started by the app (us.zoom.xos starts us.zoom.caphost). Safari's audio
/// comes from the shared WebKit process.
func belongs(_ process: AudioProcess, to bundleID: String, appPIDs: Set<pid_t> = []) -> Bool {
    if !process.bundleID.isEmpty && process.bundleID.hasPrefix(bundleID) { return true }
    if bundleID == "com.apple.Safari" && process.bundleID.hasPrefix("com.apple.WebKit") { return true }
    var pid = process.pid
    for _ in 0..<4 where pid > 1 {
        if appPIDs.contains(pid) { return true }
        pid = parentPID(of: pid)
    }
    return false
}

/// Process IDs of the running copies of an app.
func pids(of bundleID: String) -> Set<pid_t> {
    Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
}

private func parentPID(of pid: pid_t) -> pid_t {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
    return info.kp_eproc.e_ppid
}

final class Splitter: @unchecked Sendable {
    /// Posted on the main thread when capture can't start, so the user is told.
    static let failed = Notification.Name("VoiceOverAudioSplit.splitFailed")

    /// Everything that builds or takes apart the audio runs here, one job at a time, for
    /// every Splitter: a new one starts only once the old one has finished stopping.
    /// It isn't the main thread, because building can block for most of a minute while the
    /// output device is asleep (a wireless headset with the Mac locked), and the main thread
    /// carries the keyboard shortcuts.
    private static let control = DispatchQueue(label: "VOAudioSplit.control", qos: .userInitiated)

    private let configuration: SplitConfiguration
    private let queue = DispatchQueue(label: "VOAudioSplit.io", qos: .userInteractive)

    // Everything from here on is used on the control queue only.

    private var taps: [AudioObjectID] = []
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?

    /// What the current graph was built for, so we only rebuild on real changes.
    private struct Plan: Equatable {
        var speech: Set<AudioObjectID>
        var calls: Set<AudioObjectID>
        /// Bundle ID and processes for each app with its own rule that is playing.
        var apps: [String: Set<AudioObjectID>]
        var excluded: Set<AudioObjectID>
        var output: AudioDeviceID
        var speechDevice: AudioDeviceID?
    }
    private var built: Plan?
    private var listeners: [AudioListeners.Token] = []

    init(configuration: SplitConfiguration) { self.configuration = configuration }

    #if DEBUG
    /// For the self-check: build on this output instead of the Mac's current one.
    nonisolated(unsafe) static var checkOutput: AudioDeviceID?
    #endif

    /// Starts capturing. Returns at once; the audio is built in turn, off the main thread.
    func start() {
        // The first capture puts macOS' question about recording system audio on the screen.
        // A test that turned the split on and off again got there first or not by chance; on
        // 29 December 2026 it did, and the question came up in the middle of other work.
        guard !UnderTests.isOn else { return }
        Splitter.control.async { self.begin() }
    }

    private func begin() {
        failedPlan = nil
        running = true
        rebuildIfNeeded()
        // Sound captured across a sleep doesn't always come back, and nothing may change to
        // prompt a rebuild. A few seconds after waking, see whether sound is still passing
        // through; only if it has stopped, build afresh.
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
            Splitter.control.async { self?.asleep = true }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            Splitter.control.async {
                self?.asleep = false
                self?.flow = FlowTracker()
                Splitter.forgetTiming(all: false)
            }
            Splitter.control.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.running else { return }
                // A setup that couldn't be built before the Mac slept (or as it woke) is
                // worth another try now: waking is when a headset comes back, and nothing
                // else may change to prompt one.
                if self.failedPlan != nil {
                    log("Awake again; trying the audio that couldn't start.")
                    self.retries = 0
                    // The user was told when it first failed: these tries don't say so again.
                    self.quietFailuresUntil = Date().addingTimeInterval(120)
                    return self.scheduleRebuild(force: true)
                }
                guard self.aggregate != kAudioObjectUnknown else { return }
                let before = Splitter.renders
                Splitter.control.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self, self.running, self.aggregate != kAudioObjectUnknown, Splitter.renders == before else { return }
                    log("No sound passed through after waking; building the audio again.")
                    self.scheduleRebuild(force: true)
                }
            }
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice,
                         kAudioHardwarePropertyDevices] {
            if let token = AudioListeners.add(system, address(selector), handler: { [weak self] in
                Splitter.control.async { self?.scheduleRebuild() }
            }) {
                listeners.append(token)
            }
        }
        watchFlow()
    }

    // MARK: Is sound still passing through?

    /// Notices, from a count of passes that should keep rising, when sound stops passing
    /// through the app and when it starts again. Apart from the clock and the audio itself,
    /// for the tests.
    struct FlowTracker {
        enum Event: Equatable {
            case stopped
            /// With how long it had been stopped, in seconds.
            case resumed(TimeInterval)
        }

        private var last: UInt64?
        private var still = 0
        private var stoppedAt: TimeInterval?

        /// One look. `passes` is nil while nothing is built (there is nothing to stall).
        /// Says "stopped" once, when the count hasn't moved for two looks in a row (one can
        /// be chance: the audio was just rebuilt, the Mac just woke), and "resumed" once,
        /// when it moves again after that.
        mutating func look(passes: UInt64?, now: TimeInterval) -> Event? {
            defer { last = passes }
            guard let passes, let last else {
                still = 0
                stoppedAt = nil
                return nil
            }
            guard passes == last else {
                still = 0
                defer { stoppedAt = nil }
                return stoppedAt.map { .resumed(now - $0) }
            }
            still += 1
            guard still == 2 else { return nil }
            stoppedAt = now
            return .stopped
        }
    }

    /// Seconds between looks at whether sound is passing.
    static let flowInterval: TimeInterval = 30

    private var flowTimer: DispatchSourceTimer?
    private var flow = FlowTracker()

    /// While the audio is built, sound passes through the app a hundred times a second,
    /// silence included. If the count of passes stops, VoiceOver's speech is no longer being
    /// placed, and until now nothing recorded that it had happened, or for how long. It is
    /// written to the log (and so to the diagnostics report), and nothing more: the usual
    /// reason is an output that has gone to sleep, which comes back by itself, and taking
    /// the audio apart then would only make things worse. Looked at twice a minute, and not
    /// while the Mac sleeps.
    private func watchFlow() {
        let timer = DispatchSource.makeTimerSource(queue: Splitter.control)
        timer.schedule(deadline: .now() + Splitter.flowInterval, repeating: Splitter.flowInterval, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            guard let self, self.running, !self.asleep else { return }
            let passes = self.aggregate != kAudioObjectUnknown && self.ioProc != nil ? Splitter.renders : nil
            let now = Watchdog.awakeTime()
            let timing = passes != nil ? Splitter.timing(forget: true) : nil
            switch self.flow.look(passes: passes, now: now) {
            case .stopped:
                log("Sound has stopped passing through the app (the output may be asleep or gone).")
            case .resumed(let seconds):
                log("Sound is passing through the app again, after \(Int(seconds)) seconds.")
            case nil:
                // A stop and a return are said above; this is sound that kept passing, late.
                let late = timing?.cameLate == true
                Splitter.lastLook.withLock { $0 = (timing, timing == nil ? 0 : $0.late + (late ? 1 : 0)) }
                if late, let timing, now - self.lateSaidAt >= Splitter.lateSaidEvery {
                    self.lateSaidAt = now
                    log("Sound passed through the app late: \(timing.summary).")
                }
            }
        }
        timer.resume()
        flowTimer = timer
    }

    // MARK: How the passes are timed

    /// How sound is passing through the app: how much one pass carries, how far ahead of
    /// being heard it is written, how long the app holds what it captured, and the longest
    /// wait between two passes. Until this was kept, "VoiceOver is late while the split is
    /// on" could not be read from anything: the log said whether sound was passing, never
    /// how. Apart from the audio itself, for the tests.
    struct PassTiming: Equatable {
        /// Frames in one pass, and how many frames make a second.
        var frames = 0
        var rate: Double = 48000
        /// From when a pass is asked for to when what it writes is heard.
        var ahead: TimeInterval = 0
        /// From the moment the captured sound belongs to, to when it is heard again.
        var held: TimeInterval = 0
        /// The longest time between two passes since the last look.
        var longestGap: TimeInterval = 0

        /// How long one pass's sound lasts.
        var pass: TimeInterval { rate > 0 ? Double(frames) / rate : 0 }

        /// A pass came late enough for the sound to stumble or run behind: the wait before
        /// it was three passes long or more (and a thirtieth of a second at the least, so
        /// a very short pass doesn't cry wolf).
        var cameLate: Bool { frames > 0 && longestGap >= max(pass * 3, 1.0 / 30) }

        var summary: String {
            guard frames > 0 else { return "no sound has passed yet" }
            func ms(_ seconds: TimeInterval) -> String { String(format: "%.1f ms", seconds * 1000) }
            return "\(frames) frames a pass (\(ms(pass))), written \(ms(ahead)) ahead, held \(ms(held)), "
                + "longest wait between passes \(ms(longestGap))"
        }
    }

    /// Written on the audio thread in the sound system's own clock ticks, and only read
    /// elsewhere: a value caught half-way is of no consequence.
    nonisolated(unsafe) private static var passFrames = 0
    nonisolated(unsafe) private static var passAhead: UInt64 = 0
    nonisolated(unsafe) private static var passHeld: UInt64 = 0
    nonisolated(unsafe) private static var passLast: UInt64 = 0
    nonisolated(unsafe) private static var passLongestGap: UInt64 = 0
    /// The rate the audio was last built at. Control queue.
    nonisolated(unsafe) private static var passRate: Double = 48000

    /// Audio thread, once a pass: no locks, nothing allocated.
    private static func time(now: UInt64, input: UInt64, output: UInt64) {
        if passLast != 0, now > passLast, now - passLast > passLongestGap { passLongestGap = now - passLast }
        passLast = now
        if output > now { passAhead = output - now }
        if input != 0, output > input { passHeld = output - input }
    }

    private static let ticks: (numer: Double, denom: Double) = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return (Double(base.numer), Double(max(base.denom, 1)))
    }()

    /// The timing now. `forget` starts the longest wait afresh, for the next look.
    static func timing(forget: Bool = false) -> PassTiming {
        func seconds(_ value: UInt64) -> TimeInterval { Double(value) * ticks.numer / ticks.denom / 1_000_000_000 }
        let timing = PassTiming(frames: passFrames, rate: passRate, ahead: seconds(passAhead), held: seconds(passHeld),
                                longestGap: seconds(passLongestGap))
        if forget { passLongestGap = 0 }
        return timing
    }

    /// Nothing has passed yet (just built), or what passed last was before a sleep: the
    /// next wait isn't one to count.
    private static func forgetTiming(all: Bool) {
        passLast = 0
        passLongestGap = 0
        if all { (passFrames, passAhead, passHeld) = (0, 0, 0) }
    }

    /// For the diagnostics report: the timing at the last look, and how often a look found
    /// a pass that had come late.
    private static let lastLook = OSAllocatedUnfairLock(initialState: (timing: PassTiming?.none, late: 0))
    static var timingSummary: String {
        let look = lastLook.withLock { $0 }
        guard let timing = look.timing else { return "the split is off" }
        return "\(timing.summary); late at \(look.late) of the looks taken twice a minute"
    }

    /// When a late pass was last written to the log. Control queue.
    private var lateSaidAt: TimeInterval = -.infinity
    /// A late pass is written down at most this often.
    static let lateSaidEvery: TimeInterval = 300

    private var pendingRebuild: DispatchWorkItem?
    private var pendingForce = false
    private var running = false
    private var wakeObserver: Any?
    private var sleepObserver: Any?
    /// Between going to sleep and waking for the user. A sleeping Mac wakes by itself now
    /// and then, for a few seconds, with its sound switched off: not a time to judge whether
    /// sound is passing.
    private var asleep = false
    /// Failures until then aren't announced (tries made on waking, for a setup that had
    /// already failed and been announced).
    private var quietFailuresUntil = Date.distantPast
    /// Tries made for the setup that just failed.
    private var retries = 0
    /// Counts the tries set going, so only the latest one runs.
    private var retryRound = 0
    private var lastAskedRetry = Date.distantPast
    private let failed = OSAllocatedUnfairLock(initialState: false)
    /// The last setup that couldn't be built.
    private var failedPlan: Plan?

    /// Process and device lists change in bursts (connecting AirPods fires several
    /// changes in a second): wait for them to settle, then rebuild once.
    private func scheduleRebuild(force: Bool = false) {
        guard running else { return }
        pendingRebuild?.cancel()
        // A forced rebuild (the device changed shape) isn't lost to an ordinary one right after it.
        pendingForce = pendingForce || force
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.running else { return }
            if self.pendingForce { self.built = nil; self.failedPlan = nil }
            self.pendingForce = false
            self.rebuildIfNeeded()
        }
        pendingRebuild = work
        Splitter.control.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Listeners on the output device itself: its channel count or sample rate can change
    /// without it changing (AirPods switch to a mono, lower-rate mode during calls).
    private var deviceListeners: [AudioListeners.Token] = []

    /// Rebuilds only on a real change: building can itself make the device report a
    /// change, which mustn't start a loop.
    private func watchDevice(_ device: AudioObjectID) {
        func shape() -> (Int, Float64, Int, Int) {
            let stereo = stereoChannels(device)
            return (outputChannelCount(device), readValue(device, kAudioDevicePropertyNominalSampleRate, default: Float64(0)),
                    stereo.left, stereo.right)
        }
        let builtShape = shape()
        for selector in [kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyNominalSampleRate,
                         kAudioDevicePropertyPreferredChannelsForStereo] {
            let addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeWildcard,
                                                  mElement: kAudioObjectPropertyElementMain)
            if let token = AudioListeners.add(device, addr, handler: { [weak self] in
                Splitter.control.async {
                    if shape() != builtShape { self?.scheduleRebuild(force: true) }
                }
            }) {
                deviceListeners.append(token)
            }
        }
    }

    private func unwatchDevices() {
        deviceListeners.forEach(AudioListeners.remove)
        deviceListeners.removeAll()
    }

    /// Stops capturing and returns audio to normal. Returns at once; the work is done in
    /// turn, and `done` is called (on the control queue) when sound is back to normal.
    func stop(then done: (() -> Void)? = nil) {
        Splitter.control.async {
            self.end()
            done?()
        }
    }

    /// For quitting: gives the taps a moment to go, so sound is back to normal before the
    /// app leaves. (If it takes longer, they go with the app anyway.)
    func stopAndWait(seconds: Double) {
        let finished = DispatchSemaphore(value: 0)
        stop { finished.signal() }
        _ = finished.wait(timeout: .now() + seconds)
    }

    private func end() {
        pendingRebuild?.cancel()
        pendingRebuild = nil
        running = false
        flowTimer?.cancel()
        flowTimer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        listeners.forEach(AudioListeners.remove)
        listeners.removeAll()
        teardown()
    }

    /// Whether a bundle ID (or the start of one) from the settings can stand as a rule: it
    /// names something. An empty one, or one that is only a first part such as "com.",
    /// would match nearly every app on the Mac.
    static func isUsableRule(_ bundleID: String) -> Bool {
        bundleID.split(separator: ".", omittingEmptySubsequences: true).count >= 2
    }

    /// How many apps can have a sound setting of their own at the same time: a place is left
    /// for speech, for the other sounds and for calls.
    static let mostAppRules = Mixer.maxSources - 3
    /// Posted on the main thread when more apps with a rule have a sound process than there
    /// are places: the object holds the bundle IDs left out.
    static let rulesLeftOut = Notification.Name("VoiceOverAudioSplit.rulesLeftOut")
    /// Those left out the last time, so it is said once. On the control queue. (For the app,
    /// not for one splitter: muting an app makes a new one, and it was said again each time,
    /// over "Spotify muted".)
    nonisolated(unsafe) private static var leftOut: [String] = []

    private func plan() -> Plan {
        let processes = audioProcesses()
        var apps: [String: Set<AudioObjectID>] = [:]
        // A process in two apps' taps would be heard twice: the first rule that matches it wins.
        var claimed = Set<AudioObjectID>()
        // Never tap our own output (tones, the mix itself): that would feed back or go
        // silent. Kept out of every tap, the apps' and the calls' included: rules match by
        // the start of a bundle ID, and a settings file with a rule or a call app as short
        // as "com." matched this app and VoiceOver too.
        let me = Set(processes.filter { $0.pid == getpid() }.map(\.object))
        let speech = Set(processes.filter(isSpeechProcess).map(\.object))
        // Leave room for the speech, other-sounds and calls taps. The places go to rules whose
        // app is there: counted before, the tenth rule by name never worked, open or not.
        var noRoom: [String] = []
        for bundleID in configuration.appRuleIDs.filter(Self.isUsableRule) {
            let appPIDs = pids(of: bundleID)
            let matches = Set(processes.filter { belongs($0, to: bundleID, appPIDs: appPIDs) }.map(\.object))
                .subtracting(claimed).subtracting(me).subtracting(speech)
            guard !matches.isEmpty else { continue }
            guard apps.count < Self.mostAppRules else {
                noRoom.append(bundleID)
                continue
            }
            apps[bundleID] = matches
            claimed.formUnion(matches)
        }
        if noRoom != Self.leftOut {
            Self.leftOut = noRoom
            if !noRoom.isEmpty {
                log("No room for the sound settings of \(noRoom.count) more app(s).")
                DispatchQueue.main.async { NotificationCenter.default.post(name: Splitter.rulesLeftOut, object: noRoom) }
            }
        }
        let inApps = apps.values.reduce(into: Set<AudioObjectID>()) { $0.formUnion($1) }

        // Call apps are listed by prefix; collect the running apps they cover.
        let callPIDs = Set(NSWorkspace.shared.runningApplications.filter { app in
            configuration.callAppPrefixes.contains { app.bundleIdentifier?.hasPrefix($0) == true }
        }.map(\.processIdentifier))
        var calls = Set(processes.filter { candidate in
            configuration.callAppPrefixes.filter(Self.isUsableRule).contains { belongs(candidate, to: $0, appPIDs: callPIDs) }
        }.map(\.object)).subtracting(inApps).subtracting(me).subtracting(speech)
        // Calls set to go with speech get their own tap, so silencing VoiceOver doesn't silence the call.
        if configuration.callMode == .split { calls = [] }

        let excluded = speech.union(me).union(calls).union(inApps)

        var output = defaultOutputDevice()
        #if DEBUG
        if let device = Splitter.checkOutput { output = device }
        #endif
        let speechDevice = configuration.speechDeviceUID
            .flatMap { uid in outputDevices().first { $0.uid == uid }?.id }
            .flatMap { $0 == output ? nil : $0 }
        return Plan(speech: speech, calls: calls, apps: apps, excluded: excluded, output: output,
                    speechDevice: speechDevice)
    }

    private func rebuildIfNeeded() {
        guard running else { return }
        let plan = plan()
        if plan == built && aggregate != kAudioObjectUnknown { return }
        // The same setup just failed: wait for something to change rather than retry in a loop.
        if plan == failedPlan { return }
        // Our aggregate device can briefly show up as the default; ignore it.
        if plan.output == aggregate { return }

        teardown()
        built = plan
        // With no VoiceOver speech process (VoiceOver is off, or starting again) the other
        // sounds are captured all the same. Nothing at all used to be: restart VoiceOver
        // with music held down by the volume limit and the music jumped to full level
        // until VoiceOver was back, muted apps were heard, one-ear mode lost an ear, and
        // with VoiceOver off none of it worked while Settings showed it on. Speech gets
        // its own source when VoiceOver speaks: its process appears and this runs again.
        if plan.speech.isEmpty {
            log("No VoiceOver speech process yet: other sounds are captured meanwhile; speech joins when VoiceOver speaks.")
        }
        do {
            let began = Date()
            try build(plan)
            failedPlan = nil
            failed.withLock { $0 = false }
            retries = 0
            let took = Date().timeIntervalSince(began)
            log("Audio active: \(plan.apps.count) app(s) with their own settings\(plan.speechDevice != nil ? ", two devices" : "")\(took > 2 ? String(format: ", after %.0f seconds", took) : "").")
        } catch {
            log("Could not start audio: \(error)")
            teardown()
            // A different setup from the one that failed last gets its own tries.
            if failedPlan != nil, failedPlan != plan { retries = 0 }
            failedPlan = plan
            failed.withLock { $0 = true }
            if Date() >= quietFailuresUntil {
                DispatchQueue.main.async { NotificationCenter.default.post(name: Splitter.failed, object: nil) }
            }
            scheduleRetry(of: plan)
        }
    }

    /// When a setup that couldn't be built is tried again by itself. The same setup often
    /// works a moment later (a device still reconnecting after waking, the output not
    /// ready at login): two quick tries, then one a minute for ten minutes. After that it
    /// waits for a change, for the Mac to wake, or for the user to ask (`retry`).
    enum Retries {
        static let quick: [TimeInterval] = [3, 15]
        static let slow: TimeInterval = 60
        static let slowTries = 10

        /// The wait before the next try, after `tries` tries, or nil when there are no more.
        static func wait(after tries: Int) -> TimeInterval? {
            if tries < quick.count { return quick[tries] }
            return tries < quick.count + slowTries ? slow : nil
        }

        /// The slow tries say nothing: the user was told when it first failed.
        static func isQuiet(after tries: Int) -> Bool { tries >= quick.count }
    }

    private func scheduleRetry(of plan: Plan) {
        guard let wait = Retries.wait(after: retries) else { return }
        // One try waiting at a time, whoever set it going.
        retryRound += 1
        let round = retryRound
        Splitter.control.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.running, self.failedPlan == plan, self.retryRound == round else { return }
            let quiet = Retries.isQuiet(after: self.retries)
            // Nobody there to hear a split: wait, without using a try up. (Waking has its own.)
            if quiet, Away.isAway || self.asleep { return self.scheduleRetry(of: plan) }
            self.retries += 1
            if quiet { self.quietFailuresUntil = max(self.quietFailuresUntil, Date().addingTimeInterval(5)) }
            self.failedPlan = nil
            self.rebuildIfNeeded()
        }
    }

    /// The least time between two tries made because a setting changed.
    static let askedRetryGap: TimeInterval = 30

    /// Tries again, now, a setup that couldn't be built, because something was asked of
    /// the sound. Until the audit of 9 December 2026 nothing did: after three failures in
    /// eighteen seconds at login the split, the volume limit and one-ear mode stayed off
    /// until the output changed, VoiceOver restarted or the app was quit, and each press
    /// of the split key still said "Speech left, other sounds right".
    ///
    /// With `then`, the caller says how it went (on the main thread: whether the audio
    /// runs). Without, nothing is said, and it is tried at most every `askedRetryGap`.
    func retry(then: ((Bool) -> Void)? = nil) {
        Splitter.control.async { [self] in
            guard running else { return }
            if failedPlan != nil, then != nil || Date().timeIntervalSince(lastAskedRetry) >= Splitter.askedRetryGap {
                lastAskedRetry = Date()
                log("Asked again; trying the audio that couldn't start.")
                retries = 0
                // Said by the caller, or not at all: not by the notification as well.
                quietFailuresUntil = max(quietFailuresUntil, Date().addingTimeInterval(then == nil ? 20 : 1))
                failedPlan = nil
                rebuildIfNeeded()
            }
            let runs = failedPlan == nil
            if let then { DispatchQueue.main.async { then(runs) } }
        }
    }

    /// Tells, on the main thread, whether the audio runs, once the start or change under way
    /// is over. One that has been stopped meanwhile tells nothing: another took its place.
    func whenStarted(_ then: @escaping (Bool) -> Void) {
        Splitter.control.async { [self] in
            guard running else { return }
            let runs = failedPlan == nil
            DispatchQueue.main.async { then(runs) }
        }
    }

    /// Whether the audio couldn't be built the last time it was tried. For any thread. (Not
    /// known yet of one that was only just made: ask `whenStarted`.)
    var couldNotStart: Bool { failed.withLock { $0 } }

    private func makeTap(_ description: CATapDescription, name: String) throws -> String {
        description.name = "VOAudioSplit \(name)"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tap), "create \(name) tap")
        taps.append(tap)
        return description.uuid.uuidString
    }

    /// The Mixer's settings belong to the main thread. Building waits for them to be in
    /// place before sound starts; taking apart doesn't wait, so quitting can't be held up.
    private static func onMain(wait: Bool, _ work: @escaping () -> Void) {
        if Thread.isMainThread { return work() }
        wait ? DispatchQueue.main.sync(execute: work) : DispatchQueue.main.async(execute: work)
    }

    /// What is captured, in the order it is tapped: speech (when VoiceOver has a speech
    /// process), every other sound, the call apps, then each app with settings of its own.
    static func sources(speech: Bool, calls: Bool, callsWithSpeech: Bool, apps: [String]) -> [Mixer.Source] {
        var sources: [Mixer.Source] = speech ? [.speech, .others] : [.others]
        if calls { sources.append(callsWithSpeech ? .callsWithSpeech : .calls) }
        return sources + apps.map { .app($0) }
    }

    private func build(_ plan: Plan) throws {
        guard let outputUID = readString(plan.output, kAudioDevicePropertyDeviceUID) else {
            throw SplitError("no default output device")
        }

        // Tap order is source order: the IOProc reads the taps' buffers in this order.
        let apps = plan.apps.sorted(by: { $0.key < $1.key })
        let sources = Splitter.sources(speech: !plan.speech.isEmpty, calls: !plan.calls.isEmpty,
                                       callsWithSpeech: configuration.callMode == .withSpeech, apps: apps.map(\.key))
        var tapUIDs: [String] = []
        for source in sources {
            switch source {
            case .speech: tapUIDs.append(try makeTap(CATapDescription(monoMixdownOfProcesses: Array(plan.speech)), name: "speech"))
            case .others: tapUIDs.append(try makeTap(CATapDescription(stereoGlobalTapButExcludeProcesses: Array(plan.excluded)), name: "other sounds"))
            case .calls, .callsWithSpeech: tapUIDs.append(try makeTap(CATapDescription(stereoMixdownOfProcesses: Array(plan.calls)), name: "calls"))
            case .app(let bundleID):
                tapUIDs.append(try makeTap(CATapDescription(stereoMixdownOfProcesses: Array(plan.apps[bundleID] ?? [])), name: bundleID))
            }
        }

        // Main device first, so its channels come first in the output buffers.
        var subDevices: [[String: Any]] = [[kAudioSubDeviceUIDKey: outputUID]]
        if let speechDevice = plan.speechDevice, let speechUID = readString(speechDevice, kAudioDevicePropertyDeviceUID) {
            subDevices.append([kAudioSubDeviceUIDKey: speechUID, kAudioSubDeviceDriftCompensationKey: true])
        }

        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "VOAudioSplit",
            kAudioAggregateDeviceUIDKey: "VOAudioSplit-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: subDevices,
            kAudioAggregateDeviceTapListKey: tapUIDs.map {
                [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true]
            },
        ]
        try check(AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregate), "create aggregate device")

        // A device mid-switch can report a rate of 0, which would turn every filter's output
        // into something that isn't a number.
        let rate = readValue(aggregate, kAudioDevicePropertyNominalSampleRate, default: Float64(48000))
        let mainChannels = outputChannelCount(plan.output)
        // Stereo usually plays on a device's first two channels, but an audio interface can
        // be set to another pair (in Audio MIDI Setup): the ears go where the Mac sends them.
        let mainStereo = stereoChannels(plan.output)
        let speechStereo = subDevices.count > 1 ? plan.speechDevice.map(stereoChannels) : nil
        // Out of the mix's reach, nothing would be written there with the originals muted:
        // a silent Mac. Better to say that it couldn't start.
        guard max(mainStereo.left, mainStereo.right) < Mixer.maxChannels else {
            throw SplitError("the output's stereo pair is beyond channel \(Mixer.maxChannels)")
        }
        Splitter.onMain(wait: true) {
            Mixer.sampleRate = rate > 0 ? rate : 48000
            Mixer.mainChannels = mainChannels
            Mixer.mainStereo = mainStereo
            Mixer.speechStereo = speechStereo ?? (0, 1)
            Mixer.speechDeviceChannel = speechStereo != nil ? mainChannels : nil
            Mixer.sources = sources
        }
        watchDevice(plan.output)
        if let speechDevice = plan.speechDevice { watchDevice(speechDevice) }

        let tapCount = sources.count
        Splitter.passRate = rate > 0 ? rate : 48000
        Splitter.forgetTiming(all: true)
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, queue) { now, input, inputTime, output, outputTime in
            Splitter.time(now: now.pointee.mHostTime, input: inputTime.pointee.mHostTime, output: outputTime.pointee.mHostTime)
            Splitter.render(input: input, output: output, tapCount: tapCount)
        }, "create IO proc")
        try check(AudioDeviceStart(aggregate, ioProc), "start audio")
        // How it is timed, once it has settled: with which sizes and how far ahead, for
        // reading afterwards when the sound was said to be late.
        Splitter.control.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.running, self.built == plan, self.aggregate != kAudioObjectUnknown else { return }
            log("Sound through the app: \(Splitter.timing().summary).")
        }
    }

    /// Counts every pass of sound through the app, so a stall can be noticed. Written on the
    /// audio thread and only compared for change elsewhere, so an exact value doesn't matter.
    nonisolated(unsafe) private(set) static var renders: UInt64 = 0

    /// Real-time render: the last `tapCount` input buffers are the taps, in source
    /// order (any input streams of the output hardware itself, such as an AirPods
    /// mic, come first).
    private static func render(input: UnsafePointer<AudioBufferList>,
                               output: UnsafeMutablePointer<AudioBufferList>, tapCount: Int) {
        renders &+= 1
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let count = min(tapCount, inputs.count, Mixer.maxSources)
        var frames = Int.max
        for i in 0..<count {
            let buffer = inputs[inputs.count - count + i]
            let channels = max(Int(buffer.mNumberChannels), 1)
            Mixer.sourceData[i] = buffer.mData.map { UnsafePointer($0.assumingMemoryBound(to: Float.self)) }
            Mixer.sourceChannels[i] = channels
            frames = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels)
        }
        if count > 0, frames != Int.max { passFrames = frames }
        Mixer.render(count: count, tapFrames: count > 0 ? frames : 0, output: UnsafeMutableAudioBufferListPointer(output))
    }

    private func teardown() {
        unwatchDevices()
        if aggregate != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(aggregate, ioProc)
                AudioDeviceDestroyIOProcID(aggregate, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        for tap in taps { AudioHardwareDestroyProcessTap(tap) }
        taps.removeAll()
        ioProc = nil
        aggregate = AudioObjectID(kAudioObjectUnknown)
        Splitter.lastLook.withLock { $0 = (nil, 0) }
        // Nothing is captured until the next build sets these again. (In order with that
        // build's own settings, which also go through the main thread.)
        Splitter.onMain(wait: false) {
            Mixer.sources = []
            Mixer.speechDeviceChannel = nil
        }
    }
}

struct SplitError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func check(_ status: OSStatus, _ what: String) throws {
    guard status == noErr else { throw SplitError("\(what) failed (OSStatus \(status))") }
}
