// PermissionsSection.swift — the Permissions part of Settings: each permission the
// app uses, whether it's allowed (where macOS lets an app check without asking), and
// a button. Checking never shows a permission prompt. If the app hasn't asked yet, the
// button asks: macOS only lists an app in Privacy and Security (camera, microphone,
// speech recognition, controlling VoiceOver) once it has asked. After that, the button
// opens the right page of System Settings.

import AppKit
import AVFoundation
import Speech
import SwiftUI

enum Permission: String, CaseIterable, Identifiable {
    case accessibility, systemAudio, voiceOver, screen, microphone, speech, camera, automation

    var id: String { rawValue }

    enum Status { case allowed, notAllowed, notAsked, unknown }

    var title: String {
        switch self {
        case .accessibility: String(localized: "Accessibility")
        case .systemAudio: String(localized: "System audio recording")
        case .voiceOver: String(localized: "Controlling VoiceOver")
        case .screen: String(localized: "Screen recording")
        case .microphone: String(localized: "Microphone")
        case .speech: String(localized: "Speech Recognition")
        case .camera: String(localized: "Camera")
        case .automation: String(localized: "Safari and Chrome")
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: Edition.readsOtherApps
            ? String(localized: "Keyboard shortcuts, custom labels, place markers and Do It for Me.")
            : String(localized: "Keyboard shortcuts, and clicking the text you choose with Screen OCR.")
        case .systemAudio: String(localized: "The audio split, call captions and every sound feature. Nothing is recorded. Your Mac asks the first time you turn the split on.")
        case .voiceOver: String(localized: "Announcements in your VoiceOver voice, speech history, captions and Read Item. VoiceOver must be on. Also turn on the AppleScript setting in VoiceOver Utility: see the steps below.")
        case .screen: String(localized: "Describing images and videos, and reading the front window.")
        case .microphone: String(localized: "The microphone check, and voice commands if you turn them on.")
        case .speech: String(localized: "Voice commands and call captions, if you use them. Recognized on your Mac.")
        case .camera: String(localized: "Scan and Read, the camera readers, the object finder and the framing check.")
        case .automation: String(localized: "Presets for websites, and the Safari lessons, which check the page you open. Only needed if you use them.")
        }
    }

    /// The System Settings page for it.
    var settingsURL: URL {
        let page = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .systemAudio: "Privacy_AudioCapture"
        case .voiceOver, .automation: "Privacy_Automation"
        case .screen: "Privacy_ScreenCapture"
        case .microphone: "Privacy_Microphone"
        case .speech: "Privacy_SpeechRecognition"
        case .camera: "Privacy_Camera"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!
    }

    /// Checks without asking. Can wait on another app, so don't call on the main thread.
    func status() -> Status {
        switch self {
        case .accessibility: return AXIsProcessTrusted() ? .allowed : .notAllowed
        case .systemAudio: return .unknown // macOS doesn't let apps check this.
        case .screen: return CGPreflightScreenCaptureAccess() ? .allowed : .notAllowed
        case .microphone: return Self.capture(.audio)
        case .speech:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .notAllowed
            }
        case .camera: return Self.capture(.video)
        case .voiceOver: return Self.automation("com.apple.VoiceOver")
        case .automation:
            return Self.browsers(["com.apple.Safari", "com.google.Chrome"].map(Self.automation))
        }
    }

    /// One answer for the browsers. A browser that is open and refused comes first: it
    /// said "Allowed" as soon as one of them was, so someone who uses Chrome and refused
    /// it saw "Allowed" while website presets did nothing there.
    static func browsers(_ statuses: [Status]) -> Status {
        if statuses.contains(.notAllowed) { return .notAllowed }
        if statuses.contains(.allowed) { return .allowed }
        // Neither browser is open, so it can't be asked: unknown, not "not asked yet".
        if statuses.allSatisfy({ $0 == .unknown }) { return .unknown }
        return .notAsked
    }

    /// Whether the app can ask macOS itself (showing the Allow prompt and adding the
    /// app to the list), rather than only opening System Settings.
    var canAsk: Bool { self != .systemAudio }

    /// Asks macOS for the permission, showing its prompt; calls back on the main thread.
    func ask(then done: @escaping () -> Void) {
        let finish = { DispatchQueue.main.async(execute: done) }
        switch self {
        case .microphone: AVCaptureDevice.requestAccess(for: .audio) { _ in finish() }
        case .camera: AVCaptureDevice.requestAccess(for: .video) { _ in finish() }
        case .speech: SFSpeechRecognizer.requestAuthorization { _ in finish() }
        case .screen:
            _ = CGRequestScreenCaptureAccess()
            finish()
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            finish()
        case .voiceOver: Self.askToAutomate(["com.apple.VoiceOver"], then: finish)
        case .automation: Self.askToAutomate(["com.apple.Safari", "com.google.Chrome"], then: finish)
        case .systemAudio: finish()
        }
    }

    /// Shows macOS's "wants to control" prompt for apps that are running.
    private static func askToAutomate(_ bundleIDs: [String], then done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            for id in bundleIDs where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                if let descriptor = NSAppleEventDescriptor(bundleIdentifier: id).aeDesc {
                    _ = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
                }
            }
            done()
        }
    }

    private static func capture(_ type: AVMediaType) -> Status {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .notAllowed
        }
    }

    /// Whether this app may send Apple Events to another app, without prompting.
    private static func automation(_ bundleID: String) -> Status {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return .unknown }
        switch AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, false) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .notAllowed
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unknown // For example, the app isn't running.
        }
    }
}

