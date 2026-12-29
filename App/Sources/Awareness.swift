// Awareness.swift — sounds for things VoiceOver doesn't say on its own, heard through the
// accessibility interface of the app in front (the same one VoiceOver uses):
//   * Progress bar tones, like NVDA's: a short tone that rises as a progress bar fills.
//   * Indentation tones, also like NVDA's: when the text cursor moves to a line that is
//     indented differently, a tone whose pitch says how far. For reading code.
// Both are off until turned on. Nothing is read except a progress bar's value and the
// white space at the start of the line the cursor is on; nothing is stored or sent.

import AppKit
import ApplicationServices
import os

// MARK: - What is remembered of the app in front, and when it is left alone

/// What the elements that sent notifications are (their roles). An element's role doesn't
/// change, so each is asked once; after that a scroll bar or a line of text that reports
/// every change is dismissed without a question. The newest are kept.
struct RoleMemory {
    static let most = 48
    private var known: [(element: AXUIElement, role: String)] = []

    var count: Int { known.count }

    func role(of element: AXUIElement) -> String? {
        known.last { CFEqual($0.element, element) }?.role
    }

    mutating func remember(_ element: AXUIElement, role: String) {
        known.removeAll { CFEqual($0.element, element) }
        known.append((element, role))
        if known.count > Self.most { known.removeFirst(known.count - Self.most) }
    }

    mutating func forget() { known.removeAll() }
}

/// When to stop listening to an app for a while. Sending a notification costs the app
/// too, before any question is asked: measured in Mail on 1 December 2026, a twelfth of
/// its main thread went to telling this app about changes in its message list, none of
/// them a progress bar. So an app that sends them by the dozen, with nothing among them
/// that the tones read, is left alone for a short while and then listened to again: a
/// progress bar that appears meanwhile is picked up a few seconds late. An app that has
/// just shown a progress bar, or has the text cursor moving, is never left.
/// Apart from the clock, for the tests.
struct ChattyApp: Equatable {
    /// More than this many notifications within this long is "by the dozen".
    static let tooMany = 40
    static let window: TimeInterval = 2
    /// How long the app is left alone.
    static let pause: TimeInterval = 20
    /// For this long after something the tones read was heard from, nothing is too many.
    static let interestLasts: TimeInterval = 30

    private var windowBegan: TimeInterval = 0
    private var inWindow = 0
    private var lastWanted: TimeInterval = -.infinity

    /// Something the tones read (a progress bar, the text cursor) sent a notification.
    mutating func heardWanted(at now: TimeInterval) { lastWanted = now }

    /// Notes `count` more notifications. True when the app should be left alone now.
    mutating func came(_ count: Int, at now: TimeInterval) -> Bool {
        if now - windowBegan > Self.window {
            windowBegan = now
            inWindow = 0
        }
        inWindow += count
        guard inWindow > Self.tooMany, now - lastWanted > Self.interestLasts else { return false }
        inWindow = 0
        return true
    }
}

// MARK: - Hearing from the app in front

/// One accessibility observer on the app in front, for the notifications the features
/// that are switched on need. Moves to the new app when another comes forward.
enum FrontAppEvents {
    // The three below are used on the queue only.
    nonisolated(unsafe) private static var observer: AXObserver?
    nonisolated(unsafe) private static var watched: (pid: pid_t, names: [String])?
    nonisolated(unsafe) private static var wanted: (pid: pid_t, names: [String])?
    /// Asking an app to send notifications, and the questions that follow each one, happen
    /// here, not on the main thread: a busy app can take its time to answer.
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.front-app-events", qos: .userInitiated)
    /// Notifications waiting to be looked at. A scrolling list sends dozens a second;
    /// past a few, the rest are dropped rather than queued.
    private static let waiting = OSAllocatedUnfairLock(initialState: 0)
    /// Notifications that have arrived and not been counted yet (most are never looked at).
    private static let arrived = OSAllocatedUnfairLock(initialState: 0)
    /// Used on the queue only.
    nonisolated(unsafe) private static var roles = RoleMemory()
    nonisolated(unsafe) private static var chatty = ChattyApp()
    /// Apps being left alone, and until when (by the clock that stands still in sleep).
    nonisolated(unsafe) private static var leftAlone: [pid_t: TimeInterval] = [:]
    /// Apps whose first pause has been written to the log: once each is enough.
    nonisolated(unsafe) private static var saidOf: Set<pid_t> = []
    /// How many notifications came, how many led to questions, how many were dropped for
    /// the other app's sake, and how often an app was left alone, since this app started.
    /// For the diagnostics report.
    private static let counts = OSAllocatedUnfairLock(initialState: (came: 0, asked: 0, rested: 0, pauses: 0))
    static var summary: String {
        let counts = counts.withLock { $0 }
        guard counts.came > 0 else { return "no notifications from the app in front" }
        return "\(counts.came) notifications from apps in front, questions asked about \(counts.asked), \(counts.rested) left unasked to spare the app, an app left alone \(counts.pauses) times"
    }

