// Updater.swift — Check for Updates: asks GitHub for the newest release of the app,
// and if it's newer than this copy, downloads its installer, checks that it arrived
// whole and is signed with our Developer ID and notarized, and opens it in Apple's Installer.
// Nothing is installed without the user choosing to. Only in the installer build from
// build.sh: copies from TestFlight or the App Store are updated there instead. Only GitHub is contacted, and nothing about
// the user is sent.

import AppKit
import CryptoKit

enum UpdateCheck {
    static let latestURL = URL(string: "https://api.github.com/repos/amenathomas1997/voiceover-audio-split/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/amenathomas1997/voiceover-audio-split/releases")!
    /// The installer's name in every release.
    static let assetName = "VoiceOver-Audio-Split.pkg"

    struct Release: Equatable {
        /// "1.1", from the tag "v1.1".
        let version: String
        /// The build number, from a "Build 202610241900" line in the notes, if there is one.
        let build: String?
        let notes: String
        let installer: URL
        let size: Int
        /// The installer's SHA-256, as GitHub publishes it, if it does.
        let sha256: String?
    }

    /// The release described by GitHub's "latest release" answer, if it has the installer.
    static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == assetName }),
              let link = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
              // Only this project's own release downloads on GitHub, whatever the answer says.
              link.scheme == "https", link.host() == "github.com",
              link.path().hasPrefix("/amenathomas1997/voiceover-audio-split/releases/download/") else { return nil }
        let notes = json["body"] as? String ?? ""
        let digest = (asset["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)).lowercased() : nil }
        let tagged = version(fromTag: tag)
        return Release(version: tagged.version, build: build(in: notes) ?? tagged.build, notes: notes, installer: link,
                       size: asset["size"] as? Int ?? 0, sha256: digest)
    }

    /// A release's tag as its version. A version published a second time is tagged
    /// "v1.4.7-build202612071632": the version is what comes before the dash (the whole tag
    /// used to be read out in the offer), and the number after it is the build.
    static func version(fromTag tag: String) -> (version: String, build: String?) {
        let bare = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard let dash = bare.firstIndex(of: "-") else { return (bare, nil) }
        let digits = bare[bare.index(after: dash)...].drop { !$0.isNumber }.prefix { $0.isNumber }
        return (String(bare[..<dash]), digits.count >= 6 ? String(digits) : nil)
    }

    static func build(in notes: String) -> String? {
        guard let range = notes.range(of: #"Build (\d{6,})"#, options: .regularExpression) else { return nil }
        return String(notes[range].dropFirst("Build ".count))
    }

    /// Newer if its version is higher, or the same version with a higher build number.
    static func isNewer(_ release: Release, thanVersion version: String, build: String) -> Bool {
        let theirs = numbers(release.version), ours = numbers(version)
        for index in 0..<max(theirs.count, ours.count) {
            let a = index < theirs.count ? theirs[index] : 0, b = index < ours.count ? ours[index] : 0
            if a != b { return a > b }
        }
        guard let newBuild = release.build.flatMap({ Int($0) }), let ourBuild = Int(build) else { return false }
        return newBuild > ourBuild
    }

    /// How long "Later" puts updates off. The offer comes unasked and takes the front, and
    /// up to 1.4.8 it was back the next day, every day.
    static let laterLasts: TimeInterval = 7 * 24 * 3600

    /// Whether "Later" was chosen less than a week ago. Only offers made unasked are put
    /// off: Check for Updates always answers. (A time still to come is from a clock that
    /// was wrong, and puts nothing off.)
    static func isPutOff(at later: TimeInterval, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        now >= later && now - later < laterLasts
    }

    private static func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    /// The release notes as plain text to read in a dialog: no Markdown marks, links as their words.
    static func plain(_ notes: String) -> String {
        var text = notes.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?m)^#+\s*"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 900 ? String(trimmed.prefix(900)) + "…" : trimmed
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The team that signs the installer: only its Developer ID Installer is trusted.
    static let teamID = "9G2D7CDZ5D"

    /// Whether pkgutil's report says the package is signed for distribution with our own
    /// Developer ID Installer certificate, through Apple's chain, and notarized by Apple.
    /// The checksum only proves the file arrived whole; this proves who made it.
    static func isTrusted(signatureReport report: String) -> Bool {
        let lines = report.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.contains("Status: signed by a developer certificate issued by Apple for distribution"),
              lines.contains("Notarization: trusted by the Apple notary service"),
              let signer = lines.first(where: { $0.hasPrefix("1. ") }) else { return false }
        return signer.hasPrefix("1. Developer ID Installer: ") && signer.hasSuffix("(\(teamID))")
            && lines.contains("2. Developer ID Certification Authority") && lines.contains("3. Apple Root CA")
    }

    /// The installer's own package, as build.sh names it.
    static let packageID = "com.fullcircleat.VoiceOverAudioSplit.pkg"

    /// The version a package says it installs ("1.2.202611031940": the version, then the
    /// build), from the Distribution file inside it.
    static func packageVersion(inDistribution xml: String) -> String? {
        let pattern = #"<pkg-ref\s[^>]*id="\#(packageID)"[^>]*\sversion="([0-9][0-9.]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let range = Range(match.range(at: 1), in: xml) else { return nil }
        return String(xml[range])
    }

    /// Whether a package carrying `packageVersion` is newer than this copy. A signature
    /// proves who made an installer, not which one it is: an old, genuinely signed installer
    /// put under a new release would otherwise install over a newer app.
    static func isNewer(packageVersion: String, thanVersion version: String, build: String) -> Bool {
        var parts = packageVersion.split(separator: ".").map(String.init)
        // The last part is the build number when it's long enough to be one.
        let packageBuild = (parts.last?.count ?? 0) >= 6 ? parts.removeLast() : nil
        let release = Release(version: parts.joined(separator: "."), build: packageBuild, notes: "",
                              installer: releasesPage, size: 0, sha256: nil)
        return isNewer(release, thanVersion: version, build: build)
    }

    /// The version inside a downloaded package, or nil if it can't be read. Read straight
    /// from the package file: only the small text file that describes it, not its payload.
    static func packageVersion(of package: URL) -> String? {
        guard let data = Xar.file(named: "Distribution", in: package),
              let xml = String(data: data, encoding: .utf8) else { return nil }
        return packageVersion(inDistribution: xml)
    }

    /// pkgutil's signature report for a package, or nil if it isn't signed or can't be checked.
    static func signatureReport(of package: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        process.arguments = ["--check-signature", package.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    /// Installed from TestFlight or the App Store, which bring their own updates. Only the
    /// installer that build.sh makes (built with DIRECT_DOWNLOAD) can update itself: App Store
    /// and TestFlight builds never download or install code (App Store guideline 2.5.2).
    static var isStoreCopy: Bool {
        #if DIRECT_DOWNLOAD
        Bundle.main.appStoreReceiptURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        #else
        true
        #endif
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    static var buildNumber: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}

@MainActor
final class Updater {
    static let shared = Updater()

    private(set) var busy = false
    /// The offer of an update is on screen, waiting for an answer.
    private var offering = false
    private var timer: Timer?

    /// Checks once a day while automatic checks are on, starting soon after launch, but not
    /// for a week after "Later".
    func startAutomaticChecks() {
        guard !UpdateCheck.isStoreCopy else { return }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.checkIfDue() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.checkIfDue() }
    }

    private func checkIfDue() {
        let preferences = Preferences.shared
        guard preferences.checkForUpdates, preferences.finishedSetup, !UpdateCheck.isPutOff(at: preferences.updateLater),
              Date().timeIntervalSince1970 - preferences.lastUpdateCheck > 20 * 3600 else { return }
        check(userInitiated: false)
    }

    /// Asks GitHub for the newest release. Automatic checks stay quiet unless there's an update.
    func check(userInitiated: Bool) {
        guard !busy else {
            if userInitiated {
                Announcer.say(offering ? String(localized: "An update is waiting for your answer, in a window of this app.")
                                       : String(localized: "Already checking for updates"))
                if offering { NSApp.activate() }
            }
            return
        }
        guard !UpdateCheck.isStoreCopy else {
            if userInitiated { Announcer.say(String(localized: "This copy was installed from TestFlight or the App Store, which bring its updates.")) }
            return
        }
        busy = true
        if userInitiated {
            Tones.play(.status)
            Announcer.say(String(localized: "Checking for updates"))
        }
        Task {
            let release = await newerRelease(userInitiated: userInitiated)
            // A version the user chose to skip isn't offered again automatically.
            guard let release, userInitiated || Preferences.shared.skippedUpdate != release.version + (release.build ?? "") else {
                busy = false
                return
            }
            // The offer is a dialog that stays up until it's answered: see MainRunLoop. Busy
            // until then: another check opened a second offer on top of the first.
            offering = true
            MainRunLoop.perform {
                MainActor.assumeIsolated {
                    self.offer(release, userInitiated: userInitiated)
                }
            }
        }
    }

    /// The newest release, if it's newer than this copy; says why not when asked by the user.
    private func newerRelease(userInitiated: Bool) async -> UpdateCheck.Release? {
        var request = URLRequest(url: UpdateCheck.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("VoiceOverAudioSplit/\(UpdateCheck.version)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await Net.data(for: request) else {
            log("Update check failed: no response.")
            if userInitiated { Announcer.say(String(localized: "Couldn't check for updates. Check your internet connection, and try again later.")) }
            return nil
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let release = UpdateCheck.parse(data) else {
            log("Update check failed: status \(status).")
            if userInitiated {
                switch status {
                case 403, 429: Announcer.say(String(localized: "GitHub is busy. Try checking for updates again in an hour."))
                case 404: Announcer.say(String(localized: "The download page wasn't found. The latest version is at the VoiceOver Audio Split website."))
                case 200: Announcer.say(String(localized: "The latest release has no installer yet. Try again later."))
                default: Announcer.say(String(localized: "Couldn't check for updates. Check your internet connection, and try again later."))
                }
            }
            return nil
        }
        Preferences.shared.lastUpdateCheck = Date().timeIntervalSince1970
        guard UpdateCheck.isNewer(release, thanVersion: UpdateCheck.version, build: UpdateCheck.buildNumber) else {
            if userInitiated { Announcer.say(String(localized: "You have the latest version, \(UpdateCheck.version).")) }
            return nil
        }
        log("Update available: \(release.version) \(release.build ?? "").")
        return release
    }

    private func offer(_ release: UpdateCheck.Release, userInitiated: Bool) {
        Tones.play(.status)
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "VoiceOver Audio Split \(release.version) is available")
        let notes = UpdateCheck.plain(release.notes)
        alert.informativeText = String(localized: "You have version \(UpdateCheck.version). Install the update now? The app closes while it installs and opens again afterwards.")
            + (notes.isEmpty ? "" : "\n\n" + notes)
        alert.addButton(withTitle: String(localized: "Download and Install"))
        alert.addButton(withTitle: String(localized: "Later"))
        // Escape is "Later", asked for or not: without it the only key that answered was Return.
        alert.buttons[1].keyEquivalent = "\u{1b}"
        if !userInitiated {
            alert.addButton(withTitle: String(localized: "Skip This Version"))
            // Offered unasked, it can open in the middle of typing, and Return would start
            // the download: no button answers Return.
            alert.buttons[0].keyEquivalent = ""
        }
        let answer = alert.runModal()
        busy = false
        offering = false
        switch answer {
        case .alertFirstButtonReturn: install(release)
        case .alertSecondButtonReturn: Preferences.shared.updateLater = Date().timeIntervalSince1970
        case .alertThirdButtonReturn: Preferences.shared.skippedUpdate = release.version + (release.build ?? "")
        default: break
        }
    }

    private func install(_ release: UpdateCheck.Release) {
        busy = true
        Announcer.say(String(localized: "Downloading the update"))
        Task {
            defer { busy = false }
            do {
                let (download, response) = try await Net.session.download(from: release.installer)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let arrived = (try? download.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard arrived <= Net.installerLimit else {
                    try? FileManager.default.removeItem(at: download)
                    throw URLError(.dataLengthExceedsMaximum)
                }
                // In the app's own temporary folder; the Installer can read it from there.
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Update", isDirectory: true)
                try? FileManager.default.removeItem(at: folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let installer = folder.appendingPathComponent("VoiceOver Audio Split \(release.version).pkg")
                try FileManager.default.moveItem(at: download, to: installer)
                // It must arrive whole: the size, and the checksum when GitHub gives one.
                let size = (try? FileManager.default.attributesOfItem(atPath: installer.path)[.size] as? Int) ?? 0
                let hash = try await Task.detached { try UpdateCheck.sha256(of: installer) }.value
                guard release.size == 0 || size == release.size, release.sha256 == nil || hash == release.sha256 else {
                    try? FileManager.default.removeItem(at: folder)
                    log("Update download didn't match its checksum.")
                    return Announcer.say(String(localized: "The update didn't download correctly, so nothing was installed. Try again later."))
                }
                // And it must come from us: our Developer ID, notarized by Apple.
                let report = await Task.detached { UpdateCheck.signatureReport(of: installer) }.value
                guard let report, UpdateCheck.isTrusted(signatureReport: report) else {
                    try? FileManager.default.removeItem(at: folder)
                    log("Update isn't signed by our Developer ID or isn't notarized; not opened.")
                    return Announcer.say(String(localized: "The update isn't signed by Full Circle AT and notarized by Apple, so it wasn't installed."))
                }
                // And it must be newer than this copy: a signature proves who made an
                // installer, not which one it is. A version that can't be read isn't taken on
                // trust; the download page is opened instead, to install it by hand.
                guard let inside = await Task.detached(operation: { UpdateCheck.packageVersion(of: installer) }).value else {
                    try? FileManager.default.removeItem(at: folder)
                    log("Update's installer version couldn't be read; not opened.")
                    Announcer.say(String(localized: "The update's version couldn't be checked, so it wasn't installed. Opening the download page instead."))
                    NSWorkspace.shared.open(UpdateCheck.releasesPage)
                    return
                }
                guard UpdateCheck.isNewer(packageVersion: inside, thanVersion: UpdateCheck.version, build: UpdateCheck.buildNumber) else {
                    try? FileManager.default.removeItem(at: folder)
                    log("Update's installer is version \(inside), not newer than this copy; not opened.")
                    return Announcer.say(String(localized: "The download isn't newer than the version you have, so it wasn't installed."))
                }
                log("Update downloaded and verified (installer version \(inside)); opening the installer.")
                Tones.play(.device)
                Announcer.say(String(localized: "Opening the installer. Follow its steps; VoiceOver Audio Split closes while it installs and opens again afterwards."))
                let installerApp = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
                NSWorkspace.shared.open([installer], withApplicationAt: installerApp, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    guard error != nil else { return }
                    DispatchQueue.main.async {
                        log("Couldn't open the installer.")
                        Announcer.say(String(localized: "The installer couldn't be opened. Opening the download page instead."))
                        NSWorkspace.shared.open(UpdateCheck.releasesPage)
                    }
                }
            } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
                log("Update download failed: disk full.")
                Announcer.say(String(localized: "There isn't enough space on the disk to download the update."))
            } catch {
                log("Update download failed: \(type(of: error)).")
                Announcer.say(String(localized: "The update couldn't be downloaded. Check your internet connection, and try again later."))
            }
        }
    }
}
