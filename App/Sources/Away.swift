// Away.swift — whether anyone is at the Mac. While it is asleep, its screen is locked, or
// another user's session is in front, there is nobody to listen: the checks that only
// matter to someone listening (asking VoiceOver several times a second where its cursor is
// and what it last said, looking once every two seconds for a camera or microphone coming
// on) wait until the person is back. A Mac left locked on its charger used to get every one
// of those questions all night.

import AppKit
import os

enum Away {
    struct State: Equatable {
        var asleep = false
        var locked = false
        var otherUser = false

        var isAway: Bool { asleep || locked || otherUser }
    }

    enum Event {
        case willSleep, didWake, locked, unlocked, sessionResigned, sessionBecameActive
        /// The person ran one of the app's commands: whatever was missed, they are here.
        case acted
    }

    /// The state after an event. Apart from the notifications, for the tests.
    static func after(_ event: Event, _ state: State) -> State {
        var state = state
        switch event {
        case .willSleep: state.asleep = true
        case .didWake: state.asleep = false
        case .locked: state.locked = true
        case .unlocked: state.locked = false
        case .sessionResigned: state.otherUser = true
        case .sessionBecameActive: state.otherUser = false
        case .acted: state = State()
        }
        return state
    }

    /// While the screen is said to be locked, macOS is asked again this often. "Locked" and
    /// "unlocked" each come as a notification; were the second ever missed, everything
    /// that waits here would wait for good.
    static let recheckEvery: TimeInterval = 10

    /// "Asleep" ends with a notification too. Should it be missed: after this long awake
    /// (the clock used here stands still while the Mac sleeps) the Mac is plainly not asleep.
    static let longestAsleepWhileAwake: TimeInterval = 120

    private static let held = OSAllocatedUnfairLock(initialState: (state: State(), checked: TimeInterval(0), slept: TimeInterval(0)))

    /// When the screen was last locked and last unlocked, by the wall clock. Kept because of
    /// what was found on 1 December 2026: a VoiceOver that is started while the screen is
    /// locked takes no AppleScript for as long as it runs, with its setting on, so the app's
    /// announcements come in the Mac's own voice until VoiceOver is started again. That day
    /// every VoiceOver started before the unlock refused, and every one started after it
    /// accepted (five starts of five).
    private static let lockTimes = OSAllocatedUnfairLock(initialState: (locked: Date?.none, unlocked: Date?.none))

    /// Whether the screen was locked at `moment`, going by the last lock and the last
    /// unlock. Apart from the notifications, for the tests.
    static func wasLocked(at moment: Date, lockedAt: Date?, unlockedAt: Date?) -> Bool {
        guard let lockedAt, moment >= lockedAt else { return false }
        // No unlock since that lock: it is locked still.
        guard let unlockedAt, unlockedAt >= lockedAt else { return true }
        return moment < unlockedAt
    }

    /// Whether the screen was locked at `moment`, as far as this run of the app saw.
    static func wasLocked(at moment: Date) -> Bool {
        let times = lockTimes.withLock { $0 }
        return wasLocked(at: moment, lockedAt: times.locked, unlockedAt: times.unlocked)
    }
    /// Whether the screen is locked now.
    static var isLocked: Bool { isAway && held.withLock { $0.state.locked } }

    nonisolated(unsafe) private static var observers: [NSObjectProtocol] = []

    /// True while there is nobody to listen. For any thread; costs next to nothing.
    static var isAway: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let (state, askAgain, wokeUnnoticed) = held.withLock { held -> (State, Bool, Bool) in
            let woke = held.state.asleep && now - held.slept >= longestAsleepWhileAwake
            guard held.state.locked, now - held.checked >= recheckEvery else { return (held.state, false, woke) }
            held.checked = now
            return (held.state, true, woke)
        }
        if wokeUnnoticed { note(.didWake) }
        if askAgain, screenIsLocked() == false { note(.unlocked) }
        guard wokeUnnoticed || askAgain else { return state.isAway }
        return held.withLock { $0.state.isAway }
    }

    /// What macOS says of the screen: nil when it doesn't say.
    static func screenIsLocked() -> Bool? {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// `lockedSince` is for a lock that began before it was noticed (the app started with
    /// the screen already locked).
    static func note(_ event: Event, lockedSince: Date = Date()) {
        let changed = held.withLock { held -> (was: Bool, now: Bool, lockWas: Bool, lockNow: Bool) in
            let was = held.state
            held.state = after(event, held.state)
            if event == .locked { held.checked = ProcessInfo.processInfo.systemUptime }
            if event == .willSleep { held.slept = ProcessInfo.processInfo.systemUptime }
            return (was.isAway, held.state.isAway, was.locked, held.state.locked)
        }
        if changed.lockWas != changed.lockNow {
            lockTimes.withLock { times in
                if changed.lockNow { times.locked = lockedSince } else { times.unlocked = Date() }
            }
        }
        guard changed.was != changed.now else { return }
        log(changed.now ? "Nobody is at the Mac (\(event)): the checks that only matter to someone listening wait."
                        : "Someone is at the Mac again (\(event)).")
        let name = changed.now ? wentAway : cameBack
        DispatchQueue.main.async { NotificationCenter.default.post(name: name, object: nil) }
    }

    /// Posted on the main thread when someone is at the Mac again, and when nobody is.
    static let cameBack = Notification.Name("AwayCameBack")
    static let wentAway = Notification.Name("AwayWentAway")

    /// Starts following sleep, the lock and the session. Main thread, once, as the app starts.
    static func start() {
        guard observers.isEmpty else { return }
        if screenIsLocked() == true { note(.locked, lockedSince: .distantPast) }
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NSNotification.Name, Event)] = [
            (NSWorkspace.willSleepNotification, .willSleep), (NSWorkspace.didWakeNotification, .didWake),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionResigned),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive),
        ]
        for (name, event) in events {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: nil) { _ in note(event) })
        }
        let everywhere = DistributedNotificationCenter.default()
        for (name, event) in [("com.apple.screenIsLocked", Event.locked), ("com.apple.screenIsUnlocked", Event.unlocked)] {
            observers.append(everywhere.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { _ in note(event) })
        }
    }
}

/// One answer, kept for a moment, for several askers of the same question.
struct ShortMemory<Value> {
    private var kept: (value: Value, at: TimeInterval)?

    mutating func remember(_ value: Value, at time: TimeInterval) {
        kept = (value, time)
    }

    /// The answer, if it was given no longer than `seconds` before `now`.
    func recall(at now: TimeInterval, within seconds: TimeInterval) -> Value? {
        guard let kept, now >= kept.at, now - kept.at <= seconds else { return nil }
        return kept.value
    }
}
