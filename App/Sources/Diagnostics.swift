// Diagnostics.swift — help for fixing problems:
//   * Diagnostics report: the app's recent log, version, Mac details and
//     settings in one text file the user can attach to a bug report. Saved only
//     where the user chooses; never sent automatically. The API key is never included.
//   * Performance: how much processor time and memory the app is using now and
//     on average since it started, to check it's light enough to leave on all day.

import AppKit
import os
import OSLog

enum Diagnostics {
    static func report(log: String? = nil) -> String {
        let settings = (try? SettingsTransfer.exportData(forReport: true)).flatMap { String(data: $0, encoding: .utf8) } ?? "unavailable"
        return """
        VoiceOver Audio Split diagnostics report
        Created: \(Date().formatted(date: .abbreviated, time: .standard))

        \(BugReport.details)
        \(Performance.summary())
        Audio capture running: \(Mixer.sources.isEmpty ? "no" : "yes, \(Mixer.sources.count) sources")
        Sound through the app: \(Splitter.timingSummary)
        Keyboard shortcuts allowed: \(Hotkeys.isTrusted ? "yes" : "no")
        Another app holds secure keyboard entry: \(Hotkeys.secureTypingSummary)
        Other apps' controls can be read: \(!Edition.readsOtherApps ? "no, this copy is signed without it (App Store)" : AX.reach == .refused ? "no, macOS refuses it" : AX.reach.rawValue)
        Announcements to VoiceOver: \(Announcer.voiceOverSummary)
        Progress and indentation tones: \(FrontAppEvents.summary)
        Questions to other apps: \(Sparing.summary)
        Voice commands' microphone, last fifty seconds: \(Preferences.shared.voiceCommand ? VoiceCommand.heardSummary : "voice commands are off")
        Slow calls made on the main thread: \(MainThreadRule.summary)
        Questions about its own windows answered off the main thread: \(ScreenPlace.answeredHereCount == 0 ? "none" : "\(ScreenPlace.answeredHereCount)")
        Started again by its watchdog: \(Watchdog.lastRestart)
        A lot of processor for a long time: \(Performance.highUseSummary)
        Menu bar icon on screen: \(Thread.isMainThread ? ((NSApp.delegate as? AppDelegate)?.statusItemIsVisible == true ? "yes" : "no: the menu bar is full, or hidden") : "unknown")

        Recent log (last hour):
        \(log ?? recentLog())

        From the copy of the app that its watchdog last started again (kept for a week):
        \(previousCopy.withLock { $0 })

        Settings (no API key, and nothing about you: no hearing profile, sites, apps, labels, markers or scripts):
        \(settings)
        """
    }

    // MARK: What a copy that was started again leaves behind

