// Controller.swift — the app's state and actions: the split, the volume
// balance, app volumes, quiet mode, presets, devices, the microphone and start
// at login. Applies Preferences to the Mixer, and runs the Splitter whenever
// any feature needs captured audio. Every change is confirmed with a tone and spoken.

import AppKit
import ServiceManagement

enum Side: String {
    case left, right
}

final class Controller {
    static let shared = Controller()

    private let defaults = UserDefaults.standard
    private let preferences = Preferences.shared
    private var splitter: Splitter?
    private var runningConfiguration: SplitConfiguration?

    /// Called after any change so open menus and windows can refresh.
    var onChange: (() -> Void)?

    /// The ear speech is in, or nil when the split is off. Saved, so the
    /// split comes back the same way after a restart or login.
    private(set) var activeSide: Side? {
        get { defaults.string(forKey: "activeSide").flatMap(Side.init(rawValue:)) }
        set { defaults.set(newValue?.rawValue, forKey: "activeSide") }
    }

    /// The ear used most recently, so the split can come back on that side.
    private var lastSide: Side {
        get { defaults.string(forKey: "lastSide").flatMap(Side.init(rawValue:)) ?? .left }
        set { defaults.set(newValue.rawValue, forKey: "lastSide") }
    }

    /// Decibels. Positive: speech louder than other sounds. Negative: other sounds louder.
    private(set) var balance: Int {
        get { clamp(defaults.integer(forKey: "balance")) }
        set { defaults.set(newValue, forKey: "balance") }
    }

    /// Everything except VoiceOver silenced. Not saved: a restart brings sound back.
    private(set) var quietAll = false

    /// VoiceOver's voice silenced (speech on demand). Not saved, for the same reason.
    private(set) var speechSilenced = false

    var startsAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    private func clamp(_ value: Int) -> Int {
        max(-preferences.balanceLimit, min(preferences.balanceLimit, value))
    }

