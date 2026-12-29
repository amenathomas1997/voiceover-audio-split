// Commands.swift — every keyboard command, its default key, and the keys a
// command can be moved to (like JAWS Keyboard Manager). Keys are pressed with
// the shortcut modifier (Right Option by default), or on their own after the
// layer key. Digits 1 to 9 stay reserved for presets, slash for layer help.

import AppKit
import Carbon.HIToolbox
import os

enum Command: String, CaseIterable, Identifiable, Codable {
    case speechLeft, speechRight, speechLouder, othersLouder, status, menu
    case quiet, playing, appLouder, appQuieter, appMute, device, microphone
    case silence, readItem, history, clipboard, camera, layer
    case describeImage, assistant, analyzeText, research, systemStatus
    case docReader, scanAndRead, captions, focusFrame, audioHub, hubPlayPause
    case rescueVoiceOver, compareText, voiceOverCommands, reportBug
    case readWindow, describeVideo, openDownload, micCheck, colorIdentifier, lightDetector
    case commandPalette, inputHelp, tutorial, translate, audioMouse, beepMode
    case exportSettings, importSettings, diagnostics, performance
    case sensorStatus, customLabel, placeMarker, nextPlaceMarker, doItForMe
    case documentCheck, brailleExport, codeReader, labelReader, moneyReader, practice, typingTrainer, voiceOverLessons
    case listenForCommand, checkForUpdates
    case hearingProfile, callCaptions, readLastCaption, copyCallTranscript
    case meetingMuteStatus, meetingToggleMute, meetingToggleVideo, meetingToggleHand, meetingOpenChat
    case meetingReadChat, meetingWhoIsTalking, meetingLeave, meetingChatAnnounce
    case reminders, listReminders, cancelLastReminder, clipboardHistory, windowSwitcher
    case objectFinder, scanToPDF, fileToPDF
    case importLesson, exportStudentReport
    case autoDescribeImages, screenRecording
    case resourceMonitor, screenOCR
    case stopSpeaking
    case progressTones, indentTones, sayIndentation, watchWindow, whatsNext

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speechLeft: String(localized: "Speech left (again: split off)")
        case .speechRight: String(localized: "Speech right (again: split off)")
        case .speechLouder: String(localized: "Speech louder")
        case .othersLouder: String(localized: "Other sounds louder")
        case .status: String(localized: "What's on")
        case .menu: String(localized: "Open the menu")
        case .quiet: String(localized: "Quiet everything but VoiceOver")
        case .playing: String(localized: "What's playing")
        case .appLouder: String(localized: "Front app louder")
        case .appQuieter: String(localized: "Front app quieter")
        case .appMute: String(localized: "Mute front app")
        case .device: String(localized: "Next output device")
        case .microphone: String(localized: "Mute microphone")
        case .silence: String(localized: "Silence VoiceOver")
        case .readItem: String(localized: "Read item under VoiceOver cursor")
        case .history: String(localized: "Speech history")
        case .clipboard: String(localized: "Say clipboard")
        case .camera: String(localized: "Check camera framing")
        case .layer: String(localized: "Layer key")
        case .describeImage: String(localized: "Describe image under VoiceOver cursor")
        case .assistant: String(localized: "Ask the assistant")
        case .analyzeText: String(localized: "Check clipboard text")
        case .research: String(localized: "Research It")
        case .systemStatus: String(localized: "System status")
        case .docReader: String(localized: "Doc Reader")
        case .scanAndRead: String(localized: "Scan and Read")
        case .captions: String(localized: "Large-print captions")
        case .focusFrame: String(localized: "Focus frame")
        case .audioHub: String(localized: "Audio hub")
        case .hubPlayPause: String(localized: "Audio hub play or pause")
        case .rescueVoiceOver: String(localized: "Restart VoiceOver")
        case .compareText: String(localized: "Compare text")
        case .voiceOverCommands: String(localized: "Find a VoiceOver command")
        case .reportBug: String(localized: "Report a bug to Apple")
        case .readWindow: String(localized: "Read the text in the front window")
        case .describeVideo: String(localized: "Describe what's happening in a video")
        case .openDownload: String(localized: "Open the latest download")
        case .micCheck: String(localized: "Microphone check")
        case .colorIdentifier: String(localized: "Identify a color with the camera")
        case .lightDetector: String(localized: "Light detector")
        case .commandPalette: String(localized: "Command palette: search and run any command")
        case .inputHelp: String(localized: "Input help: hear what keys do without doing it")
        case .tutorial: String(localized: "Tutorial")
        case .translate: String(localized: "Translate")
        case .audioMouse: String(localized: "Audio mouse: hear where the pointer is")
        case .beepMode: String(localized: "Beeps while VoiceOver is silenced")
        case .exportSettings: String(localized: "Export settings")
        case .importSettings: String(localized: "Import settings")
        case .diagnostics: String(localized: "Save a diagnostics report")
        case .performance: String(localized: "App performance")
        case .stopSpeaking: String(localized: "Stop the Mac's own voice")
        case .checkForUpdates: String(localized: "Check for updates")
        case .hearingProfile: String(localized: "Hearing profile")
        case .callCaptions: String(localized: "Call captions: see what people in a call say")
        case .readLastCaption: String(localized: "Read the last call caption")
        case .copyCallTranscript: String(localized: "Copy the call transcript")
        case .meetingMuteStatus: String(localized: "Meeting: am I muted?")
        case .meetingToggleMute: String(localized: "Meeting: mute or unmute")
        case .meetingToggleVideo: String(localized: "Meeting: camera on or off")
        case .meetingToggleHand: String(localized: "Meeting: raise or lower hand")
        case .meetingOpenChat: String(localized: "Meeting: open the chat")
        case .meetingReadChat: String(localized: "Meeting: read the latest chat messages")
        case .meetingWhoIsTalking: String(localized: "Meeting: who's talking?")
        case .meetingLeave: String(localized: "Meeting: leave the meeting")
        case .meetingChatAnnounce: String(localized: "Meeting: read new chat messages as they arrive")
        case .reminders: String(localized: "Timers and reminders")
        case .listReminders: String(localized: "List timers and reminders")
        case .cancelLastReminder: String(localized: "Cancel the last timer or reminder")
        case .clipboardHistory: String(localized: "Clipboard history")
        case .windowSwitcher: String(localized: "Switch to a window")
        case .objectFinder: String(localized: "Find an object with the camera")
        case .scanToPDF: String(localized: "Scan pages to an accessible PDF")
        case .fileToPDF: String(localized: "Make a picture or PDF file accessible")
        case .importLesson: String(localized: "Import a lesson file")
        case .exportStudentReport: String(localized: "Export the student's lesson report")
        case .autoDescribeImages: String(localized: "Describe images automatically when VoiceOver lands on them")
        case .screenRecording: String(localized: "Start or stop recording the screen")
        case .resourceMonitor: String(localized: "Resource monitor: processor, memory, disks, battery, uptime")
        case .screenOCR: String(localized: "Screen OCR: read and click text in apps without accessibility")
        case .progressTones: String(localized: "Progress bar tones: a rising tone as a progress bar fills")
        case .indentTones: String(localized: "Indentation tones: hear how far each line of code is indented")
        case .sayIndentation: String(localized: "Say how far this line is indented")
        case .watchWindow: String(localized: "Watch the front window and say when its text changes")
        case .whatsNext: String(localized: "What's next on my calendar (again: open its meeting link)")
        case .sensorStatus: String(localized: "What's using the camera and microphone")
        case .customLabel: String(localized: "Label the item under the VoiceOver cursor")
        case .placeMarker: String(localized: "Add a place marker on this web page")
        case .nextPlaceMarker: String(localized: "Go to the next place marker")
        case .doItForMe: String(localized: "Do it for me: ask the assistant to find or press something")
        case .documentCheck: String(localized: "Check a document's accessibility")
        case .brailleExport: String(localized: "Save text as braille")
        case .codeReader: String(localized: "Read a barcode or QR code")
        case .labelReader: String(localized: "Read a medicine label")
        case .moneyReader: String(localized: "Identify money")
        case .practice: String(localized: "VoiceOver practice")
        case .typingTrainer: String(localized: "Typing trainer")
        case .voiceOverLessons: String(localized: "VoiceOver lessons: learn VoiceOver from the beginning")
        case .listenForCommand: String(localized: "Listen for a voice command, without saying Audio Split")
        }
    }

    /// The key this command has unless changed in Settings; nil for commands
    /// with no key by default (they're in the menu and the command palette).
    var defaultKey: Int64? {
        switch self {
        case .speechLeft: 123
        case .speechRight: 124
        case .speechLouder: 126
        case .othersLouder: 125
        case .status: 49
        case .menu: 46
        case .quiet: 12
        case .playing: 13
        case .appLouder: 24
        case .appQuieter: 27
        case .appMute: 29
        case .device: 2
        case .microphone: 7
        case .silence: 1
        case .readItem: 15
        case .history: 4
        case .clipboard: 8
        case .camera: 3
        case .layer: 37
        case .describeImage: 34
        case .assistant: 0
        case .analyzeText: 17
        case .research: 5
        case .systemStatus: 11
        case .docReader: 31
        case .scanAndRead: 45
        case .captions: 32
        case .focusFrame: 16
        case .audioHub: 35
        case .hubPlayPause: 38
        case .rescueVoiceOver: 40
        case .compareText: 14
        case .voiceOverCommands: 9
        case .reportBug: 43
        case .readWindow: 6
        case .describeVideo: 33
        case .openDownload: 47
        case .micCheck: 41
        case .colorIdentifier: 30
        case .lightDetector: 42
        case .commandPalette: 36
        case .inputHelp: 50
        case .translate: 39
        case .tutorial, .audioMouse, .beepMode, .exportSettings, .importSettings, .diagnostics, .performance,
             .sensorStatus, .customLabel, .placeMarker, .nextPlaceMarker, .doItForMe, .documentCheck,
             .brailleExport, .codeReader, .labelReader, .moneyReader, .practice, .typingTrainer, .voiceOverLessons, .listenForCommand, .checkForUpdates,
             .hearingProfile, .callCaptions, .readLastCaption, .copyCallTranscript,
             .meetingMuteStatus, .meetingToggleMute, .meetingToggleVideo, .meetingToggleHand, .meetingOpenChat,
             .meetingReadChat, .meetingWhoIsTalking, .meetingLeave, .meetingChatAnnounce,
             .reminders, .listReminders, .cancelLastReminder, .clipboardHistory, .windowSwitcher,
             .objectFinder, .scanToPDF, .fileToPDF, .importLesson, .exportStudentReport,
             .autoDescribeImages, .screenRecording, .resourceMonitor, .screenOCR, .stopSpeaking,
             .progressTones, .indentTones, .sayIndentation, .watchWindow, .whatsNext: nil
        }
    }
}

