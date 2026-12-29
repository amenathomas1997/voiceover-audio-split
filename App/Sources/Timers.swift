// Timers.swift — timers and reminders, set by voice or typing: "set a timer for
// 10 minutes", "remind me on Friday at 3 pm to call the doctor", "remind me in 20 minutes
// to check the oven" (also in Spanish, French and German; see ReminderParser). When one is due, a
// tone plays and it is spoken, and a notification is posted if allowed.
// Pending ones are saved in UserDefaults on this Mac only, so they survive a
// restart; any that came due while the app wasn't running are said once, as missed.

import AppKit
import SwiftUI
import UserNotifications

/// A timer (it has a duration) or a reminder at a time, with an optional message.
struct Reminder: Codable, Identifiable, Equatable {
    var id = UUID()
    var due: Date
    /// What to be reminded of, or empty.
    var message: String
    /// For timers: how long it runs. Nil for reminders.
    var duration: TimeInterval?
    var created: Date
    /// Asked for as an alarm, so "cancel the alarm" finds it. Nil in those saved before this was kept.
    var alarm: Bool?

    var isTimer: Bool { duration != nil }
}

// MARK: - Model

/// Pending timers and reminders: schedules them, says them when due, and keeps
/// them in UserDefaults so they survive a restart.
final class Reminders: ObservableObject {
    static let shared = Reminders(settle: 12)
    /// Where pending ones are saved, as JSON.
    static let storageKey = "reminders"
    /// Whether to post a notification as well as speaking (on unless turned off).
    static let notificationsKey = "reminderNotifications"
    /// Later than this when finally noticed (for example after sleep), it is said as missed.
    static let lateAfter: TimeInterval = 120

    /// Soonest first.
    @Published private(set) var pending: [Reminder] = []

    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: Calendar
    private let announce: (String) -> Void
    private let sound: (Tone) -> Void
    /// Called with the ones due on time and the ones missed; by default, tones, speech and a notification.
    var deliver: (_ due: [Reminder], _ missed: [Reminder]) -> Void = { _, _ in }
    private var timer: Timer?
    private var started = false
    private var askedForNotifications = false

    /// How long after starting or waking before anything due is said. Reminders that came
    /// due while the Mac slept or the app wasn't running were said about a second after
    /// waking: before Bluetooth headphones had reconnected, behind the lock screen, before
    /// VoiceOver was up. Said once and unheard, they were gone.
    private let settle: TimeInterval
    private var quietUntil = Date.distantPast