    /// The role that matters for a notification: the one whose element the tones read.
    static func wanted(_ notification: String) -> String? {
        switch notification {
        case kAXValueChangedNotification: kAXProgressIndicatorRole
        case kAXSelectedTextChangedNotification: kAXTextAreaRole
        default: nil
        }
    }

    #if DEBUG
    /// For the self-check: listen to this process instead of the app in front, and hear
    /// what was understood from each notification.
    nonisolated(unsafe) static var checkPID: pid_t?
    nonisolated(unsafe) static var onCheck: ((String) -> Void)?
    #endif

    /// Starts, stops or moves the observer to match the settings and the app in front.
    /// Call on the main thread, after either changes. Returns at once: the app is asked on
    /// the queue. (It was asked here, on the main thread, each time another app came to the
    /// front, and an app still starting up or showing a beach ball held the main thread
    /// for as long as it took to answer.)
    static func update() {
        let preferences = Preferences.shared
        var names: [String] = []
        // (The settings may be on from another copy of the app: they are kept, and rest here.)
        if Edition.readsOtherApps {
            if preferences.progressTones { names.append(kAXValueChangedNotification) }
            if preferences.indentTones { names.append(kAXSelectedTextChangedNotification) }
        }
        var pid = names.isEmpty || !Hotkeys.isTrusted ? nil : Controller.shared.lastUsedApp?.processIdentifier
        #if DEBUG
        if let checkPID, !names.isEmpty { pid = checkPID }
        #endif
        let want = pid.map { (pid: $0, names: names) }
        queue.async { follow(want, mayRetry: true) }
    }

    /// On the queue.
    private static func follow(_ want: (pid: pid_t, names: [String])?, mayRetry: Bool) {
        wanted = want
        if let want, let watched, watched.pid == want.pid, watched.names == want.names { return }
        stop()
        guard let want else { return }
        // An app being left alone is listened to again by the timer set when it was left.
        let now = ProcessInfo.processInfo.systemUptime
        leftAlone = leftAlone.filter { $0.value > now }
        guard leftAlone[want.pid] == nil else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, _ in
            FrontAppEvents.received(element, notification as String)
        }
        guard AXObserverCreate(want.pid, callback, &created) == .success, let created else { return }
        let app = AX.application(want.pid)
        var added = false
        for name in want.names where AXObserverAddNotification(created, app, name as CFString, nil) == .success { added = true }
        guard added else {
            // An app still starting up may not take the request yet. Left at that, the tones
            // stayed silent in it until another app had been in front: one more try, a moment on.
            guard mayRetry else { return }
            queue.asyncAfter(deadline: .now() + 1.5) {
                guard let wanted, wanted.pid == want.pid, wanted.names == want.names, watched == nil else { return }
                follow(wanted, mayRetry: false)
            }
            return
        }
        // Notifications arrive on the main thread and are handed straight to the queue.
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        watched = want
        chatty = ChattyApp()
        _ = arrived.withLock { count -> Int in defer { count = 0 }; return count }
        IndentTones.reset()
        DispatchQueue.main.async { ProgressTones.reset() }
    }

    /// On the queue: stops listening to an app that sends notifications by the dozen with
    /// nothing for the tones among them, and listens again after the pause.
    private static func leaveAlone(_ pid: pid_t, at now: TimeInterval) {
        leftAlone[pid] = now + ChattyApp.pause
        counts.withLock { $0.pauses += 1 }
        if saidOf.insert(pid).inserted {
            log("The app in front sends more than \(ChattyApp.tooMany) notifications in \(Int(ChattyApp.window)) seconds, none from a progress bar or a text cursor: not listening to it for \(Int(ChattyApp.pause)) seconds at a time, so as not to slow it.")
        }
        stop()
        queue.asyncAfter(deadline: .now() + ChattyApp.pause + 0.1) {
            guard watched == nil, let wanted else { return }
            follow(wanted, mayRetry: false)
        }
    }

    private static func stop() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        watched = nil
        roles.forget()
    }

    private static func received(_ element: AXUIElement, _ notification: String) {
        arrived.withLock { $0 += 1 }
        let room = waiting.withLock { count -> Bool in
            guard count < 6 else { return false }
            count += 1
            return true
        }
        guard room else { return }
        queue.async {
            waiting.withLock { $0 -= 1 }
            let began = ProcessInfo.processInfo.systemUptime
            let came = arrived.withLock { count -> Int in defer { count = 0 }; return count }
            counts.withLock { $0.came += came }
            guard let app = watched else { return }
            if chatty.came(came, at: began) { return leaveAlone(app.pid, at: began) }
            guard let wanted = wanted(notification) else { return }
            // Something already known to be of no interest costs the other app nothing.
            let known = roles.role(of: element)
            if let known, known != wanted { return }
            // The app's one budget (see Sparing), shared with whatever else asks it unasked.
            let target = Sparing.key(app.pid)
            guard Sparing.mayAsk(target) else { return counts.withLock { $0.rested += 1 } }
            counts.withLock { $0.asked += 1 }
            let asking = Sparing.clock
            defer { Sparing.asked(target, from: asking, least: 1 / AskBudget.mostASecond) }
            var role = known
            if role == nil {
                let answer = AX.string(element, kAXRoleAttribute)
                // No answer (the app was busy, or the element has gone) is not remembered.
                if !answer.isEmpty { roles.remember(element, role: answer) }
                role = answer
            }
            guard role == wanted else { return }
            chatty.heardWanted(at: began)
            switch notification {
            case kAXValueChangedNotification: ProgressTones.changed(element)
            case kAXSelectedTextChangedNotification: IndentTones.moved(in: element)
            default: break
            }
        }
    }
}

