// Preferences.swift — every user setting, saved in UserDefaults. The settings
// window binds to these directly; each change is pushed to the Controller.

import Combine
import Foundation

/// Where speech and other sounds go when both play on the same device.
enum Layout: String, Codable, CaseIterable, Identifiable {
    /// Speech in one ear, other sounds in the other (like JAWS).
    case opposite
    /// Speech in both ears, other sounds in one ear.
    case speechBoth
    /// Other sounds in both ears, speech in one ear.
    case othersBoth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opposite: String(localized: "Speech in one ear, other sounds in the other")
        case .speechBoth: String(localized: "Speech in both ears, other sounds in one ear")
        case .othersBoth: String(localized: "Other sounds in both ears, speech in one ear")
        }
    }
}

/// How audio from call apps (Zoom, Teams, FaceTime…) is handled.
enum CallMode: String, Codable, CaseIterable, Identifiable {
    /// Treated like any other sound.
    case split
    /// Left alone: plays normally in both ears.
    case bothEars
    /// Goes to the speech ear along with VoiceOver.
    case withSpeech

    var id: String { rawValue }

    var title: String {
        switch self {
        case .split: String(localized: "Split like other sounds")
        case .bothEars: String(localized: "Keep in both ears")
        case .withSpeech: String(localized: "Put with VoiceOver speech")
        }
    }
}

/// The right-hand modifier key that triggers the shortcuts.
enum ShortcutModifier: String, CaseIterable, Identifiable {
    case option, command, control, shift

    var id: String { rawValue }
    var title: String {
        switch self {
        case .option: String(localized: "Right Option")
        case .command: String(localized: "Right Command")
        case .control: String(localized: "Right Control")
        case .shift: String(localized: "Right Shift")
        }
    }
}

/// An app whose audio counts as a call. Matched by bundle ID prefix, because
/// call apps often play audio from helper processes (us.zoom.caphost…).
struct CallApp: Codable, Hashable, Identifiable {
    var name: String
    var bundleID: String
    var id: String { bundleID }

    static let defaults: [CallApp] = [
        CallApp(name: String(localized: "Zoom"), bundleID: "us.zoom"),
        CallApp(name: "Microsoft Teams", bundleID: "com.microsoft.teams"),
        CallApp(name: "FaceTime", bundleID: "com.apple.FaceTime"),
        CallApp(name: String(localized: "FaceTime and phone calls"), bundleID: "com.apple.avconferenced"),
        CallApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap"),
        CallApp(name: "Discord", bundleID: "com.hnc.Discord"),
        CallApp(name: "Webex", bundleID: "Cisco-Systems.Spark"),
        CallApp(name: "Skype", bundleID: "com.skype"),
    ]

    /// The one default whose name is words and not an app's own name. A list kept from
    /// before those words were translated holds them in English: they are given in the
    /// app's language. A name the user chose is left as it is.
    static func inTheAppsLanguage(_ apps: [CallApp]) -> [CallApp] {
        apps.map { app in
            app.bundleID == "com.apple.avconferenced" && app.name == "FaceTime and phone calls"
                ? CallApp(name: String(localized: "FaceTime and phone calls"), bundleID: app.bundleID) : app
        }
    }
}

/// Which ear an app plays in.
enum EarChoice: String, Codable, CaseIterable, Identifiable {
    /// Goes wherever other sounds go (follows the split).
    case follow, left, right, both
    /// Anywhere from left to right, set with the app's position.
    case position

    var id: String { rawValue }

    var title: String {
        switch self {
        case .follow: String(localized: "Same as other sounds")
        case .left: String(localized: "Left ear")
        case .right: String(localized: "Right ear")
        case .both: String(localized: "Both ears")
        case .position: String(localized: "A position you choose")
        }
    }
}

/// Play everything in one ear, for people who hear in only one ear.
enum OneEar: String, Codable, CaseIterable, Identifiable {
    case off, left, right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .left: String(localized: "Everything in the left ear")
        case .right: String(localized: "Everything in the right ear")
        }
    }
}

/// Volume, mute and ear for one app. Matched by bundle ID prefix, like call apps.
struct AppRule: Codable, Hashable, Identifiable {
    var name: String
    var bundleID: String
    /// Decibels relative to normal: negative is quieter.
    var volume: Int = 0
    var muted = false
    var ear: EarChoice = .follow
    /// With `ear` set to position: -100 is fully left, 0 the middle, 100 fully right.
    var position = 0
    /// Bass and treble, in decibels.
    var bass = 0
    var treble = 0

    var id: String { bundleID }
    /// A rule with nothing changed can be dropped.
    var isDefault: Bool { volume == 0 && !muted && ear == .follow && bass == 0 && treble == 0 }

    init(name: String, bundleID: String, volume: Int = 0, muted: Bool = false, ear: EarChoice = .follow) {
        self.name = name
        self.bundleID = bundleID
        self.volume = volume
        self.muted = muted
        self.ear = ear
    }