extension Command {
    /// Whether the command asks other apps about their own controls. The App Store copy
    /// may not, and leaves these commands out (see Edition.swift).
    var needsOtherApps: Bool {
        switch self {
        case .customLabel, .placeMarker, .nextPlaceMarker, .doItForMe, .windowSwitcher, .autoDescribeImages,
             .progressTones, .indentTones, .sayIndentation,
             .meetingMuteStatus, .meetingToggleMute, .meetingToggleVideo, .meetingToggleHand, .meetingOpenChat,
             .meetingReadChat, .meetingWhoIsTalking, .meetingLeave, .meetingChatAnnounce: true
        default: false
        }
    }

    static func offered(readsOtherApps: Bool) -> [Command] {
        allCases.filter { readsOtherApps || !$0.needsOtherApps }
    }

    /// The commands this copy of the app has. Everything that lists commands, or gives
    /// them keys, goes by this and not by `allCases`.
    static let offered = offered(readsOtherApps: Edition.readsOtherApps)

    var isOffered: Bool { Edition.readsOtherApps || !needsOtherApps }
}

/// A key a command can use: its virtual key code, spoken name, and menu key equivalent.
struct Key: Identifiable, Hashable {
    let code: Int64
    let name: String
    let equivalent: String
    var id: Int64 { code }

