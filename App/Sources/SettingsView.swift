// SettingsView.swift — the Settings window: a sidebar of categories on the left, and the
// chosen category's sections on the right. Every control is a standard SwiftUI control with
// a text label, so VoiceOver reads it as-is.

import AppKit
import SwiftUI

/// The categories of Settings, in the sidebar's order (7 December 2026, the user's request,
/// after Guest House's settings). One page of twenty-one sections was long to move through
/// with VoiceOver; each section now belongs to one category, and Command with a category's
/// number shows it from anywhere in the window.
enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, sound, appsAndPresets, calls, voice, keys, tools, assistant, lowVision

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .sound: return String(localized: "Sound")
        case .appsAndPresets: return String(localized: "Apps and presets")
        case .calls: return String(localized: "Calls")
        case .voice: return String(localized: "Voice and announcements")
        case .keys: return String(localized: "Keys")
        case .tools: return String(localized: "Tools")
        case .assistant: return String(localized: "Assistant")
        case .lowVision: return String(localized: "Low vision")
        }
    }

    /// The picture beside the title. For sighted people only: VoiceOver reads the title.
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .sound: return "speaker.wave.2"
        case .appsAndPresets: return "square.grid.2x2"
        case .calls: return "phone"
        case .voice: return "mic"
        case .keys: return "keyboard"
        case .tools: return "wrench.and.screwdriver"
        case .assistant: return "sparkles"
        case .lowVision: return "eye"
        }
    }

    /// 1 to 9: with Command, the key that shows the category.
    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
}

/// Which category the Settings window shows. Kept while the app runs: the window opens
/// again on the category it was closed on, and a menu item can open it on its own category.
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()

    @Published var category: SettingsCategory = .general
    /// Raised each time a category is chosen with its Command key. VoiceOver's cursor is
    /// then put on the category's heading: the key changes what the window shows without
    /// moving the cursor, so nothing else would say that anything happened.
    @Published private(set) var jumps = 0

    func jump(to category: SettingsCategory) {
        self.category = category
        jumps += 1
    }
}

/// One of the three "Restore default…" buttons. Each replaced what the user had made at
/// one press, without a question or a word afterwards.
enum RestoreChoice: String, Identifiable, CaseIterable {
    case presets, callApps, keys

    var id: String { rawValue }

    var question: String {
        switch self {
        case .presets: String(localized: "Restore the default presets?")
        case .callApps: String(localized: "Restore the default call apps?")
        case .keys: String(localized: "Restore the default keys?")
        }
    }

    var consequence: String {
        switch self {
        case .presets: String(localized: "The presets you made are removed, and apps and websites stop using them.")
        case .callApps: String(localized: "The apps you added are taken off the list, and the ones you removed come back.")
        case .keys: String(localized: "Every key you chose for a command goes back to the key it came with.")
        }
    }

    var done: String {
        switch self {
        case .presets: String(localized: "Presets restored to the defaults.")
        case .callApps: String(localized: "Call apps restored to the defaults.")
        case .keys: String(localized: "Keys restored to the defaults.")
        }
    }
}

struct SettingsView: View {
    /// What is said when choosing a key takes it from another command: that command gets
    /// the key this one had, or is left without one. (It happened without a word.)
    static func keyMoved(other: String, to key: String?) -> String {
        if let key { return String(localized: "\(other) now has the key \(key).") }
        return String(localized: "\(other) now has no key.")
    }

    /// Whether the speech device pop-up needs a row for a chosen device that isn't
    /// among the connected ones.
    static func needsRow(saved: String, connected: [String]) -> Bool { !saved.isEmpty && !connected.contains(saved) }

    @ObservedObject var preferences = Preferences.shared
    @ObservedObject var navigation = SettingsNavigation.shared
    /// From the picture of the devices kept for the main thread (a window never asks the
    /// sound system itself), brought up to date when the window appears.
    @State private var devices: [OutputDevice] = AudioSystem.known.outputs
    @State private var appToAdd = ""
    @State private var ruleAppToAdd = ""
    @State private var newPresetName = ""
    @State private var restoring: RestoreChoice?
    @State private var presetToRemove: Preset?
    @State private var removingKey = false
    @State private var presetAppToAdd = ""
    @State private var apiKey = ""
    /// Looked up when the page with the key is shown, not on the main thread.
    @State private var hasAPIKey = false
    @State private var newSite = ""
    @AccessibilityFocusState private var headingFocused: Bool

    /// The sidebar's width, and the width of the sections beside it (as wide as the whole
    /// window was before it had a sidebar).
    static let sidebarWidth: CGFloat = 270, sectionsWidth: CGFloat = 560