    /// Rules saved by earlier versions have no position or tone.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        bundleID = try values.decode(String.self, forKey: .bundleID)
        // Numbers are kept within what Settings allows: a file can't make an app 90 dB louder.
        volume = max(-30, min(6, try values.decodeIfPresent(Int.self, forKey: .volume) ?? 0))
        muted = try values.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        ear = try values.decodeIfPresent(EarChoice.self, forKey: .ear) ?? .follow
        position = max(-100, min(100, try values.decodeIfPresent(Int.self, forKey: .position) ?? 0))
        bass = max(-12, min(12, try values.decodeIfPresent(Int.self, forKey: .bass) ?? 0))
        treble = max(-12, min(12, try values.decodeIfPresent(Int.self, forKey: .treble) ?? 0))
    }
}

/// Decodes a saved list keeping every element that still decodes, so one odd entry (or a
/// field a newer version added) doesn't throw the whole list away.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

extension JSONDecoder {
    func decodeList<Value: Decodable>(_ type: Value.Type, from data: Data) -> [Value]? {
        guard let items = try? decode([Lenient<Value>].self, from: data) else { return nil }
        let kept = items.compactMap(\.value)
        if kept.count < items.count { log("Saved list of \(Value.self): \(items.count - kept.count) entries couldn't be read and were skipped.") }
        return kept
    }
}

/// A saved combination of settings, applied with the shortcut key + a number.
struct Preset: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// "off", "left" or "right".
    var split: String
    var balance: Int
    var layout: Layout
    var stereoOthers: Bool
    var ducking: Bool
    var duckingAmount: Int
    var callMode: CallMode
    var clarity: Bool
    var leveler: Bool
    var volumeLimit: Bool
    var volumeLimitLevel: Int
    var oneEar: OneEar
    var earBalance: Int

    init(id: UUID = UUID(), name: String, split: String, balance: Int, layout: Layout, stereoOthers: Bool, ducking: Bool, duckingAmount: Int,
         callMode: CallMode, clarity: Bool, leveler: Bool, volumeLimit: Bool, volumeLimitLevel: Int, oneEar: OneEar, earBalance: Int) {
        self.id = id; self.name = name; self.split = split; self.balance = balance; self.layout = layout; self.stereoOthers = stereoOthers
        self.ducking = ducking; self.duckingAmount = duckingAmount; self.callMode = callMode; self.clarity = clarity; self.leveler = leveler
        self.volumeLimit = volumeLimit; self.volumeLimitLevel = volumeLimitLevel; self.oneEar = oneEar; self.earBalance = earBalance
    }

    /// Presets saved by an earlier version may lack fields added since: those take their defaults.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try values.decode(String.self, forKey: .name)
        split = try values.decodeIfPresent(String.self, forKey: .split) ?? "off"
        balance = try values.decodeIfPresent(Int.self, forKey: .balance) ?? 0
        layout = try values.decodeIfPresent(Layout.self, forKey: .layout) ?? .opposite
        stereoOthers = try values.decodeIfPresent(Bool.self, forKey: .stereoOthers) ?? false
        ducking = try values.decodeIfPresent(Bool.self, forKey: .ducking) ?? false
        // Kept within what Settings allows, like the settings themselves: a preset applies
        // these as they are, and a negative ducking amount makes other sounds louder.
        duckingAmount = max(3, min(30, try values.decodeIfPresent(Int.self, forKey: .duckingAmount) ?? 10))
        callMode = try values.decodeIfPresent(CallMode.self, forKey: .callMode) ?? .split
        clarity = try values.decodeIfPresent(Bool.self, forKey: .clarity) ?? false
        leveler = try values.decodeIfPresent(Bool.self, forKey: .leveler) ?? false
        volumeLimit = try values.decodeIfPresent(Bool.self, forKey: .volumeLimit) ?? false
        volumeLimitLevel = max(-24, min(-1, try values.decodeIfPresent(Int.self, forKey: .volumeLimitLevel) ?? -6))
        oneEar = try values.decodeIfPresent(OneEar.self, forKey: .oneEar) ?? .off
        earBalance = max(-12, min(12, try values.decodeIfPresent(Int.self, forKey: .earBalance) ?? 0))
    }

    /// Fixed IDs, so apps and sites set to a default preset keep it after a restart or a restore.
    static let defaults: [Preset] = [
        Preset(id: UUID(uuidString: "5E1A0001-0000-4000-8000-000000000001")!, name: String(localized: "Meeting"), split: "left", balance: 6, layout: .opposite, stereoOthers: false, ducking: false,
               duckingAmount: 10, callMode: .bothEars, clarity: true, leveler: true, volumeLimit: false,
               volumeLimitLevel: -6, oneEar: .off, earBalance: 0),
        Preset(id: UUID(uuidString: "5E1A0001-0000-4000-8000-000000000002")!, name: String(localized: "Music"), split: "off", balance: 0, layout: .opposite, stereoOthers: true, ducking: true,
               duckingAmount: 9, callMode: .split, clarity: false, leveler: false, volumeLimit: false,
               volumeLimitLevel: -6, oneEar: .off, earBalance: 0),
        Preset(id: UUID(uuidString: "5E1A0001-0000-4000-8000-000000000003")!, name: String(localized: "Focus"), split: "left", balance: 9, layout: .opposite, stereoOthers: false, ducking: true,
               duckingAmount: 15, callMode: .split, clarity: true, leveler: true, volumeLimit: false,
               volumeLimitLevel: -6, oneEar: .off, earBalance: 0),
    ]
}