    static let presetDigits: [Int64: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
    static let slash: Int64 = 44
    static let escape: Int64 = 53
    static let returnKey: Int64 = 36
    /// Stored as a chosen key to mean "no key".
    static let none: Int64 = -1

    /// Keys commands can be assigned to (everything except digits 1 to 9 and slash), named
    /// as on the keyboard in use.
    ///
    /// Shortcuts go by where a key is, and every key was named as a US keyboard has it.
    /// On a French keyboard the app said "press Right Option M to open its menu", and the
    /// key marked M there runs Microphone Check; on a German one Y and Z were swapped.
    static var assignable: [Key] {
        let typed = KeyboardLayout.typed
        return typed.isEmpty ? usKeys : usKeys.map { $0.onLayout(typing: typed[$0.code]) }
    }

    /// The key as the keyboard in use has it.
    static func named(_ code: Int64) -> Key? { us(code)?.onLayout(typing: KeyboardLayout.typed[code]) }

    /// The key as a US keyboard has it. VoiceOver's own commands are named that way, so
    /// the VoiceOver lessons use this.
    static func us(_ code: Int64) -> Key? { usKeys.first { $0.code == code } }

    /// The key itself, with the name of what it types on the keyboard in use. Arrows,
    /// Space, Return and the digit 0 are the same everywhere.
    func onLayout(typing character: String?) -> Key {
        guard !Self.sameEverywhere.contains(code), let character, let named = Self.name(typing: character) else { return self }
        return Key(code: code, name: named.name, equivalent: named.equivalent)
    }

    /// What to call a key that types this, and its menu key equivalent. Nil for anything
    /// that isn't one visible character.
    static func name(typing character: String) -> (name: String, equivalent: String)? {
        guard character.count == 1, let first = character.first, !first.isWhitespace,
              first.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.illegalCharacters.contains($0) })
        else { return nil }
        if first.isLetter {
            let upper = character.uppercased()
            return (upper.count == 1 ? upper : character, character.lowercased())
        }
        return (punctuation[first] ?? character, character)
    }

    /// Punctuation with a name; anything else is shown as itself, which VoiceOver reads.
    static let punctuation: [Character: String] = [
        "=": String(localized: "Equals"), "-": String(localized: "Minus"), "[": String(localized: "Left Bracket"),
        "]": String(localized: "Right Bracket"), ";": String(localized: "Semicolon"), "'": String(localized: "Apostrophe"),
        ",": String(localized: "Comma"), ".": String(localized: "Period"), "\\": String(localized: "Backslash"),
        "`": String(localized: "Grave Accent"), "/": String(localized: "Slash"), ":": String(localized: "Colon"),
    ]

    /// 0, the arrows, Space and Return.
    static let sameEverywhere: Set<Int64> = [29, 123, 124, 125, 126, 49, 36]

    static let usKeys: [Key] = {
        let letters: [(Int64, String)] = [
            (0, "a"), (11, "b"), (8, "c"), (2, "d"), (14, "e"), (3, "f"), (5, "g"), (4, "h"), (34, "i"),
            (38, "j"), (40, "k"), (37, "l"), (46, "m"), (45, "n"), (31, "o"), (35, "p"), (12, "q"), (15, "r"),
            (1, "s"), (17, "t"), (32, "u"), (9, "v"), (13, "w"), (7, "x"), (16, "y"), (6, "z"),
        ]
        func arrow(_ key: Int) -> String { String(Character(UnicodeScalar(key)!)) }
        return letters.map { Key(code: $0.0, name: $0.1.uppercased(), equivalent: $0.1) } + [
            Key(code: 29, name: "0", equivalent: "0"),
            Key(code: 123, name: String(localized: "Left Arrow"), equivalent: arrow(NSLeftArrowFunctionKey)),
            Key(code: 124, name: String(localized: "Right Arrow"), equivalent: arrow(NSRightArrowFunctionKey)),
            Key(code: 126, name: String(localized: "Up Arrow"), equivalent: arrow(NSUpArrowFunctionKey)),
            Key(code: 125, name: String(localized: "Down Arrow"), equivalent: arrow(NSDownArrowFunctionKey)),
            Key(code: 49, name: String(localized: "Space"), equivalent: " "),
            Key(code: 24, name: String(localized: "Equals"), equivalent: "="),
            Key(code: 27, name: String(localized: "Minus"), equivalent: "-"),
            Key(code: 33, name: String(localized: "Left Bracket"), equivalent: "["),
            Key(code: 30, name: String(localized: "Right Bracket"), equivalent: "]"),
            Key(code: 41, name: String(localized: "Semicolon"), equivalent: ";"),
            Key(code: 39, name: String(localized: "Apostrophe"), equivalent: "'"),
            Key(code: 43, name: String(localized: "Comma"), equivalent: ","),
            Key(code: 47, name: String(localized: "Period"), equivalent: "."),
            Key(code: 42, name: String(localized: "Backslash"), equivalent: "\\"),
            Key(code: 50, name: String(localized: "Grave Accent"), equivalent: "`"),
            Key(code: 36, name: String(localized: "Return"), equivalent: "\r"),
        ]
    }()
}

