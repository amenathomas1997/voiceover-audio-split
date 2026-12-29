// KeysAtLaunch.swift — what starting the app does when macOS doesn't allow its keys.
//
// Up to 1.4.8 macOS was made to ask for the Accessibility permission at every start while
// it was missing: at each login, after each update, and whenever the app started itself
// again. Someone who had refused, or whose permission no longer counted, got a system
// dialog out of nowhere time after time. ("A user keeps getting random system dialogs",
// 22 December 2026.) Now macOS asks once for each kind of copy, and after that the app
// says it in words, at most once a day.

import AppKit
import Security

extension Hotkeys.KeysPermission {
    enum AtLaunch: Equatable {
        /// It is there, or the Setup Guide is about to explain it.
        case nothing
        /// macOS puts its question on the screen.
        case ask
        /// The app says in words that its keys aren't allowed.
        case remind
    }

    /// At least this long between two spoken reminders.
    static let remindEvery: TimeInterval = 20 * 3600

    /// - Parameters:
    ///   - copy: how this copy is signed, and `asked` the one macOS was last made to ask about.
    ///   - reminded: when it was last asked or said, in seconds since 1970.
    static func atLaunch(granted: Bool, copy: String, asked: String, finishedSetup: Bool,
                         reminded: TimeInterval, now: TimeInterval) -> AtLaunch {
        if granted { return .nothing }
        if asked != copy { return .ask }
        // The Setup Guide opens at every start until it is done, with this as its first step.
        guard finishedSetup else { return .nothing }
        // (A time still to come is from a clock that was wrong.)
        return now - reminded >= remindEvery || now < reminded ? .remind : .nothing
    }

    static var reminder: String {
        String(localized: "The keyboard shortcuts of VoiceOver Audio Split are off, because macOS doesn't allow them. Open System Settings, Privacy and Security, Accessibility, and turn on VoiceOver Audio Split. If it is already on, turn it off and on again.")
    }

    /// Puts macOS's question on the screen, which also adds the app to the list in System
    /// Settings. Replaced in the tests, which must never ask.
    nonisolated(unsafe) static var askMacOS: () -> Void = { Permission.accessibility.ask {} }

    /// Once, as the app starts, on the main thread. The reminder waits until the first
    /// things said at launch are over: whichever is said second cuts the first one off.
    static func atLaunch(copy: String = signedAs, now: Date = Date(), sayAfter seconds: TimeInterval = 7) {
        let preferences = Preferences.shared
        switch atLaunch(granted: isGranted(), copy: copy, asked: preferences.keysAskedFor,
                        finishedSetup: preferences.finishedSetup, reminded: preferences.keysReminded,
                        now: now.timeIntervalSince1970) {
        case .nothing: break
        case .ask:
            preferences.keysAskedFor = copy
            // The question is as good as a reminder: none on the same day.
            preferences.keysReminded = now.timeIntervalSince1970
            log("Asking macOS for the Accessibility permission, once for this copy.")
            askMacOS()
        case .remind: if preferences.announceAppTrouble { remind(after: seconds) }
        }
    }

    private static func remind(after seconds: TimeInterval, tries: Int = 5) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            // Allowed meanwhile, or nobody there to hear it: then the next start says it.
            guard !isGranted(), !Away.isAway else { return }
            let busy = Announcer.speakingUntil.timeIntervalSinceNow
            if busy > 0, tries > 0 { return remind(after: busy + 0.5, tries: tries - 1) }
            Preferences.shared.keysReminded = Date().timeIntervalSince1970
            Announcer.say(reminder)
        }
    }

    /// How this copy is signed, as macOS notes it beside a permission. A copy from
    /// TestFlight carries another signature than one from the App Store or from GitHub, and
    /// what was allowed for one may not count for another, though System Settings goes on
    /// showing it as on. So another kind of copy is asked about again. An update of the
    /// same kind has the same signature, and isn't.
    static var signedAs: String {
        var code: SecCode?
        var onDisk: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &onDisk) == errSecSuccess, let onDisk,
              SecCodeCopyDesignatedRequirement(onDisk, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text else { return "unknown" }
        return text as String
    }
}
