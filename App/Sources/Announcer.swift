// Announcer.swift — speaks status changes. With VoiceOver running, the text is
// sent to VoiceOver itself (via Apple Events), so it uses the user's own voice
// and settings. VoiceOver ignores accessibility announcements from background
// apps like this one, so those can't be used. If VoiceOver refuses (it isn't
// running, "Allow VoiceOver to be controlled with AppleScript" is off, it was
// started while the screen was locked, or the user declined the Automation
// prompt), the system voice is used instead.

import AppKit
import AVFoundation
import os

enum Announcer {
    private static let synthesizer = AVSpeechSynthesizer()
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.announcer")
    /// While VoiceOver is silenced its voice can't be heard, so use the system voice.
    nonisolated(unsafe) static var useSystemVoice = false

    /// Announcements are asked for from the main thread and from the queues that look at
    /// devices, other apps and the camera, so the two notes below sit behind a lock.
    private static let notes = OSAllocatedUnfairLock(initialState: (lastText: "", speakingUntil: Date.distantPast))

    /// The last thing announced, for "Audio Split, repeat that".
    static var lastText: String { notes.withLock { $0.lastText } }
    /// About when the current announcement will have been spoken, so the voice commands
    /// can ignore the microphone hearing the app's own speech.
    static var speakingUntil: Date { notes.withLock { $0.speakingUntil } }

    static let longestSpeaking: TimeInterval = 30

    /// Roughly how long `text` takes to say, up to `longestSpeaking`.
    static func speakingSeconds(_ text: String) -> TimeInterval {
        min(longestSpeaking, 1.0 + Double(text.split(separator: " ").count) * 0.4)
    }

    /// Notes that something is being said aloud, roughly how long it takes.
    static func markSpeaking(_ text: String) {
        // (Capped: a whole scanned page counted as minutes or hours of speaking, long after
        // it had been interrupted, and all that time the voice commands heard nothing.)
        let seconds = speakingSeconds(text)
        notes.withLock { $0.speakingUntil = max($0.speakingUntil, Date().addingTimeInterval(seconds)) }
    }

    static func say(_ text: String) {
        notes.withLock { $0.lastText = text }
        markSpeaking(text)
        // Under the unit tests the words are noted, as above, and not said: `UnderTests`.
        guard !UnderTests.isOn else { return }
        queue.async {
            var notice: String?
            if !useSystemVoice && NSWorkspace.shared.isVoiceOverEnabled {
                // After a choice in the menu, VoiceOver first says where the keyboard landed.
                if waitForLanding() { markSpeaking(text) }
                if sendToVoiceOver(text) { return }
                notice = noticeAfterRefusal()
            }
            DispatchQueue.main.async {
                synthesizer.stopSpeaking(at: .immediate)
                synthesizer.speak(utterance(text))
                // Said after the announcement itself, by the same voice.
                if let notice { synthesizer.speak(utterance(notice)) }
            }
        }
    }

    // MARK: After a choice in the menu

    /// The keyboard is on its way back to another app: a choice was made in the app's menu,
    /// or one of its windows closed itself. VoiceOver then says where the keyboard landed
    /// ("Mail, Inbox, table"), and whatever it was saying is cut off for that, an answer
    /// this app has only just given included. (Found on 8 December 2026: What's Next on My
    /// Calendar, chosen in the menu, began its answer and was cut off at once; Open My
    /// Meeting's Link and the timers' list said, as far as could be heard, nothing at all.
    /// The same commands by their keys, with no menu to close, were heard in full.)
    ///
    /// So the next announcement waits until VoiceOver has begun saying something new, or
    /// has had long enough to: then it is the answer that cuts off "Mail, Inbox, table",
    /// not the other way round.
    struct Landing: Equatable {
        /// VoiceOver needs a moment to notice: nothing is said sooner than this.
        static let shortest: TimeInterval = 0.3
        /// However quiet VoiceOver stays, the announcement is made by now.
        static let longest: TimeInterval = 1.2
        /// The wait when VoiceOver couldn't be asked what it had last said, so that a new
        /// phrase can't be told from the old one: long enough for it to land, as a rule.
        static let unheard: TimeInterval = 0.7
        /// When the choice was made.
        var began: Date
        /// The last thing VoiceOver had said by then: the menu item's name, as a rule. Nil
        /// when it couldn't be asked (it is asked sparingly: see Sparing).
        var saidBefore: String?

