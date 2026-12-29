// AudioSystem.swift — Mac-wide audio controls that don't need capture:
// switching the output device, muting the microphones, and finding out which
// apps are making sound.

import AppKit
import CoreAudio
import os

enum AudioSystem {
    /// Where the app looks at the Mac's sound devices when they change. Never the main
    /// thread: reading a device can wait a long time (a wireless headset asleep, the Mac
    /// just woken), and once it waited for good, which left the menu and every shortcut
    /// dead until the app was restarted.
    static let queue = DispatchQueue(label: "VoiceOverAudioSplit.devices", qos: .utility)

    /// What kind of device it is, for logs and the diagnostics report: how it's connected,
    /// its channels and its rate, which help find a problem, and not its name, which is
    /// often the owner's.
    static func kind(of device: AudioDeviceID) -> String {
        let transport = readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0))
        let how = switch transport {
        case kAudioDeviceTransportTypeBuiltIn: "built-in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth"
        case kAudioDeviceTransportTypeUSB: "USB"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
        case kAudioDeviceTransportTypeAirPlay: "AirPlay"
        case kAudioDeviceTransportTypeAggregate: "aggregate"
        case kAudioDeviceTransportTypeVirtual: "virtual"
        default: "other"
        }
        let rate = Int(readValue(device, kAudioDevicePropertyNominalSampleRate, default: Float64(0)))
        return "\(how), \(outputChannelCount(device)) channels, \(rate) Hz"
    }

    // MARK: - What the main thread may know

    /// The Mac's sound devices as last seen from the devices queue. The main thread reads
    /// this picture and never asks the sound system itself (see `queue`): the menu, the
    /// Settings window and the spoken descriptions all use it.
    struct Known {
        var outputs: [OutputDevice] = []
        /// The output in use.
        var outputUID = ""
        /// How the output in use is connected, its channels and its rate (never its name).
        var outputKind = "unknown"
        var inputName = String(localized: "Microphone")
        /// Who has the microphone of the headset in use open, if it is one and anyone has.
        var headsetMicrophone: HeadsetMicrophone.Use?
    }

    /// Posted on the main thread when another app has opened the microphone of the headset
    /// in use, which can end the split: see `HeadsetMicrophone`.
    static let headsetMicrophoneTaken = Notification.Name("VoiceOverAudioSplit.headsetMicrophoneTaken")

    private static let knownDevices = OSAllocatedUnfairLock<Known>(uncheckedState: Known())
    static var known: Known { knownDevices.withLockUnchecked { $0 } }

    /// Looks at the devices again, on the devices queue. `done`, when given, hears the new
    /// picture on the main thread.
    static func refresh(then done: ((Known) -> Void)? = nil) {
        queue.async {
            let fresh = look()
            if let done { DispatchQueue.main.async { done(fresh) } }
        }
    }

    /// Takes the picture. On the devices queue.
    @discardableResult
    private static func look() -> Known {
        let output = defaultOutputDevice()
        let headset = HeadsetMicrophone.look(at: output)
        let fresh = Known(outputs: outputDevices(),
                          outputUID: readString(output, kAudioDevicePropertyDeviceUID) ?? "",
                          outputKind: kind(of: output) + (headset.use == nil ? "" : ", the headset's own microphone in use"),
                          inputName: readString(defaultInputDevice(), kAudioObjectPropertyName) ?? String(localized: "Microphone"),
                          headsetMicrophone: headset.use)
        let before = knownDevices.withLockUnchecked { known in
            defer { known = fresh }
            return known.headsetMicrophone
        }
        guard watchingInputs else { return fresh }
        listen(to: headset.microphones)
        if before != headset.use {
            // (How many apps, and not which: the log may be sent with a report.)
            log(headset.use.map { "The headset's own microphone is in use by \($0.apps.count) other app(s)\($0.thisApp ? " and by this one" : "")." }
                ?? "The headset's own microphone is free again.")
        }
        // What was on already when the app started is not news.
        if lookedBefore, HeadsetMicrophone.isNews(before: before, now: headset.use) {
            DispatchQueue.main.async { NotificationCenter.default.post(name: headsetMicrophoneTaken, object: nil) }
        }
        lookedBefore = true
        return fresh
    }

    /// The headset's microphones being listened to for coming on and going off. Set and
    /// used on the devices queue.
    nonisolated(unsafe) private static var headsetListeners: (microphones: [AudioDeviceID], tokens: [AudioListeners.Token]) = ([], [])
    nonisolated(unsafe) private static var lookedBefore = false

    /// macOS says when a microphone comes on or goes off, so there is nothing to look for
    /// in between. On the devices queue.
    private static func listen(to microphones: [AudioDeviceID]) {
        guard microphones != headsetListeners.microphones else { return }
        headsetListeners.tokens.forEach(AudioListeners.remove)
        headsetListeners = (microphones, microphones.compactMap { microphone in
            AudioListeners.add(microphone, address(kAudioDevicePropertyDeviceIsRunningSomewhere)) {
                queue.async {
                    lookSoon()
                    // Once more a little later: who has it open, and how many channels a
                    // Bluetooth headset is left with, can follow a moment after.
                    queue.asyncAfter(deadline: .now() + 2) { look() }
                }
            }
        })
    }

    /// Devices change in bursts (a headset connecting fires several changes in a second):
    /// one look once they settle. On the devices queue.
    nonisolated(unsafe) private static var pendingLook: DispatchWorkItem?
    private static func lookSoon() {
        pendingLook?.cancel()
        let work = DispatchWorkItem { look() }
        pendingLook = work
        queue.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    // MARK: - Output device

    /// The device the user picked with the shortcut, held for a short time.
    /// AirPods automatic switching can take the sound back a second or two after
    /// a switch (for example while a call app is using audio); within this window
    /// the choice is put back, a few times at most.
    private static let heldChoice = OSAllocatedUnfairLock<(device: AudioDeviceID, from: AudioDeviceID, until: Date, restores: Int)?>(uncheckedState: nil)
    /// Set and looked at on the devices queue; let go of from the main thread too.
    private static var held: (device: AudioDeviceID, from: AudioDeviceID, until: Date, restores: Int)? {
        get { heldChoice.withLockUnchecked { $0 } }
        set { heldChoice.withLockUnchecked { $0 = newValue } }
    }
    nonisolated(unsafe) private static var watchingOutput = false

    /// Switches to the next output device and returns its name. On the devices queue.
    static func nextOutputDevice() -> String? {
        let devices = outputDevices()
        guard !devices.isEmpty else { return nil }
        // Step on from the device the user last picked, even if macOS has just taken it back.
        let current = held.map { $0.until > Date() ? $0.device : defaultOutputDevice() } ?? defaultOutputDevice()
        let index = devices.firstIndex { $0.id == current }.map { ($0 + 1) % devices.count } ?? 0
        let next = devices[index]
        let from = defaultOutputDevice()
        guard setDefaultOutput(next.id) else { return nil }
        held = (next.id, from, Date().addingTimeInterval(20), 0)
        watchOutput()
        return next.name
    }

    /// The output device in use now.
    static var currentOutputDevice: AudioDeviceID { defaultOutputDevice() }

    /// Stops holding the chosen output device.
    static func releaseHold() {
        held = nil
    }

    /// Sets both the main output and the alert-sound output. On the devices queue.
    @discardableResult
    static func setDefaultOutput(_ device: AudioDeviceID) -> Bool {
        MainThreadRule.check("changing the sound output")
        var id = device
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil,
                                                UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        var systemAddr = address(kAudioHardwarePropertyDefaultSystemOutputDevice)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &systemAddr, 0, nil,
                                   UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        if status != noErr { log("Could not switch output device (OSStatus \(status))") }
        return status == noErr
    }

    private static func watchOutput() {
        guard !watchingOutput else { return }
        watchingOutput = true
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue) { _, _ in
            guard let choice = held, choice.until > Date() else { return }
            let current = defaultOutputDevice()
            guard current != choice.device, outputDevices().contains(where: { $0.id == choice.device }),
                  outputDevices().contains(where: { $0.id == current }) else { return }
            // Only undo the Bluetooth device that was switched away from taking the sound back
            // on its own. Speakers or headphones chosen in Control Center, plugged in, or
            // newly connected, are the user's choice.
            let transport: UInt32 = readValue(current, kAudioDevicePropertyTransportType, default: UInt32(0))
            guard current == choice.from,
                  transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else {
                held = nil
                return
            }
            let taker = outputDevices().first { $0.id == current }?.name ?? String(localized: "Another device")
            if choice.restores < 8 {
                heldChoice.withLockUnchecked { $0?.restores += 1 }
                log("Output taken back by another device; restoring the chosen one.")
                queue.asyncAfter(deadline: .now() + 0.3) { setDefaultOutput(choice.device) }
            } else {
                held = nil
                log("Output keeps being taken back by another device; giving up.")
                DispatchQueue.main.async {
                    Announcer.say(String(localized: "\(taker) keeps taking the sound back. To stop this, open \(taker) in System Settings and set Connect to This Mac to When Last Connected to This Mac."))
                }
            }
        }
    }

    // MARK: - Microphone

    enum MicResult { case muted, unmuted, unsupported }

    /// Muting covers every microphone, because macOS can switch the active one at
    /// any moment (for example AirPods automatic switching). Saved, so a restart
    /// keeps you muted.
    private(set) static var isMicMuted: Bool {
        get { UserDefaults.standard.bool(forKey: "micMuted") }
        set { UserDefaults.standard.set(newValue, forKey: "micMuted") }
    }

    /// Volumes of microphones we muted by turning them down, so they can be restored.
    private static var savedVolumes: [String: Float] {
        get { UserDefaults.standard.dictionary(forKey: "savedMicVolumes") as? [String: Float] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "savedMicVolumes") }
    }

    /// Microphones we muted by their mute switch, so that one unplugged while muted, and
    /// plugged in again after the unmuting, is given its sound back too. (macOS remembers
    /// a device's switch, and nothing in System Settings shows or changes it.)
    private static var switchedOff: [String] {
        get { UserDefaults.standard.stringArray(forKey: "mutedMicSwitches") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "mutedMicSwitches") }
    }

    nonisolated(unsafe) private static var watchingInputs = false

    private static func defaultInputDevice() -> AudioDeviceID {
        readValue(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice,
                  default: AudioDeviceID(kAudioObjectUnknown))
    }

    /// The microphone in use, as last seen (see `known`): safe to ask on any thread.
    static var inputDeviceName: String { known.inputName }

    /// Real microphones, leaving out virtual and aggregate devices.
    private static func inputDevices() -> [AudioDeviceID] {
        readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioDeviceID.self)
            .filter { device in
                let transport = readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0))
                return transport != kAudioDeviceTransportTypeVirtual && transport != kAudioDeviceTransportTypeAggregate
                    && channelCount(device, scope: kAudioObjectPropertyScopeInput) > 0
            }
    }

    private static func deviceUID(_ device: AudioDeviceID) -> String {
        readString(device, kAudioDevicePropertyDeviceUID) ?? "\(device)"
    }

    /// Call at launch: keeps microphones muted across restarts and device changes, and
    /// keeps the picture of the devices up to date. Returns at once: all of it, the
    /// listeners included, is set up on the devices queue. This is the app's first word with
    /// the sound system, and at login, with a headset still connecting, that first word
    /// can be slow to get an answer; the menu bar icon and the shortcuts don't wait for it.
    static func start() {
        queue.async {
            guard !watchingInputs else { return }
            watchingInputs = true
            look()
            if isMicMuted { muteAll() }
            // A microphone that appears or becomes active while muted gets muted too.
            for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
                var addr = address(selector)
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue) { _, _ in
                    lookSoon()
                    if isMicMuted { muteNewcomers() }
                    // A microphone turned down while muted, and unplugged before unmuting, comes back at its volume.
                    else {
                        let saved = savedVolumes, switched = switchedOff
                        // Nothing was turned down or off, so there is nothing to look for: most changes end here.
                        guard !saved.isEmpty || !switched.isEmpty else { return }
                        for device in inputDevices() {
                            let uid = deviceUID(device)
                            if saved[uid] != nil || switched.contains(uid) { _ = setMuted(device, false) }
                        }
                    }
                }
            }
            var output = address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, queue) { _, _ in lookSoon() }
        }
    }

    /// Mutes or unmutes every microphone. On the devices queue.
    static func toggleMicrophone() -> MicResult {
        let muting = !isMicMuted
        let inUse = defaultInputDevice()
        let results = inputDevices().map { (device: $0, done: setMuted($0, muting)) }
        remember(results, muting: muting)
        let outcome = micOutcome(muting: muting, results: results.map { (inUse: $0.device == inUse, done: $0.done) })
        switch outcome {
        case .muted: isMicMuted = true
        case .unmuted: isMicMuted = false
        case .unsupported:
            // Not muted where it counts: the ones that did take it are given back, so no
            // microphone is left off behind an app that says nothing is muted.
            if muting { for result in results where result.done { _ = setMuted(result.device, false) } }
            liveNames.withLock { $0 = [] }
        }
        return outcome
    }

    /// Posted on the main thread, with the names, when a microphone that can't be muted from
    /// here turns up while the app is muted.
    static let microphoneStayedLive = Notification.Name("VoiceOverAudioSplit.microphoneStayedLive")

    private static let liveNames = OSAllocatedUnfairLock<[String]>(initialState: [])

    /// The microphones that would not be muted and can still be heard while the app is
    /// muted. Safe to ask on any thread. (Until the audit of 28 December 2026 what became
    /// of each was thrown away, at launch and when one was plugged in, and in a call on a
    /// USB microphone without a mute the menu and System Status went on saying "Microphone
    /// muted".)
    static var stillLive: [String] { isMicMuted ? liveNames.withLock { $0 } : [] }

    /// Mutes every real microphone and remembers those that refused. On the devices queue.
    private static func muteAll() {
        remember(inputDevices().map { (device: $0, done: setMuted($0, true)) }, muting: true)
    }

    /// While muted: mutes what has turned up, and tells of one that can't be muted.
    private static func muteNewcomers() {
        let known = liveNames.withLock { $0 }
        func newOnes() -> [String] { liveNames.withLock { $0 }.filter { !known.contains($0) } }
        muteAll()
        guard !newOnes().isEmpty else { return }
        // A headset that was connected this moment may not have its mute ready yet: only
        // one that refuses a second time is told of.
        queue.asyncAfter(deadline: .now() + 0.7) {
            guard isMicMuted else { return }
            muteAll()
            let new = newOnes()
            if !new.isEmpty { DispatchQueue.main.async { NotificationCenter.default.post(name: microphoneStayedLive, object: new) } }
        }
    }

    /// iPhones whose microphone is watched for being opened. On the devices queue.
    private static var watchedPhones = Set<AudioDeviceID>()

    /// An iPhone's microphone that refused counts from the moment an app opens it, which
    /// changes nothing about the devices: it was live for a whole call without a word.
    private static func watch(phone device: AudioDeviceID) {
        guard watchedPhones.insert(device).inserted else { return }
        var addr = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        AudioObjectAddPropertyListenerBlock(device, &addr, queue) { _, _ in if isMicMuted { muteNewcomers() } }
    }

    private static func remember(_ results: [(device: AudioDeviceID, done: Bool)], muting: Bool) {
        let inUse = defaultInputDevice()
        if muting { for result in results where !result.done && isPhone(result.device) { watch(phone: result.device) } }
        let names = muting ? results.filter { !$0.done && matters($0.device, inUse: inUse) }.map {
            readString($0.device, kAudioObjectPropertyName) ?? deviceUID($0.device)
        } : []
        liveNames.withLock { $0 = names }
    }

    /// An iPhone nearby is listed as a microphone all day long: it counts once it is used.
    private static func matters(_ device: AudioDeviceID, inUse: AudioDeviceID) -> Bool {
        guard isPhone(device) else { return true }
        return device == inUse || readValue(device, kAudioDevicePropertyDeviceIsRunningSomewhere, default: UInt32(0)) != 0
    }

    private static func isPhone(_ device: AudioDeviceID) -> Bool {
        let transport = readValue(device, kAudioDevicePropertyTransportType, default: UInt32(0))
        return transport == kAudioDeviceTransportTypeContinuityCaptureWired || transport == kAudioDeviceTransportTypeContinuityCaptureWireless
    }

    /// Whether a device is still there, of whatever kind. On the devices queue.
    static func isThere(_ device: AudioDeviceID) -> Bool {
        readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioDeviceID.self).contains(device)
    }

    /// "Microphone muted", with any that isn't.
    static func mutedWords(stillLive names: [String]) -> String {
        guard !names.isEmpty else { return String(localized: "Microphone muted") }
        return String(localized: "Microphone muted, but not \(ListFormatter.localizedString(byJoining: names)): it can't be muted from here, and can still be heard")
    }

    /// What a round of muting or unmuting came to. `results` has one entry for each real
    /// microphone: whether it is the one in use, and whether it took the change.
    ///
    /// "Muted" is said only when the microphone in use was muted. (Until the audit of
    /// 9 December 2026 it was said when any microphone was: in a call on a USB microphone
    /// with no mute of its own, the built-in one took the mute, the app said "Microphone
    /// muted", and the call went on hearing everything.) Unmuting always ends the muted
    /// state, whatever is plugged in at that moment: with the lid closed and only such a
    /// USB microphone there, the app used to stay "muted" for good.
    static func micOutcome(muting: Bool, results: [(inUse: Bool, done: Bool)]) -> MicResult {
        guard muting else { return .unmuted }
        guard results.contains(where: \.done) else { return .unsupported }
        if results.contains(where: { $0.inUse && !$0.done }) { return .unsupported }
        return .muted
    }

    /// Mutes or unmutes one microphone, by its mute switch or, if it has none, by
    /// turning its volume to zero and back. Returns whether it worked.
    private static func setMuted(_ device: AudioDeviceID, _ muted: Bool) -> Bool {
        MainThreadRule.check("muting a microphone")
        var settable: DarwinBoolean = false
        var muteAddr = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeInput)
        if AudioObjectHasProperty(device, &muteAddr),
           AudioObjectIsPropertySettable(device, &muteAddr, &settable) == noErr, settable.boolValue {
            var value: UInt32 = muted ? 1 : 0
            let done = AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
            if done {
                let uid = deviceUID(device)
                var switched = switchedOff.filter { $0 != uid }
                if muted { switched.append(uid) }
                if switched != switchedOff { switchedOff = switched }
            }
            return done
        }

        var volumeAddr = address(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeInput)
        guard AudioObjectHasProperty(device, &volumeAddr),
              AudioObjectIsPropertySettable(device, &volumeAddr, &settable) == noErr, settable.boolValue
        else { return false }
        let uid = deviceUID(device)
        var volume: Float
        if muted {
            var current: Float = 1
            var size = UInt32(MemoryLayout<Float>.size)
            AudioObjectGetPropertyData(device, &volumeAddr, 0, nil, &size, &current)
            if current > 0 { savedVolumes[uid] = current }
            volume = 0
        } else {
            volume = savedVolumes[uid] ?? 0.75
            savedVolumes[uid] = nil
        }
        return AudioObjectSetPropertyData(device, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float>.size), &volume) == noErr
    }

    // MARK: - What's playing

    /// Names of the apps currently making sound, not counting VoiceOver or this app. On the
    /// devices queue.
    static func appsPlaying() -> [String] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var names: [String] = []
        for process in audioProcesses() {
            guard readValue(process.object, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0,
                  process.pid != getpid(), !isSpeechProcess(process) else { continue }
            let name = appName(for: process, among: running)
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// The app a sound comes from: the process itself if it is an app, otherwise
    /// the app whose bundle ID it extends (us.zoom.caphost → zoom.us).
    private static func appName(for process: AudioProcess, among apps: [NSRunningApplication]) -> String {
        if let app = apps.first(where: { $0.processIdentifier == process.pid }), let name = app.localizedName {
            return name
        }
        if process.bundleID.hasPrefix("com.apple.WebKit") { return String(localized: "a web page", comment: "Before \"is playing\": the sound comes from a web page") }
        let parts = process.bundleID.split(separator: ".")
        for length in stride(from: parts.count - 1, through: 2, by: -1) {
            let prefix = parts.prefix(length).joined(separator: ".")
            if let app = apps.first(where: { $0.bundleIdentifier?.hasPrefix(prefix) == true }), let name = app.localizedName {
                return name
            }
        }
        return NSRunningApplication(processIdentifier: process.pid)?.localizedName
            ?? (process.bundleID.isEmpty ? String(localized: "a system sound", comment: "Before \"is playing\": the sound comes from macOS itself") : process.bundleID)
    }
}
