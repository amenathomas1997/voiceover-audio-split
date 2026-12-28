// ThreadRules.swift — the rule the app once froze for breaking.
//
// The main thread carries the menu, every window and the answers to the keyboard
// shortcuts. It must never wait for something that can take seconds: the sound system
// (slow while a wireless headset sleeps or the Mac wakes, and once stuck for good),
// another app's answer to AppleScript, or a walk through another app's controls. Those
// all have queues of their own.
//
// The slow calls check in here. One made on the main thread is noted, in the log and in
// the diagnostics report, so a slip is found in testing or from a user's report instead
// of on the day the sound system is slow to answer.

import Foundation
import os

enum MainThreadRule {
    private static let seen = OSAllocatedUnfairLock(initialState: [String: Int]())

    /// What has broken the rule since launch, and how many times.
    static var broken: [String: Int] { seen.withLock { $0 } }

    /// One line for the diagnostics report.
    static var summary: String {
        let broken = broken
        guard !broken.isEmpty else { return "none" }
        return broken.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
    }

    /// Forgets what was noted (for the tests).
    static func forget() { seen.withLock { $0 = [:] } }

    /// Call at the top of anything that can wait on the sound system or on another app.
    /// Costs nothing off the main thread.
    @inline(__always)
    static func check(_ what: StaticString) {
        guard pthread_main_np() != 0 else { return }
        note("\(what)")
    }

    private static func note(_ what: String) {
        let first = seen.withLock { counts -> Bool in
            counts[what, default: 0] += 1
            return counts[what] == 1
        }
        guard first else { return }
        #if DEBUG
        // Who asked: the frames above this one and its caller.
        let from = Thread.callStackSymbols.dropFirst(2).prefix(6)
            .map { $0.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).last.map(String.init) ?? $0 }
            .joined(separator: " < ")
        logger.fault("On the main thread: \(what, privacy: .public), from \(from, privacy: .public)")
        #else
        logger.fault("On the main thread: \(what, privacy: .public)")
        #endif
    }
}

/// Work for the main thread that must not wait behind a menu or a dialog.
///
/// `DispatchQueue.main.async` hands a job to the main queue, which does one job at a time.
/// A job that opens a menu, an alert or a save panel doesn't finish until that is closed:
/// it runs a loop of its own in the meantime, and that loop serves the screen and the
/// keyboard but not the main queue. So for as long as a menu opened with the shortcut
/// stayed open, every other main-queue job in the app waited, the watchdog's question
/// among them, and after 45 seconds the watchdog took the app for stuck and started it
/// again under the user's hands.
///
/// A job given to the main run loop instead is run by whichever loop the main thread is in,
/// the menu's or dialog's own included. Commands (which may open a menu or a dialog) and
/// the questions that must always be answered (the watchdog's, a key's) go this way.
enum MainRunLoop {
    /// Runs `work` on the main thread soon. From any thread.
    static func perform(_ work: @escaping () -> Void) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(main)
    }

    /// The same, after a wait.
    static func perform(after seconds: TimeInterval, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { perform(work) }
    }
}

/// A limit on how long an answer is waited for.
enum TimeLimit {
    struct Passed: Error {}

    /// The result of `work`, or `Passed` thrown once `seconds` have gone by. The work is
    /// cancelled then but not waited for, so work that takes no notice of being cancelled
    /// can't hold its caller. (A task group would wait for it.)
    ///
    /// When the caller itself is cancelled, the work is cancelled with it and the caller
    /// goes on at once. (It used not to be: the model on this Mac went on describing a
    /// picture the cursor had left, and the next one waited behind it, up to a second.)
    static func wait<T: Sendable>(seconds: TimeInterval, for work: @escaping @Sendable () async throws -> T) async throws -> T {
        let answered = OSAllocatedUnfairLock(initialState: false)
        // What to do when the caller is cancelled, once there is something to do.
        let stop = OSAllocatedUnfairLock<(cancelled: Bool, act: (@Sendable () -> Void)?)>(initialState: (false, nil))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
                let finish: @Sendable (Result<T, Error>) -> Void = { result in
                    let first = answered.withLock { was -> Bool in
                        defer { was = true }
                        return !was
                    }
                    if first { continuation.resume(with: result) }
                }
                let task = Task {
                    do {
                        finish(.success(try await work()))
                    } catch {
                        finish(.failure(error))
                    }
                }
                let clock = Task {
                    do { try await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000)) } catch { return }
                    task.cancel()
                    finish(.failure(Passed()))
                }
                let act: @Sendable () -> Void = {
                    task.cancel()
                    clock.cancel()
                    finish(.failure(CancellationError()))
                }
                let already = stop.withLock { state -> Bool in
                    state.act = act
                    return state.cancelled
                }
                if already { act() }
            }
        } onCancel: {
            stop.withLock { state -> (@Sendable () -> Void)? in
                state.cancelled = true
                return state.act
            }?()
        }
    }
}