    /// The log is read from this process alone, so after the watchdog started the app
    /// again a report showed "Started again by the watchdog" and none of the lines that
    /// could say why. The copy that is about to be replaced writes its last minutes here.
    static var lastWordsFile: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("last-restart-log.txt")
    }

    static func lastWords(reason: String, at date: Date, slowCalls: String, log: String) -> String {
        [
            "Started again at \(date.formatted(date: .abbreviated, time: .standard)): \(reason)",
            "Slow calls made on the main thread: \(slowCalls)",
            "Its last ten minutes:",
            log,
        ].joined(separator: "\n")
    }

    /// Called by the watchdog, off the main thread, just before it starts the app again.
    static func leaveLastWords(reason: String) {
        let text = lastWords(reason: reason, at: Date(), slowCalls: MainThreadRule.summary, log: recentLog(seconds: 600, lines: 200))
        try? FileManager.default.createDirectory(at: lastWordsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: lastWordsFile, atomically: true, encoding: .utf8)
    }

    /// What the earlier copy left, read once as the app starts.
    private static let previousCopy = OSAllocatedUnfairLock(initialState: "(none)")

    /// What to show of a file left at `written`: its text for a week, nothing after.
    static func previous(text: String?, written: Date?, now: Date = Date()) -> String {
        guard let text, !text.isEmpty, let written, now.timeIntervalSince(written) < 7 * 86_400 else { return "(none)" }
        return text
    }

    /// Reads what the earlier copy left. Off the main thread, as the app starts.
    static func readLastWords() {
        DispatchQueue.global(qos: .utility).async {
            let values = try? lastWordsFile.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let text = (values?.fileSize ?? 0) < 200_000 ? try? String(contentsOf: lastWordsFile, encoding: .utf8) : nil
            let shown = previous(text: text, written: values?.contentModificationDate)
            previousCopy.withLock { $0 = shown }
        }
    }

    /// This app's own log entries from the last hour.
    private static func recentLog(seconds: TimeInterval = 3600, lines count: Int = 400) -> String {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return "unavailable" }
        let start = store.position(date: Date().addingTimeInterval(-seconds))
        let entries = (try? store.getEntries(at: start, matching: NSPredicate(
            format: "subsystem == %@", "com.fullcircleat.VoiceOverAudioSplit"))) ?? AnySequence([])
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.map {
            "\($0.date.formatted(date: .omitted, time: .standard)) \($0.composedMessage)"
        }
        return lines.isEmpty ? "(no entries)" : lines.suffix(count).joined(separator: "\n")
    }

    @MainActor
    static func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = String(localized: "VoiceOver Audio Split diagnostics.txt")
        panel.allowedContentTypes = [.plainText]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Announcer.say(String(localized: "Saving"))
        // Reading the log can take a moment: not on the main thread.
        Task.detached(priority: .userInitiated) {
            let log = recentLog()
            await MainActor.run {
                do {
                    try report(log: log).write(to: url, atomically: true, encoding: .utf8)
                    Announcer.say(String(localized: "Diagnostics saved. Attach \(url.lastPathComponent) to your bug report."))
                } catch {
                    Announcer.say(String(localized: "Couldn't save the diagnostics report"))
                }
            }
        }
    }
}

enum Performance {
    private static let launch = Date()

    /// Call as the app starts. (The time above is only set when first looked at: without
    /// this, the first report divided all the work since launch by one second.)
    static func noteLaunch() { _ = launch }

    /// Total processor time this app has used, in seconds.
    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Memory in use, in megabytes (the same "memory footprint" Activity Monitor shows).
    static func memoryMegabytes() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    /// Average share of one processor core since launch, as a percentage.
    static func averagePercent() -> Double {
        let elapsed = max(Date().timeIntervalSince(launch), 1)
        return cpuSeconds() / elapsed * 100
    }

    static func summary() -> String {
        String(format: "Processor: %.1f%% of one core on average since launch. Memory: %.0f MB.",
               averagePercent(), memoryMegabytes())
    }

    private static let highUse = OSAllocatedUnfairLock(initialState: (times: 0, percent: 0, at: Date.distantPast))

    /// Called by the watchdog when the app has used a lot of processor for ten minutes.
    static func noteHighUse(percent: Int) {
        highUse.withLock { $0 = ($0.times + 1, percent, Date()) }
    }

    /// For the diagnostics report: when the app last used a lot of processor for long.
    static var highUseSummary: String {
        let last = highUse.withLock { $0 }
        guard last.times > 0 else { return "never since it started" }
        return "\(last.percent)% of one core over ten minutes, last at \(last.at.formatted(date: .omitted, time: .shortened)) (\(last.times) \(last.times == 1 ? "time" : "times") since it started; the log names the busiest threads)"
    }

    /// Measures the next two seconds as well, then speaks the result.
    static func announce() {
        let startCPU = cpuSeconds()
        Announcer.say(String(localized: "Measuring for two seconds"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let now = (cpuSeconds() - startCPU) / 2 * 100
            let audio = Mixer.sources.isEmpty ? String(localized: "Audio capture is off.") : String(localized: "Audio capture is on.")
            let average = String(format: "%.1f", averagePercent())
            Announcer.say(String(localized: "Using \(Int(now.rounded())) percent of one processor core now, \(average) percent on average since it started, and \(Int(memoryMegabytes().rounded())) megabytes of memory. \(audio)"))
        }
    }
}
