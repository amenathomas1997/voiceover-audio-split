// SpeechTools.swift — features built on what VoiceOver says:
//   * speech history: everything VoiceOver said recently, to review and copy
//   * read item: speak the item under the VoiceOver cursor on request (useful
//     while VoiceOver is silenced, like JAWS speech on demand)
//   * say clipboard: read out what was copied
// VoiceOver's text comes from its AppleScript interface (the "last phrase" and
// the "vo cursor"), which needs "Allow VoiceOver to be controlled with AppleScript".

import AppKit
import Combine
import os

struct SpokenPhrase: Identifiable, Hashable {
    let id = UUID()
    let time: Date
    let text: String
}

final class SpeechHistory: ObservableObject {
    static let shared = SpeechHistory()
    static let limit = 300

    /// Newest first. Kept in memory only, never saved to disk.
    @Published private(set) var phrases: [SpokenPhrase] = []

    private let queue = DispatchQueue(label: "VoiceOverAudioSplit.history")
    private var timer: DispatchSourceTimer?
    private var lastText = ""

    /// Starts or stops listening, following the setting.
    func update(enabled: Bool) {
        if enabled && timer == nil {
            // VoiceOver has no "phrase spoken" notification, so ask a few times a second.
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(350))
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            self.timer = timer
        } else if !enabled, let timer {
            timer.cancel()
            self.timer = nil
        }
    }

    private func poll() {
        guard NSWorkspace.shared.isVoiceOverEnabled, !Away.isAway else { return }
        // VoiceOver answers on its main thread: when it is slow to, it is asked less often
        // (see Sparing), and a phrase may be missed sooner than VoiceOver held up.
        var answer: String?
        // Checked several times a second, so failures aren't logged.
        Sparing.ask(VoiceOverText.bundleID, as: "speech history") { answer = VoiceOverText.run("return content of last phrase", logErrors: false, keep: true) }
        guard let text = answer, !text.isEmpty, text != lastText else { return }
        lastText = text
        let phrase = SpokenPhrase(time: Date(), text: text)
        DispatchQueue.main.async {
            self.phrases.insert(phrase, at: 0)
            if self.phrases.count > Self.limit { self.phrases.removeLast(self.phrases.count - Self.limit) }
        }
    }

    func clear() {
        phrases.removeAll()
    }
}

enum AppleScriptRunner {
    /// NSAppleScript isn't safe to use from several threads at once, and history,
    /// announcements, Read Item, the focus frame and website presets all use it,
    /// so every script goes through this one queue.
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.applescript")

    /// How long a script waits for the other app to answer. AppleScript's own limit is two
    /// minutes, and every script shares one queue, so one app that had stopped answering
    /// (VoiceOver mid-restart, a browser showing a beach ball) held up every announcement.
    static let timeoutSeconds = 10
    /// How long an app that didn't answer is left alone before it's asked again.
    static let restSeconds: TimeInterval = 20
    /// Apple's error number for "the other app didn't answer in time".
    static let timedOut = -1712
    /// Apple's error number for "the other app doesn't understand the message". It is what
    /// VoiceOver answers to everything while "Allow VoiceOver to be controlled with
    /// AppleScript" is off.
    static let notUnderstood = -1708

    /// The error number of the last script sent to each app; none after one that worked.
    private static let lastErrors = OSAllocatedUnfairLock(initialState: [String: Int]())
    static func lastError(for target: String) -> Int? {
        lastErrors.withLock { $0[target] }
    }

    /// Apps that didn't answer in time, and until when they're left alone.
    private static let resting = OSAllocatedUnfairLock(initialState: [String: Date]())
    /// Scripts kept ready to run again, by their text. Used on the queue only.
    nonisolated(unsafe) private static var kept: [String: NSAppleScript] = [:]
    /// How many scripts are kept (for the tests).
    static var keptCount: Int { queue.sync { kept.count } }
    /// A kept script that failed: when it may be tried again, and the wait it is on now.
    /// Used on the queue only.
    nonisolated(unsafe) private static var waits: [String: (until: Date, wait: TimeInterval)] = [:]
    /// The first wait after a kept script fails, and the longest: each failure in a row
    /// doubles it, and the first success ends it.
    static let firstWait: TimeInterval = 1
    static let longestWait: TimeInterval = 8