/// What each key types on the keyboard in use, with nothing held and with Shift.
enum KeyboardLayout {
    private struct Table {
        var plain: [Int64: String] = [:]
        var shifted: [Int64: String] = [:]
    }
    private static let table = OSAllocatedUnfairLock<Table>(uncheckedState: Table())

    /// Empty until the layout has been read (and always under the tests): keys then keep
    /// their US names.
    static var typed: [Int64: String] { table.withLockUnchecked { $0.plain } }

    /// What a key types, for any thread.
    static func character(_ code: Int64, shift: Bool) -> String? {
        table.withLockUnchecked { shift ? $0.shifted[code] : $0.plain[code] }
    }

    /// Whether a key press types a slash, wherever that is: Shift with 7 on a German or
    /// Spanish keyboard, Shift with the colon key on a French one.
    static func typesSlash(_ code: Int64, shift: Bool) -> Bool { character(code, shift: shift) == "/" }

    static func set(plain: [Int64: String], shifted: [Int64: String] = [:]) {
        table.withLockUnchecked { $0 = Table(plain: plain, shifted: shifted) }
    }

    /// Reads the layout now, and again whenever another keyboard is chosen. On the main thread.
    @MainActor
    static func watch() {
        guard !UnderTests.isOn else { return }
        read()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { read() } }
    }

    @MainActor
    private static func read() {
        // The Latin keyboard in use. With a Russian or Greek keyboard chosen this is the
        // Latin one beside it, which is what macOS itself names shortcut keys by.
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let keyboard = UInt32(LMGetKbdType())
        var found = Table()
        data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            func typed(_ code: Int64, shift: Bool) -> String? {
                var dead: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), shift ? UInt32(shiftKey >> 8) & 0xFF : 0,
                                            keyboard, OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
                guard status == noErr, length > 0, length <= 4 else { return nil }
                return String(utf16CodeUnits: characters, count: length)
            }
            for code in Int64(0)...50 {
                found.plain[code] = typed(code, shift: false)
                found.shifted[code] = typed(code, shift: true)
            }
        }
        guard !found.plain.isEmpty else { return }
        table.withLockUnchecked { $0 = found }
    }
}