    /// Reminders said while nobody was at the Mac (the screen locked, or asleep), kept
    /// until someone is back. One that came due then was spoken once to an empty room
    /// and was gone: nothing was said on the return, and the notification was filed
    /// without a sound. They are still said at their time, since a locked screen doesn't
    /// mean nobody is listening (a kitchen timer), and said again as missed on the return.
    private(set) var saidWhileAway: [Reminder] = []
    static let awayKey = "remindersSaidWhileAway"
    private let isAway: () -> Bool

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, calendar: Calendar = .autoupdatingCurrent,
         announce: @escaping (String) -> Void = Announcer.say, sound: @escaping (Tone) -> Void = Tones.play,
         deliver: ((_ due: [Reminder], _ missed: [Reminder]) -> Void)? = nil, settle: TimeInterval = 0,
         isAway: @escaping () -> Bool = { Away.isAway }) {
        self.settle = settle
        self.isAway = isAway
        saidWhileAway = defaults.data(forKey: Self.awayKey).flatMap { JSONDecoder().decodeList(Reminder.self, from: $0) } ?? []
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
        self.announce = announce
        self.sound = sound
        pending = Self.load(defaults)
        self.deliver = deliver ?? { [weak self] due, missed in self?.alert(due: due, missed: missed) }
    }

    /// At launch: says any that came due while the app wasn't running, once, then
    /// schedules the rest. Also checks again after sleep and clock changes.
    func start() {
        guard !started else { return }
        started = true
        checkAfterSettling()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkAfterSettling()
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.checkDue()
        }
        // Back at the Mac: what was said to nobody is said again, once headphones and
        // VoiceOver have had the same time to settle as after waking.
        NotificationCenter.default.addObserver(forName: Away.cameBack, object: nil, queue: .main) { [weak self] _ in
            self?.sayHeldAfterSettling()
        }
        sayHeldAfterSettling() // Left from a run of the app that ended while nobody was there.
    }

    private func sayHeldAfterSettling() {
        guard !saidWhileAway.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + settle + 0.2) { [weak self] in self?.sayHeld() }
    }

    /// Says again, as missed, what came due while nobody was at the Mac. Spoken only: its
    /// notification was posted at the time.
    func sayHeld() {
        guard !isAway(), !saidWhileAway.isEmpty else { return }
        let held = saidWhileAway
        saidWhileAway = []
        defaults.removeObject(forKey: Self.awayKey)
        sound(.device)
        announce(dueText(due: [], missed: held))
    }

    // MARK: Adding

    /// Understands a spoken or typed request and sets it, confirming aloud, or cancels the
    /// one named. Says why when a reminder was asked for and none could be set. Returns false
    /// (saying nothing) if it isn't about a timer or reminder.
    @discardableResult
    func handle(_ text: String) -> Bool {
        if let request = ReminderParser.cancelRequest(text) {
            cancel(request)
            return true
        }
        let understood = ReminderParser.understand(text, now: now(), calendar: calendar)
        if case .set(let reminder) = understood {
            add(reminder)
            return true
        }
        guard let explanation = understood.explanation else { return false }
        sound(.quieter)
        announce(explanation)
        return true
    }

    /// A timer for a number of minutes, for a menu item or command.
    func setTimer(minutes: Double) {
        let length = minutes * 60
        add(Reminder(due: now().addingTimeInterval(length), message: "", duration: length, created: now()))
    }

    func add(_ reminder: Reminder) {
        pending.append(reminder)
        changed()
        sound(.status)
        announce(confirmation(for: reminder))
        askForNotifications()
    }

    func confirmation(for reminder: Reminder) -> String {
        if let duration = reminder.duration {
            let length = Self.spoken(duration)
            return reminder.message.isEmpty ? String(localized: "Timer set for \(length).")
                                            : String(localized: "Timer set for \(length): \(reminder.message).")
        }
        // The day is always said, "today" as well: a reminder meant for Friday and set for
        // today was confirmed with the time alone, and sounded right.
        let when = spokenTime(reminder.due, sayingToday: true)
        if reminder.alarm == true { return String(localized: "Alarm set for \(when).") }
        return reminder.message.isEmpty ? String(localized: "Reminder set for \(when).")
                                        : String(localized: "Reminder set for \(when): \(reminder.message).")
    }

    // MARK: Listing and cancelling

    /// "2 timers and reminders. Timer for 10 minutes, ends at 3:10 PM, in 8 minutes. Alarm for
    /// tomorrow at 7:00 AM, in 9 hours."
    var spokenList: String {
        guard !pending.isEmpty else { return String(localized: "No timers or reminders.") }
        let count = pending.count == 1 ? String(localized: "1 timer or reminder.")
                                       : String(localized: "\(pending.count) timers and reminders.")
        return ([count] + pending.map(describe)).joined(separator: " ")
    }

    func speakList() { announce(spokenList) }

    /// One line for the list: what it is, when, and how long until then.
    func describe(_ reminder: Reminder) -> String {
        let left = Self.spoken(max(0, reminder.due.timeIntervalSince(now())))
        if let duration = reminder.duration {
            let length = Self.spoken(duration)
            // How long is left says the day: "ends at tomorrow at 12:05 AM" was said.
            let time = reminder.due.formatted(date: .omitted, time: .shortened)
            return reminder.message.isEmpty
                ? String(localized: "Timer for \(length), ends at \(time), in \(left).")
                : String(localized: "Timer for \(length), \(reminder.message), ends at \(time), in \(left).")
        }
        let when = spokenTime(reminder.due, sayingToday: true)
        if reminder.alarm == true { return String(localized: "Alarm for \(when), in \(left).") }
        return reminder.message.isEmpty ? String(localized: "Reminder for \(when), in \(left).")
                                        : String(localized: "\(reminder.message), \(when), in \(left).")
    }

    /// Cancels the one set most recently, and says which.
    func cancelLast() {
        guard let last = pending.max(by: { $0.created < $1.created }) else {
            return announce(String(localized: "There are no timers or reminders to cancel."))
        }
        cancel(last.id)
    }

    /// Cancels the one that was named, and never another: "cancel the reminder to call the
    /// doctor" used to cancel whatever was set last, a timer included.
    func cancel(_ request: ReminderParser.Cancelling) {
        let kind = request.those(of: pending)
        guard !kind.isEmpty else {
            let none = switch request.kind {
            case .timer: String(localized: "There's no timer to cancel.")
            case .reminder: String(localized: "There's no reminder to cancel.")
            case .alarm: String(localized: "There's no alarm to cancel.")
            }
            return announce(none)
        }
        // "Stop the timer", said to the one that just went off, cancelled another that was
        // still running. One set since then is meant, of course.
        if request.about.isEmpty, let justDone, (0..<60).contains(now().timeIntervalSince(justDone.at)), !request.those(of: justDone.those).isEmpty,
           !kind.contains(where: { $0.created > justDone.at }) {
            return announce(String(localized: "The one that just went off is already done, so nothing was cancelled. To cancel another, say which, for example: cancel the 10 minute timer."))
        }
        let isMeant = { (one: Reminder) in ReminderParser.isMeant(one, by: request, now: self.now(), calendar: self.calendar) }
        var those = kind.filter(isMeant)
        // "Cancel the 7 AM reminder", said of an alarm.
        if those.isEmpty, request.kind == .reminder { those = pending.filter { !$0.isTimer && isMeant($0) } }
        guard let meant = those.max(by: { $0.created < $1.created }) else {
            let unknown = switch request.kind {
            case .timer: String(localized: "I couldn't find that timer, so nothing was cancelled.")
            case .reminder: String(localized: "I couldn't find that reminder, so nothing was cancelled.")
            case .alarm: String(localized: "I couldn't find that alarm, so nothing was cancelled.")
            }
            return announce(unknown)
        }
        cancel(meant.id)
    }

    /// What went off last, and when.
    private var justDone: (at: Date, those: [Reminder])?

    func cancelAll() {
        let count = pending.count
        guard count > 0 else { return announce(String(localized: "There are no timers or reminders to cancel.")) }
        pending = []
        changed()
        announce(count == 1 ? String(localized: "Cancelled 1 timer or reminder.")
                            : String(localized: "Cancelled \(count) timers and reminders."))
    }

    func cancel(_ id: UUID) {
        guard let reminder = pending.first(where: { $0.id == id }) else { return }
        pending.removeAll { $0.id == id }
        changed()
        if let duration = reminder.duration {
            announce(String(localized: "Cancelled the timer for \(Self.spoken(duration))."))
        } else if reminder.alarm == true {
            announce(String(localized: "Cancelled the alarm for \(spokenTime(reminder.due, sayingToday: true))."))
        } else {
            announce(reminder.message.isEmpty ? String(localized: "Cancelled the reminder for \(spokenTime(reminder.due, sayingToday: true)).")
                                              : String(localized: "Cancelled the reminder: \(reminder.message)."))
        }
    }

    // MARK: Due

    /// Says every one that is due, and schedules the next.
    /// Holds what's due until the Mac has settled after starting or waking, then says it.
    private var settleCheck: DispatchWorkItem?

    private func checkAfterSettling() {
        guard settle > 0 else { return checkDue() }
        quietUntil = Date().addingTimeInterval(settle)
        DispatchQueue.main.asyncAfter(deadline: .now() + settle + 0.1) { [weak self] in self?.checkDue() }
    }

    func checkDue() {
        // Still settling: the check at the end of it covers these. That check is timed by a
        // clock that can't be set, and this one by the clock on the wall: if the wall clock
        // is put back in between (a time correction just after waking or logging in), the
        // check at the end arrived "too early" and nothing came after it, so reminders had
        // no timer at all until something else changed. So: look again when the quiet time
        // is really over, and if it is further off than it can be, the clock moved; forget it.
        let quiet = quietUntil.timeIntervalSinceNow
        if quiet > 0 {
            guard quiet > settle + 1 else {
                settleCheck?.cancel()
                let again = DispatchWorkItem { [weak self] in self?.checkDue() }
                settleCheck = again
                DispatchQueue.main.asyncAfter(deadline: .now() + quiet + 0.1, execute: again)
                return
            }
            quietUntil = .distantPast
        }
        let current = now()
        let due = pending.filter { $0.due <= current }
        if !due.isEmpty {
            pending.removeAll { $0.due <= current }
            justDone = (current, due)
            save()
            let missed = due.filter { current.timeIntervalSince($0.due) > Self.lateAfter }
            deliver(due.filter { current.timeIntervalSince($0.due) <= Self.lateAfter }, missed)
            if isAway() {
                saidWhileAway = Array((saidWhileAway + due).suffix(50))
                if let data = try? JSONEncoder().encode(saidWhileAway) { defaults.set(data, forKey: Self.awayKey) }
            }
        }
        schedule()
    }

    /// What is said when they come due: on time first, then any missed.
    func dueText(due: [Reminder], missed: [Reminder]) -> String {
        let onTime = due.map { reminder -> String in
            if let duration = reminder.duration {
                let length = Self.spoken(duration)
                return reminder.message.isEmpty ? String(localized: "Timer done: \(length).")
                                                : String(localized: "Timer done: \(reminder.message), \(length).")
            }
            if reminder.alarm == true { return String(localized: "Alarm: it's \(spokenTime(reminder.due)).") }
            return reminder.message.isEmpty ? String(localized: "Reminder: it's \(spokenTime(reminder.due)).")
                                            : String(localized: "Reminder: \(reminder.message).")
        }
        let late = missed.map { reminder -> String in
            // A missed one from an earlier day is said with its day: "at 9:00 AM" alone
            // sounded an hour old when it was three days old.
            if !calendar.isDate(reminder.due, inSameDayAs: now()) {
                let when = spokenTime(reminder.due)
                if reminder.alarm == true, !reminder.isTimer { return String(localized: "Missed alarm, \(when).") }
                return switch (reminder.isTimer, reminder.message.isEmpty) {
                case (true, true): String(localized: "Missed timer, which ended \(when).")
                case (true, false): String(localized: "Missed timer, which ended \(when): \(reminder.message).")
                case (false, true): String(localized: "Missed reminder, \(when).")
                case (false, false): String(localized: "Missed reminder, \(when): \(reminder.message).")
                }
            }
            let time = spokenTime(reminder.due)
            if let duration = reminder.duration {
                let length = Self.spoken(duration)
                return reminder.message.isEmpty ? String(localized: "Missed timer for \(length), which ended at \(time).")
                                                : String(localized: "Missed timer for \(length), \(reminder.message), which ended at \(time).")
            }
            if reminder.alarm == true { return String(localized: "Missed alarm at \(time).") }
            return reminder.message.isEmpty ? String(localized: "Missed reminder at \(time).")
                                            : String(localized: "Missed reminder at \(time): \(reminder.message).")
        }
        return (onTime + late).joined(separator: " ")
    }

    private func alert(due: [Reminder], missed: [Reminder]) {
        let text = dueText(due: due, missed: missed)
        // Three tones to stand out, then the words.
        for step in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.45) { [weak self] in self?.sound(.device) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.announce(text) }
        postNotification(text, timer: due.allSatisfy(\.isTimer) && missed.isEmpty)
    }

    // MARK: Scheduling and saving

    private func changed() {
        pending.sort { $0.due < $1.due }
        save()
        schedule()
    }

    /// One timer, for the soonest. Run loop timers can fire late after sleep; waking checks again.
    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let soonest = pending.map(\.due).min() else { return }
        let timer = Timer(fire: Date().addingTimeInterval(max(0, soonest.timeIntervalSince(now()))), interval: 0, repeats: false) { [weak self] _ in self?.checkDue() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func save() {
        if pending.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private static func load(_ defaults: UserDefaults) -> [Reminder] {
        guard let data = defaults.data(forKey: storageKey),
              let saved = JSONDecoder().decodeList(Reminder.self, from: data) else { return [] }
        return saved.sorted { $0.due < $1.due }
    }

    // MARK: Notifications

    private var notificationsOn: Bool { defaults.object(forKey: Self.notificationsKey) as? Bool ?? true }

    /// Asked the first time one is set, so the permission prompt makes sense.
    private func askForNotifications() {
        guard notificationsOn, !askedForNotifications, Bundle.main.bundleIdentifier != nil,
              !UnderTests.isOn else { return }
        askedForNotifications = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            log("Reminder notifications allowed: \(granted)")
        }
    }

    private func postNotification(_ text: String, timer: Bool) {
        guard notificationsOn, !UnderTests.isOn else { return }
        let content = UNMutableNotificationContent()
        content.title = timer ? String(localized: "Timer done") : String(localized: "Reminder")
        content.body = text
        // When VoiceOver takes the app's words, filed in Notification Center without a
        // banner or a sound: the app has already chimed and is about to say the words, and
        // a banner would have VoiceOver say them a second time. When it does not (it is
        // off, or it refuses announcements), the banner is shown: for someone who reads by
        // braille with a VoiceOver that refuses, it is the only place the reminder appears.
        if Announcer.reachesVoiceOver { content.interruptionLevel = .passive }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error { log("Could not post reminder notification: \(error.localizedDescription)") }
        }
    }

    // MARK: Words

    /// "10 minutes", "1 hour, 30 minutes", "45 seconds".
    static func spoken(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = seconds < 60 ? [.second] : seconds < 3600 ? [.minute, .second] : [.day, .hour, .minute]
        // Under an hour, the seconds count ("1 minute, 30 seconds"); above it, whole minutes.
        let rounded = seconds < 3600 ? seconds.rounded() : (seconds / 60).rounded() * 60
        return formatter.string(from: max(seconds < 60 ? 1 : 60, rounded)) ?? ""
    }

    /// "3:00 PM" (or "today at 3:00 PM"), "tomorrow at 9:00 AM", "yesterday at 9:00 AM", or a
    /// date for others.
    func spokenTime(_ date: Date, sayingToday: Bool = false) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now()) { return sayingToday ? String(localized: "today at \(time)") : time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now()), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "yesterday at \(time)")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now()), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "tomorrow at \(time)")
        }
        return date.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())
    }
}

