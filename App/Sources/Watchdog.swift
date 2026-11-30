// Watchdog.swift — notices when the app has stopped working, and starts it again.
//
// A menu bar app that is stuck looks exactly like one that isn't running: no menu, no
// shortcuts, and for someone who can't see the menu bar, nothing to say what went wrong.
// It happened on the user's Mac: one audio thread got stuck running flat out for a day,
// the main thread waited behind it for good, and the app sat there, dead, using a whole
// processor core and keeping the Mac awake all night.
//
// Two things are watched, from a thread that has nothing to do with either:
//   * the main thread, which is asked every few seconds to answer; and
//   * the audio threads, which do a few thousandths of a second of work at a time, so one
//     that has been busy without a break for minutes is stuck.
// When one of them has plainly stopped, a new copy of the app is started and this one
// ends. The new copy says what happened.

import AppKit
import os

enum Watchdog {
    /// Seconds between looks.
    static let interval: TimeInterval = 5
    /// How long the main thread may go without answering while it is waiting on something.
    static let patience: TimeInterval = 45
    /// How long it may go without answering while it is hard at work (reading in a very long
    /// document, say). Work that long is slow, not stuck; work without end is stuck.
    static let workingPatience: TimeInterval = 300
    /// How long an audio thread may run flat out.
    static let busyPatience: TimeInterval = 300
    /// The audio threads are looked at once in this many looks.
    static let busyEvery = 6
    /// No second restart within this long, so something that sticks again at once can't
    /// turn into the app starting over and over.
    static let restartGap: TimeInterval = 600

    enum Reason: String {
        case mainThread = "main thread"
        case audioThread = "audio thread"
    }

    /// Counts the looks the main thread hasn't answered. Apart from the clock, for the tests.
    struct AnswerTracker {
        private(set) var unanswered = 0
        /// Of those, the looks at which it was waiting, not working.
        private(set) var waiting = 0

        /// One look: `answered` says whether the last question was answered, `working`
        /// whether the main thread spent most of the time since the last look computing.
        /// True when it has been silent and waiting for `patience` (it is stuck behind
        /// something, as it was the day the app went dead), or silent for `workingPatience`
        /// whatever it was doing. A main thread that is silent because it is busy with a
        /// long piece of real work is given that longer time, and not started again in the
        /// middle of it.
        mutating func look(answered: Bool, working: Bool = false, interval: TimeInterval, patience: TimeInterval,
                           workingPatience: TimeInterval = Watchdog.workingPatience) -> Bool {
            guard !answered else {
                unanswered = 0
                waiting = 0
                return false
            }
            unanswered += 1
            if !working { waiting += 1 }
            return TimeInterval(waiting) * interval >= patience || TimeInterval(unanswered) * interval >= workingPatience
        }
    }

    /// Follows how much processor time each audio thread uses. Apart from the clock and the
    /// threads themselves, for the tests.
    struct BusyTracker {
        private var last: [UInt64: TimeInterval] = [:]
        private var busySince: [UInt64: TimeInterval] = [:]
        private var lastLook: TimeInterval?

        /// One look: `times` is the processor time each thread has used so far, `now` the
        /// time the Mac has been awake. True when a thread has been busy nine tenths of the
        /// time or more, without a break, for `patience`.
        mutating func look(_ times: [UInt64: TimeInterval], now: TimeInterval, patience: TimeInterval) -> Bool {
            defer { last = times; lastLook = now }
            guard let lastLook, now > lastLook else { return false }
            let elapsed = now - lastLook
            var stuck = false
            var still: [UInt64: TimeInterval] = [:]
            for (thread, used) in times {
                guard let before = last[thread], (used - before) / elapsed >= 0.9 else { continue }
                let since = busySince[thread] ?? lastLook
                still[thread] = since
                if now - since >= patience { stuck = true }
            }
            busySince = still
            return stuck
        }
    }

    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.watchdog", qos: .utility)
    private static let answered = OSAllocatedUnfairLock(initialState: true)
    // Used on the queue only.
    nonisolated(unsafe) private static var timer: DispatchSourceTimer?
    nonisolated(unsafe) private static var answers = AnswerTracker()
    nonisolated(unsafe) private static var busy = BusyTracker()
    nonisolated(unsafe) private static var looks = 0
    nonisolated(unsafe) private static var restarting = false
    nonisolated(unsafe) private static var heldBack = false
    nonisolated(unsafe) private static var mainPatience = patience
    /// The main thread, and the processor time it had used at the last look.
    nonisolated(unsafe) private static var mainThread: thread_act_t?
    nonisolated(unsafe) private static var mainUsed: (time: TimeInterval, at: TimeInterval)?

    /// Starts watching. `patience` is shortened by the self-check. Call on the main thread.
    static func start(patience: TimeInterval = Watchdog.patience) {
        let main = Thread.isMainThread ? mach_thread_self() : nil
        queue.async {
            guard timer == nil else { return }
            mainThread = main
            mainPatience = patience
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
            source.setEventHandler { look() }
            source.resume()
            timer = source
        }
    }

    private static func look() {
        guard !restarting else { return }
        looks += 1
        // The question is asked again only once the last one was answered: a main thread
        // that comes back after a long wait answers once, not twenty times.
        let wasAnswered = answered.withLock { state -> Bool in
            let was = state
            state = false
            return was
        }
        // Asked through the main run loop, not the main queue: a menu or a dialog that is
        // open runs a loop of its own, which answers this but would not serve the main
        // queue, and an app with its menu open is not stuck (see MainRunLoop).
        if wasAnswered { MainRunLoop.perform { answered.withLock { $0 = true } } }
        if answers.look(answered: wasAnswered, working: mainIsWorking(), interval: interval, patience: mainPatience) {
            return restart(.mainThread)
        }
        if looks % busyEvery == 0, busy.look(audioThreadTimes(), now: awakeTime(), patience: busyPatience) {
            restart(.audioThread)
        }
    }