/// The current key for each command: the default, unless changed in Settings.
/// The commands as the app's menu groups them. For places that list them all: ninety-eight
/// in one run had a single heading to jump to.
enum CommandGroup: CaseIterable, Identifiable {
    case main, sound, speech, reading, camera, calls, assistant, help, learning, tools, backup

    var id: Self { self }

    var title: String {
        switch self {
        case .main: String(localized: "The split and the menu")
        case .sound: String(localized: "Sound and Devices")
        case .speech: String(localized: "Speech")
        case .reading: String(localized: "Reading and Text")
        case .camera: String(localized: "Camera")
        case .calls: String(localized: "Calls and Meetings")
        case .assistant: String(localized: "Assistant and Research")
        case .help: String(localized: "VoiceOver Help")
        case .learning: String(localized: "Learning")
        case .tools: String(localized: "Everyday Tools")
        case .backup: String(localized: "Backup and Diagnostics")
        }
    }

    /// The group's commands in this copy of the app.
    var commands: [Command] { commands(readsOtherApps: Edition.readsOtherApps) }

    func commands(readsOtherApps: Bool) -> [Command] {
        everyCommand.filter { readsOtherApps || !$0.needsOtherApps }
    }

    private var everyCommand: [Command] {
        switch self {
        case .main: [.menu, .commandPalette, .layer, .speechLeft, .speechRight, .speechLouder, .othersLouder, .quiet, .status]
        case .sound: [.appLouder, .appQuieter, .appMute, .playing, .device, .microphone, .micCheck, .sensorStatus,
                      .hearingProfile, .audioHub, .hubPlayPause]
        case .speech: [.silence, .beepMode, .stopSpeaking, .readItem, .history, .clipboard, .systemStatus, .captions]
        case .reading: [.docReader, .scanAndRead, .readWindow, .analyzeText, .compareText, .translate, .documentCheck,
                        .brailleExport, .fileToPDF, .focusFrame]
        case .camera: [.codeReader, .labelReader, .moneyReader, .colorIdentifier, .lightDetector, .camera, .objectFinder, .scanToPDF]
        case .calls: [.callCaptions, .readLastCaption, .copyCallTranscript, .meetingMuteStatus, .meetingToggleMute,
                      .meetingToggleVideo, .meetingToggleHand, .meetingWhoIsTalking, .meetingOpenChat, .meetingReadChat,
                      .meetingChatAnnounce, .meetingLeave]
        case .assistant: [.describeImage, .describeVideo, .autoDescribeImages, .assistant, .doItForMe, .research]
        case .help: [.rescueVoiceOver, .voiceOverCommands, .customLabel, .placeMarker, .nextPlaceMarker, .listenForCommand, .reportBug]
        case .learning: [.voiceOverLessons, .tutorial, .inputHelp, .practice, .typingTrainer, .importLesson, .exportStudentReport]
        case .tools: [.openDownload, .audioMouse, .reminders, .listReminders, .cancelLastReminder, .clipboardHistory, .windowSwitcher,
                      .screenRecording, .resourceMonitor, .screenOCR, .watchWindow, .whatsNext, .progressTones, .indentTones, .sayIndentation]
        case .backup: [.exportSettings, .importSettings, .diagnostics, .performance, .checkForUpdates]
        }
    }