/// High-contrast color pairs for large-print text (Doc Reader, captions).
enum ReadingTheme: String, Codable, CaseIterable, Identifiable {
    case blackOnWhite, whiteOnBlack, yellowOnBlack, blackOnYellow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blackOnWhite: String(localized: "Black on white")
        case .whiteOnBlack: String(localized: "White on black")
        case .yellowOnBlack: String(localized: "Yellow on black")
        case .blackOnYellow: String(localized: "Black on yellow")
        }
    }
}

/// A command the user adds: one of their AppleScripts or a Shortcut from the Shortcuts app.
struct UserCommand: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case appleScript, shortcut }

    var id = UUID()
    var name: String
    var kind: Kind
    /// The script's file name in the app's scripts folder, or the Shortcut's name.
    var target: String
    var key: Int64?
}

/// Colors for the focus frame.
enum FrameColor: String, Codable, CaseIterable, Identifiable {
    case yellow, red, magenta, cyan, green, orange

    var id: String { rawValue }
    /// In the app's language. (It was the English word in every language.)
    var title: String {
        switch self {
        case .yellow: String(localized: "Yellow")
        case .red: String(localized: "Red")
        case .magenta: String(localized: "Magenta")
        case .cyan: String(localized: "Cyan")
        case .green: String(localized: "Green")
        case .orange: String(localized: "Orange")
        }
    }
}