        /// Whether the announcement can be made at `now`, with `saying` the last thing
        /// VoiceOver has said (nil when it didn't answer).
        func isOver(at now: Date, saying: String?) -> Bool {
            let waited = now.timeIntervalSince(began)
            // (A clock put back counts as long enough.)
            if waited >= Self.longest || waited < 0 { return true }
            guard let saidBefore else { return waited >= Self.unheard }
            guard waited >= Self.shortest, let saying else { return false }
            return saying != saidBefore
        }
    }

    /// Used on the announcer's queue only.
    nonisolated(unsafe) private static var landing: Landing?

    /// Call when a choice in the menu, or a window closing itself, sends the keyboard back
    /// to another app, before what was chosen is done. From the main thread.
    static func keyboardIsGoingBack() {
        guard !UnderTests.isOn else { return }
        let began = Date()
        queue.async {
            landing = nil
            // Only VoiceOver cuts itself off: the Mac's own voice is heard over it.
            guard !useSystemVoice, NSWorkspace.shared.isVoiceOverEnabled else { return }
            landing = Landing(began: began, saidBefore: lastPhrase())
        }
    }

    /// The last thing VoiceOver said; nil when it doesn't answer. On the announcer's queue.
    private static func lastPhrase() -> String? {
        var answer: String?
        Sparing.ask(VoiceOverText.bundleID) { answer = VoiceOverText.run("return content of last phrase", logErrors: false, keep: true) }
        return answer
    }

    /// Waits, when the keyboard is on its way back, until VoiceOver has said where it
    /// landed. Only the first announcement after the choice waits: the ones behind it are
    /// behind it anyway. True when it waited at all. On the announcer's queue.
    private static func waitForLanding() -> Bool {
        guard let waiting = landing else { return false }
        landing = nil
        var waited = false
        while true {
            let now = Date()
            let asking = waiting.saidBefore != nil && now.timeIntervalSince(waiting.began) >= Landing.shortest
            if waiting.isOver(at: now, saying: asking ? lastPhrase() : nil) { return waited }
            Thread.sleep(forTimeInterval: 0.1)
            waited = true
        }
    }

    // MARK: When VoiceOver stops taking announcements

    /// What the user is told, in the Mac's own voice, when VoiceOver has stopped taking the
    /// app's announcements. (Seen on 1 December 2026: the setting was found off in the
    /// morning, was turned on again, and was off once more after a macOS update an hour
    /// later. Each time the app went on in the Mac's voice and said nothing about why.)
    static var refusalNotice: String {
        String(localized: "VoiceOver is no longer taking announcements from VoiceOver Audio Split, so you are hearing the Mac's own voice. First turn VoiceOver off and on again: press Command F5 twice. A VoiceOver that was started at the login window, or while the screen was locked, does not take them. If that does not help, check in VoiceOver Utility, under General, that Allow VoiceOver to be controlled with AppleScript is turned on. The steps are in this app's Settings, under Permissions.")
    }

    /// The same, when the app saw for itself that this VoiceOver was started while the
    /// screen was locked. (Found the same afternoon, when the user said the Mac's voice came
    /// "randomly" with the setting checked. VoiceOver had been switched off and on at the
    /// lock screen four seconds before the password went in, and refused from then on. The
    /// day's log had five starts of VoiceOver: the two made while the screen was locked
    /// refused every announcement until VoiceOver was started again, and the three made
    /// after unlocking took every one. The setting has nothing to do with it, so sending
    /// the user to VoiceOver Utility, as the first notice did, was sending them the wrong way.)
    static var lockedStartNotice: String {
        String(localized: "VoiceOver is not taking announcements from VoiceOver Audio Split, so you are hearing the Mac's own voice. This VoiceOver was started while the screen was locked, and one started that way does not take them. Turn VoiceOver off and on again: press Command F5 twice.")
    }