final class PermissionsModel: ObservableObject {
    @Published var statuses: [Permission: Permission.Status] = [:]
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        // Pick up changes made in System Settings while this window is open.
        // Not with nobody there: Settings left open looked every two seconds, locked or
        // asleep, day and night, and three of the looks ask another app.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard !Away.isAway else { return }
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private var checking = false

    /// One look at a time: some of the checks ask another app and can wait on it, and a
    /// new look every two seconds behind one that was waiting piled up threads for as long
    /// as the Settings window stayed open. And nothing is published when nothing changed, so
    /// the window isn't drawn again every two seconds for no reason.
    func refresh() {
        guard !checking else { return }
        checking = true
        DispatchQueue.global(qos: .utility).async {
            let found = Dictionary(uniqueKeysWithValues: Permission.allCases.map { ($0, $0.status()) })
            DispatchQueue.main.async {
                self.checking = false
                guard found != self.statuses else { return }
                let changed = Self.changes(from: self.statuses, to: found)
                self.statuses = found
                // Said when it happens: "Microphone: allowed" appeared without a word.
                if !changed.isEmpty { Announcer.say(changed.joined(separator: ". ")) }
            }
        }
    }

    /// What changed between two looks, in words. Nothing for the first look, when every
    /// row goes from "checking" to its answer.
    static func changes(from old: [Permission: Permission.Status], to new: [Permission: Permission.Status]) -> [String] {
        guard !old.isEmpty else { return [] }
        return Permission.allCases.compactMap { permission in
            guard let now = new[permission], let was = old[permission], now != was else { return nil }
            return String(localized: "\(permission.title): \(PermissionsSection.describe(now))")
        }
    }

    deinit { timer?.invalidate() }
}

struct PermissionsSection: View {
    @StateObject private var model = PermissionsModel()

    var body: some View {
        Section(String(localized: "Permissions")) {
            Text(String(localized: "What the app is allowed to do. If it hasn't asked yet, the button asks: your Mac shows a prompt, and you choose Allow. After that, the button opens the right page of System Settings, where VoiceOver Audio Split is in the list and you can turn it on or off."))
                .helpText()
                // On one row, not the whole section: a Form applies section modifiers to every row.
                .onAppear { model.start() }
                .onDisappear { model.stop() }
            ForEach(Permission.allCases) { permission in
                // The button under the words, not beside them. Beside them, in German, French
                // and Spanish the button's name was cut short ("Ouvrir les réglages
                // Enregistrement a…" stood for system audio and, with a "d", for the screen),
                // and the words were pressed into half the width.
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "\(permission.title): \(Self.describe(model.statuses[permission]))"))
                        Text(permission.purpose).helpText()
                    }
                    .accessibilityElement(children: .combine)
                    // One button whose name and action change. (Two buttons, one replacing
                    // the other, took the keyboard's place away when the answer came.)
                    let asks = model.statuses[permission] == .notAsked && permission.canAsk
                    Button(asks ? String(localized: "Ask for \(permission.title)") : String(localized: "Open \(permission.title) Settings")) {
                        if asks {
                            permission.ask { model.refresh() }
                        } else if [.screen, .accessibility].contains(permission) && model.statuses[permission] != .allowed {
                            // Asking first puts the app in these lists; macOS can't say whether it was asked.
                            permission.ask { NSWorkspace.shared.open(permission.settingsURL) }
                        } else {
                            NSWorkspace.shared.open(permission.settingsURL)
                        }
                    }
                }
            }
            VoiceOverAppleScriptSteps()
            HStack {
                Button(String(localized: "Open the Setup Guide")) {
                    (NSApp.delegate as? AppDelegate)?.showSetupGuide()
                }
            }
        }
    }

    static func describe(_ status: Permission.Status?) -> String {
        switch status {
        case .allowed: String(localized: "allowed")
        case .notAllowed: String(localized: "not allowed")
        case .notAsked: String(localized: "not asked yet")
        case .unknown: String(localized: "macOS doesn't say; if the feature works, it's allowed")
        case nil: String(localized: "checking")
        }
    }
}

