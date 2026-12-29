// Extend.swift — making the app the user's own:
//   * Your commands: run any AppleScript (placed in the app's scripts folder) or
//     any Shortcut from the Shortcuts app, from a key, the menu or the palette
//   * Export and import settings: keys, presets, app and website rules and
//     everything else in one file, to back up, move to a new Mac, or share

import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum UserCommands {
    /// ~/Library/Application Scripts/<app ID>: the one folder a sandboxed app may run scripts from.
    static var scriptsFolder: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
    }

    /// AppleScripts in the scripts folder.
    static func availableScripts() -> [String] {
        guard let folder = scriptsFolder,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { ["scpt", "applescript", "scptd"].contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
    }

    static func run(_ id: UUID) {
        guard let command = Preferences.shared.userCommands.first(where: { $0.id == id }) else { return }
        Tones.play(.status)
        switch command.kind {
        case .appleScript:
            // A script is one of the files in the scripts folder, by name: never a path out of it.
            guard availableScripts().contains(command.target),
                  let url = scriptsFolder?.appendingPathComponent(command.target),
                  let task = try? NSUserAppleScriptTask(url: url) else {
                return Announcer.say(String(localized: "Couldn't find the script \(command.target)"))
            }
            task.execute(withAppleEvent: nil) { result, error in
                DispatchQueue.main.async {
                    if let error {
                        // Which script, and what it said, stay out of the log.
                        log("A script failed: error \((error as NSError).code).")
                        Announcer.say(String(localized: "\(command.name) failed"))
                    } else if let text = result?.stringValue, !text.isEmpty {
                        // A script that returns text has it spoken.
                        Announcer.say(text)
                    }
                }
            }
        case .shortcut:
            var url = URLComponents(string: "shortcuts://run-shortcut")!
            url.queryItems = [.init(name: "name", value: command.target)]
            if let address = url.url { NSWorkspace.shared.open(address) }
        }
    }

    static func openScriptsFolder() {
        guard let folder = scriptsFolder else { return Announcer.say(String(localized: "The scripts folder isn't available")) }
        NSWorkspace.shared.open(folder)
    }
}

struct UserCommandsSection: View {
    @ObservedObject var preferences = Preferences.shared
    @State private var scripts = UserCommands.availableScripts()
    @State private var scriptToAdd = ""
    @State private var shortcutName = ""