    /// The wait after one more failure in a row.
    static func nextWait(after last: TimeInterval?) -> TimeInterval {
        min(longestWait, last.map { $0 * 2 } ?? firstWait)
    }

    /// What the log says of a script that failed: the error's number and, for the common
    /// ones, what it means. Never AppleScript's own message: that message quotes the script,
    /// and the script that fails most is `output "…"`, which holds the words the app was
    /// about to say. (Found in the audit of 9 December 2026: while VoiceOver refused
    /// scripts, every announcement was written to the log in full, what was copied and
    /// what was on the clipboard included, and the log goes into the diagnostics report.)
    static func logLine(forError number: Int?) -> String {
        guard let number else { return "AppleScript failed, with no error number." }
        let meaning: String
        switch number {
        case notUnderstood: meaning = ": the other app didn't understand it (for VoiceOver: its AppleScript setting is off, or it was started at the lock screen)"
        case -1743: meaning = ": macOS doesn't allow this app to control the other one (Automation)"
        case -600: meaning = ": the other app isn't running"
        case -609: meaning = ": the connection to the other app broke"
        case -1728: meaning = ": the other app couldn't find what was asked for"
        case -128: meaning = ": cancelled"
        default: meaning = ""
        }
        return "AppleScript failed: error \(number)\(meaning)."
    }

    /// The script inside AppleScript's own time limit.
    static func limited(_ source: String) -> String {
        "with timeout of \(timeoutSeconds) seconds\n\(source)\nend timeout"
    }

    /// Whether `target` didn't answer lately and is being left alone.
    static func isResting(_ target: String, now: Date = Date()) -> Bool {
        resting.withLock { ($0[target] ?? .distantPast) > now }
    }

    /// Notes that `target` didn't answer in time (or, with nil, that it's answering again).
    static func rest(_ target: String, until date: Date?) {
        resting.withLock { $0[target] = date }
    }

    /// Runs a script and returns its text result, or nil on failure. Don't call from the main thread.
    /// A failure is logged by its number only (see `logLine`), never with the script or
    /// AppleScript's message, either of which may hold the user's words.
    /// `target` names the app the script talks to: one that doesn't answer within the time
    /// limit isn't asked again for a while, so the scripts queued behind it fail at once
    /// instead of each waiting its turn to time out.
    /// `keep` is for a fixed script that is run over and over (VoiceOver is asked for its
    /// last phrase three times a second): it is made once and kept. Making it afresh each
    /// time took a hundred times as long and set off a round of the system's security
    /// checks every time, all day. A kept script that fails is made afresh the next time
    /// (after the other app restarts, the old one no longer reaches it), but not at once:
    /// while VoiceOver keeps refusing (its AppleScript setting is off, which is how every
    /// Mac starts out) the script was being made afresh three times a second after all. It
    /// now waits a second after a failure, then two, up to eight, until one works.
    @discardableResult
    static func run(_ source: String, target: String? = nil, logErrors: Bool = true, keep: Bool = false) -> String? {
        MainThreadRule.check("AppleScript")
        return queue.sync {
            // Checked here, on the queue: scripts that queued up behind a hung one see its result.
            if let target, isResting(target) { return nil }
            if keep, let waiting = waits[source], waiting.until > Date() { return nil }
            var error: NSDictionary?
            let script = (keep ? kept[source] : nil) ?? NSAppleScript(source: limited(source))
            if keep { kept[source] = script }
            let result = script?.executeAndReturnError(&error)
            if let target {
                let number = error.map { ($0[NSAppleScript.errorNumber] as? Int) ?? 0 }
                lastErrors.withLock { $0[target] = number }
            }
            if keep {
                if error == nil {
                    waits[source] = nil
                } else {
                    let wait = nextWait(after: waits[source]?.wait)
                    waits[source] = (Date().addingTimeInterval(wait), wait)
                }
            }
            if let error {
                // A kept script that failed is made afresh next time.
                kept[source] = nil
                if let target, (error[NSAppleScript.errorNumber] as? Int) == timedOut {
                    rest(target, until: Date().addingTimeInterval(restSeconds))
                    log("AppleScript: \(target) didn't answer in \(timeoutSeconds) seconds; leaving it alone for \(Int(restSeconds)).")
                } else if logErrors {
                    log(logLine(forError: error[NSAppleScript.errorNumber] as? Int))
                }
                return nil
            }
            return result?.stringValue ?? ""
        }
    }
}