    /// When a process was started, by the kernel's account.
    static func startDate(of pid: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let started = info.kp_proc.p_starttime
        guard started.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(started.tv_sec) + TimeInterval(started.tv_usec) / 1_000_000)
    }

    /// When the VoiceOver that is running now was started; nil when that can't be told.
    static func voiceOverStarted() -> Date? {
        guard let voiceOver = NSRunningApplication.runningApplications(withBundleIdentifier: VoiceOverText.bundleID).first else { return nil }
        return startDate(of: voiceOver.processIdentifier) ?? voiceOver.launchDate
    }

    /// Whether the VoiceOver that is running was started while the screen was locked, as
    /// far as this run of the app saw the screen lock and unlock.
    static var voiceOverStartedWhileLocked: Bool {
        voiceOverStarted().map { Away.wasLocked(at: $0) } ?? false
    }

    /// Used on the announcer's queue only.
    nonisolated(unsafe) private static var refusal: RefusalNotice?
    nonisolated(unsafe) private static var patience = RefusalNotice.patience
    #if DEBUG
    /// For the self-check: announcements are taken to have worked before, nothing has been
    /// told yet, and the wait before telling is this short.
    static func checkRefusal(patience seconds: TimeInterval) {
        queue.async {
            refusal = RefusalNotice(everWorked: true)
            patience = seconds
        }
    }
    #endif
    /// For the diagnostics report: since when VoiceOver has refused, if it does.
    private static let refusingSince = OSAllocatedUnfairLock<Date?>(initialState: nil)

    private static func loadedRefusal() -> RefusalNotice {
        if let refusal { return refusal }
        let defaults = UserDefaults.standard
        return RefusalNotice(everWorked: defaults.bool(forKey: "voiceOverAnnouncementsWorked"),
                             toldAt: defaults.object(forKey: "voiceOverRefusalToldAt") as? Date,
                             told: defaults.integer(forKey: "voiceOverRefusalTold"))
    }

    private static func keep(_ state: RefusalNotice, was: RefusalNotice) {
        refusal = state
        refusingSince.withLock { $0 = state.refusingSince }
        guard state.everWorked != was.everWorked || state.toldAt != was.toldAt || state.told != was.told else { return }
        let defaults = UserDefaults.standard
        defaults.set(state.everWorked, forKey: "voiceOverAnnouncementsWorked")
        defaults.set(state.toldAt, forKey: "voiceOverRefusalToldAt")
        defaults.set(state.told, forKey: "voiceOverRefusalTold")
    }

    /// VoiceOver spoke an announcement. On the announcer's queue.
    private static func noteAccepted() {
        let was = loadedRefusal()
        var state = was
        state.accepted()
        if was.refusingSince != nil { log("VoiceOver is taking announcements again.") }
        keep(state, was: was)
    }

    /// An announcement didn't reach VoiceOver: the notice to add, if this is the moment
    /// for it. Only "doesn't understand" counts, which is VoiceOver's answer while its
    /// AppleScript setting is off; a VoiceOver that is slow or restarting says other things.
    /// On the announcer's queue.
    private static func noticeAfterRefusal() -> String? {
        guard AppleScriptRunner.lastError(for: VoiceOverText.bundleID) == AppleScriptRunner.notUnderstood else { return nil }
        // A VoiceOver started while the screen was locked goes on refusing until it is
        // started again: there is nothing to wait for, and the user is told at once.
        let startedLocked = voiceOverStartedWhileLocked
        let was = loadedRefusal()
        var state = was
        let tell = state.refused(at: Date(), patience: startedLocked ? 0 : patience)
        keep(state, was: was)
        guard tell else { return nil }
        log("VoiceOver has refused announcements since \(state.refusingSince?.formatted(date: .omitted, time: .standard) ?? "?")\(startedLocked ? " (it was started while the screen was locked)" : ""); telling the user (time \(state.told) of \(RefusalNotice.most)).")
        return startedLocked ? lockedStartNotice : refusalNotice
    }

    /// For the diagnostics report.
    static var voiceOverSummary: String {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return "VoiceOver is off" }
        guard let since = refusingSince.withLock({ $0 }) else { return "not refused since the app started" }
        let when = since.formatted(date: .abbreviated, time: .shortened)
        if voiceOverStartedWhileLocked {
            return "refused since \(when): this VoiceOver was started while the screen was locked, and takes them again once it is turned off and on"
        }
        return "refused since \(when): VoiceOver was started at the login window or while the screen was locked, or its AppleScript setting is off"
    }

    /// Speaks with the Mac's own voice, whatever VoiceOver is doing: for telling the user that
    /// the connection to VoiceOver itself isn't working.
    static func sayWithSystemVoice(_ text: String) {
        notes.withLock { $0.lastText = text }
        markSpeaking(text)
        guard !UnderTests.isOn else { return }
        DispatchQueue.main.async {
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(utterance(text))
        }
    }

    /// How loud the Mac's own voice speaks, of full volume: no louder than the volume
    /// limit's ceiling (nil while the limit is off). The app's own sound never passes
    /// through the limiter, so with a low limit, and the Mac's volume set high to suit it,
    /// this voice came out far louder than everything else.
    static func voiceVolume(limit: Float?) -> Float {
        max(0, min(1, limit ?? 1))
    }

    /// Words for the Mac's own voice, at the loudness the volume limit allows.
    static func utterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.volume = voiceVolume(limit: Mixer.limiterEnabled ? Mixer.limiterCeiling : nil)
        return utterance
    }

    /// For the setup guide: tries to speak through VoiceOver and reports whether it worked.
    static func testVoiceOver(completion: @escaping (Bool) -> Void) {
        queue.async {
            let ok = !UnderTests.isOn && NSWorkspace.shared.isVoiceOverEnabled && sendToVoiceOver("VoiceOver announcements are working")
            DispatchQueue.main.async { completion(ok) }
        }
    }

    /// On the announcer's queue.
    private static func sendToVoiceOver(_ text: String) -> Bool {
        let spoken = VoiceOverText.run("output " + VoiceOverText.quoted(text)) != nil
        if spoken { noteAccepted() }
        return spoken
    }
}