// MARK: - Progress bar tones

enum ProgressTones {
    /// The last tone played: how full the bar was, and when. Main thread.
    private static var last: (fraction: Double, time: Date)?

    static func reset() { last = nil }

    /// How full a bar is, from 0 to 1; nil when it doesn't say (a spinner, a busy bar).
    static func fraction(value: Double, min: Double, max: Double) -> Double? {
        guard max > min, value.isFinite else { return nil }
        return Swift.min(1, Swift.max(0, (value - min) / (max - min)))
    }

    /// Empty is a low tone (220 Hz) and full a high one (1760 Hz), evenly spaced in pitch.
    static func frequency(for fraction: Double) -> Double {
        220 * pow(8, Swift.min(1, Swift.max(0, fraction)))
    }

    /// Whether a new reading deserves a tone: the first one, one that has just filled the
    /// bar, a step of two percent (not more often than four times a second), or a jump.
    static func shouldSound(_ fraction: Double, last: Double?, secondsSinceLast: TimeInterval) -> Bool {
        guard let last else { return true }
        if fraction >= 1 { return last < 1 }
        let moved = abs(fraction - last)
        return moved >= 0.1 || (moved >= 0.02 && secondsSinceLast >= 0.25)
    }

    /// On the events queue: a progress bar's value changed in the app in front. (That it is
    /// a progress bar has been asked already, once for each element.)
    static func changed(_ element: AXUIElement) {
        func number(_ attribute: String) -> Double? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
            return (value as? NSNumber)?.doubleValue
        }
        guard let value = number(kAXValueAttribute),
              let fraction = fraction(value: value, min: number(kAXMinValueAttribute) ?? 0, max: number(kAXMaxValueAttribute) ?? 1)
        else { return }
        #if DEBUG
        FrontAppEvents.onCheck?(String(format: "bar %.2f", fraction))
        #endif
        DispatchQueue.main.async {
            guard Preferences.shared.progressTones else { return }
            let now = Date()
            guard shouldSound(fraction, last: last?.fraction, secondsSinceLast: now.timeIntervalSince(last?.time ?? .distantPast)) else { return }
            last = (fraction, now)
            Tones.beep(frequency: frequency(for: fraction))
        }
    }
}

// MARK: - Indentation

enum Indentation {
    struct Measure: Equatable {
        /// Columns of white space before the first character; a tab counts as four.
        let width: Int
        let tabs: Int
        let spaces: Int
    }

    /// The white space a line starts with, or nil for a blank line (which says nothing
    /// about how the text around it is indented).
    static func measure(_ line: String, tabWidth: Int = 4) -> Measure? {
        var tabs = 0, spaces = 0
        for character in line {
            if character == "\t" {
                tabs += 1
            } else if character == " " || character == "\u{00A0}" {
                spaces += 1
            } else if character.isNewline {
                return nil
            } else {
                return Measure(width: tabs * tabWidth + spaces, tabs: tabs, spaces: spaces)
            }
        }
        return nil
    }

    /// No indentation is 220 Hz; every column is a quarter tone higher, so four spaces are
    /// one whole tone and each level of code is easy to tell from the next. It stops rising
    /// after 72 columns.
    static func frequency(forWidth width: Int) -> Double {
        220 * pow(2, Double(Swift.min(Swift.max(width, 0), 72)) / 24)
    }

