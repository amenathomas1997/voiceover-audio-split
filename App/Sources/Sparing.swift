// Sparing.swift — how much the app may ask of other apps when nobody asked it to.
//
// Several features question other apps by themselves: the progress and indentation tones
// (the app in front, about each notification it sends), custom labels and automatic image
// descriptions (the app under the VoiceOver cursor), the focus frame and speech history
// (VoiceOver itself, several times a second), the meeting chat watch (Zoom or Teams) and
// website presets (the browser). Every such question is answered on the other app's main
// thread, in turn with VoiceOver's own questions to it. On 1 December 2026, the day the
// app could first read other apps at all, VoiceOver was slow in Mail's message list
// whenever this app was running: a sample showed the tones waiting on Mail for an answer
// 73 percent of the time, asking the next question the moment the last was answered.
//
// So everything that asks unasked goes through here. Each app has one budget, shared by
// all the features: after a round of questions comes a rest in proportion to how long the
// round took, which keeps the asking to a twentieth of that app's time however slow it
// is. What a command asks, because the user pressed its key, is not limited.

import Foundation
import os

/// When an app may next be asked. Apart from the clock, for the tests.
struct AskBudget: Equatable {
    /// Of any stretch of time, at most this share goes to asking.
    static let share = 0.05
    /// For questions set off by the other app's own notifications, which can come by the
    /// dozen: however quick the answers, at most this many rounds a second.
    static let mostASecond = 8.0

    /// When the next round may begin (on the clock handed to `asked`).
    private(set) var freeAt: TimeInterval = 0

    func mayAsk(now: TimeInterval) -> Bool { now >= freeAt }

    /// Notes a round of questions that began at `began` and has just ended. `least` is the
    /// shortest rest, however quick the round was.
    mutating func asked(from began: TimeInterval, to now: TimeInterval, least: TimeInterval = 0) {
        let took = max(0, now - began)
        freeAt = now + max(took / Self.share - took, least)
    }
}

/// Whose turn it is among features that share one app's budget. Two that ask at the same
/// pace, the second always just after the first, left the second without an answer for as
/// long as both were on: with speech history on, automatic descriptions looked while
/// VoiceOver was resting from it, every time.
struct AskTurns: Equatable {
    /// How long one that was refused is waited for.
    static let patience: TimeInterval = 1.5

    private var last: String?
    private var refused: [String: TimeInterval] = [:]

    /// Whether `asker` lets another go first: it was the last to ask, and another has been
    /// refused since.
    func givesWay(_ asker: String, now: TimeInterval) -> Bool {
        last == asker && refused.contains { $0.key != asker && now - $0.value <= Self.patience }
    }

    mutating func wasRefused(_ asker: String, now: TimeInterval) { refused[asker] = now }

    mutating func asked(_ asker: String) {
        last = asker
        refused[asker] = nil
    }
}

enum Sparing {
    private static let turns = OSAllocatedUnfairLock(initialState: [String: AskTurns]())
    private static let budgets = OSAllocatedUnfairLock(initialState: [String: AskBudget]())
    /// Rounds asked and rounds left unasked, since the app started.
    private static let counts = OSAllocatedUnfairLock(initialState: (asked: 0, rested: 0))

    /// The name an app's budget goes by.
    static func key(_ pid: pid_t) -> String { "pid \(pid)" }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Whether `target` may be asked now. For any thread.
    static func mayAsk(_ target: String) -> Bool {
        let now = now
        let free = budgets.withLock { $0[target]?.mayAsk(now: now) ?? true }
        if !free { counts.withLock { $0.rested += 1 } }
        return free
    }

    /// Notes a round of questions to `target` that began at `began` (by `clock`) and has
    /// just ended.
    static func asked(_ target: String, from began: TimeInterval, least: TimeInterval = 0) {
        let now = now
        budgets.withLock { budgets in
            // Apps that have quit, and rests long over, aren't kept.
            if budgets.count > 64 { budgets = budgets.filter { $0.value.freeAt > now } }
            var budget = budgets[target] ?? AskBudget()
            budget.asked(from: began, to: now, least: least)
            budgets[target] = budget
        }
        counts.withLock { $0.asked += 1 }
    }

    /// The clock `asked` counts from: read it before the first question of a round.
    static var clock: TimeInterval { now }

    /// Asks unless `target` is resting, and notes how long the asking took. True when the
    /// questions were asked. Those that ask one app all the time give their name (`asker`)
    /// and take turns.
    @discardableResult
    static func ask(_ target: String, as asker: String? = nil, least: TimeInterval = 0, _ questions: () -> Void) -> Bool {
        let began = now
        if let asker, turns.withLock({ $0[target]?.givesWay(asker, now: began) ?? false }) {
            counts.withLock { $0.rested += 1 }
            return false
        }
        guard mayAsk(target) else {
            if let asker { turns.withLock { $0[target, default: AskTurns()].wasRefused(asker, now: began) } }
            return false
        }
        if let asker { turns.withLock { $0[target, default: AskTurns()].asked(asker) } }
        questions()
        asked(target, from: began, least: least)
        return true
    }

    /// For the diagnostics report.
    static var summary: String {
        let counts = counts.withLock { $0 }
        return "\(counts.asked) rounds asked of other apps unasked, \(counts.rested) left unasked to spare them"
    }

    #if DEBUG
    /// For the tests: every budget afresh.
    static func forgetAll() {
        budgets.withLock { $0 = [:] }
        turns.withLock { $0 = [:] }
        counts.withLock { $0 = (0, 0) }
    }
    #endif
}