/// When to tell the user that VoiceOver has stopped taking the app's announcements. Only
/// someone for whom they used to work is told: who never turned the setting on has the
/// setup guide for that. Only after VoiceOver has refused for a full minute, since one
/// refusal can be a moment's trouble. And not over and over: once, then once a day, three
/// times in all, until announcements have worked again.
struct RefusalNotice: Equatable {
    /// Announcements have reached VoiceOver at some time.
    var everWorked = false
    /// Since when VoiceOver has refused without a break; nil while it accepts. Not kept
    /// from one run of the app to the next.
    var refusingSince: Date?
    /// When the user was last told, and how often since announcements last worked.
    var toldAt: Date?
    var told = 0

    static let patience: TimeInterval = 60
    /// Between the first telling and the second, and the second and the third.
    static let again: TimeInterval = 24 * 3600
    /// After announcements have worked again, the next first telling isn't sooner than this
    /// after the last one: a VoiceOver that takes one and refuses the next isn't narrated.
    static let soonest: TimeInterval = 10 * 60
    static let most = 3

    mutating func accepted() {
        everWorked = true
        refusingSince = nil
        told = 0
    }

    /// Notes a refusal; true when the user should be told now.
    mutating func refused(at now: Date, patience: TimeInterval = RefusalNotice.patience) -> Bool {
        let since = refusingSince ?? now
        refusingSince = since
        guard everWorked, told < Self.most, now.timeIntervalSince(since) >= patience else { return false }
        if let toldAt, now.timeIntervalSince(toldAt) < (told == 0 ? Self.soonest : Self.again) { return false }
        toldAt = now
        told += 1
        return true
    }
}

/// Says something if a piece of work is still going after a moment, so a long wait isn't
/// silent and a short one isn't chatty. Make it as the work starts and call `done()` when
/// it ends, both on the main thread.
final class StillWorking {
    private var notice: DispatchWorkItem?
    private let text: String
    private let every: TimeInterval?

    /// With `every`, it is said again that often for as long as the work goes on: work
    /// that can take minutes (every page of a long scan) is otherwise one notice and
    /// then silence, and silence sounds like an app that has stopped.
    init(_ text: String, after seconds: TimeInterval = 1.5, every: TimeInterval? = nil) {
        self.text = text
        self.every = every
        say(after: seconds)
    }

    private func say(after seconds: TimeInterval) {
        let notice = DispatchWorkItem { [weak self] in
            guard let self, self.notice != nil else { return }
            Announcer.say(self.text)
            if let every = self.every { self.say(after: every) }
        }
        self.notice = notice
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: notice)
    }

    func done() {
        notice?.cancel()
        notice = nil
    }
}