// MARK: - Window

/// See and cancel timers and reminders, or type a new one.
struct RemindersView: View {
    @ObservedObject var reminders = Reminders.shared
    @State private var selection: Reminder.ID?
    @State private var request = ""
    @State private var problem = ""
    @State private var askingToCancelAll = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The field shows its short name and the example stands under it. As one phrase
            // inside the field, the example ran past the field's edge in every language and
            // was cut off in the middle of a word. VoiceOver hears the name and the example
            // together as the field's name, as before.
            TextField(String(localized: "New timer or reminder"), text: $request)
                .accessibilityLabel(String(localized: "New timer or reminder, for example: remind me in 20 minutes to check the oven"))
                .focused($fieldFocused)
                .onSubmit(add)
            Text(String(localized: "For example: remind me in 20 minutes to check the oven."))
                .helpText()
                .accessibilityHidden(true)
            if !problem.isEmpty { Text(problem) }
            if reminders.pending.isEmpty {
                Text(String(localized: "No timers or reminders."))
            }
            // Drawn again each minute: ten minutes later it still said "in 10 minutes".
            TimelineView(.everyMinute) { _ in
                List(reminders.pending, selection: $selection) { reminder in
                    Text(reminders.describe(reminder)).tag(reminder.id)
                }
                .accessibilityLabel(String(localized: "Timers and reminders, soonest first"))
                .onKeyPress(.delete) {
                    cancelSelected()
                    return .handled
                }
            }
            HStack {
                Button(String(localized: "Add"), action: add).disabled(request.trimmingCharacters(in: .whitespaces).isEmpty)
                Button(String(localized: "Cancel selected"), action: cancelSelected).disabled(selection == nil)
                Spacer()
                // One is cancelled at once, as Cancel selected does; several are asked about first.
                Button(String(localized: "Cancel all…")) {
                    if reminders.pending.count > 1 { askingToCancelAll = true } else { reminders.cancelAll() }
                }
                .disabled(reminders.pending.isEmpty)
            }
            Text(String(localized: "Saved on this Mac only, so they still go off after a restart."))
                .helpText()
        }
        .padding()
        .frame(width: 520, height: 420)
        .onAppear { fieldFocused = true }
        .alert(String(localized: "Cancel all \(reminders.pending.count) timers and reminders?"), isPresented: $askingToCancelAll) {
            Button(String(localized: "Cancel Them All"), role: .destructive) { reminders.cancelAll() }
            Button(String(localized: "Keep Them"), role: .cancel) {}
        }
    }

    private func add() {
        if reminders.handle(request) {
            request = ""
            problem = ""
        } else {
            problem = String(localized: "That isn't a timer or reminder I understand. Try: set a timer for 10 minutes, or remind me at 3 pm to call the doctor.")
            Announcer.say(problem)
        }
    }

    private func cancelSelected() {
        guard let selection else { return }
        reminders.cancel(selection)
        self.selection = nil
    }
}