enum VoiceOverText {
    static let bundleID = "com.apple.VoiceOver"

    /// Runs one line of AppleScript inside `tell application "VoiceOver"` and
    /// returns the text result, or nil on failure. Don't call from the main thread.
    @discardableResult
    static func run(_ line: String, logErrors: Bool = true, keep: Bool = false) -> String? {
        AppleScriptRunner.run("tell application id \"\(bundleID)\" to \(line)", target: bundleID,
                              logErrors: logErrors, keep: keep)
    }

    /// Escapes text for use inside an AppleScript string.
    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// The text of the item under the VoiceOver cursor.
    static func itemUnderCursor() -> String? {
        run("return text under cursor of vo cursor")
    }

    /// How long one answer about the cursor serves everyone. The focus frame, custom
    /// labels and automatic image descriptions each ask several times a second; within
    /// this long of one another they share an answer, so VoiceOver is asked once.
    static let cursorFreshFor: TimeInterval = 0.14
    private static let cursorMemory = OSAllocatedUnfairLock(initialState: ShortMemory<CGRect?>())

    /// What is known about the cursor. Not knowing is not the same as there being none.
    enum Cursor: Equatable {
        case at(CGRect), nowhere, notKnown

        init(_ bounds: CGRect?) { self = bounds.map(Cursor.at) ?? .nowhere }
    }

    /// Where the VoiceOver cursor is, in top-left based screen coordinates. An answer up
    /// to `maxAge` seconds old is given again without asking.
    static func cursorBounds(maxAge: TimeInterval = cursorFreshFor) -> CGRect? {
        if case .at(let bounds) = cursor(maxAge: maxAge) { return bounds }
        return nil
    }

    static func cursor(maxAge: TimeInterval = cursorFreshFor) -> Cursor {
        if let recent = cursorMemory.withLock({ $0.recall(at: ProcessInfo.processInfo.systemUptime, within: maxAge) }) {
            return Cursor(recent)
        }
        // To answer, VoiceOver asks the app the cursor is in. While VoiceOver is resting
        // from this app's questions (see Sparing), the last answer serves a little longer:
        // the frame and the labels follow the cursor a moment late rather than slow it.
        var bounds: CGRect?
        guard Sparing.ask(bundleID, as: "cursor", { bounds = askCursorBounds() }) else {
            return cursorMemory.withLock { $0.recall(at: ProcessInfo.processInfo.systemUptime, within: cursorStaleAfter) }.map(Cursor.init) ?? .notKnown
        }
        let answer = bounds
        cursorMemory.withLock { $0.remember(answer, at: ProcessInfo.processInfo.systemUptime) }
        return Cursor(answer)
    }

    /// Where the VoiceOver cursor is, asked now, whatever VoiceOver was asked lately: for a
    /// command the user pressed whose answer must not be a guess. (`cursorBounds` gives
    /// nil while VoiceOver rests from this app's questions, and speech history alone puts
    /// it to rest most of the time.) Not for anything that repeats.
    static func cursorBoundsNow() -> CGRect? {
        let began = Sparing.clock
        let answer = askCursorBounds()
        Sparing.asked(bundleID, from: began)
        cursorMemory.withLock { $0.remember(answer, at: ProcessInfo.processInfo.systemUptime) }
        return answer
    }

    /// How old an answer about the cursor may be and still serve while VoiceOver rests.
    static let cursorStaleAfter: TimeInterval = 5

    private static func askCursorBounds() -> CGRect? {
        guard let text = run("set b to bounds of vo cursor\nreturn (item 1 of b as text) & \",\" & (item 2 of b as text) & \",\" "
                             + "& (item 3 of b as text) & \",\" & (item 4 of b as text)", logErrors: false, keep: true) else { return nil }
        let values = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard values.count == 4 else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
    }
}

enum Clipboard {
    /// The marks apps put on what they copy to say it's secret (password managers do).
    static let secretMarks = ["org.nspasteboard.ConcealedType", "com.agilebits.onepassword"]

    static func isSecret(types: [String]) -> Bool { types.contains(where: secretMarks.contains) }

    /// Whether what's on the clipboard now was marked as secret by the app that copied it.
    static var holdsSecret: Bool { isSecret(types: (NSPasteboard.general.types ?? []).map(\.rawValue)) }