/// Where the AppleScript setting is in VoiceOver Utility, step by step with VoiceOver.
struct VoiceOverAppleScriptSteps: View {
    @State private var result: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Turning on the AppleScript setting in VoiceOver Utility")).font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(String(localized: "1. Press Open VoiceOver Utility below, or press VO F8. (VO is Control and Option held together.)"))
            Text(String(localized: "2. VoiceOver Utility opens with General chosen in the list of categories."))
            Text(String(localized: "3. Press VO F to find text, type AppleScript, and press Return. VoiceOver goes to the checkbox \u{201C}Allow VoiceOver to be controlled with AppleScript\u{201D}. Or press Tab until you hear it."))
            Text(String(localized: "4. If it says unchecked, press VO Space to check it."))
            Text(String(localized: "5. Close VoiceOver Utility with Command Q, and press Test Announcement below."))
            Text(String(localized: "The first time, your Mac asks whether VoiceOver Audio Split may control VoiceOver. Choose OK. If you chose Don't Allow before, turn it on in System Settings, Privacy and Security, Automation, under VoiceOver Audio Split."))
                .helpText()
            Text(String(localized: "If announcements come in the Mac's own voice although the setting is checked: a VoiceOver that was started at the login window, or while the screen was locked, doesn't take them. Press Command F5 twice to turn VoiceOver off and on again."))
                .helpText()
            HStack {
                Button(String(localized: "Open VoiceOver Utility")) { Self.openVoiceOverUtility() }
                Button(String(localized: "Test Announcement")) {
                    result = String(localized: "Testing…")
                    VoiceOverSetup.check { message in
                        result = message
                        // VoiceOver spoke the test if it worked; otherwise the Mac's voice says what's wrong.
                        if message != VoiceOverSetup.message(.working) { Announcer.sayWithSystemVoice(message) }
                    }
                }
            }
            if let result { Text(result) }
        }
        .padding(.vertical, 4)
    }

    static func openVoiceOverUtility() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.VoiceOverUtility") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// Works out which part of controlling VoiceOver is missing, and says what to do.
enum VoiceOverSetup {
    enum Result: Equatable { case working, voiceOverOff, notAllowed, appleScriptOff }

    static func message(_ result: Result) -> String {
        switch result {
        case .working: String(localized: "Working. VoiceOver spoke the test.")
        case .voiceOverOff: String(localized: "VoiceOver is off. Turn it on with Command F5, then test again.")
        case .notAllowed: String(localized: "Your Mac doesn't allow VoiceOver Audio Split to control VoiceOver. Open System Settings, Privacy and Security, Automation, and under VoiceOver Audio Split turn on VoiceOver.")
        case .appleScriptOff: String(localized: "VoiceOver didn't respond. If the AppleScript setting is already checked, turn VoiceOver off and on again by pressing Command F5 twice: a VoiceOver that was started at the login window, or while the screen was locked, doesn't respond. If it is not checked, follow the steps above to check it in VoiceOver Utility.")
        }
    }

    /// Tests, asking for permission to control VoiceOver if the Mac hasn't asked yet.
    static func check(completion: @escaping (String) -> Void) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return completion(message(.voiceOverOff)) }
        DispatchQueue.global(qos: .userInitiated).async {
            var allowed = true
            if let descriptor = NSAppleEventDescriptor(bundleIdentifier: "com.apple.VoiceOver").aeDesc {
                let status = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
                allowed = status == noErr || status == OSStatus(procNotFound)
            }
            guard allowed else { return DispatchQueue.main.async { completion(message(.notAllowed)) } }
            Announcer.testVoiceOver { working in completion(message(working ? .working : .appleScriptOff)) }
        }
    }
}