    var body: some View {
        Section(String(localized: "Your commands")) {
            Text(String(localized: "Run your own AppleScripts or Shortcuts from a key, the menu or the command palette. A script that returns text has it spoken."))
                .helpText()
            ForEach(preferences.userCommands) { command in
                HStack {
                    Picker(command.kind == .appleScript ? String(localized: "\(command.name) (script)") : String(localized: "\(command.name) (shortcut)"),
                           selection: keyBinding(command)) {
                        Text(String(localized: "No key")).tag(Key.none)
                        ForEach(freeKeys(for: command)) { Text($0.name).tag($0.code) }
                    }
                    Button(String(localized: "Remove \(command.name)")) {
                        defer { Announcer.say(String(localized: "Removed")) }
                        preferences.userCommands.removeAll { $0.id == command.id }
                        refreshKeys()
                    }
                }
            }
            HStack {
                Picker(String(localized: "Add a script"), selection: $scriptToAdd) {
                    Text(scripts.isEmpty ? String(localized: "No scripts in the folder yet") : String(localized: "Choose a script")).tag("")
                    ForEach(scripts, id: \.self) { Text($0).tag($0) }
                }
                Button(String(localized: "Add Script")) {
                    let name = (scriptToAdd as NSString).deletingPathExtension
                    defer { Announcer.say(String(localized: "Added \(name)")) }
                    preferences.userCommands.append(UserCommand(name: name, kind: .appleScript, target: scriptToAdd))
                    scriptToAdd = ""
                }
                .disabled(scriptToAdd.isEmpty)
            }
            WrappingRow {
                Button(String(localized: "Open Scripts Folder")) { UserCommands.openScriptsFolder() }
                Button(String(localized: "Refresh Script List")) { scripts = UserCommands.availableScripts() }
            }
            HStack {
                TextField(String(localized: "Shortcut name, exactly as in the Shortcuts app"), text: $shortcutName)
                Button(String(localized: "Add Shortcut")) {
                    let name = shortcutName.trimmingCharacters(in: .whitespaces)
                    preferences.userCommands.append(UserCommand(name: name, kind: .shortcut, target: name))
                    Announcer.say(String(localized: "Added \(name)"))
                    shortcutName = ""
                }
                .disabled(shortcutName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    /// Keys not used by a built-in command or another of the user's commands.
    private func freeKeys(for command: UserCommand) -> [Key] {
        let taken = Set(KeyMap.commandForKey.keys).union(
            preferences.userCommands.filter { $0.id != command.id }.compactMap(\.key))
        return Key.assignable.filter { !taken.contains($0.code) }
    }

    private func keyBinding(_ command: UserCommand) -> Binding<Int64> {
        Binding(
            get: { command.key ?? Key.none },
            set: { key in
                guard let index = preferences.userCommands.firstIndex(where: { $0.id == command.id }) else { return }
                preferences.userCommands[index].key = key == Key.none ? nil : key
                refreshKeys()
            })
    }

    private func refreshKeys() {
        KeyMap.update(custom: preferences.customKeys, userCommands: preferences.userCommands)
    }
}

// MARK: - Export and import

enum SettingsTransfer {
    /// Settings that make sense on another Mac. Left out: permissions and consent
    /// (like allowing image uploads), setup progress, and this Mac's microphone use (voice commands).
    static let portableKeys = [
        "layout", "stereoOthers", "ducking", "duckingAmount", "speechDeviceUID", "callMode", "callApps",
        "playTones", "modifier", "balanceStep", "balanceLimit", "clarity", "leveler", "volumeLimit",
        "volumeLimitLevel", "oneEar", "earBalance", "appRules", "presets", "speechHistory", "customKeys",
        "appPresets", "otherAppsPreset", "readingTheme", "readerFontSize", "readerLineSpacing", "readerLinePercent", "readerRate",
        "captionsOn", "captionSize", "focusFrameOn", "focusFrameColor", "focusFrameThickness", "focusFrameFlash",
        "newsFeeds", "keepAudioAwake", "sitePresets", "announceDownloads", "announceDevices", "announceNetwork",
        "announceBattery", "announceLock", "clockInterval", "userCommands", "beepsWhenSilenced",
        "announceClipboard", "translateTarget", "preferIPhoneCamera", "balance", "lastSide",
        "announceCamera", "announceAppTrouble", "layerWaits", "announceMicrophone", "announceHeadsetMicrophone", "customLabels", "placeMarkers", "typingBest", "typingSound", "lessonsDone", "lessonsMissed", "lessonSchedule", "lessonChallengeBest", "lessonMode",
        "practiceLearnMode", "typingSayEachKey", "lessonLetterKeys", "checkForUpdates", "showSpokenWords", "captionsAtTop",
        "hearingProfileOn", "hearingLeft", "hearingRight", "confirmSoundChanges", "aiProvider", "autoDescribeImages", "sayPictureActions", "recordMicrophone",
        "meetingChatAnnounce", "clipboardHistory", "reminderNotifications", "brailleGrade", "objectFinderCameraFacesYou",
        "voiceCommandGuard", "progressTones", "indentTones",
    ]

    /// Settings about the user rather than the app: their hearing (the profile, and what
    /// one-ear mode and the ear balance say of it), the sites and apps they use,
    /// their labels and markers, their scripts. In their own export, never in a bug report.
    static let personalKeys: Set<String> = [
        "hearingLeft", "hearingRight", "hearingProfileOn", "oneEar", "earBalance", "sitePresets", "appPresets", "appRules", "callApps", "customLabels", "placeMarkers",
        // A device's address, and names the user typed.
        "speechDeviceUID", "presets",
        "newsFeeds", "userCommands", "lessonsDone", "lessonsMissed", "lessonSchedule", "lessonChallengeBest", "typingBest",
    ]

    static func exportData(forReport: Bool = false) throws -> Data {
        let all = UserDefaults.standard.dictionaryRepresentation()
        var settings = all.filter { portableKeys.contains($0.key) && !(forReport && personalKeys.contains($0.key)) }
        settings["formatVersion"] = 1
        return try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
    }

    /// What a file can't switch on or off for you. Things that keep, record or send what's
    /// on the Mac can't be turned on by a file, and protections can't be turned off by one:
    /// a settings file from someone else would otherwise do either without a word. (Your own
    /// file turns the same things on again in Settings, by hand.)
    static let notByFile: [String: Bool] = [
        "autoDescribeImages": true, "recordMicrophone": true, "clipboardHistory": true, "announceClipboard": true,
        "meetingChatAnnounce": true, "checkForUpdates": false, "confirmSoundChanges": false, "volumeLimit": false,
        "voiceCommandGuard": false,
        // (Kept in memory only, but kept: turned off, no file turns it on again.)
        "speechHistory": true,
    ]

    /// Of those, the ones the App Store copy has no switch for (Edition.swift).
    static let needsOtherApps: Set<String> = ["autoDescribeImages", "meetingChatAnnounce"]

    /// Whether a file's value for `key` is one only the user may choose.
    static func isHeld(_ key: String, _ value: Any, current: Any?) -> Bool {
        if key == "aiProvider" {
            // Switching to the AI in the cloud sends window text there.
            return (value as? String) == AIProvider.claude.rawValue && (current as? String) != AIProvider.claude.rawValue
        }
        guard let barred = notByFile[key], let wanted = readAsBool(value) else { return false }
        return wanted == barred && (current.flatMap(readAsBool) ?? !barred) != barred
    }

    /// A value as the settings will read it when they ask for yes or no. A file need not
    /// write a yes as a true: the text "YES" or the number 2 is read as yes all the same,
    /// and until the audit of 9 December 2026 a file that wrote it so got past `isHeld`,
    /// which only knew a true when it saw one. Nil for what is never a yes or a no.
    static func readAsBool(_ value: Any) -> Bool? {
        if let number = value as? NSNumber { return number.doubleValue != 0 }
        if let text = value as? String { return (text as NSString).boolValue }
        return nil
    }

    /// A file's presets with the volume limit kept: no preset in them turns the limit off,
    /// or sets it louder than it is now. (A preset is applied by itself when its app comes
    /// to the front, without the "Keep this sound setting?" question: a file's preset with
    /// the limit off, set as the preset for all other apps, took the limit away at the next
    /// switch of app.) Only while the limit is on; nil when the value isn't a list of presets.
    static func presetsKeepingLimit(_ value: Any, limitOn: Bool, level: Int) -> Data? {
        guard let data = value as? Data, var presets = JSONDecoder().decodeList(Preset.self, from: data) else { return nil }
        guard limitOn else { return data }
        for index in presets.indices {
            presets[index].volumeLimitLevel = presets[index].volumeLimit ? min(presets[index].volumeLimitLevel, level) : level
            presets[index].volumeLimit = true
        }
        return try? JSONEncoder().encode(presets)
    }

    /// Applies settings from a file; returns how many were applied, and how many were left
    /// for the user to choose.
    ///
    /// With more than one student on this Mac, the lesson progress in a file is left out
    /// (`lessonsLeftOut`). It is the progress of whoever was current when the file was
    /// saved, and it landed on whoever is current here: a trainer who imported their own
    /// settings on the classroom Mac, for the presets and shortcuts, replaced a student's
    /// lessons done, missed keys and practice schedule without a word.
    @discardableResult
    static func importData(_ data: Data, into defaults: UserDefaults = .standard, readsOtherApps: Bool = Edition.readsOtherApps) throws -> (applied: Int, held: Int, lessonsLeftOut: Bool, values: [String: Any]) {
        guard let settings = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              settings["formatVersion"] != nil else { throw CocoaError(.fileReadCorruptFile) }
        var portable = settings.filter { portableKeys.contains($0.key) }
        var lessonsLeftOut = false
        if LessonProgress.studentCount(in: defaults) > 1 {
            for key in studentKeys where portable.removeValue(forKey: key) != nil { lessonsLeftOut = true }
        }
        // What only the user may choose is written as a plain yes or no, or not at all.
        for key in notByFile.keys {
            guard let value = portable[key] else { continue }
            portable[key] = readAsBool(value)
        }
        if let presets = portable["presets"] {
            // The limit as it will be after this import: the file can't turn it off.
            let limitOn = defaults.object(forKey: "volumeLimit").flatMap(readAsBool) ?? false
            let level = defaults.object(forKey: "volumeLimitLevel") as? Int ?? -6
            portable["presets"] = presetsKeepingLimit(presets, limitOn: limitOn, level: level)
        }
        // The same for the limit itself: at -1 decibel it is "on" and limits next to nothing.
        if let wanted = portable["volumeLimitLevel"], defaults.object(forKey: "volumeLimit").flatMap(readAsBool) ?? false {
            let level = defaults.object(forKey: "volumeLimitLevel") as? Int ?? -6
            portable["volumeLimitLevel"] = (wanted as? NSNumber).map { min($0.intValue, level) } ?? level
        }
        let held = portable.filter { isHeld($0.key, $0.value, current: defaults.object(forKey: $0.key)) }
        let applied = portable.filter { held[$0.key] == nil }
        write(applied, into: defaults)
        if !held.isEmpty { log("Settings import: \(held.count) privacy or safety settings were left as they are.") }
        if lessonsLeftOut { log("Settings import: lesson progress was left out, because there is more than one student.") }
        // Where a copy has no switch for one, there is nothing to tell the user to turn on.
        let told = held.filter { readsOtherApps || !needsOtherApps.contains($0.key) }
        return (applied.count, told.count, lessonsLeftOut, applied)
    }

    static func write(_ values: [String: Any], into defaults: UserDefaults) {
        for (key, value) in values { defaults.set(value, forKey: key) }
    }

    /// What belongs to one student, not to the Mac.
    static let studentKeys: Set<String> = ["lessonsDone", "lessonsMissed", "lessonSchedule", "lessonChallengeBest", "typingBest"]

    @MainActor
    static func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = String(localized: "VoiceOver Audio Split settings.voasettings")
        panel.allowedContentTypes = [UTType(filenameExtension: "voasettings") ?? .propertyList]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try exportData().write(to: url)
            Announcer.say(String(localized: "Settings saved to \(url.lastPathComponent)"))
        } catch {
            Announcer.say(String(localized: "Couldn't save the settings"))
        }
    }

    @MainActor
    static func importFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "voasettings") ?? .propertyList, .propertyList]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Asked first: the file's settings take the place of this Mac's, and nothing
        // brings the old ones back.
        let alert = NSAlert()
        alert.messageText = String(localized: "Replace your settings with the ones in \(url.lastPathComponent)?")
        alert.informativeText = String(localized: "Your settings now are not kept. To be able to go back, cancel and export them first. VoiceOver Audio Split starts again to use the new ones.")
        alert.addButton(withTitle: String(localized: "Replace Settings"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons[1].keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let file = try Data(contentsOf: url)
            let (count, held, lessonsLeftOut, values) = try importData(file)
            var said = held == 0
                ? String(localized: "Imported \(count) settings. VoiceOver Audio Split starts again to use them.")
                : String(localized: "Imported \(count) settings. \(held) privacy or safety settings in the file were left as they are; turn those on or off yourself in Settings. VoiceOver Audio Split starts again to use them.")
            if lessonsLeftOut {
                said += " " + String(localized: "The lesson progress in the file was left out, because this Mac has more than one student.")
            }
            // Settings are read at launch, so restart to apply them all consistently. When
            // the button is pressed: after three seconds, the app went in the middle of
            // saying what had been left out, and nothing said it again.
            let result = NSAlert()
            result.messageText = String(localized: "Settings imported")
            result.informativeText = said
            result.addButton(withTitle: String(localized: "Restart VoiceOver Audio Split"))
            result.runModal()
            // Once more, right before: while the message waited for its button the app went on
            // with the old settings, and a preset for an app, or a key for the balance, had
            // written them over the new ones. The same values, not the file read again: with the
            // volume limit in it, that found the limit on by then, and put it into every preset.
            write(values, into: .standard)
            Relaunch.now()
        } catch {
            Announcer.say(String(localized: "That file isn't a VoiceOver Audio Split settings file"))
        }
    }
}

/// Restarts the app: starts a new copy, then quits this one.
enum Relaunch {
    @MainActor
    static func now() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                // Only quit once the new copy is running; otherwise the shortcuts would just vanish.
                guard error == nil else {
                    return Announcer.say(String(localized: "Settings imported. Quit VoiceOver Audio Split and open it again to use them."))
                }
                NSApp.terminate(nil)
            }
        }
    }
}