    /// Whether the main thread spent at least half the time since the last look computing.
    private static func mainIsWorking() -> Bool {
        guard let mainThread, let used = processorTime(of: mainThread) else { return false }
        let now = awakeTime()
        defer { mainUsed = (used, now) }
        guard let last = mainUsed, now > last.at else { return false }
        return isWorking(used: used - last.time, over: now - last.at)
    }

    /// Apart from the clock, for the tests.
    static func isWorking(used: TimeInterval, over elapsed: TimeInterval) -> Bool {
        elapsed > 0 && used / elapsed >= 0.5
    }

    /// Processor time a thread has used so far.
    static func processorTime(of thread: thread_act_t) -> TimeInterval? {
        var info = thread_basic_info()
        var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let got = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
            }
        }
        guard got == KERN_SUCCESS else { return nil }
        func seconds(_ time: time_value_t) -> TimeInterval { TimeInterval(time.seconds) + TimeInterval(time.microseconds) / 1_000_000 }
        return seconds(info.user_time) + seconds(info.system_time)
    }

    /// Seconds the Mac has been awake. Time asleep isn't counted, so a night with the lid
    /// closed never looks like a thread that was busy all night.
    static func awakeTime() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
    }

    /// Processor time used so far by each of the app's audio threads, by thread number.
    static func audioThreadTimes() -> [UInt64: TimeInterval] {
        var list: thread_act_array_t?
        var count = mach_msg_type_number_t(0)
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [:] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)),
                          vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride))
        }
        var times: [UInt64: TimeInterval] = [:]
        for index in 0..<Int(count) {
            let thread = list[index]
            defer { mach_port_deallocate(mach_task_self_, thread) }
            var info = thread_extended_info()
            var size = mach_msg_type_number_t(MemoryLayout<thread_extended_info>.size / MemoryLayout<natural_t>.size)
            let got = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                    thread_info(thread, thread_flavor_t(THREAD_EXTENDED_INFO), $0, &size)
                }
            }
            guard got == KERN_SUCCESS else { continue }
            let name = withUnsafeBytes(of: &info.pth_name) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard name.contains("audio.IOThread") else { continue }
            var identity = thread_identifier_info()
            var identitySize = mach_msg_type_number_t(MemoryLayout<thread_identifier_info>.size / MemoryLayout<natural_t>.size)
            let identified = withUnsafeMutablePointer(to: &identity) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(identitySize)) {
                    thread_info(thread, thread_flavor_t(THREAD_IDENTIFIER_INFO), $0, &identitySize)
                }
            }
            guard identified == KERN_SUCCESS else { continue }
            times[identity.thread_id] = TimeInterval(info.pth_user_time + info.pth_system_time) / 1_000_000_000
        }
        return times
    }

    // MARK: Starting again

    private static let restartedAtKey = "watchdogRestartedAt"
    private static let reasonKey = "watchdogReason"

    /// Whether a restart is allowed now: not if the last one was within `gap`.
    static func mayRestart(last: TimeInterval, now: TimeInterval, gap: TimeInterval = restartGap) -> Bool {
        now - last > gap || now < last
    }

    private static func restart(_ reason: Reason) {
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard mayRestart(last: defaults.double(forKey: restartedAtKey), now: now) else {
            if !heldBack { log("The app has stopped working again (\(reason.rawValue)), soon after starting again; leaving it be.") }
            heldBack = true
            return
        }
        restarting = true
        log("The app has stopped working (\(reason.rawValue)); starting it again.")
        defaults.set(now, forKey: restartedAtKey)
        defaults.set(reason.rawValue, forKey: reasonKey)
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error {
                // Better stuck than gone: with no new copy, this one stays.
                log("Could not start the app again: \(error.localizedDescription)")
                queue.async { restarting = false; heldBack = true }
                return
            }
            // Not a tidy quit: this copy is stuck, and a tidy quit would wait on what it's stuck on.
            _exit(1)
        }
        // If the Mac never says whether the new copy started, don't wait on that for good:
        // look again, and try again once the gap between restarts allows.
        queue.asyncAfter(deadline: .now() + restartWait) {
            guard restarting else { return }
            log("No word on starting the app again; watching it once more.")
            restarting = false
        }
    }

    /// How long to wait to hear whether the new copy started.
    static let restartWait: TimeInterval = 60

    /// When the watchdog last started the app again, for the diagnostics report.
    static var lastRestart: String {
        let at = UserDefaults.standard.double(forKey: restartedAtKey)
        guard at > 0 else { return "never" }
        return Date(timeIntervalSince1970: at).formatted(date: .abbreviated, time: .shortened)
    }

    /// At launch: if this copy was started by the last one's watchdog, says so, once.
    /// Call on the main thread.
    static func reportRestart() {
        let defaults = UserDefaults.standard
        guard let reason = defaults.string(forKey: reasonKey) else { return }
        defaults.removeObject(forKey: reasonKey)
        // An old note (the new copy never got as far as reading it) isn't news any more.
        guard Date().timeIntervalSince1970 - defaults.double(forKey: restartedAtKey) < 120 else { return }
        log("Started again by the watchdog: the last copy had stopped working (\(reason)).")
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            Announcer.say(String(localized: "VoiceOver Audio Split had stopped responding, so it has started itself again."))
        }
    }
}