    /// Restores the saved state at launch, without announcing it.
    func restore() {
        preferences.onChange = { [weak self] in self?.update() }
        // Capture can fail (permission turned off, an unusual output device); say so,
        // at most every half minute, instead of announcing a split that does nothing.
        NotificationCenter.default.addObserver(forName: Splitter.failed, object: nil, queue: .main) { [weak self] _ in
            self?.sayCouldNotStart(evenIfJustSaid: false)
        }
        NotificationCenter.default.addObserver(forName: Splitter.rulesLeftOut, object: nil, queue: .main) { [weak self] note in
            self?.sayRulesLeftOut(note.object as? [String] ?? [])
        }
        NotificationCenter.default.addObserver(forName: AudioSystem.microphoneStayedLive, object: nil, queue: .main) { [weak self] note in
            guard let names = note.object as? [String], AudioSystem.isMicMuted else { return }
            log("A microphone that can't be muted turned up while muted.")
            Tones.play(.micOn)
            Announcer.say(AudioSystem.mutedWords(stillLive: names))
            self?.onChange?()
        }
        NotificationCenter.default.addObserver(forName: AudioSystem.headsetMicrophoneTaken, object: nil, queue: .main) { [weak self] _ in
            self?.sayHeadsetMicrophoneTaken()
        }
        watchFrontApp()
        AudioSystem.start()
        SystemStatus.start()
        SystemEvents.start()
        update()
        if preferences.captionsOn { Captions.show() }
        if preferences.focusFrameOn { FocusFrame.show() }
        // A mute is kept across restarts, and was kept without a word: muted after
        // Monday's call, nobody heard you in Tuesday's. Said once the Mac has settled.
        if AudioSystem.isMicMuted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                let live = AudioSystem.stillLive
                // (After the watchdog's "it has started itself again", not over it.)
                Announcer.sayWhenQuiet(live.isEmpty ? String(localized: "Your microphone is still muted from last time. Use Mute Microphone to turn it on.")
                                                    : AudioSystem.mutedWords(stillLive: live), after: 0, unless: { !AudioSystem.isMicMuted })
            }
        }
        // An update can bring a built-in command on a key that one of the user's own had.
        if let lost = preferences.dropTakenKeys() { Announcer.sayWhenQuiet(lost, after: 12) }
    }

    // MARK: - Engine

    /// Whether any feature needs captured audio right now.
    private var engineNeeded: Bool {
        activeSide != nil || quietAll || speechSilenced || preferences.clarity || preferences.leveler || preferences.volumeLimit
            || preferences.oneEar != .off || preferences.earBalance != 0 || !preferences.appRules.isEmpty
            || preferences.hearingProfileOn || (preferences.ducking && activeSide != nil)
    }

    private func configuration() -> SplitConfiguration {
        SplitConfiguration(speechDeviceUID: preferences.speechDeviceUID.isEmpty ? nil : preferences.speechDeviceUID,
                           callMode: preferences.callMode,
                           callAppPrefixes: preferences.callApps.map(\.bundleID),
                           appRuleIDs: Self.ruleOrder(preferences.appRules))
    }

    /// The app rules in the order they get a place in the mix. With more of them than there
    /// are places, those that change something come first. (Otherwise as they are: a new
    /// order means building the audio again, a moment's gap in the sound.)
    static func ruleOrder(_ rules: [AppRule]) -> [String] {
        guard rules.count > Splitter.mostAppRules else { return rules.map(\.bundleID) }
        return (rules.filter { !$0.isDefault } + rules.filter(\.isDefault)).map(\.bundleID)
    }

    /// Pushes every setting to the Mixer, and starts, restarts or stops capture as needed.
    private func update() {
        let gains = Mixer.gains(balance: balance)
        Mixer.state = Mixer.State(split: activeSide, layout: preferences.layout,
                                  stereoOthers: preferences.stereoOthers,
                                  speechGain: gains.speech, othersGain: gains.others,
                                  quietAll: quietAll, speechMuted: speechSilenced,
                                  appRules: preferences.appRules)
        Mixer.duckingEnabled = preferences.ducking && activeSide != nil
        Mixer.duckGain = powf(10, -Float(preferences.duckingAmount) / 20)
        Mixer.clarityEnabled = preferences.clarity
        Mixer.levelerEnabled = preferences.leveler
        Mixer.limiterEnabled = preferences.volumeLimit
        Mixer.limiterCeiling = powf(10, Float(preferences.volumeLimitLevel) / 20)
        Mixer.oneEar = switch preferences.oneEar { case .off: -1; case .left: 0; case .right: 1 }
        let ear = Float(preferences.earBalance)
        Mixer.earGainLeft = ear > 0 ? powf(10, -ear / 20) : 1
        Mixer.earGainRight = ear < 0 ? powf(10, ear / 20) : 1
        AutoDescribe.update(enabled: preferences.autoDescribeImages)
        Mixer.hearingEnabled = preferences.hearingProfileOn
        if preferences.hearingProfileOn {
            Mixer.setHearing(left: HearingProfile.gains(for: preferences.hearingLeft),
                             right: HearingProfile.gains(for: preferences.hearingRight))
        }
        Hotkeys.modifier = preferences.modifier
        Hotkeys.layerWaits = preferences.layerWaits
        KeyMap.update(custom: preferences.customKeys, userCommands: preferences.userCommands)
        Announcer.useSystemVoice = speechSilenced
        Announcer.sendsSilentCopy = speechSilenced
        AudioHub.shared.applyMix(othersGain: activeSide == nil ? 1 : gains.others, quiet: quietAll,
                                 limit: preferences.volumeLimit ? Mixer.limiterCeiling : nil)
        AudioHub.shared.applySound(HubSoundSettings(oneEar: preferences.oneEar, earBalance: preferences.earBalance,
                                                    hearingOn: preferences.hearingProfileOn,
                                                    lossesLeft: preferences.hearingLeft, lossesRight: preferences.hearingRight))
        // (Captions show what speech history hears, so it runs while they are on.)
        SpeechHistory.shared.update(enabled: preferences.speechHistory || Captions.isShowing)
        KeepAudioAwake.update(enabled: preferences.keepAudioAwake)
        SystemEvents.updateClock()
        SensorWatch.update()
        CustomLabels.update(preferences.customLabels)
        VoiceCommand.shared.update(enabled: preferences.voiceCommand)
        BeepMode.update(active: speechSilenced && preferences.beepsWhenSilenced)
        ClipboardWatcher.update(enabled: preferences.announceClipboard)
        FrontAppEvents.update()
        updateSiteWatching()

        if !engineNeeded {
            if splitter != nil { log("Audio capture off.") }
            splitter?.stop()
            splitter = nil
            runningConfiguration = nil
        } else if splitter == nil || runningConfiguration != configuration() {
            // Devices, call apps and app rules change what is captured: rebuild.
            splitter?.stop()
            let configuration = configuration()
            let splitter = Splitter(configuration: configuration)
            splitter.start()
            self.splitter = splitter
            runningConfiguration = configuration
        } else if splitter?.couldNotStart == true {
            // Something was just asked of the sound, and the audio couldn't start earlier:
            // worth another try (quietly, and not at every change: see `Splitter.retry`).
            splitter?.retry()
        }
        onChange?()
    }

    private var lastFailureSaid = Date.distantPast
    static var couldNotStartMessage: String {
        String(localized: "The sound split couldn't start. Check System audio recording in Settings, under Permissions, and try another output device.")
    }

    /// Says that capture couldn't start: by itself at most every half minute, and always
    /// when the user has just asked for the split. (Once, though: a new start that fails is
    /// told by the notification and to the one who asked.)
    private func sayCouldNotStart(evenIfJustSaid: Bool) {
        guard Date().timeIntervalSince(lastFailureSaid) > (evenIfJustSaid ? 1 : 30) else { return }
        lastFailureSaid = Date()
        Announcer.say(Controller.couldNotStartMessage)
    }

    /// Says that something was turned on, once the audio that does it runs. When it can't be
    /// started, that is said instead, and `undo` takes the wish back. ("Everything but
    /// VoiceOver is quiet" was said with everything still to be heard, and "VoiceOver
    /// silenced" with VoiceOver talking on, the Mac's own voice beside it. With nothing else
    /// on, the audio is only starting at that moment, and whether it can is not known yet.)
    private func sayOnceRunning(_ tone: Tone, undo: (() -> Void)? = nil, _ message: @escaping () -> String) {
        answers += 1
        let mine = answers
        guard let splitter else {
            Tones.play(tone)
            return Announcer.say(message())
        }
        var said = false
        let sayIt = { [weak self] in
            // A later press has its own answer, which this one would come after.
            guard let self, !said, self.answers == mine else { return }
            said = true
            Tones.play(tone)
            Announcer.say(message())
        }
        let ended = { [weak self] (runs: Bool) in
            guard !runs else { return sayIt() }
            said = true
            undo?()
            self?.sayCouldNotStart(evenIfJustSaid: true)
        }
        splitter.couldNotStart ? splitter.retry(then: ended) : splitter.whenStarted(ended)
        // An output that is slow to answer (a headset asleep) can hold the start up for long:
        // the press is answered all the same, and put right if it comes to nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak splitter] in
            if let splitter, self?.splitter === splitter { sayIt() }
        }
    }

    /// Counts the answers given or on their way, so that an old one isn't said after a new one.
    private var answers = 0

    /// More apps with a sound setting of their own are playing than there is room for.
    private func sayRulesLeftOut(_ bundleIDs: [String]) {
        let names = bundleIDs.compactMap { id in preferences.appRules.first { $0.bundleID == id && !$0.isDefault }?.name }
        guard !names.isEmpty else { return }
        // After the answer to the key that brought it about ("Spotify muted"), not over it.
        Announcer.sayWhenQuiet(String(localized: "Only \(Splitter.mostAppRules) apps can have sound settings of their own at the same time. Without them for now: \(ListFormatter.localizedString(byJoining: names))."), after: 1.2)
    }

    func stopForQuit() {
        splitter?.stopAndWait(seconds: 1.5)
    }

    // MARK: - Split

    /// Notes the side for the next start, and changes nothing now: for quitting.
    func rememberSide(_ side: Side) { activeSide = side }

    func setSide(_ side: Side?) {
        activeSide = side
        answers += 1
        if let side { lastSide = side } else { log("Split off.") }
        // The answer goes by the picture there is. Should it be out of date, what is missing
        // from the answer follows by itself (`sayHeadsetMicrophoneTaken`).
        if side != nil { AudioSystem.refresh() }
        update()
        // A split that couldn't start is tried again before anything is said of it. It
        // used to be announced as on, with its tone, at every press, and never tried again.
        guard side != nil, let splitter, splitter.couldNotStart else {
            Tones.play(tone(for: side))
            Announcer.say(withHeadsetNotice(describeSplit()))
            // One that has only just been started may still come to nothing, and that is told
            // each time it was asked for. (By the notification alone, at most every half
            // minute: a second try inside it was "Speech left", and nothing more.)
            if side != nil {
                splitter?.whenStarted { [weak self] runs in
                    if !runs, self?.activeSide != nil { self?.sayCouldNotStart(evenIfJustSaid: true) }
                }
            }
            return
        }
        splitter.retry { [weak self] runs in
            guard let self else { return }
            guard runs else { return self.sayCouldNotStart(evenIfJustSaid: true) }
            Tones.play(self.tone(for: self.activeSide))
            Announcer.say(self.withHeadsetNotice(self.describeSplit()))
        }
    }

    /// Pressing the side that is already active turns the split off.
    func toggle(_ side: Side) {
        setSide(activeSide == side ? nil : side)
    }

    // MARK: - A headset whose microphone is in use

    private var headsetNotices = HeadsetMicrophone.Notices()

    /// Who has the headset's microphone open, when that can spoil the split being heard now:
    /// the split is on, running, and plays both its sides in the same headset. From the
    /// picture of the devices kept for the main thread.
    private var headsetMicrophoneInTheWay: HeadsetMicrophone.Use? {
        guard preferences.announceHeadsetMicrophone, activeSide != nil, speechDeviceName == nil,
              splitter?.couldNotStart != true else { return nil }
        return AudioSystem.known.headsetMicrophone
    }

    private func headsetNotice(asked: Bool) -> String? {
        guard let use = headsetMicrophoneInTheWay,
              let text = HeadsetMicrophone.explanation(of: use, voiceCommandsOn: preferences.voiceCommand),
              headsetNotices.allow(asked: asked) else { return nil }
        return text
    }

    /// "Speech left, other sounds right", and why it may not be heard that way.
    private func withHeadsetNotice(_ message: String) -> String {
        [message, headsetNotice(asked: true)].compactMap { $0 }.joined(separator: ". ")
    }

    /// Another app has just opened the headset's microphone while the split is on: a call
    /// began, and the split that was there a moment ago is gone. Said a few seconds on, once
    /// nothing else is being said: "zoom.us is using the microphone" (see `SensorWatch`)
    /// comes at the same moment, and whichever is said second cuts the first one off.
    private func sayHeadsetMicrophoneTaken(tries: Int = 3, after delay: TimeInterval = 3) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.headsetMicrophoneInTheWay != nil else { return }
            let busy = Announcer.speakingUntil.timeIntervalSinceNow
            if busy > 0, tries > 0 { return self.sayHeadsetMicrophoneTaken(tries: tries - 1, after: busy + 0.5) }
            guard let text = self.headsetNotice(asked: false) else { return }
            Announcer.say(text)
        }
    }

    // MARK: - Descriptions

    /// From the picture of the devices kept for the main thread: this is asked for by the
    /// menu, by every spoken description and by presets that switch on their own, and must
    /// never wait on the sound system.
    private var speechDeviceName: String? {
        let known = AudioSystem.known
        return Self.speechDevice(chosen: preferences.speechDeviceUID, output: known.outputUID, among: known.outputs)
    }

    /// The device speech goes to, when it isn't the one the Mac plays on already. (AirPods
    /// chosen for speech become the Mac's output when they connect: both sides then play in
    /// them, split left and right, and the app went on saying there were two devices.)
    static func speechDevice(chosen uid: String, output: String, among devices: [OutputDevice]) -> String? {
        guard !uid.isEmpty, uid != output else { return nil }
        return devices.first { $0.uid == uid }?.name
    }

    /// "Speech left, other sounds right", "Audio split off", and so on.
    func describeSplit() -> String {
        guard let side = activeSide else { return String(localized: "Audio split off") }
        // Not "Speech left, other sounds right" while nothing is being split.
        if splitter?.couldNotStart == true { return String(localized: "The sound split is on but couldn't start") }
        if let device = speechDeviceName { return String(localized: "Speech on \(device), other sounds on the other device") }
        // Whole sentences for each case, so each language can word them naturally.
        switch (preferences.layout, side) {
        case (.opposite, .left): return String(localized: "Speech left, other sounds right")
        case (.opposite, .right): return String(localized: "Speech right, other sounds left")
        case (.speechBoth, .left): return String(localized: "Speech in both ears, other sounds right")
        case (.speechBoth, .right): return String(localized: "Speech in both ears, other sounds left")
        case (.othersBoth, .left): return String(localized: "Speech left, other sounds in both ears")
        case (.othersBoth, .right): return String(localized: "Speech right, other sounds in both ears")
        }
    }

    static func describe(balance: Int) -> String {
        if balance == 0 { return String(localized: "Speech and other sounds equal volume") }
        return balance > 0 ? String(localized: "Speech \(balance) decibels louder") : String(localized: "Other sounds \(-balance) decibels louder")
    }

    private func tone(for side: Side?) -> Tone {
        guard let side else { return .off }
        if speechDeviceName != nil || preferences.layout == .speechBoth { return .speechBoth }
        return side == .left ? .speechLeft : .speechRight
    }

    /// Says what is on, for the status shortcut.
    func announceStatus() {
        var parts = [describeSplit()]
        // With the split on, its own sentence says so.
        if activeSide == nil, engineNeeded, splitter?.couldNotStart == true {
            parts.append(String(localized: "The sound couldn't be started, so what follows has no effect yet"))
        }
        if activeSide != nil {
            if let use = headsetMicrophoneInTheWay, HeadsetMicrophone.explanation(of: use, voiceCommandsOn: preferences.voiceCommand) != nil {
                parts.append(String(localized: "Headset microphone in use, so both ears may sound the same"))
            }
            parts.append(Self.describe(balance: balance))
            if preferences.ducking { parts.append(String(localized: "Other sounds lower while VoiceOver speaks")) }
        }
        if quietAll { parts.append(String(localized: "Everything but VoiceOver is quiet")) }
        if speechSilenced { parts.append(String(localized: "VoiceOver is silenced")) }
        if preferences.oneEar != .off { parts.append(preferences.oneEar.title) }
        if preferences.clarity { parts.append(String(localized: "Speech clarity on")) }
        if preferences.leveler { parts.append(String(localized: "Loud media evened out")) }
        if preferences.volumeLimit { parts.append(String(localized: "Volume limit on")) }
        if AudioSystem.isMicMuted { parts.append(AudioSystem.mutedWords(stillLive: AudioSystem.stillLive)) }
        Tones.play(.status)
        Announcer.say(parts.joined(separator: ". "))
    }

    // MARK: - Balance

    /// Changes the balance. The balance only affects what you hear while the
    /// split is running, so this turns the split back on (last ear used) if it is off.
    func changeBalance(by delta: Int) {
        balance = clamp(balance + delta)
        log("Balance \(balance) dB.")
        var message = Self.describe(balance: balance)
        let turnsOn = activeSide == nil
        if turnsOn {
            activeSide = lastSide
            message = describeSplit() + ". " + message
        }
        update()
        Tones.play(delta > 0 ? .louder : .quieter)
        Announcer.say(turnsOn ? withHeadsetNotice(message) : message)
    }

    func resetBalance() {
        balance = 0
        update()
        Tones.play(.status)
        Announcer.say(Self.describe(balance: 0))
    }

    // MARK: - Quiet everything but VoiceOver

    func toggleQuiet() {
        quietAll.toggle()
        answers += 1
        update()
        guard quietAll else {
            Tones.play(.unquiet)
            return Announcer.say(String(localized: "Other sounds back"))
        }
        sayOnceRunning(.quiet, undo: { [weak self] in
            self?.quietAll = false
            self?.update()
        }) { String(localized: "Everything but VoiceOver is quiet") }
    }

    // MARK: - Commands

    /// Runs a keyboard command (from a shortcut, the layer, or the menu).
    func run(_ command: Command) {
        // A command is someone at the Mac, whatever notification may have been missed.
        Away.note(.acted)
        let app = NSApp.delegate as? AppDelegate
        defer { NotificationCenter.default.post(name: .commandRan, object: command) }
        // (Nothing offers one that this copy doesn't have.)
        guard command.isOffered else { return Announcer.say(AX.refusedMessage) }
        switch command {
        case .speechLeft: toggle(.left)
        case .speechRight: toggle(.right)
        case .speechLouder: changeBalance(by: preferences.balanceStep)
        case .othersLouder: changeBalance(by: -preferences.balanceStep)
        case .status: announceStatus()
        case .menu: app?.popUpMenu()
        case .quiet: toggleQuiet()
        case .playing: announcePlaying()
        case .appLouder: changeFrontAppVolume(by: 3)
        case .appQuieter: changeFrontAppVolume(by: -3)
        case .appMute: toggleFrontAppMute()
        case .device: nextOutputDevice()
        case .microphone: toggleMicrophone()
        case .silence: toggleSilence()
        case .readItem: readItem()
        case .history: app?.showHistory()
        case .clipboard: sayClipboard()
        case .camera: checkCamera()
        case .layer:
            Tones.play(.status)
            Announcer.say(String(localized: "Layer"))
        case .describeImage: app?.showAssistant(describingImage: true)
        case .assistant: app?.showAssistant(describingImage: false)
        case .analyzeText: analyzeClipboard()
        case .research: app?.showResearch()
        case .systemStatus: announceSystemStatus()
        case .resourceMonitor: MainActor.assumeIsolated { ResourceMonitor.announce() }
        case .screenOCR: MainActor.assumeIsolated { ScreenOCR.shared.capture(thenNavigate: true) }
        case .watchWindow: MainActor.assumeIsolated { ScreenWatch.shared.toggle() }
        case .whatsNext: MainActor.assumeIsolated { Agenda.whatsNext() }
        case .progressTones: toggleProgressTones()
        case .indentTones: toggleIndentTones()
        case .sayIndentation: IndentTones.sayCurrent()
        case .docReader: app?.showDocReader()
        case .scanAndRead: app?.showScan()
        case .captions: toggleCaptions()
        case .focusFrame: toggleFocusFrame()
        case .audioHub: app?.showAudioHub()
        case .hubPlayPause: AudioHub.shared.togglePlay()
        case .rescueVoiceOver: MainActor.assumeIsolated { VoiceOverRescue.restart() }
        case .compareText:
            CompareModel.shared.step()
            if CompareModel.shared.original == nil { app?.showCompare() }
        case .voiceOverCommands: app?.showVoiceOverCommands()
        case .reportBug: app?.showBugReport()
        case .readWindow: ScreenText.readFrontWindow()
        case .describeVideo: AssistantModel.shared.describeImage(.video)
        case .openDownload: SystemEvents.openLatestDownload()
        case .micCheck: MicCheck.run()
        case .colorIdentifier: ColorIdentifier.identify()
        case .lightDetector: LightDetector.toggle()
        case .commandPalette: app?.showPalette()
        case .inputHelp: InputHelp.toggle()
        case .tutorial: app?.showTutorial()
        case .translate:
            // After the window has appeared: it only reacts to requests made while it's
            // showing. (The clipboard is read off the main thread and answers a moment later.)
            app?.showTranslate { TranslateModel.shared.loadClipboard { TranslateModel.shared.translate() } }
        case .audioMouse: AudioMouse.toggle()
        case .beepMode:
            preferences.beepsWhenSilenced.toggle()
            Announcer.say(preferences.beepsWhenSilenced ? String(localized: "Beeps on while VoiceOver is silenced") : String(localized: "Beeps off"))
        case .exportSettings: MainActor.assumeIsolated { SettingsTransfer.export() }
        case .importSettings: MainActor.assumeIsolated { SettingsTransfer.importFromFile() }
        case .diagnostics: MainActor.assumeIsolated { Diagnostics.save() }
        case .performance: Performance.announce()
        case .stopSpeaking: Announcer.stop()
        case .checkForUpdates: MainActor.assumeIsolated { Updater.shared.check(userInitiated: true) }
        case .sensorStatus: SensorWatch.queueSummary()
        case .customLabel: app?.showLabelEditor()
        case .placeMarker: PlaceMarkers.add()
        case .nextPlaceMarker: PlaceMarkers.next()
        case .doItForMe: app?.showDoItForMe()
        case .hearingProfile: app?.showHearingProfile()
        case .callCaptions: MainActor.assumeIsolated { CallCaptions.shared.toggle() }
        case .readLastCaption: MainActor.assumeIsolated { CallCaptions.shared.readLast() }
        case .copyCallTranscript: MainActor.assumeIsolated { CallCaptions.shared.copyTranscript() }
        case .meetingMuteStatus: MeetingHelpers.sayMuteStatus()
        case .meetingToggleMute: MeetingHelpers.toggleMute()
        case .meetingToggleVideo: MeetingHelpers.toggleVideo()
        case .meetingToggleHand: MeetingHelpers.toggleHand()
        case .meetingOpenChat: MeetingHelpers.openChat()
        case .meetingReadChat: MeetingHelpers.readChat()
        case .meetingWhoIsTalking: MeetingHelpers.sayWhoIsTalking()
        case .meetingLeave: MainActor.assumeIsolated { app?.confirmLeaveMeeting() }
        case .meetingChatAnnounce: MeetingHelpers.toggleChatAnnouncements()
        case .reminders: app?.showReminders()
        case .listReminders: Reminders.shared.speakList()
        case .cancelLastReminder: Reminders.shared.cancelLast()
        case .clipboardHistory: app?.showClipboardHistory()
        case .windowSwitcher: app?.showWindowSwitcher()
        case .objectFinder: app?.showObjectFinder()
        case .scanToPDF: MainActor.assumeIsolated { AccessiblePDF.makeFromCamera() }
        case .fileToPDF: MainActor.assumeIsolated { AccessiblePDF.makeFromFile() }
        case .autoDescribeImages: toggleAutoDescribe()
        case .screenRecording: MainActor.assumeIsolated { ScreenRecorder.shared.toggle() }
        case .importLesson:
            MainActor.assumeIsolated { CustomLessons.shared.importWithPanel { Announcer.say($0) } }
        case .exportStudentReport:
            if let message = MainActor.assumeIsolated({ LessonProgress.shared.exportWithPanel(csv: false) }) { Announcer.say(message) }
        case .documentCheck: app?.showDocumentCheck()
        case .brailleExport: app?.showBraille()
        case .codeReader: CodeReader.toggle()
        case .labelReader: LabelReader.toggle()
        case .moneyReader: MoneyReader.identify()
        case .practice: app?.showPractice()
        case .typingTrainer: app?.showTypingTrainer()
        case .voiceOverLessons: app?.showLessons()
        case .listenForCommand: VoiceCommand.shared.listenOnce()
        }
    }

    // MARK: - Speech on demand

    /// Silences VoiceOver's voice, or brings it back. VoiceOver keeps working;
    /// use Read Item to hear the item under the VoiceOver cursor while silenced.
    func toggleSilence() {
        speechSilenced.toggle()
        answers += 1
        update()
        guard speechSilenced else {
            Tones.play(.unquiet)
            return Announcer.say(String(localized: "VoiceOver speaking"))
        }
        sayOnceRunning(.quiet, undo: { [weak self] in
            self?.speechSilenced = false
            self?.update()
        }) { String(localized: "VoiceOver silenced. Read item speaks on request.") }
    }

    /// Speaks the item under the VoiceOver cursor.
    func readItem() {
        DispatchQueue.global(qos: .userInitiated).async {
            let text = VoiceOverText.itemUnderCursor()
            DispatchQueue.main.async {
                guard let text, !text.isEmpty else {
                    return Announcer.say(String(localized: "Nothing to read. Check that VoiceOver allows AppleScript control."))
                }
                Announcer.say(text)
            }
        }
    }

    private var secretAsked = Date.distantPast

    func sayClipboard() {
        Tones.play(.status)
        // A password manager's copy is said only when asked for twice, so a slip of the
        // finger doesn't speak a password aloud.
        // (Read off the main thread: fetching a big copy from a slow app held up every key.)
        let askedAgain = Date().timeIntervalSince(secretAsked) <= 10
        Clipboard.takeDescription(evenIfSecret: askedAgain) { [self] secret, description in
            guard let description else {
                let notice = String(localized: "The clipboard holds a password or other hidden text. Ask again within 10 seconds to hear it.")
                // From when it has been said: that alone takes eight of the ten.
                secretAsked = Date().addingTimeInterval(Announcer.speakingSeconds(notice))
                return Announcer.say(notice)
            }
            secretAsked = .distantPast
            Announcer.say(description)
        }
    }

    func toggleAutoDescribe() {
        guard OnDeviceAI.canSeeImages else { return Announcer.say(OnDeviceAI.status) }
        // It finds the pictures by asking the app under the cursor.
        guard preferences.autoDescribeImages || AX.reach != .refused else { return Announcer.say(AX.refusedMessage) }
        preferences.autoDescribeImages.toggle()
        Tones.play(.status)
        Announcer.say(preferences.autoDescribeImages
                      ? String(localized: "Images are described automatically when VoiceOver rests on them.")
                      : String(localized: "Automatic image descriptions off."))
    }

    /// Both tones listen to the app in front through the accessibility interface, which
    /// needs the same permission as the keyboard shortcuts.
    private func canListenToFrontApp() -> Bool {
        guard Hotkeys.isTrusted else {
            Announcer.say(String(localized: "Allow keyboard shortcuts in Settings first; this uses the same permission."))
            return false
        }
        guard AX.reach != .refused else {
            Announcer.say(AX.refusedMessage)
            return false
        }
        return true
    }

    func toggleProgressTones() {
        guard preferences.progressTones || canListenToFrontApp() else { return }
        preferences.progressTones.toggle()
        Tones.play(.status)
        Announcer.say(preferences.progressTones
            ? String(localized: "Progress bar tones on. A tone rises as a progress bar in the front app fills.")
            : String(localized: "Progress bar tones off"))
    }

    func toggleIndentTones() {
        guard preferences.indentTones || canListenToFrontApp() else { return }
        preferences.indentTones.toggle()
        Tones.play(.status)
        Announcer.say(preferences.indentTones
            ? String(localized: "Indentation tones on. Moving to a line that is indented differently plays a tone: higher means further in.")
            : String(localized: "Indentation tones off"))
    }

    func toggleCaptions() {
        if Captions.isShowing { Captions.hide() } else { Captions.show() }
        preferences.captionsOn = Captions.isShowing
        Announcer.say(Captions.isShowing ? String(localized: "Captions on") : String(localized: "Captions off"))
    }

    func toggleFocusFrame() {
        if FocusFrame.isShowing { FocusFrame.hide() } else { FocusFrame.show() }
        preferences.focusFrameOn = FocusFrame.isShowing
        Announcer.say(FocusFrame.isShowing ? String(localized: "Focus frame on") : String(localized: "Focus frame off"))
    }

    func announceSystemStatus() {
        Tones.play(.status)
        // The output's name and volume are asked of the sound system: not on the main thread.
        AudioSystem.queue.async {
            let summary = SystemStatus.summary()
            DispatchQueue.main.async { Announcer.say(summary) }
        }
    }

    /// Checks the clipboard and opens the Text Checker to step through the problems.
    func analyzeClipboard() {
        Tones.play(.status)
        TextCheckerModel.shared.checkClipboard()
        (NSApp.delegate as? AppDelegate)?.showTextChecker()
    }

    func checkCamera() {
        Tones.play(.status)
        Announcer.say(String(localized: "Checking the camera"))
        FaceCheck.shared.run { message in Announcer.say(message) }
    }

    // MARK: - Front app

    /// The last app in front other than this one. Opening this app's menu or
    /// windows brings it to the front, so the app before it is remembered.
    private var frontApp: NSRunningApplication?

    private func watchFrontApp() {
        let isMe = { (app: NSRunningApplication?) in app?.bundleIdentifier == Bundle.main.bundleIdentifier }
        if !isMe(NSWorkspace.shared.frontmostApplication) { frontApp = NSWorkspace.shared.frontmostApplication }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if !isMe(app) {
                self?.frontApp = app
                self?.applyAutomaticPreset(for: app)
                FrontAppEvents.update()
            }
        }
    }

    var frontAppName: String? { frontApp?.localizedName }
    /// The app in front, or the last one before this app's own windows came forward.
    var lastUsedApp: NSRunningApplication? { frontApp }

    /// The preset last switched on automatically, so switching between apps that
    /// share a preset doesn't announce it again.
    private var automaticPresetID: String?

    /// Switches to the preset chosen for this app in Settings, or the one for all
    /// other apps. Apps with neither leave the current settings alone.
    private func applyAutomaticPreset(for app: NSRunningApplication?) {
        guard let bundleID = app?.bundleIdentifier else { return }
        // In a browser, a preset for the current website wins (checked by the site timer).
        if SitePresets.browsers[bundleID] != nil, currentSitePresetID != nil { return }
        applyAutomaticPreset(id: appPresetID(for: bundleID), reason: bundleID)
    }

    private func appPresetID(for bundleID: String) -> String? {
        preferences.appPresets[bundleID] ?? (preferences.otherAppsPreset.isEmpty ? nil : preferences.otherAppsPreset)
    }

    private func applyAutomaticPreset(id presetID: String?, reason: String) {
        guard let presetID, presetID != automaticPresetID,
              let preset = preferences.presets.first(where: { $0.id.uuidString == presetID }) else { return }
        // Neither the preset's name nor which app or site: what's used when isn't logged.
        log("Automatic preset number \((preferences.presets.firstIndex(of: preset) ?? 0) + 1) for \(reason.hasPrefix("a website") ? "a website" : "an app").")
        // Switching with the app in front is expected: it doesn't ask to keep the sound.
        SoundSafety.shared.withoutAsking { applyPreset(preset, automatic: true) }
        automaticPresetID = presetID
    }

    // MARK: - Website presets

    private var siteTimer: Timer?

    private var checkingSite = false
    /// The website preset in effect, if the front browser is on a site that has one.
    private var currentSitePresetID: String?

    /// Checks the front browser's address every two seconds, only while website presets exist.
    private func updateSiteWatching() {
        if preferences.sitePresets.isEmpty {
            siteTimer?.invalidate()
            siteTimer = nil
            currentSitePresetID = nil
        } else if siteTimer == nil {
            siteTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkSite() }
        }
    }

    private func checkSite() {
        guard !Away.isAway else { return }
        guard let front = NSWorkspace.shared.frontmostApplication, let bundleID = front.bundleIdentifier,
              let script = SitePresets.browsers[bundleID] else { return }
        let rules = preferences.sitePresets
        // One question at a time: a browser slow to answer would otherwise collect a new
        // waiting thread every two seconds.
        guard !checkingSite else { return }
        // A browser slow to answer is asked less often (see Sparing). A check left out
        // changes nothing: the preset in effect stays.
        guard Sparing.mayAsk(bundleID) else { return }
        checkingSite = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let began = Sparing.clock
            // Asked every two seconds, so the script is made once and kept.
            let host = AppleScriptRunner.run(script, target: bundleID, logErrors: false, keep: true).flatMap { URL(string: $0)?.host() }
            Sparing.asked(bundleID, from: began)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkingSite = false
                let sitePreset = host.flatMap { SitePresets.match(host: $0, in: rules) }
                self.currentSitePresetID = sitePreset
                // Which website is never logged: PRIVACY.md promises addresses are never stored.
                self.applyAutomaticPreset(id: sitePreset ?? self.appPresetID(for: bundleID), reason: host != nil ? "a website in \(bundleID)" : bundleID)
            }
        }
    }

    var frontAppMuted: Bool {
        frontApp?.bundleIdentifier.flatMap { preferences.rule(for: $0) }?.muted ?? false
    }

    private func frontRule() -> AppRule? {
        guard let app = frontApp, let id = app.bundleIdentifier else { return nil }
        return preferences.rule(for: id) ?? AppRule(name: app.localizedName ?? id, bundleID: id)
    }

    func changeFrontAppVolume(by delta: Int) {
        guard var rule = frontRule() else { return Announcer.say(String(localized: "No app in front")) }
        rule.volume = max(-30, min(6, rule.volume + delta))
        rule.muted = false
        preferences.setRule(rule)
        update()
        sayOnceRunning(delta > 0 ? .louder : .quieter) { String(localized: "\(rule.name): \(Self.describe(appVolume: rule.volume))") }
    }

    func toggleFrontAppMute() {
        guard var rule = frontRule() else { return Announcer.say(String(localized: "No app in front")) }
        rule.muted.toggle()
        preferences.setRule(rule)
        update()
        sayOnceRunning(rule.muted ? .quiet : .unquiet) {
            rule.muted ? String(localized: "\(rule.name) muted") : String(localized: "\(rule.name) unmuted")
        }
    }

    static func describe(appVolume: Int) -> String {
        if appVolume == 0 { return String(localized: "normal volume") }
        return appVolume > 0 ? String(localized: "\(appVolume) decibels louder") : String(localized: "\(-appVolume) decibels quieter")
    }

    /// -100 to 100, as words: "middle", "left 50", "fully right".
    static func describe(position: Int) -> String {
        switch position {
        case 0: String(localized: "middle")
        case ...(-100): String(localized: "fully left")
        case 100...: String(localized: "fully right")
        case ..<0: String(localized: "left \(-position)")
        default: String(localized: "right \(position)")
        }
    }

    static func describe(tone: Int) -> String {
        if tone == 0 { return String(localized: "normal") }
        return tone > 0 ? String(localized: "plus \(tone) decibels") : String(localized: "minus \(-tone) decibels")
    }

    // MARK: - What's playing

    // The three commands below ask the sound system, so they do it on the devices queue and
    // come back to the main thread to speak: a device slow to answer (a headset asleep, the
    // Mac just woken) delays that one answer, not the menu and every other shortcut.

    func announcePlaying() {
        Tones.play(.status)
        AudioSystem.queue.async {
            let apps = AudioSystem.appsPlaying()
            DispatchQueue.main.async {
                switch apps.count {
                case 0: Announcer.say(String(localized: "Nothing else is playing"))
                case 1: Announcer.say(String(localized: "\(apps[0]) is playing"))
                default: Announcer.say(String(localized: "\(ListFormatter.localizedString(byJoining: apps)) are playing"))
                }
            }
        }
    }

    // MARK: - Devices and microphone

    func nextOutputDevice() {
        AudioSystem.queue.async {
            let before = AudioSystem.currentOutputDevice
            let name = AudioSystem.nextOutputDevice()
            // The kind of device, not its name (which is often "<someone>'s AirPods").
            if name != nil { log("Output switched: \(AudioSystem.kind(of: defaultOutputDevice())).") }
            DispatchQueue.main.async {
                guard let name else { return Announcer.say(String(localized: "Could not switch output")) }
                SoundSafety.shared.note("outputDevice", String(localized: "the output device"), restoreThen: { done in
                    AudioSystem.queue.async {
                        AudioSystem.releaseHold()
                        // A headset switched off since then can't be gone back to.
                        // (Among all devices: `outputDevices` leaves out several outputs in one
                        // and virtual ones, which can well be what the Mac was playing on.)
                        let back = AudioSystem.isThere(before) && AudioSystem.setDefaultOutput(before)
                        DispatchQueue.main.async { done(back) }
                    }
                })
                Tones.play(.device)
                Announcer.say(String(localized: "Output: \(name)"))
            }
        }
    }

    /// "Quiet everything" and "sound back" go to that state, and say so when it is so already.
    func quietEverything() {
        quietAll ? Announcer.say(String(localized: "Everything but VoiceOver is already quiet.")) : toggleQuiet()
    }

    func bringSoundBack() {
        quietAll ? toggleQuiet() : Announcer.say(String(localized: "Sound is already on."))
    }

    func toggleMicrophone() {
        AudioSystem.queue.async {
            let result = AudioSystem.toggleMicrophone()
            log("Microphones: \(result).")
            let using = AudioSystem.inputDeviceName, live = AudioSystem.stillLive
            DispatchQueue.main.async { [self] in
                switch result {
                case .muted where !live.isEmpty:
                    Tones.play(.micMuted)
                    Announcer.say(AudioSystem.mutedWords(stillLive: live))
                case .muted:
                    Tones.play(.micMuted)
                    // Every microphone is muted, the one voice commands listen on included.
                    Announcer.say(preferences.voiceCommand
                                  ? String(localized: "Microphone muted. Voice commands can't hear you until it is on again.")
                                  : String(localized: "Microphone muted"))
                case .unmuted:
                    Tones.play(.micOn)
                    Announcer.say(String(localized: "Microphone on, using \(using)"))
                case .unsupported:
                    Announcer.say(String(localized: "This microphone can't be muted from here"))
                }
                onChange?()
            }
        }
    }

    // MARK: - Presets

    func applyPreset(number: Int) {
        guard number >= 1, number <= preferences.presets.count else {
            return Announcer.say(String(localized: "No preset \(number)"))
        }
        applyPreset(preferences.presets[number - 1])
    }

    /// Chosen by hand, a preset ends the automatic one, so coming back to that app applies it again.
    func applyPreset(_ preset: Preset, automatic: Bool = false) {
        if !automatic { automaticPresetID = nil }
        preferences.layout = preset.layout
        preferences.stereoOthers = preset.stereoOthers
        preferences.ducking = preset.ducking
        preferences.duckingAmount = preset.duckingAmount
        preferences.callMode = preset.callMode
        preferences.clarity = preset.clarity
        preferences.leveler = preset.leveler
        preferences.volumeLimit = preset.volumeLimit
        preferences.volumeLimitLevel = preset.volumeLimitLevel
        preferences.oneEar = preset.oneEar
        preferences.earBalance = preset.earBalance
        // The split and the balance aren't preferences, so "Keep this sound setting?" is
        // told about them here; going back then restores the whole preset, not part of it.
        if balance != clamp(preset.balance) {
            SoundSafety.shared.note("balance", String(localized: "the balance")) { [balance] in
                self.balance = balance
                self.update()
            }
        }
        if activeSide != Side(rawValue: preset.split) {
            SoundSafety.shared.note("split", String(localized: "the split")) { [activeSide, lastSide] in
                self.activeSide = activeSide
                self.lastSide = lastSide
                self.update()
            }
        }
        balance = clamp(preset.balance)
        activeSide = Side(rawValue: preset.split)
        if let side = activeSide { lastSide = side }
        update()
        Tones.play(.preset)
        Announcer.say(String(localized: "\(preset.name). \(describeSplit())"))
    }

    /// Saves the current settings as a new preset.
    func saveCurrentAsPreset(named name: String) {
        let preset = Preset(name: name, split: activeSide?.rawValue ?? "off", balance: balance,
                            layout: preferences.layout, stereoOthers: preferences.stereoOthers,
                            ducking: preferences.ducking, duckingAmount: preferences.duckingAmount,
                            callMode: preferences.callMode, clarity: preferences.clarity,
                            leveler: preferences.leveler, volumeLimit: preferences.volumeLimit,
                            volumeLimitLevel: preferences.volumeLimitLevel, oneEar: preferences.oneEar,
                            earBalance: preferences.earBalance)
        preferences.presets.append(preset)
        Announcer.say(String(localized: "Saved preset \(name), number \(preferences.presets.count)"))
    }

    // MARK: - Login

    func toggleStartAtLogin() {
        do {
            if startsAtLogin {
                try SMAppService.mainApp.unregister()
                Announcer.say(String(localized: "Audio split will not start at login"))
            } else {
                try SMAppService.mainApp.register()
                Announcer.say(String(localized: "Audio split will start at login"))
            }
        } catch {
            Announcer.say(String(localized: "Could not change start at login. Check Login Items in System Settings."))
        }
        onChange?()
    }
}
