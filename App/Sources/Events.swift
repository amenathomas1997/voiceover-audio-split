// Events.swift — speaks things VoiceOver stays silent about, each one optional:
//   * a download finished (and a key to open the latest download)
//   * a sound device connected or disconnected (AirPods, headphones…)
//   * the network dropped or came back
//   * the battery is low, or charging started or stopped
//   * the screen locked
// Plus a talking clock that chimes and says the time on the hour, half hour or quarter hour.

import AppKit
import CoreAudio
import IOKit.ps
import Network

enum SystemEvents {
    private static var started = false
    private static var downloadsWatcher: DispatchSourceFileSystemObject?
    private static var knownDownloads = Set<String>()
    /// The files themselves, whatever they are called: a renamed one is not a new download.
    private static var knownFiles = Set<UInt64>()
    private static var knownMarks = Set<String>()
    private static var pendingDownloadsScan: DispatchWorkItem?
    private static var knownDevices = Set<String>()
    private static var pendingDevicesLook: DispatchWorkItem?
    private static let networkMonitor = NWPathMonitor()
    private static var networkOnline: Bool?
    private static var batteryState: (percent: Int, charging: Bool)?
    private static var clockTimer: Timer?

    /// The real ~/Downloads. Inside the sandbox the usual lookup returns a folder in the
    /// app's container, which only links to Downloads if the container was made after
    /// the Downloads permission was added; the permission covers the real folder.
    static var downloadsFolder: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Downloads", isDirectory: true)
    }

    static func start() {
        guard !started else { return }
        started = true
        watchDownloads()
        watchDevices()
        watchNetwork()
        watchBattery()
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { _ in
            if Preferences.shared.announceLock { Announcer.say(String(localized: "Screen locked")) }
        }
        updateClock()
    }

    // MARK: Downloads

    /// Files still being downloaded by Safari, Chrome and Firefox.
    static func isPartial(_ name: String) -> Bool {
        let lower = name.lowercased()
        return name.hasPrefix(".") || lower.hasSuffix(".download") || lower.hasSuffix(".crdownload")
            || lower.hasSuffix(".part") || lower.hasSuffix(".partial")
    }

    /// The finished files in Downloads. Only files not already known are looked at closely,
    /// so a big Downloads folder doesn't slow the app down after each download.
    private static func finishedDownloads(known: Set<String> = []) -> Set<String> {
        guard let folder = downloadsFolder,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        // Firefox makes an empty file with the final name beside "name.part" while downloading.
        let all = Set(names)
        return Set(names.filter { name in
            !isPartial(name) && !all.contains(name + ".part")
                && (known.contains(name)
                    || ((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? 1) != 0)
        })
    }

    /// The Downloads folder is read here, never on the main thread: at launch every file in
    /// it is looked at, and at login, with the disk busy and a folder of thousands, that held
    /// up the menu bar icon and the shortcuts. What is known about the folder is used on this
    /// queue only.
    private static let files = DispatchQueue(label: "VoiceOverAudioSplit.downloads", qos: .utility)

    /// The numbers macOS gives those files, which stay the same when a file is renamed.
    private static func fileNumbers(of names: Set<String>) -> Set<UInt64> {
        guard let folder = downloadsFolder else { return [] }
        return Set(names.compactMap { name in
            (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.systemFileNumber] as? NSNumber)?.uint64Value
        })
    }

    /// The mark macOS puts on a file that came from somewhere else, as browsers, Mail and
    /// AirDrop have it do; nil for one that was saved or moved there by hand. The same for
    /// two files that came with the same download: what is unpacked from a zip file is given
    /// the zip file's mark. (Its parts are flags, the time, the app and a number of its own.)
    static func downloadMark(of file: URL) -> String? {
        var bytes = [UInt8](repeating: 0, count: 1024)
        let count = getxattr(file.path, "com.apple.quarantine", &bytes, bytes.count, 0, XATTR_NOFOLLOW)
        guard count >= 0 else { return nil }
        let parts = String(decoding: bytes.prefix(count), as: UTF8.self).split(separator: ";", omittingEmptySubsequences: false)
        if parts.count > 3, !parts[3].isEmpty { return String(parts[3]) }
        return parts.dropFirst().joined(separator: ";")
    }

    private static func downloadMarks(of names: Set<String>) -> Set<String> {
        guard let folder = downloadsFolder else { return [] }
        return Set(names.compactMap { downloadMark(of: folder.appendingPathComponent($0)) })
    }

    /// Whether a file that is new in the folder is a new download: marked as one, and not
    /// with the mark of a download that was there before.
    static func isNewDownload(mark: String?, known: Set<String>) -> Bool { mark.map { !known.contains($0) } ?? false }

    private static func watchDownloads() {
        guard let folder = downloadsFolder else { return }
        files.async {
            knownDownloads = finishedDownloads()
            knownFiles = fileNumbers(of: knownDownloads)
            knownMarks = downloadMarks(of: knownDownloads)
            let descriptor = open(folder.path, O_EVTONLY)
            guard descriptor >= 0 else { return log("Can't watch the Downloads folder.") }
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: files)
            watcher.setEventHandler {
                // Browsers rename the partial file when the download completes; wait a moment for it.
                // A burst of changes makes one look, not one each.
                pendingDownloadsScan?.cancel()
                let scan = DispatchWorkItem {
                    let current = finishedDownloads(known: knownDownloads)
                    let added = current.subtracting(knownDownloads)
                    knownDownloads = current
                    let new = added.filter { name in
                        let file = folder.appendingPathComponent(name)
                        return !fileNumbers(of: [name]).isSubset(of: knownFiles) && isNewDownload(mark: downloadMark(of: file), known: knownMarks)
                    }
                    knownFiles.formUnion(fileNumbers(of: added))
                    knownMarks.formUnion(downloadMarks(of: added))
                    guard !new.isEmpty else { return }
                    DispatchQueue.main.async {
                        guard Preferences.shared.announceDownloads else { return }
                        Tones.play(.status)
                        Announcer.say(new.count == 1 ? String(localized: "Download finished: \(new.first!)") : String(localized: "\(new.count) downloads finished"))
                    }
                }
                pendingDownloadsScan = scan
                files.asyncAfter(deadline: .now() + 1, execute: scan)
            }
            watcher.setCancelHandler { close(descriptor) }
            watcher.resume()
            downloadsWatcher = watcher
        }
    }

    /// The most recently added finished file in Downloads.
    static func latestDownload() -> URL? {
        guard let folder = downloadsFolder else { return nil }
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return files.filter { !isPartial($0.lastPathComponent) }.max { a, b in
            func date(_ url: URL) -> Date {
                let values = try? url.resourceValues(forKeys: Set(keys))
                return values?.addedToDirectoryDate ?? values?.creationDate ?? .distantPast
            }
            return date(a) < date(b)
        }
    }

    static func openLatestDownload() {
        // Listing a folder is file work, and Downloads can be large or on a slow disk:
        // not on the main thread (CONTRIBUTING, rule 8).
        DispatchQueue.global(qos: .userInitiated).async {
            let file = latestDownload()
            DispatchQueue.main.async {
                guard let file else { return Announcer.say(String(localized: "No downloads found")) }
                Announcer.say(String(localized: "Opening \(file.lastPathComponent)"))
                NSWorkspace.shared.open(file)
            }
        }
    }

    // MARK: Devices

    /// The devices are read on the devices queue, never the main thread: a device that is
    /// slow to answer (a headset asleep, the Mac just woken) must not hold up the app.
    /// (Asking to be told of changes is itself a call to the sound system, so that is done
    /// on the devices queue as well.)
    private static func watchDevices() {
        AudioSystem.queue.async {
            knownDevices = Set(outputDevices().map(\.name))
            var addr = address(kAudioHardwarePropertyDevices)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, AudioSystem.queue) { _, _ in
                // Device lists change in bursts while a device connects: one look once they settle.
                pendingDevicesLook?.cancel()
                let look = DispatchWorkItem {
                    let current = Set(outputDevices().map(\.name))
                    let added = current.subtracting(knownDevices), removed = knownDevices.subtracting(current)
                    knownDevices = current
                    guard !added.isEmpty || !removed.isEmpty else { return }
                    DispatchQueue.main.async {
                        guard Preferences.shared.announceDevices else { return }
                        var said: [String] = []
                        if !added.isEmpty { said.append(String(localized: "\(ListFormatter.localizedString(byJoining: added.sorted())) connected")) }
                        if !removed.isEmpty { said.append(String(localized: "\(ListFormatter.localizedString(byJoining: removed.sorted())) disconnected")) }
                        if !said.isEmpty { Announcer.say(said.joined(separator: ". ")) }
                    }
                }
                pendingDevicesLook = look
                AudioSystem.queue.asyncAfter(deadline: .now() + 1, execute: look)
            }
        }
    }

    // MARK: Network

    private static func watchNetwork() {
        networkMonitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                defer { networkOnline = online }
                guard let previous = networkOnline, previous != online, Preferences.shared.announceNetwork else { return }
                Announcer.say(online ? String(localized: "Network connection back") : String(localized: "Network connection lost"))
            }
        }
        networkMonitor.start(queue: DispatchQueue(label: "VoiceOverAudioSplit.events-network"))
    }

    // MARK: Battery

    private static func watchBattery() {
        let source = IOPSNotificationCreateRunLoopSource({ _ in SystemEvents.batteryChanged() }, nil)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source.takeRetainedValue(), .defaultMode) }
        batteryState = readBattery()
    }

    private static func readBattery() -> (percent: Int, charging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return (current * 100 / maximum, description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    /// A full battery, or one that macOS holds at 80 percent, is on power and not charging.
    static func powerWords(percent: Int, onPower: Bool, charging: Bool) -> String {
        guard onPower else { return String(localized: "Not charging, \(percent) percent") }
        return charging ? String(localized: "Charging, \(percent) percent") : String(localized: "On power, \(percent) percent")
    }

    /// The low-battery levels that are announced.
    static let lowLevels = [20, 10, 5]

    private static func batteryChanged() {
        guard let now = readBattery() else { return }
        let before = batteryState
        batteryState = now
        guard Preferences.shared.announceBattery, let before else { return }
        if now.charging != before.charging {
            // macOS decides a moment after the plug goes in whether the battery is charged.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard let settled = batteryState, settled.charging == now.charging else { return }
                Announcer.say(powerWords(percent: settled.percent, onPower: settled.charging, charging: SystemStatus.isCharging))
            }
        } else if !now.charging, let level = lowLevels.last(where: { before.percent > $0 && now.percent <= $0 }) {
            Tones.play(.quieter)
            Announcer.say(String(localized: "Battery low: \(level) percent"))
        }
    }

    // MARK: Talking clock

    private static var clockObservers: [NSObjectProtocol] = []

    /// Schedules the next announcement on the chosen boundary (every 15, 30 or 60 minutes).
    static func updateClock(after earliest: Date = Date()) {
        // A timer set before the Mac slept fires late by as long as it slept, off the
        // boundary ("9:23"), and the real one is skipped: set it again on waking and when
        // the clock or time zone changes.
        if clockObservers.isEmpty {
            clockObservers = [
                NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in updateClock() },
                NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { _ in updateClock() },
                NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in updateClock() },
            ]
        }
        clockTimer?.invalidate()
        clockTimer = nil
        let interval = Preferences.shared.clockInterval
        guard interval > 0, let next = nextClockTime(after: earliest, every: interval) else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { _ in
            // Only on time: a timer that fired late anyway (the Mac was busy waking) says nothing.
            let now = Date(), onTime = abs(now.timeIntervalSince(next)) < 90
            if onTime {
                Tones.play(.preset)
                // The time it was set for: a few thousandths of a second early, the clock on
                // the Mac still says 9:59, and ten o'clock would be said right after it.
                Announcer.say(DateFormatter.localizedString(from: max(now, next), dateStyle: .none, timeStyle: .short))
            }
            updateClock(after: onTime ? max(now, next) : now)
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    /// The next time on an exact boundary of `minutes`, for example 10:30 for every 30 minutes.
    static func nextClockTime(after date: Date, every minutes: Int, calendar: Calendar = .current) -> Date? {
        // The start of this exact hour: also right in the hour that repeats when the clocks go back.
        guard let hourStart = calendar.dateInterval(of: .hour, for: date)?.start else { return nil }
        let minute = Int(date.timeIntervalSince(hourStart) / 60)
        let nextMinute = (minute / minutes + 1) * minutes
        guard let next = calendar.date(byAdding: .minute, value: nextMinute, to: hourStart), next > date else { return nil }
        return next
    }
}