final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let store = UserDefaults.standard

    /// Called after any change, so the Controller can apply it.
    var onChange: (() -> Void)?

    @Published var layout: Layout { didSet { save(layout.rawValue, "layout"); guardSound("layout", String(localized: "the layout")) { [oldValue] in self.layout = oldValue } } }
    /// Keep other sounds in stereo instead of mixing them to mono.
    @Published var stereoOthers: Bool { didSet { save(stereoOthers, "stereoOthers"); guardSound("stereoOthers", String(localized: "stereo for other sounds")) { [oldValue] in self.stereoOthers = oldValue } } }
    /// Lower other sounds while VoiceOver is speaking.
    @Published var ducking: Bool { didSet { save(ducking, "ducking"); guardSound("ducking", String(localized: "lowering other sounds while VoiceOver speaks")) { [oldValue] in self.ducking = oldValue } } }
    /// How much to lower other sounds while VoiceOver speaks, in decibels.
    @Published var duckingAmount: Int { didSet { save(duckingAmount, "duckingAmount"); guardSound("duckingAmount", String(localized: "how much other sounds are lowered")) { [oldValue] in self.duckingAmount = oldValue } } }
    /// Output device UID for speech, or "" to use the same device as other sounds.
    @Published var speechDeviceUID: String { didSet { save(speechDeviceUID, "speechDeviceUID"); guardSound("speechDeviceUID", String(localized: "the speech device")) { [oldValue] in self.speechDeviceUID = oldValue } } }
    @Published var callMode: CallMode { didSet { save(callMode.rawValue, "callMode"); guardSound("callMode", String(localized: "call audio")) { [oldValue] in self.callMode = oldValue } } }
    @Published var callApps: [CallApp] { didSet { save(try? JSONEncoder().encode(callApps), "callApps") } }
    @Published var playTones: Bool { didSet { save(playTones, "playTones") } }
    @Published var modifier: ShortcutModifier { didSet { save(modifier.rawValue, "modifier") } }
    /// Decibels per Up / Down press.
    @Published var balanceStep: Int { didSet { save(balanceStep, "balanceStep") } }
    /// Largest balance either way, in decibels.
    @Published var balanceLimit: Int { didSet { save(balanceLimit, "balanceLimit") } }
    @Published var finishedSetup: Bool { didSet { save(finishedSetup, "finishedSetup") } }

    /// Make VoiceOver speech easier to understand over other sounds.
    @Published var clarity: Bool { didSet { save(clarity, "clarity") } }
    /// Even out sudden loud moments in other sounds.
    @Published var leveler: Bool { didSet { save(leveler, "leveler") } }
    /// Keep the overall output below a set level.
    @Published var volumeLimit: Bool { didSet { save(volumeLimit, "volumeLimit"); guardSound("volumeLimit", String(localized: "the volume limit")) { [oldValue] in self.volumeLimit = oldValue } } }
    /// The limit, in decibels below full scale (for example -6).
    @Published var volumeLimitLevel: Int { didSet { save(volumeLimitLevel, "volumeLimitLevel"); guardSound("volumeLimitLevel", String(localized: "the volume limit")) { [oldValue] in self.volumeLimitLevel = oldValue } } }
    @Published var oneEar: OneEar { didSet { save(oneEar.rawValue, "oneEar"); guardSound("oneEar", String(localized: "one-ear mode")) { [oldValue] in self.oneEar = oldValue } } }
    /// Decibels: positive makes the right ear louder, negative the left.
    @Published var earBalance: Int { didSet { save(earBalance, "earBalance"); guardSound("earBalance", String(localized: "ear balance")) { [oldValue] in self.earBalance = oldValue } } }
    @Published var appRules: [AppRule] { didSet { save(try? JSONEncoder().encode(appRules), "appRules") } }
    @Published var presets: [Preset] { didSet { save(try? JSONEncoder().encode(presets), "presets") } }
    /// Keys changed from their defaults in Settings, by command ID.
    @Published var customKeys: [String: Int64] { didSet { save(customKeys, "customKeys") } }
    /// Preset to switch to when an app comes to the front, by bundle ID (preset IDs as strings).
    @Published var appPresets: [String: String] { didSet { save(appPresets, "appPresets") } }
    /// Preset for apps without their own, or "" for none.
    @Published var otherAppsPreset: String { didSet { save(otherAppsPreset, "otherAppsPreset") } }
    /// Allowed sending pictures of the screen to Anthropic for descriptions.
    @Published var allowImageUpload: Bool { didSet { save(allowImageUpload, "allowImageUpload") } }
    @Published var readingTheme: ReadingTheme { didSet { save(readingTheme.rawValue, "readingTheme") } }
    @Published var readerFontSize: Int { didSet { save(readerFontSize, "readerFontSize") } }
    /// How far apart the Doc Reader's lines are, as a percentage of the text's size.
    @Published var readerLinePercent: Int { didSet { save(readerLinePercent, "readerLinePercent") } }
    static let linePercents = [125, 150, 175, 200, 250]

    /// The nearest choice to the points between lines that were chosen before (1.4.12 and earlier).
    static func linePercent(points: Int, size: Int) -> Int {
        guard size > 0 else { return 150 }
        let share = Int((ReaderLines.natural(CGFloat(size)) + CGFloat(points)) / CGFloat(size) * 100)
        return linePercents.min { abs($0 - share) < abs($1 - share) } ?? 150
    }
    /// Words per minute for the Doc Reader, as a fraction of the system range (0 to 1).
    @Published var readerRate: Double { didSet { save(readerRate, "readerRate") } }
    @Published var captionsOn: Bool { didSet { save(captionsOn, "captionsOn") } }
    /// The large-print captions sit at the top of the screen, not the bottom, for when
    /// the strip covers what is being worked on.
    @Published var captionsAtTop: Bool { didSet { save(captionsAtTop, "captionsAtTop") } }
    /// Show on screen what the Mac's own voice says (`SpokenWords`).
    @Published var showSpokenWords: Bool { didSet { save(showSpokenWords, "showSpokenWords") } }
    @Published var captionSize: Int { didSet { save(captionSize, "captionSize") } }
    @Published var focusFrameOn: Bool { didSet { save(focusFrameOn, "focusFrameOn") } }
    @Published var focusFrameColor: FrameColor { didSet { save(focusFrameColor.rawValue, "focusFrameColor") } }
    @Published var focusFrameThickness: Int { didSet { save(focusFrameThickness, "focusFrameThickness") } }
    @Published var focusFrameFlash: Bool { didSet { save(focusFrameFlash, "focusFrameFlash") } }
    /// Play silence so headphones and Bluetooth devices don't sleep and clip VoiceOver's first words.
    @Published var keepAudioAwake: Bool { didSet { save(keepAudioAwake, "keepAudioAwake") } }
    /// Preset to switch to on a website, by host name such as "youtube.com" (preset IDs as strings).
    @Published var sitePresets: [String: String] { didSet { save(sitePresets, "sitePresets") } }
    @Published var announceDownloads: Bool { didSet { save(announceDownloads, "announceDownloads") } }
    @Published var announceDevices: Bool { didSet { save(announceDevices, "announceDevices") } }
    @Published var announceNetwork: Bool { didSet { save(announceNetwork, "announceNetwork") } }
    @Published var announceBattery: Bool { didSet { save(announceBattery, "announceBattery") } }
    @Published var announceLock: Bool { didSet { save(announceLock, "announceLock") } }
    /// Talking clock: minutes between announcements (0 off, 15, 30 or 60).
    @Published var clockInterval: Int { didSet { save(clockInterval, "clockInterval") } }
    @Published var userCommands: [UserCommand] { didSet { save(try? JSONEncoder().encode(userCommands), "userCommands") } }
    /// While VoiceOver is silenced, beep each time it would have spoken.
    @Published var beepsWhenSilenced: Bool { didSet { save(beepsWhenSilenced, "beepsWhenSilenced") } }
    /// Speak what was just copied.
    @Published var announceClipboard: Bool { didSet { save(announceClipboard, "announceClipboard") } }
    /// Language code for Translate, such as "es".
    @Published var translateTarget: String { didSet { save(translateTarget, "translateTarget") } }
    /// Prefer an iPhone (Continuity Camera) for the camera tools when one is nearby.
    @Published var preferIPhoneCamera: Bool { didSet { save(preferIPhoneCamera, "preferIPhoneCamera") } }
    /// News feeds for the audio hub (RSS addresses).
    @Published var newsFeeds: [String] { didSet { save(newsFeeds, "newsFeeds") } }
    /// Keep a list of what VoiceOver says, to review with the history window.
    @Published var speechHistory: Bool { didSet { save(speechHistory, "speechHistory") } }
    /// Say when another app turns the camera or microphone on or off.
    @Published var announceCamera: Bool { didSet { save(announceCamera, "announceCamera") } }
    /// Whether the layer key waits for the next key for as long as it takes.
    @Published var layerWaits: Bool { didSet { save(layerWaits, "layerWaits"); Hotkeys.layerWaits = layerWaits } }
    /// The app's words about itself: its keys or its icon can't be had, or it has started again.
    @Published var announceAppTrouble: Bool { didSet { save(announceAppTrouble, "announceAppTrouble") } }
    @Published var announceMicrophone: Bool { didSet { save(announceMicrophone, "announceMicrophone") } }
    /// Say when a headset's own microphone is in use, which can end the split.
    @Published var announceHeadsetMicrophone: Bool { didSet { save(announceHeadsetMicrophone, "announceHeadsetMicrophone") } }
    @Published var customLabels: [CustomLabel] { didSet { save(try? JSONEncoder().encode(customLabels), "customLabels") } }
    @Published var placeMarkers: [PlaceMarker] { didSet { save(try? JSONEncoder().encode(placeMarkers), "placeMarkers") } }
    /// The typing trainer's best words per minute, by lesson.
    @Published var typingBest: [String: Int] { didSet { save(typingBest, "typingBest") } }
    /// The typing trainer's sound for a key typed right (a TypingSound).
    @Published var typingSound: String { didSet { save(typingSound, "typingSound") } }
    /// VoiceOver lessons finished, by lesson ID.
    @Published var lessonsDone: [String] { didSet { save(lessonsDone, "lessonsDone") } }
    /// Lesson keys missed in a quick check, to practice again.
    @Published var lessonsMissed: [String] { didSet { save(lessonsMissed, "lessonsMissed") } }
    /// Spaced practice: for each lesson key, its box and when it's next due (seconds since 1970).
    @Published var lessonSchedule: [String: [Double]] { didSet { save(lessonSchedule, "lessonSchedule") } }
    @Published var lessonChallengeBest: Int { didSet { save(lessonChallengeBest, "lessonChallengeBest") } }
    /// VoiceOver lessons: on your own (more detail and feedback) or with a trainer (a LessonMode).
    @Published var lessonMode: String { didSet { save(lessonMode, "lessonMode") } }
    /// VoiceOver Practice: learn mode (keys said with each task) or quiz mode.
    @Published var practiceLearnMode: Bool { didSet { save(practiceLearnMode, "practiceLearnMode") } }
    /// Typing Trainer: say each key typed correctly.
    @Published var typingSayEachKey: Bool { didSet { save(typingSayEachKey, "typingSayEachKey") } }
    /// Whether single letters and digits steer a lesson (R, B, H, S, 1 to 4). Off for
    /// someone whose stray keys or dictation would steer it; the buttons do the same.
    @Published var lessonLetterKeys: Bool { didSet { save(lessonLetterKeys, "lessonLetterKeys") } }
    /// Listen for "Launch VoiceOver training" anywhere on the Mac.
    @Published var voiceCommand: Bool { didSet { save(voiceCommand, "voiceCommand") } }
    /// A rising tone as a progress bar in the front app fills.
    @Published var progressTones: Bool { didSet { save(progressTones, "progressTones") } }
    /// A tone when the text cursor moves to a line that is indented differently.
    @Published var indentTones: Bool { didSet { save(indentTones, "indentTones") } }
    /// While a call plays through loudspeakers, don't take risky commands by voice alone.
    @Published var voiceCommandGuard: Bool { didSet { save(voiceCommandGuard, "voiceCommandGuard") } }
    /// Look for a new version on GitHub once a day (not for TestFlight or App Store copies).
    @Published var checkForUpdates: Bool { didSet { save(checkForUpdates, "checkForUpdates") } }
    /// Ask "Keep this sound setting?" after a risky sound change, and go back after a minute.
    @Published var confirmSoundChanges: Bool { didSet { save(confirmSoundChanges, "confirmSoundChanges") } }
    /// Which AI the assistant features use: an AIProvider (on this Mac by default).
    @Published var aiProvider: String { didSet { save(aiProvider, "aiProvider") } }
    /// Describe a picture by itself when the VoiceOver cursor rests on it, on the Mac only.
    @Published var autoDescribeImages: Bool { didSet { save(autoDescribeImages, "autoDescribeImages") } }
    /// After an automatic description, what can be done with the picture is said too.
    @Published var sayPictureActions: Bool { didSet { save(sayPictureActions, "sayPictureActions") } }
    /// Include the microphone in screen recordings.
    @Published var recordMicrophone: Bool { didSet { save(recordMicrophone, "recordMicrophone") } }
    /// Hearing profile: shape each ear's sound to a hearing loss.
    @Published var hearingProfileOn: Bool { didSet { save(hearingProfileOn, "hearingProfileOn"); guardSound("hearingProfileOn", String(localized: "the hearing profile")) { [oldValue] in self.hearingProfileOn = oldValue } } }
    /// Hearing loss in dB at each of HearingProfile.frequencies, for the left and right ear.
    @Published var hearingLeft: [Double] { didSet { save(hearingLeft, "hearingLeft"); guardSound("hearingLeft", String(localized: "the hearing profile")) { [oldValue] in self.hearingLeft = oldValue } } }
    @Published var hearingRight: [Double] { didSet { save(hearingRight, "hearingRight"); guardSound("hearingRight", String(localized: "the hearing profile")) { [oldValue] in self.hearingRight = oldValue } } }
    /// A version the user chose to skip ("1.1" plus its build), so it isn't offered again by itself.
    var skippedUpdate: String { didSet { save(skippedUpdate, "skippedUpdate") } }
    /// When updates were last checked, in seconds since 1970.
    var lastUpdateCheck: Double { didSet { save(lastUpdateCheck, "lastUpdateCheck") } }
    /// When "Later" was last chosen for an update, in seconds since 1970.
    var updateLater: Double { didSet { save(updateLater, "updateLater") } }
    /// The copy of the app macOS was last made to ask about, for the keyboard shortcuts:
    /// see KeysAtLaunch.swift.
    var keysAskedFor: String { didSet { save(keysAskedFor, "keysAskedFor") } }
    /// When that was last asked, or said in words, in seconds since 1970.
    var keysReminded: Double { didSet { save(keysReminded, "keysReminded") } }

    /// The presets to start with: the saved list, even an empty one, or the defaults when
    /// none was saved or it can't be read.
    static func presets(saved: Data?) -> [Preset] {
        saved.flatMap { JSONDecoder().decodeList(Preset.self, from: $0) } ?? Preset.defaults
    }

    private init() {
        store.register(defaults: [
            "layout": Layout.opposite.rawValue, "stereoOthers": false, "ducking": false, "duckingAmount": 10,
            "speechDeviceUID": "", "callMode": CallMode.split.rawValue, "playTones": true,
            "modifier": ShortcutModifier.option.rawValue, "balanceStep": 3, "balanceLimit": 18,
            "finishedSetup": false, "clarity": false, "leveler": false, "volumeLimit": false,
            "volumeLimitLevel": -6, "oneEar": OneEar.off.rawValue, "earBalance": 0, "speechHistory": true,
            "readingTheme": ReadingTheme.yellowOnBlack.rawValue, "readerFontSize": 32, "readerLineSpacing": 10,
            "readerRate": 0.5, "captionsOn": false, "captionSize": 40, "focusFrameOn": false,
            "focusFrameColor": FrameColor.yellow.rawValue, "focusFrameThickness": 8, "focusFrameFlash": true,
            "newsFeeds": ["https://feeds.bbci.co.uk/news/rss.xml", "https://feeds.npr.org/1001/rss.xml"],
            "keepAudioAwake": false, "announceDownloads": true, "announceDevices": true,
            "announceNetwork": true, "announceBattery": true, "announceLock": false, "clockInterval": 0,
            "beepsWhenSilenced": true, "announceClipboard": false, "translateTarget": "es", "preferIPhoneCamera": true,
            "announceCamera": true, "announceAppTrouble": true, "layerWaits": false, "announceMicrophone": true, "announceHeadsetMicrophone": true,
        ])
        layout = Layout(rawValue: store.string(forKey: "layout") ?? "") ?? .opposite
        stereoOthers = store.bool(forKey: "stereoOthers")
        ducking = store.bool(forKey: "ducking")
        duckingAmount = store.integer(forKey: "duckingAmount")
        speechDeviceUID = store.string(forKey: "speechDeviceUID") ?? ""
        callMode = CallMode(rawValue: store.string(forKey: "callMode") ?? "") ?? .split
        callApps = store.data(forKey: "callApps").flatMap { JSONDecoder().decodeList(CallApp.self, from: $0) }
            .map(CallApp.inTheAppsLanguage) ?? CallApp.defaults
        playTones = store.bool(forKey: "playTones")
        modifier = ShortcutModifier(rawValue: store.string(forKey: "modifier") ?? "") ?? .option
        balanceStep = store.integer(forKey: "balanceStep")
        balanceLimit = store.integer(forKey: "balanceLimit")
        finishedSetup = store.bool(forKey: "finishedSetup")
        clarity = store.bool(forKey: "clarity")
        leveler = store.bool(forKey: "leveler")
        volumeLimit = store.bool(forKey: "volumeLimit")
        volumeLimitLevel = store.integer(forKey: "volumeLimitLevel")
        oneEar = OneEar(rawValue: store.string(forKey: "oneEar") ?? "") ?? .off
        earBalance = store.integer(forKey: "earBalance")
        appRules = store.data(forKey: "appRules").flatMap { JSONDecoder().decodeList(AppRule.self, from: $0) } ?? []
        speechHistory = store.bool(forKey: "speechHistory")
        customKeys = (store.dictionary(forKey: "customKeys") as? [String: Int64])
            ?? (store.dictionary(forKey: "customKeys") as? [String: Int])?.mapValues(Int64.init) ?? [:]
        appPresets = store.dictionary(forKey: "appPresets") as? [String: String] ?? [:]
        otherAppsPreset = store.string(forKey: "otherAppsPreset") ?? ""
        allowImageUpload = store.bool(forKey: "allowImageUpload")
        readingTheme = ReadingTheme(rawValue: store.string(forKey: "readingTheme") ?? "") ?? .yellowOnBlack
        readerFontSize = store.integer(forKey: "readerFontSize")
        readerLinePercent = store.object(forKey: "readerLinePercent") as? Int
            ?? Self.linePercent(points: store.integer(forKey: "readerLineSpacing"), size: store.integer(forKey: "readerFontSize"))
        readerRate = store.double(forKey: "readerRate")
        captionsOn = store.bool(forKey: "captionsOn")
        captionsAtTop = store.bool(forKey: "captionsAtTop")
        showSpokenWords = store.object(forKey: "showSpokenWords") as? Bool ?? true
        captionSize = store.integer(forKey: "captionSize")
        focusFrameOn = store.bool(forKey: "focusFrameOn")
        focusFrameColor = FrameColor(rawValue: store.string(forKey: "focusFrameColor") ?? "") ?? .yellow
        focusFrameThickness = store.integer(forKey: "focusFrameThickness")
        focusFrameFlash = store.bool(forKey: "focusFrameFlash")
        newsFeeds = store.stringArray(forKey: "newsFeeds") ?? []
        keepAudioAwake = store.bool(forKey: "keepAudioAwake")
        announceDownloads = store.bool(forKey: "announceDownloads")
        announceDevices = store.bool(forKey: "announceDevices")
        announceNetwork = store.bool(forKey: "announceNetwork")
        announceBattery = store.bool(forKey: "announceBattery")
        announceLock = store.bool(forKey: "announceLock")
        clockInterval = store.integer(forKey: "clockInterval")
        userCommands = store.data(forKey: "userCommands").flatMap { JSONDecoder().decodeList(UserCommand.self, from: $0) } ?? []
        beepsWhenSilenced = store.bool(forKey: "beepsWhenSilenced")
        announceClipboard = store.bool(forKey: "announceClipboard")
        translateTarget = store.string(forKey: "translateTarget") ?? "es"
        preferIPhoneCamera = store.bool(forKey: "preferIPhoneCamera")
        announceCamera = store.bool(forKey: "announceCamera")
        announceMicrophone = store.bool(forKey: "announceMicrophone")
        announceAppTrouble = store.bool(forKey: "announceAppTrouble")
        layerWaits = store.bool(forKey: "layerWaits")
        announceHeadsetMicrophone = store.bool(forKey: "announceHeadsetMicrophone")
        customLabels = store.data(forKey: "customLabels").flatMap { JSONDecoder().decodeList(CustomLabel.self, from: $0) } ?? []
        typingBest = store.dictionary(forKey: "typingBest") as? [String: Int] ?? [:]
        typingSound = store.string(forKey: "typingSound") ?? TypingSound.click.rawValue
        lessonsDone = store.stringArray(forKey: "lessonsDone") ?? []
        lessonsMissed = store.stringArray(forKey: "lessonsMissed") ?? []
        lessonSchedule = store.dictionary(forKey: "lessonSchedule") as? [String: [Double]] ?? [:]
        lessonChallengeBest = store.integer(forKey: "lessonChallengeBest")
        lessonMode = store.string(forKey: "lessonMode") ?? LessonMode.onYourOwn.rawValue
        practiceLearnMode = store.object(forKey: "practiceLearnMode") as? Bool ?? true
        typingSayEachKey = store.bool(forKey: "typingSayEachKey")
        lessonLetterKeys = store.object(forKey: "lessonLetterKeys") as? Bool ?? true
        voiceCommand = store.bool(forKey: "voiceCommand")
        voiceCommandGuard = store.object(forKey: "voiceCommandGuard") as? Bool ?? true
        progressTones = store.bool(forKey: "progressTones")
        indentTones = store.bool(forKey: "indentTones")
        checkForUpdates = store.object(forKey: "checkForUpdates") as? Bool ?? true
        confirmSoundChanges = store.object(forKey: "confirmSoundChanges") as? Bool ?? true
        aiProvider = store.string(forKey: "aiProvider") ?? AIProvider.onDevice.rawValue
        autoDescribeImages = store.bool(forKey: "autoDescribeImages")
        sayPictureActions = store.object(forKey: "sayPictureActions") as? Bool ?? true
        // Off until chosen: a recording that includes your voice is something to ask for.
        recordMicrophone = store.object(forKey: "recordMicrophone") as? Bool ?? false
        hearingProfileOn = store.bool(forKey: "hearingProfileOn")
        hearingLeft = HearingProfile.valid(store.array(forKey: "hearingLeft") as? [Double])
        hearingRight = HearingProfile.valid(store.array(forKey: "hearingRight") as? [Double])
        skippedUpdate = store.string(forKey: "skippedUpdate") ?? ""
        lastUpdateCheck = store.double(forKey: "lastUpdateCheck")
        updateLater = store.double(forKey: "updateLater")
        keysAskedFor = store.string(forKey: "keysAskedFor") ?? ""
        keysReminded = store.double(forKey: "keysReminded")
        placeMarkers = store.data(forKey: "placeMarkers").flatMap { JSONDecoder().decodeList(PlaceMarker.self, from: $0) } ?? []
        sitePresets = store.dictionary(forKey: "sitePresets") as? [String: String] ?? [:]
        // The defaults when nothing was saved. A saved list with nothing in it is the
        // user's own: with every preset removed, the three defaults used to come back at
        // the next start, "Meeting" on Right Option 1 again. (Settings has a button to
        // restore them.)
        presets = Preferences.presets(saved: store.data(forKey: "presets"))
        clampLoadedValues()
        loading = false
    }

    /// True until the saved settings have been read. Bringing a saved number back within
    /// range while reading them is a change like any other, and a change to the sound asks
    /// "Keep this sound setting?", which looks at these very settings before they exist:
    /// that ended the app as it started, every time, for anyone whose settings file held
    /// such a number. Nothing is asked while loading.
    private var loading = true

    /// Apps and sites set to a preset that's gone go back to no preset.
    /// Whether an app, a website or "all other apps" switches to this preset.
    func isUsed(_ preset: Preset) -> Bool {
        let id = preset.id.uuidString
        return appPresets.values.contains(id) || sitePresets.values.contains(id) || otherAppsPreset == id
    }

    func forgetMissingPresets() {
        let ids = Set(presets.map(\.id.uuidString))
        let apps = appPresets.filter { ids.contains($0.value) }
        if apps != appPresets { appPresets = apps }
        let sites = sitePresets.filter { ids.contains($0.value) }
        if sites != sitePresets { sitePresets = sites }
        if !otherAppsPreset.isEmpty && !ids.contains(otherAppsPreset) { otherAppsPreset = "" }
    }

    func rule(for bundleID: String) -> AppRule? {
        appRules.first { $0.bundleID == bundleID }
    }

    /// Adds, changes or (when back to normal) removes an app's rule.
    func setRule(_ rule: AppRule) {
        var rules = appRules.filter { $0.bundleID != rule.bundleID }
        if !rule.isDefault { rules.append(rule) }
        appRules = rules.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Lets go of the keys that a built-in command has taken from the user's own commands,
    /// and says which commands have none now. Until the audit of 28 December 2026 the menu
    /// and the palette went on naming the old key, which ran the other command.
    func dropTakenKeys() -> String? {
        let taken = KeyMap.taken(custom: customKeys, from: userCommands)
        guard !taken.isEmpty else { return nil }
        for command in taken {
            if let index = userCommands.firstIndex(where: { $0.id == command.id }) { userCommands[index].key = nil }
        }
        return taken.map { SettingsView.keyMoved(other: $0.name, to: nil) }.joined(separator: " ")
    }

    private var changePending = false

    /// A settings file from someone else, or an older version, may hold numbers outside what
    /// Settings allows: a negative ducking amount would make other sounds louder, a volume
    /// limit of -200 silence. They're kept within the steppers' ranges when loaded.
    func clampLoadedValues() {
        func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int { min(max(value, range.lowerBound), range.upperBound) }
        if duckingAmount != clamp(duckingAmount, 3...30) { duckingAmount = clamp(duckingAmount, 3...30) }
        if volumeLimitLevel != clamp(volumeLimitLevel, -24...(-1)) { volumeLimitLevel = clamp(volumeLimitLevel, -24...(-1)) }
        if balanceStep != clamp(balanceStep, 1...6) { balanceStep = clamp(balanceStep, 1...6) }
        if balanceLimit != clamp(balanceLimit, 6...30) { balanceLimit = clamp(balanceLimit, 6...30) }
        if earBalance != clamp(earBalance, -12...12) { earBalance = clamp(earBalance, -12...12) }
        if captionSize != clamp(captionSize, 20...96) { captionSize = clamp(captionSize, 20...96) }
        if readerFontSize != clamp(readerFontSize, 14...96) { readerFontSize = clamp(readerFontSize, 14...96) }
        if !Self.linePercents.contains(readerLinePercent) { readerLinePercent = 150 }
        if !(0.1...0.9).contains(readerRate) { readerRate = 0.5 }
        if focusFrameThickness != clamp(focusFrameThickness, 2...24) { focusFrameThickness = clamp(focusFrameThickness, 2...24) }
        if ![0, 15, 30, 60].contains(clockInterval) { clockInterval = 0 }
    }

    /// Saves a setting. Several changes in a row (applying a preset) are
    /// reported to the Controller once.
    /// A change that could leave the user unable to hear: ask whether to keep it.
    private func guardSound(_ key: String, _ name: String, restore: @escaping () -> Void) {
        guard !loading else { return }
        SoundSafety.shared.note(key, name, restore: restore)
    }

    private func save(_ value: Any?, _ key: String) {
        store.set(value, forKey: key)
        guard !changePending else { return }
        changePending = true
        DispatchQueue.main.async {
            self.changePending = false
            self.onChange?()
        }
    }
}