    static func spoken(_ measure: Measure?) -> String {
        guard let measure else { return String(localized: "This line is blank.") }
        if measure.width == 0 { return String(localized: "Not indented.") }
        let tabs = String(localized: "\(measure.tabs) tabs"), spaces = String(localized: "\(measure.spaces) spaces")
        if measure.tabs > 0 && measure.spaces > 0 { return String(localized: "Indented \(tabs) and \(spaces).") }
        return String(localized: "Indented \(measure.tabs > 0 ? tabs : spaces).")
    }
}

enum IndentTones {
    /// Events queue: the text being edited, the line the cursor was on, and how far the
    /// last line that had text was indented.
    nonisolated(unsafe) private static var lastElement: AXUIElement?
    nonisolated(unsafe) private static var lastLine = -1
    nonisolated(unsafe) private static var lastWidth: Int?

    /// On the events queue, like everything that touches these.
    static func reset() {
        lastElement = nil
        lastLine = -1
        lastWidth = nil
    }

    /// The start of the line the text cursor is on, in `element`, with its line number.
    /// Only the first characters are read: enough to see the white space.
    static func currentLine(in element: AXUIElement) -> (number: Int, start: String)? {
        var value: CFTypeRef?
        var number: Int?
        if AXUIElementCopyAttributeValue(element, kAXInsertionPointLineNumberAttribute as CFString, &value) == .success {
            number = (value as? NSNumber)?.intValue
        }
        if number == nil {
            // Some apps only say where the selection is: ask which line that is.
            var selection: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selection) == .success,
                  let selection, CFGetTypeID(selection) == AXValueGetTypeID() else { return nil }
            var range = CFRange()
            AXValueGetValue(selection as! AXValue, .cfRange, &range)
            guard AXUIElementCopyParameterizedAttributeValue(element, kAXLineForIndexParameterizedAttribute as CFString,
                                                             NSNumber(value: range.location), &value) == .success else { return nil }
            number = (value as? NSNumber)?.intValue
        }
        guard let number else { return nil }
        var lineRange: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXRangeForLineParameterizedAttribute as CFString,
                                                         NSNumber(value: number), &lineRange) == .success,
              let lineRange, CFGetTypeID(lineRange) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        AXValueGetValue(lineRange as! AXValue, .cfRange, &range)
        range.length = Swift.min(range.length, 200)
        guard range.length > 0, let start = AXValueCreate(.cfRange, &range) else { return (number, "") }
        var text: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         start, &text) == .success else { return nil }
        return (number, text as? String ?? "")
    }

    /// On the events queue: the text cursor or selection moved in the app in front.
    static func moved(in element: AXUIElement) {
        // Only where text has lines: a text area, not a search field. (Asked already, once
        // for each element.)
        guard let line = currentLine(in: element) else { return }
        let sameText = lastElement.map { CFEqual($0, element) } ?? false
        if !sameText {
            lastElement = element
            lastLine = -1
            lastWidth = nil
        }
        guard line.number != lastLine else { return }
        lastLine = line.number
        #if DEBUG
        FrontAppEvents.onCheck?("line \(line.number) indent \(Indentation.measure(line.start)?.width ?? -1)")
        #endif
        guard let measure = Indentation.measure(line.start), measure.width != lastWidth else { return }
        // The first line looked at in a text sets the level without a tone, unless it's indented.
        let first = lastWidth == nil
        lastWidth = measure.width
        if first && measure.width == 0 { return }
        DispatchQueue.main.async {
            guard Preferences.shared.indentTones else { return }
            Tones.beep(frequency: Indentation.frequency(forWidth: measure.width), seconds: 0.08)
        }
    }

    /// Says how far the line the text cursor is on is indented, whichever app it's in.
    /// Call on the main thread.
    static func sayCurrent() {
        func say(_ line: (number: Int, start: String)?) {
            guard let line else {
                return Announcer.say(String(localized: "Put the text cursor in some text first, such as a code editor."))
            }
            Announcer.say(Indentation.spoken(Indentation.measure(line.start)))
        }
        _ = AX.application(getpid()) // Sets the time limit for every question.
        // With one of this app's own windows in front (Doc Reader, Settings, the lessons)
        // the control that has the keyboard is the app's own, and a question about it is
        // answered inside the app on the thread that asked: so on this one, the main
        // thread, never on another (CONTRIBUTING, rule 4; found in the audit of 9 December 2026).
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() {
            let focused = AX.element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
            return say(focused.flatMap { currentLine(in: $0) })
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let focused = AX.element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
            // (The app in front can change between the look above and the question.)
            let line = focused.flatMap { AX.pid($0) == getpid() ? nil : currentLine(in: $0) }
            DispatchQueue.main.async { say(line) }
        }
    }
}