    static var secretNotice: String {
        String(localized: "The clipboard holds a password or other hidden text, so it wasn't used.")
    }

    /// What a tool you started (the reader, translation, the text checks, braille) finds
    /// when it asks for the clipboard: its text, or that there is none, or that it's
    /// marked as secret. A password is never read out, shown or translated by them.
    enum Taken: Equatable {
        case text(String), secret, nothing

        /// From what the clipboard says it holds. A password is never handed to a tool.
        init(types: [String], text: String?) {
            if Clipboard.isSecret(types: types) { self = .secret }
            else if let text, !text.isEmpty { self = .text(text) }
            else { self = .nothing }
        }
    }

    private static let reader = DispatchQueue(label: "VoiceOverAudioSplit.clipboard.tools", qos: .userInitiated)

    /// The clipboard for a tool you started, read off the main thread and answered on it.
    /// What was copied is fetched from the app that copied it, and that can take a long
    /// time: a big range of a spreadsheet, or an app that has stopped answering. On the
    /// main thread the menu and every shortcut waited meanwhile, and past 45 seconds the
    /// watchdog restarted the app. (`ClipboardWatcher` learned this first; since the audit
    /// of 9 December 2026 every tool reads it this way.)
    static func take(_ then: @escaping (Taken) -> Void) {
        reader.async {
            let board = NSPasteboard.general
            let types = (board.types ?? []).map(\.rawValue)
            let taken = Taken(types: types, text: isSecret(types: types) ? nil : board.string(forType: .string))
            DispatchQueue.main.async { then(taken) }
        }
    }

    /// What Speak Clipboard says, worked out off the main thread and answered on it. A
    /// clipboard marked secret is described only when `evenIfSecret` (it was asked for
    /// twice); otherwise it isn't fetched at all and the description is nil.
    static func takeDescription(evenIfSecret: Bool, _ then: @escaping (_ secret: Bool, _ description: String?) -> Void) {
        reader.async {
            let secret = holdsSecret
            let described = secret && !evenIfSecret ? nil : describe()
            DispatchQueue.main.async { then(secret, described) }
        }
    }

    /// A spoken description of the clipboard: its text (shortened if long), or what kind of thing it holds.
    static func describe() -> String {
        let board = NSPasteboard.general
        if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            let limit = 1000
            return text.count > limit ? String(text.prefix(limit)) + ". " + String(localized: "And more") : text
        }
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !files.isEmpty {
            let names = files.prefix(5).map(\.lastPathComponent)
            let list = ListFormatter.localizedString(byJoining: names)
            return files.count == 1 ? String(localized: "1 file: \(list)") : String(localized: "\(files.count) files: \(list)")
        }
        // By its kind alone: asking for the picture itself fetches all of it, just to say "an image".
        if board.types?.contains(where: { $0 == .tiff || $0 == .png }) == true { return String(localized: "An image") }
        return String(localized: "The clipboard is empty")
    }
}

/// Presets for websites: which browsers can be asked for their current address,
/// and how a site's host name matches a rule.
enum SitePresets {
    /// Bundle ID to the AppleScript that returns the front tab's address.
    static let browsers: [String: String] = [
        "com.apple.Safari": "tell application id \"com.apple.Safari\" to return URL of front document",
        "com.google.Chrome": "tell application id \"com.google.Chrome\" to return URL of active tab of front window",
    ]

    /// A rule for "youtube.com" also matches "www.youtube.com" and "m.youtube.com".
    static func match(host: String, in rules: [String: String]) -> String? {
        let host = host.lowercased()
        // The closest one: with rules for youtube.com and music.youtube.com, both match the
        // second, and which came first changed from one start of the app to the next.
        return rules.filter { site, _ in host == site || host.hasSuffix("." + site) }.max { $0.key.count < $1.key.count }?.value
    }

    /// "https://www.YouTube.com/watch" or "www.youtube.com" becomes "youtube.com".
    static func normalize(_ entry: String) -> String {
        var text = entry.trimmingCharacters(in: .whitespaces).lowercased()
        if let host = URL(string: text.contains("://") ? text : "https://\(text)")?.host() { text = host }
        return text.hasPrefix("www.") ? String(text.dropFirst(4)) : text
    }
}