    /// "Speech. S: Silence VoiceOver. R: Read item under VoiceOver cursor.": the commands
    /// that have a key, by the user's own keys and keyboard. Nil when none has.
    func keyLine(key: (Command) -> Key? = { KeyMap.key(for: $0) }) -> String? {
        let keys = commands.compactMap { command in key(command).map { String(localized: "\($0.name): \(command.title)") + "." } }
        return keys.isEmpty ? nil : ([title + "."] + keys).joined(separator: " ")
    }
}

enum KeyMap {
    private struct Table {
        var commands: [Int64: Command]
        var users: [Int64: UUID]
    }
    /// Read on the key thread for every key pressed; rebuilt on the main thread when the
    /// setting changes. Behind a lock, so neither ever sees the other halfway through.
    private static let table = OSAllocatedUnfairLock<Table>(uncheckedState: Table(commands: build([:]), users: [:]))

    static var commandForKey: [Int64: Command] { table.withLockUnchecked { $0.commands } }
    /// Keys of the user's own commands (scripts and shortcuts), on keys no built-in command uses.
    static var userCommandForKey: [Int64: UUID] { table.withLockUnchecked { $0.users } }

    /// The user's own commands whose key a built-in command has, and so has no effect.
    static func taken(custom: [String: Int64], from userCommands: [UserCommand]) -> [UserCommand] {
        let commands = build(custom)
        return userCommands.filter { command in command.key.map { commands[$0] != nil } ?? false }
    }

    static func update(custom: [String: Int64], userCommands: [UserCommand] = []) {
        let commands = build(custom)
        var users: [Int64: UUID] = [:]
        for command in userCommands {
            if let key = command.key, commands[key] == nil { users[key] = command.id }
        }
        table.withLockUnchecked { $0 = Table(commands: commands, users: users) }
    }

    /// Keys the user chose always win. A command whose default key is already
    /// taken by a chosen key (for example a default added in a later version)
    /// has no key until one is chosen for it in Settings.
    ///
    /// Only the commands this copy has: a key chosen in another copy for one that is left
    /// out here (settings move between them) is free, not silent.
    static func build(_ custom: [String: Int64], from commands: [Command] = Command.offered) -> [Int64: Command] {
        var map: [Int64: Command] = [:]
        for command in commands {
            if let key = custom[command.rawValue], key != Key.none { map[key] = command }
        }
        // A command that gave its key to one that is left out here has it back.
        let leftOut = Set(Command.allCases).subtracting(commands).compactMap { custom[$0.rawValue] }
        for command in commands {
            let own = custom[command.rawValue]
            guard own == nil || (own == Key.none && command.defaultKey.map(leftOut.contains) == true) else { continue }
            if let key = command.defaultKey, map[key] == nil { map[key] = command }
        }
        return map
    }

    static func key(for command: Command) -> Key? {
        commandForKey.first { $0.value == command }.flatMap { Key.named($0.key) }
    }

    /// Spoken list of commands, for layer help.
    static var spokenList: String {
        Command.offered.compactMap { command in
            key(for: command).map { "\($0.name): \(command.title)" }
        }.joined(separator: ". ") + ". " + String(localized: "1 to 9: presets. Escape cancels.")
    }
}