    var body: some View {
        HStack(spacing: 0) {
            // A plain list beside the sections, not a NavigationSplitView: that one adds a
            // splitter VoiceOver stops on, and a sidebar that can be dragged shut.
            List(SettingsCategory.allCases, selection: chosenCategory) { category in
                Label(category.title, systemImage: category.symbol)
                    .accessibilityHint(String(localized: "Press Command \(category.number) to show these settings from anywhere in Settings."))
            }
            .listStyle(.sidebar)
            .accessibilityLabel(String(localized: "Categories"))
            // For the eye, what VoiceOver has as a hint on every category.
            .safeAreaInset(edge: .bottom) {
                Text(String(localized: "Command 1 to 9 shows a category from anywhere in Settings."))
                    .helpText()
                    .padding(10)
                    .accessibilityHidden(true)
            }
            .frame(width: Self.sidebarWidth)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(navigation.category.title)
                    .font(.title2.bold())
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocused)
                Form { sections(of: navigation.category) }
                    .formStyle(.grouped)
                    // A category starts at its top, not where the last one was scrolled to.
                    .id(navigation.category)
            }
            .frame(width: Self.sectionsWidth)
        }
        .frame(minHeight: 400, idealHeight: 720, maxHeight: .infinity)
        .background { categoryKeys }
        .alert(restoring?.question ?? "", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
               presenting: restoring) { choice in
            Button(String(localized: "Restore"), role: .destructive) { restore(choice) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { choice in
            Text(choice.consequence)
        }
        .onChange(of: navigation.jumps) { headingFocused = true }
        .onAppear { AudioSystem.refresh { devices = $0.outputs } }
    }

    private func restore(_ choice: RestoreChoice) {
        switch choice {
        case .presets:
            preferences.presets = Preset.defaults
            preferences.forgetMissingPresets()
        case .callApps:
            preferences.callApps = CallApp.defaults
        case .keys:
            preferences.customKeys = [:]
            let lost = preferences.dropTakenKeys()
            KeyMap.update(custom: preferences.customKeys, userCommands: preferences.userCommands)
            return Announcer.say([choice.done, lost].compactMap { $0 }.joined(separator: " "))
        }
        Announcer.say(choice.done)
    }

    /// The sidebar's selection. A list can be left with nothing selected (a click below
    /// its last row); the window then keeps showing the category it had.
    private var chosenCategory: Binding<SettingsCategory?> {
        Binding(get: { navigation.category },
                set: { if let category = $0 { navigation.category = category } })
    }

    /// Command-1 to Command-9, from anywhere in the window. Buttons nobody sees or hears:
    /// the sidebar's rows are what VoiceOver reads, and each one's hint says its key.
    private var categoryKeys: some View {
        ForEach(SettingsCategory.allCases) { category in
            Button(category.title) { navigation.jump(to: category) }
                .keyboardShortcut(KeyEquivalent(Character(String(category.number))), modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: - Categories

    /// Each category's sections, in the order they were on the one page.
    @ViewBuilder
    private func sections(of category: SettingsCategory) -> some View {
        switch category {
        case .general:
            PermissionsSection()
            backupSection
            if !UpdateCheck.isStoreCopy { updatesSection }
            aboutSection
        case .sound:
            whereSoundsGoSection
            volumeSection
            clearerSpeechSection
            feedbackTonesSection
        case .appsAndPresets:
            appsSection
            presetsSection
            automaticPresetsSection
            sitePresetsSection
        case .calls:
            callsSection
        case .voice:
            voiceCommandSection
            spokenEventsSection
        case .keys:
            commandKeysSection
            UserCommandsSection()
        case .tools:
            everydayToolsSection
            if Edition.readsOtherApps { PlaceMarkersSection() }
        case .assistant:
            assistantSection
        case .lowVision:
            lowVisionSection
        }
    }

    // MARK: - Sections

    private var whereSoundsGoSection: some View {
        Section(String(localized: "Where sounds go")) {
            Picker(String(localized: "Layout"), selection: $preferences.layout) {
                ForEach(Layout.allCases) { Text($0.title).tag($0) }
            }
            Toggle(String(localized: "Keep other sounds in stereo"), isOn: $preferences.stereoOthers)
            Text(String(localized: "Music keeps its stereo sound but leans toward its ear. Off mixes other sounds to mono, like JAWS."))
                .helpText()
            Picker(String(localized: "Play speech on"), selection: $preferences.speechDeviceUID) {
                Text(String(localized: "Same device as other sounds")).tag("")
                ForEach(devices) { Text($0.name).tag($0.uid) }
                // The chosen device isn't connected (AirPods in their case): it still has
                // a row, or the pop-up had no value for VoiceOver to read, and nothing said
                // that speech will move when the device comes back.
                if SettingsView.needsRow(saved: preferences.speechDeviceUID, connected: devices.map(\.uid)) {
                    Text(String(localized: "The device you chose, not connected now")).tag(preferences.speechDeviceUID)
                }
            }
            Text(String(localized: "Choose another device, such as AirPods, to hear VoiceOver privately while other sounds play on the current output."))
                .helpText()
            Button(String(localized: "Refresh device list")) { AudioSystem.refresh { devices = $0.outputs } }
            Toggle(String(localized: "Keep audio awake, so the first words VoiceOver says aren't cut off"), isOn: $preferences.keepAudioAwake)
            Text(String(localized: "Plays silence so headphones and Bluetooth devices like AirPods don't go to sleep between phrases."))
                .helpText()
            Toggle(String(localized: "Ask before keeping sound changes"), isOn: $preferences.confirmSoundChanges)
            Text(String(localized: "After a change that could stop you hearing your Mac, such as the output device, one-ear mode, the volume limit or the hearing profile, the app asks whether to keep it. If you don't answer within a minute, it goes back by itself."))
                .helpText()
        }
    }

    private var volumeSection: some View {
        Section(String(localized: "Volume")) {
            Stepper(String(localized: "Change per key press: \(preferences.balanceStep) decibels"),
                    value: $preferences.balanceStep, in: 1...6)
            Stepper(String(localized: "Largest difference: \(preferences.balanceLimit) decibels"),
                    value: $preferences.balanceLimit, in: 6...30, step: 3)
            Toggle(String(localized: "Lower other sounds while VoiceOver speaks"), isOn: $preferences.ducking)
            Stepper(String(localized: "Lower by: \(preferences.duckingAmount) decibels"),
                    value: $preferences.duckingAmount, in: 3...30, step: 3)
                .disabled(!preferences.ducking)
        }
    }

    private var clearerSpeechSection: some View {
        Section(String(localized: "Clearer speech and hearing")) {
            Toggle(String(localized: "Speech clarity boost"), isOn: $preferences.clarity)
            Text(String(localized: "Makes VoiceOver easier to understand over loud media, without just making it louder."))
                .helpText()
            Toggle(String(localized: "Even out loud media"), isOn: $preferences.leveler)
            Text(String(localized: "Turns down sudden loud moments in videos, music and ads."))
                .helpText()
            Toggle(String(localized: "Volume limit"), isOn: $preferences.volumeLimit)
            Stepper(String(localized: "Limit: \(-preferences.volumeLimitLevel) decibels below full volume"),
                    value: $preferences.volumeLimitLevel, in: -24...(-1), step: 1)
                .disabled(!preferences.volumeLimit)
            Text(String(localized: "Keeps all sound below this level to protect your hearing. It works on top of the Mac's volume."))
                .helpText()
            Picker(String(localized: "One ear"), selection: $preferences.oneEar) {
                ForEach(OneEar.allCases) { Text($0.title).tag($0) }
            }
            Text(String(localized: "For hearing in one ear: VoiceOver and every other sound are combined into that ear."))
                .helpText()
            Stepper(earBalanceTitle, value: $preferences.earBalance, in: -12...12)
            Text(String(localized: "Makes one ear louder than the other, for people who hear less on one side."))
                .helpText()
            Toggle(String(localized: "Use my hearing profile"), isOn: $preferences.hearingProfileOn)
            Button(String(localized: "Set Up My Hearing Profile…")) { (NSApp.delegate as? AppDelegate)?.showHearingProfile() }
            Text(String(localized: "Boosts the frequencies you hear less well, for each ear, from an audiogram or a quick listening test."))
                .helpText()
        }
    }

    /// The tones the app itself makes as it works. (Progress bar and indentation tones are tools, in Tools.)
    private var feedbackTonesSection: some View {
        Section(String(localized: "Feedback tones")) {
            Toggle(String(localized: "Play a short tone with each change"), isOn: $preferences.playTones)
            Toggle(String(localized: "Beep each time VoiceOver would speak while it's silenced"), isOn: $preferences.beepsWhenSilenced)
        }
    }

    private var appsSection: some View {
        Section(String(localized: "Apps")) {
            Text(String(localized: "Give an app its own volume, ear or place between your ears, and bass and treble. You can also hold the shortcut key and press equals, minus or zero to change the app in front."))
                .helpText()
            ForEach(preferences.appRules) { rule in
                VStack(alignment: .leading) {
                    Text(rule.name).font(.headline).accessibilityAddTraits(.isHeader)
                    Stepper(String(localized: "\(rule.name) volume: \(Controller.describe(appVolume: rule.volume))"),
                            value: ruleBinding(rule, \.volume), in: -30...6, step: 3)
                    Toggle(String(localized: "Mute \(rule.name)"), isOn: ruleBinding(rule, \.muted))
                    Picker(String(localized: "\(rule.name) plays in"), selection: ruleBinding(rule, \.ear)) {
                        ForEach(EarChoice.allCases) { Text($0.title).tag($0) }
                    }
                    if rule.ear == .position {
                        Stepper(String(localized: "\(rule.name) position: \(Controller.describe(position: rule.position))"),
                                value: ruleBinding(rule, \.position), in: -100...100, step: 25)
                    }
                    Stepper(String(localized: "\(rule.name) bass: \(Controller.describe(tone: rule.bass))"),
                            value: ruleBinding(rule, \.bass), in: -12...12, step: 3)
                    Stepper(String(localized: "\(rule.name) treble: \(Controller.describe(tone: rule.treble))"),
                            value: ruleBinding(rule, \.treble), in: -12...12, step: 3)
                    Button(String(localized: "Remove \(rule.name)")) {
                        preferences.appRules.removeAll { $0.bundleID == rule.bundleID }
                        Announcer.say(String(localized: "Removed"))
                    }
                }
            }
            if preferences.appRules.count > Splitter.mostAppRules {
                Text(String(localized: "These settings work for up to \(Splitter.mostAppRules) apps playing at the same time."))
                    .helpText()
            }
            // The button under the menu: side by side, German had room for "Geöffnete Ap…" only.
            VStack(alignment: .leading) {
                Picker(String(localized: "Add sound settings for an app"), selection: $ruleAppToAdd) {
                    Text(String(localized: "Choose an open app")).tag("")
                    ForEach(openApps.filter { app in preferences.rule(for: app.bundleID) == nil }, id: \.bundleID) {
                        Text($0.name).tag($0.bundleID)
                    }
                }
                Button(String(localized: "Add sound settings")) {
                    if let app = openApps.first(where: { $0.bundleID == ruleAppToAdd }) {
                        // Start at a slightly lower volume so the new rule takes effect.
                        preferences.setRule(AppRule(name: app.name, bundleID: app.bundleID, volume: -3))
                        ruleAppToAdd = ""
                        Announcer.say(String(localized: "Added \(app.name), 3 decibels quieter"))
                    }
                }
                .disabled(ruleAppToAdd.isEmpty)
            }
        }
    }

    private var presetsSection: some View {
        Section(String(localized: "Presets")) {
            Text(String(localized: "Hold the shortcut key and press a number to switch to a preset."))
                .helpText()
            ForEach(Array(preferences.presets.enumerated()), id: \.element.id) { index, preset in
                HStack {
                    Text(index < 9 ? "\(index + 1): \(preset.name)" : preset.name)
                    Spacer()
                    Button(String(localized: "Use \(preset.name)")) { Controller.shared.applyPreset(preset) }
                    Button(String(localized: "Remove \(preset.name)")) {
                        // One that apps or websites use takes their choice with it: asked first.
                        if preferences.isUsed(preset) { presetToRemove = preset } else { remove(preset) }
                    }
                }
            }
            HStack {
                TextField(String(localized: "New preset name"), text: $newPresetName)
                Button(String(localized: "Save current settings")) {
                    Controller.shared.saveCurrentAsPreset(named: newPresetName.trimmingCharacters(in: .whitespaces))
                    newPresetName = ""
                }
                .disabled(newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Button(String(localized: "Restore default presets…")) { restoring = .presets }
                .alert(String(localized: "Remove the preset \(presetToRemove?.name ?? "")?"),
                       isPresented: Binding(get: { presetToRemove != nil }, set: { if !$0 { presetToRemove = nil } }),
                       presenting: presetToRemove) { preset in
                    Button(String(localized: "Remove"), role: .destructive) { remove(preset) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { _ in
                    Text(String(localized: "Apps or websites use this preset. They stop switching to it."))
                }
        }
    }

    private func remove(_ preset: Preset) {
        preferences.presets.removeAll { $0.id == preset.id }
        preferences.forgetMissingPresets()
        Announcer.say(String(localized: "Removed"))
    }

    private var automaticPresetsSection: some View {
        Section(String(localized: "Automatic presets")) {
            Text(String(localized: "Switch to a preset whenever an app comes to the front, for example Meeting for Zoom."))
                .helpText()
            ForEach(preferences.appPresets.keys.sorted(), id: \.self) { bundleID in
                HStack {
                    Picker(appName(bundleID), selection: appPresetBinding(bundleID)) {
                        ForEach(preferences.presets) { Text($0.name).tag($0.id.uuidString) }
                    }
                    Button(String(localized: "Remove \(appName(bundleID))")) { preferences.appPresets[bundleID] = nil; Announcer.say(String(localized: "Removed")) }
                }
            }
            VStack(alignment: .leading) {
                Picker(String(localized: "Add a preset for an app"), selection: $presetAppToAdd) {
                    Text(String(localized: "Choose an open app")).tag("")
                    ForEach(openApps.filter { preferences.appPresets[$0.bundleID] == nil }, id: \.bundleID) {
                        Text($0.name).tag($0.bundleID)
                    }
                }
                Button(String(localized: "Add app preset")) {
                    if let first = preferences.presets.first, !presetAppToAdd.isEmpty {
                        let added = appName(presetAppToAdd)
                        preferences.appPresets[presetAppToAdd] = first.id.uuidString
                        presetAppToAdd = ""
                        Announcer.say(String(localized: "Added \(added), with the preset \(first.name)"))
                    }
                }
                .disabled(presetAppToAdd.isEmpty || preferences.presets.isEmpty)
            }
            Picker(String(localized: "All other apps"), selection: $preferences.otherAppsPreset) {
                Text(String(localized: "Keep current settings")).tag("")
                ForEach(preferences.presets) { Text($0.name).tag($0.id.uuidString) }
            }
        }
    }

    private var sitePresetsSection: some View {
        Section(String(localized: "Presets for websites")) {
            Text(String(localized: "Switch to a preset on a website in Safari or Chrome, for example a quieter preset on youtube.com. The first time, your Mac asks to let VoiceOver Audio Split see which site is open."))
                .helpText()
            ForEach(preferences.sitePresets.keys.sorted(), id: \.self) { site in
                HStack {
                    Picker(site, selection: Binding(get: { preferences.sitePresets[site] ?? "" },
                                                    set: { preferences.sitePresets[site] = $0 })) {
                        ForEach(preferences.presets) { Text($0.name).tag($0.id.uuidString) }
                    }
                    Button(String(localized: "Remove \(site)")) { preferences.sitePresets[site] = nil; Announcer.say(String(localized: "Removed")) }
                }
            }
            HStack {
                TextField(String(localized: "Website, for example youtube.com"), text: $newSite)
                Button(String(localized: "Add website")) {
                    if let first = preferences.presets.first {
                        let added = SitePresets.normalize(newSite)
                        preferences.sitePresets[added] = first.id.uuidString
                        newSite = ""
                        Announcer.say(String(localized: "Added \(added), with the preset \(first.name)"))
                    }
                }
                .disabled(SitePresets.normalize(newSite).isEmpty || preferences.presets.isEmpty)
            }
        }
    }

    private var callsSection: some View {
        Section(String(localized: "Calls")) {
            Picker(String(localized: "Call audio"), selection: $preferences.callMode) {
                ForEach(CallMode.allCases) { Text($0.title).tag($0) }
            }
            ForEach(preferences.callApps) { app in
                HStack {
                    Text(app.name)
                    Spacer()
                    Button(String(localized: "Remove \(app.name)")) {
                        preferences.callApps.removeAll { $0 == app }
                        Announcer.say(String(localized: "Removed"))
                    }
                }
            }
            VStack(alignment: .leading) {
                Picker(String(localized: "Add a call app"), selection: $appToAdd) {
                    Text(String(localized: "Choose an open app")).tag("")
                    ForEach(addableApps, id: \.bundleID) { Text($0.name).tag($0.bundleID) }
                }
                Button(String(localized: "Add call app")) {
                    if let app = addableApps.first(where: { $0.bundleID == appToAdd }) {
                        preferences.callApps.append(app)
                        appToAdd = ""
                        Announcer.say(String(localized: "Added \(app.name)"))
                    }
                }
                .disabled(appToAdd.isEmpty)
            }
            Button(String(localized: "Restore default call apps…")) { restoring = .callApps }
            Toggle(String(localized: "Say when a headset's microphone may stop the split"), isOn: $preferences.announceHeadsetMicrophone)
            Text(String(localized: "Many wireless headsets play the same sound in both ears while an app uses their microphone, so the split can't be heard in a call. To keep it, choose another microphone in the call app, such as the one in your Mac, and keep the headset as its speaker."))
                .helpText()
            if Edition.readsOtherApps {
                Toggle(String(localized: "Read new meeting chat messages as they arrive"), isOn: Binding(
                    get: { MeetingHelpers.chatAnnounceEnabled }, set: { MeetingHelpers.chatAnnounceEnabled = $0 }))
                Text(String(localized: "Call captions and the meeting commands, such as Am I Muted and Raise My Hand, are in the menu under Calls and Meetings. Captions are recognized on your Mac and never recorded or sent."))
                    .helpText()
            } else {
                Text(String(localized: "Call captions are in the menu under Calls and Meetings. They are recognized on your Mac and never recorded or sent."))
                    .helpText()
            }
        }
    }

    private var voiceCommandSection: some View {
        Section(String(localized: "Voice command")) {
            Toggle(String(localized: "Always listen for \u{201C}Audio Split\u{201D} and \u{201C}Launch VoiceOver training\u{201D}"), isOn: $preferences.voiceCommand)
            Text(Edition.readsOtherApps
                 ? String(localized: "Say Audio Split, then a command, such as: Audio Split, quiet everything. Say Audio Split, what can I say, to hear them all. Launch VoiceOver training works on its own. Speech is recognized on your Mac and never recorded or saved; only Audio Split, find… sends your request to Anthropic, through Do It for Me. It uses the built-in microphone, so AirPods keep their full sound, and the microphone indicator stays on while it listens.")
                 : String(localized: "Say Audio Split, then a command, such as: Audio Split, quiet everything. Say Audio Split, what can I say, to hear them all. Launch VoiceOver training works on its own. Speech is recognized on your Mac and never recorded or saved. It uses the built-in microphone, so AirPods keep their full sound, and the microphone indicator stays on while it listens."))
                .helpText()
            Text(String(localized: "Prefer not to keep the microphone on? Leave this off and give Listen for a Voice Command a key in Command keys: press it, then say the command without Audio Split."))
                .helpText()
            Toggle(String(localized: "Don't take risky voice commands while a call plays through speakers"), isOn: $preferences.voiceCommandGuard)
            Text(Edition.readsOtherApps
                 ? String(localized: "With a call on loudspeakers, the microphone hears the other people too. While that's so, unmuting, turning on the camera, recording, leaving, switching the output and Find aren't done by voice alone. Pressing the Listen for a Voice Command key first still works, and so do headphones.")
                 : String(localized: "With a call on loudspeakers, the microphone hears the other people too. While that's so, unmuting, recording and switching the output aren't done by voice alone. Pressing the Listen for a Voice Command key first still works, and so do headphones."))
                .helpText()
            Button(String(localized: "Hear the Voice Commands")) { Announcer.say(VoiceCommands.whatCanISay()) }
        }
    }

    private var spokenEventsSection: some View {
        Section(String(localized: "Spoken events and clock")) {
            Toggle(String(localized: "Say when a download finishes"), isOn: $preferences.announceDownloads)
            Toggle(String(localized: "Say when headphones or speakers connect or disconnect"), isOn: $preferences.announceDevices)
            Toggle(String(localized: "Say when the network connection drops or comes back"), isOn: $preferences.announceNetwork)
            Toggle(String(localized: "Say when the battery is low, and when charging starts or stops"), isOn: $preferences.announceBattery)
            Toggle(String(localized: "Say when the screen locks"), isOn: $preferences.announceLock)
            Toggle(String(localized: "Say when another app turns the camera on or off"), isOn: $preferences.announceCamera)
            Toggle(String(localized: "Say when an app starts or stops using the microphone"), isOn: $preferences.announceMicrophone)
            Toggle(String(localized: "Say when the app's own keys or menu bar icon aren't available, or it had to start itself again"), isOn: $preferences.announceAppTrouble)
            Picker(String(localized: "Talking clock"), selection: $preferences.clockInterval) {
                Text(String(localized: "Off")).tag(0)
                Text(String(localized: "Every hour")).tag(60)
                Text(String(localized: "Every half hour")).tag(30)
                Text(String(localized: "Every quarter hour")).tag(15)
            }
        }
    }

    /// The shortcut key, then a key for every command.
    /// A heading for every group of the menu: under one, the key of a command far down was a
    /// hundred pickers away.
    @ViewBuilder private var commandKeysSection: some View {
        Section(String(localized: "Command keys")) {
            Picker(String(localized: "Shortcut key"), selection: $preferences.modifier) {
                ForEach(ShortcutModifier.allCases) { Text($0.title).tag($0) }
            }
            Text(String(localized: "Hold it with a command's key below, or press the layer key first and then the command's key on its own. Digits 1 to 9 switch presets. The key of the same kind on the left keeps working normally."))
                .helpText()
            // Before the hundred pickers it is about, not after them.
            Text(String(localized: "Choosing a key another command uses swaps the two commands' keys."))
                .helpText()
            Picker(String(localized: "After the layer key, wait for a command's key"), selection: $preferences.layerWaits) {
                Text(String(localized: "20 seconds")).tag(false)
                Text(String(localized: "Until a key is pressed")).tag(true)
            }
            Button(String(localized: "Restore default keys…")) { restoring = .keys }
        }
        ForEach(CommandGroup.allCases) { group in
            Section(group.title) {
                ForEach(group.commands) { command in
                    Picker(command.title, selection: keyBinding(command)) {
                        Text(String(localized: "No key")).tag(Key.none)
                        ForEach(Key.assignable) { Text($0.name).tag($0.code) }
                    }
                }
            }
        }
    }

    private var everydayToolsSection: some View {
        Section(String(localized: "Everyday tools")) {
            Toggle(String(localized: "Keep a clipboard history"), isOn: Binding(
                get: { ClipboardHistory.shared.isEnabled }, set: { ClipboardHistory.shared.isEnabled = $0 }))
            Text(String(localized: "Keeps the last 20 things you copy, in memory only, so you can hear and copy them again. Passwords copied from password managers are left out."))
                .helpText()
            Toggle(String(localized: "Say what you copy"), isOn: $preferences.announceClipboard)
            Toggle(String(localized: "Keep timers and reminders in Notification Center"), isOn: Binding(
                get: { UserDefaults.standard.object(forKey: Reminders.notificationsKey) as? Bool ?? true },
                set: { UserDefaults.standard.set($0, forKey: Reminders.notificationsKey) }))
            Text(String(localized: "Timers and reminders are always spoken. A notification is also kept in Notification Center, to find later. While VoiceOver is on it's filed there quietly, so the words aren't spoken twice; with VoiceOver off it shows on screen too."))
                .helpText()
            if Edition.readsOtherApps {
                Toggle(String(localized: "Progress bar tones"), isOn: $preferences.progressTones)
                Text(String(localized: "A short tone that rises as a progress bar in the front app fills, so you can hear a download or an installer move along without checking it."))
                    .helpText()
                Toggle(String(localized: "Indentation tones"), isOn: $preferences.indentTones)
                Text(String(localized: "For reading code: when the text cursor moves to a line that is indented differently, a tone plays, higher the further in the line starts. Say This Line's Indentation, in Everyday Tools, says it in words. Works best in Xcode and other native editors."))
                    .helpText()
            }
            Toggle(String(localized: "Keep speech history"), isOn: $preferences.speechHistory)
            Text(String(localized: "Keeps a list of what VoiceOver says, in memory only, to review and copy from the Speech History window."))
                .helpText()
            Toggle(String(localized: "Include my microphone in screen recordings"), isOn: $preferences.recordMicrophone)
            Text(String(localized: "Off unless you turn it on. Each recording says, as it starts, whether your microphone is included."))
                .helpText()
            Text(String(localized: "Record the Screen, in Everyday Tools, starts and stops with one command; give it a key in Command keys. Recordings, with the Mac's sound and VoiceOver, are saved in Movies, VoiceOver Audio Split Recordings, and never sent anywhere."))
                .helpText()
            Toggle(String(localized: "Use a nearby iPhone as the camera when available"), isOn: $preferences.preferIPhoneCamera)
        }
    }

    private var assistantSection: some View {
        Section(String(localized: "Assistant and image descriptions")) {
            Picker(String(localized: "Use AI"), selection: $preferences.aiProvider) {
                ForEach(AIProvider.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Text(OnDeviceAI.status + " " + (Edition.readsOtherApps
                 ? String(localized: "The AI on this Mac describes images and videos, answers questions, finds controls and identifies money without sending anything anywhere, and needs no key. Claude can give longer, more detailed answers.")
                 : String(localized: "The AI on this Mac describes images and videos, answers questions and identifies money without sending anything anywhere, and needs no key. Claude can give longer, more detailed answers.")))
                .helpText()
            if Edition.readsOtherApps {
                Toggle(String(localized: "Describe images automatically when VoiceOver lands on them"), isOn: $preferences.autoDescribeImages)
                    .disabled(!OnDeviceAI.canSeeImages)
                Text(String(localized: "The AI on this Mac starts describing a picture as soon as VoiceOver lands on it, so you can go through photos quickly. Pictures are never sent anywhere for this. Needs screen recording permission."))
                    .helpText()
                Toggle(String(localized: "After an automatic description, say what you can do with the picture"), isOn: $preferences.sayPictureActions)
                    .disabled(!OnDeviceAI.canSeeImages || !preferences.autoDescribeImages)
            }
            Text(hasAPIKey ? String(localized: "An Anthropic API key is saved in your Keychain.") :
                    String(localized: "The assistant and image descriptions use Claude. Paste an API key from console.anthropic.com. Requests are billed to that account."))
            SecureField(hasAPIKey ? String(localized: "Replace API key") : String(localized: "API key"), text: $apiKey)
                .task { hasAPIKey = await Task.detached { APIKey.isSet }.value }
            HStack {
                Button(String(localized: "Save key")) {
                    let saved = APIKey.save(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
                    if saved { apiKey = "" }
                    hasAPIKey = APIKey.isSet
                    Announcer.say(APIKey.savedMessage(saved))
                }
                .disabled(apiKey.isEmpty)
                Button(String(localized: "Remove key…")) { removingKey = true }
                    .disabled(!hasAPIKey)
                    .alert(String(localized: "Remove the API key?"), isPresented: $removingKey) {
                        Button(String(localized: "Remove"), role: .destructive) {
                            let removed = APIKey.save("")
                            hasAPIKey = APIKey.isSet
                            Announcer.say(removed ? String(localized: "Key removed") : String(localized: "The key could not be removed from your Keychain."))
                        }
                        Button(String(localized: "Cancel"), role: .cancel) {}
                    } message: {
                        Text(String(localized: "The app never shows the key, so it can't be copied back from here. Without a copy of your own, you need to make a new one at console.anthropic.com."))
                    }
            }
            Toggle(String(localized: "Allow sending pictures of the screen for image descriptions"), isOn: $preferences.allowImageUpload)
            Text(String(localized: "Only the item under the VoiceOver cursor is sent (the whole screen when VoiceOver is off, the front window for a video, a camera picture for money), and only when you ask."))
                .helpText()
        }
    }

    private var lowVisionSection: some View {
        Section(String(localized: "Low vision")) {
            Picker(String(localized: "Colors for large print"), selection: $preferences.readingTheme) {
                ForEach(ReadingTheme.allCases) { Text($0.title).tag($0) }
            }
            Stepper(String(localized: "Caption text size: \(preferences.captionSize)"), value: $preferences.captionSize, in: 20...96, step: 4)
            Toggle(String(localized: "Show large-print captions of what VoiceOver says"), isOn: Binding(
                get: { preferences.captionsOn },
                set: { on in if on != Captions.isShowing { Controller.shared.toggleCaptions() } }))
            Toggle(String(localized: "Show captions at the top of the screen"), isOn: $preferences.captionsAtTop)
            Toggle(String(localized: "Show the words on screen when the Mac's own voice speaks"), isOn: $preferences.showSpokenWords)
            Toggle(String(localized: "Show a focus frame around the VoiceOver cursor"), isOn: Binding(
                get: { preferences.focusFrameOn },
                set: { on in if on != FocusFrame.isShowing { Controller.shared.toggleFocusFrame() } }))
            Picker(String(localized: "Focus frame color"), selection: $preferences.focusFrameColor) {
                ForEach(FrameColor.allCases) { Text($0.title).tag($0) }
            }
            Stepper(String(localized: "Focus frame thickness: \(preferences.focusFrameThickness)"),
                    value: $preferences.focusFrameThickness, in: 2...24, step: 2)
            Toggle(String(localized: "Flash the focus frame when it moves"), isOn: $preferences.focusFrameFlash)
            Stepper(String(localized: "Doc Reader text size: \(preferences.readerFontSize)"), value: $preferences.readerFontSize,
                    in: 14...96, step: 4)
        }
        .onChange(of: preferences.focusFrameColor) { FocusFrame.refresh() }
        .onChange(of: preferences.focusFrameThickness) { FocusFrame.refresh() }
    }

    private var backupSection: some View {
        Section(String(localized: "Backup and diagnostics")) {
            HStack {
                Button(String(localized: "Export Settings…")) { SettingsTransfer.export() }
                Button(String(localized: "Import Settings…")) { SettingsTransfer.importFromFile() }
            }
            Button(String(localized: "Save a Diagnostics Report…")) { Diagnostics.save() }
            Text(String(localized: "Export saves your keys, presets, app and website rules and other settings in one file, to back up or set up another Mac. Diagnostics reports include the app's recent log for bug reports; never your API key or files."))
                .helpText()
        }
    }

    /// Not in the App Store's copy: the App Store updates that one.
    private var updatesSection: some View {
        Section(String(localized: "Updates")) {
            Toggle(String(localized: "Check for updates automatically"), isOn: $preferences.checkForUpdates)
            Button(String(localized: "Check for Updates Now")) { Updater.shared.check(userInitiated: true) }
            Text(String(localized: "Once a day, the app asks GitHub whether a newer version is out; nothing about you is sent. If there is one, it asks before downloading. The installer is checked, then opens in Apple's Installer. If you choose Later, it doesn't ask again for a week."))
                .helpText()
        }
    }

    private var aboutSection: some View {
        Section(String(localized: "About")) {
            Text(String(localized: "VoiceOver Audio Split \(Self.version)"))
            Text(String(localized: "Copyright 2026 Full Circle AT LLC. Free software under the GNU General Public License version 3."))
                .helpText()
            Link("Privacy policy", destination: URL(string: "https://github.com/amenathomas1997/voiceover-audio-split/blob/main/PRIVACY.md")!)
            Link("Source code on GitHub", destination: URL(string: "https://github.com/amenathomas1997/voiceover-audio-split")!)
            // Email needs no account; GitHub issues need a GitHub account.
            Link("Email a problem or an idea", destination: URL(string: "mailto:amena.thomas@fullcircleat.com?subject=VoiceOver%20Audio%20Split%20feedback")!)
            Link("Report it on GitHub (needs a GitHub account)", destination: URL(string: "https://github.com/amenathomas1997/voiceover-audio-split/issues/new/choose")!)
        }
    }

    // MARK: - Helpers

    /// "1.0 (202610221631)": the version and build, as shown in App Store Connect.
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    /// The command's key; choosing a key another command uses swaps their keys.
    private func keyBinding(_ command: Command) -> Binding<Int64> {
        Binding(
            get: { KeyMap.key(for: command)?.code ?? Key.none },
            set: { newKey in
                var keys = preferences.customKeys
                let oldKey = KeyMap.key(for: command)?.code ?? Key.none
                var moved: String?
                if newKey != Key.none, let other = KeyMap.commandForKey[newKey], other != command {
                    keys[other.rawValue] = oldKey
                    moved = Self.keyMoved(other: other.title, to: Key.named(oldKey)?.name)
                } else if newKey != Key.none, let id = KeyMap.userCommandForKey[newKey],
                          let index = preferences.userCommands.firstIndex(where: { $0.id == id }) {
                    // One of the user's own commands had it: swapped in the same way, and said.
                    preferences.userCommands[index].key = oldKey == Key.none ? nil : oldKey
                    moved = Self.keyMoved(other: preferences.userCommands[index].name, to: Key.named(oldKey)?.name)
                }
                defer { if let moved { Announcer.say(moved) } }
                keys[command.rawValue] = newKey
                // Nor may a command this copy leaves out keep a claim to either key: back in a
                // copy that has it, two commands would have the same one.
                for other in Command.allCases where !other.isOffered {
                    if let key = keys[other.rawValue], key != Key.none, key == newKey || key == oldKey { keys[other.rawValue] = Key.none }
                }
                // Keep only real changes, so restoring a default key leaves nothing saved.
                preferences.customKeys = keys.filter { id, key in key != (Command(rawValue: id)?.defaultKey ?? Key.none) }
                // The old key may be another command's usual one, which then takes it back.
                if let lost = preferences.dropTakenKeys() { moved = lost }
                KeyMap.update(custom: preferences.customKeys, userCommands: preferences.userCommands)
            })
    }

    private func appPresetBinding(_ bundleID: String) -> Binding<String> {
        Binding(get: { preferences.appPresets[bundleID] ?? "" },
                set: { preferences.appPresets[bundleID] = $0 })
    }

    private func appName(_ bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
            ?? bundleID
    }

    private var earBalanceTitle: String {
        let value = preferences.earBalance
        if value == 0 { return String(localized: "Ear balance: even") }
        return value > 0 ? String(localized: "Ear balance: right ear \(abs(value)) decibels louder")
                         : String(localized: "Ear balance: left ear \(abs(value)) decibels louder")
    }

    /// A binding to one field of an app rule, saved through Preferences.
    private func ruleBinding<T>(_ rule: AppRule, _ field: WritableKeyPath<AppRule, T>) -> Binding<T> {
        Binding(
            get: { (preferences.rule(for: rule.bundleID) ?? rule)[keyPath: field] },
            set: { value in
                var updated = preferences.rule(for: rule.bundleID) ?? rule
                updated[keyPath: field] = value
                // Keep the app listed even when everything is back to normal, until Reset.
                var rules = preferences.appRules.filter { $0.bundleID != rule.bundleID }
                rules.append(updated)
                preferences.appRules = rules.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            })
    }

    private var openApps: [CallApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app -> CallApp? in
                guard let id = app.bundleIdentifier, let name = app.localizedName else { return nil }
                return CallApp(name: name, bundleID: id)
            }
            .sorted { $0.name < $1.name }
    }

    /// Open apps that aren't already in the call list.
    private var addableApps: [CallApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> CallApp? in
                guard let id = app.bundleIdentifier, let name = app.localizedName else { return nil }
                return CallApp(name: name, bundleID: id)
            }
            .filter { app in !preferences.callApps.contains { $0.bundleID == app.bundleID } }
            .sorted { $0.name < $1.name }
    }
}
