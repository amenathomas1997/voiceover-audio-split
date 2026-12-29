// ScreenRecorder.swift — a one-key screen recorder, for demos and for showing how to do
// something with VoiceOver: start, and later stop, with the same command. It records the
// main screen with the Mac's sound (VoiceOver included) and, if chosen, your microphone,
// into a movie in Movies, VoiceOver Audio Split Recordings. No window to open, nothing to
// set up. Recording uses screen recording permission (macOS 15 or later), and the
// microphone's if it's included. Nothing is sent anywhere.

import AppKit
import ScreenCaptureKit

@MainActor
final class ScreenRecorder: ObservableObject {
    static let shared = ScreenRecorder()

    @Published private(set) var isRecording = false
    private var session: AnyObject?
    private var starting = false
    private var stopping = false

    // A recording that was forgotten had no end: it went on until the disk was full.
    private var watch: Timer?
    private var began = Date()
    private var reminded = 0
    private var sleepObserver: NSObjectProtocol?
    /// With less free space than this on the disk, the recording is stopped and saved.
    nonisolated static let lowDisk: Int64 = 2_000_000_000
    /// A reminder that the recording is still going is spoken this often.
    nonisolated static let remindEvery: TimeInterval = 3600

    enum Look: Equatable {
        case nothing
        case remind(minutes: Int)
        case stopForDisk
    }

    /// What a look at a running recording calls for. Apart from the clock and the disk,
    /// for the tests. `free` is nil when the disk didn't say.
    nonisolated static func look(free: Int64?, elapsed: TimeInterval, reminded: Int) -> Look {
        if let free, free < lowDisk { return .stopForDisk }
        let due = Int(elapsed / remindEvery)
        return due > reminded ? .remind(minutes: due * Int(remindEvery / 60)) : .nothing
    }

    private func startWatching() {
        began = Date()
        reminded = 0
        watch = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            // The disk is asked off the main thread.
            DispatchQueue.global(qos: .utility).async {
                let free = (try? Self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                    .volumeAvailableCapacityForImportantUsage
                DispatchQueue.main.async { MainActor.assumeIsolated { ScreenRecorder.shared.looked(free: free) } }
            }
        }
        // The movie is finished before the Mac sleeps: left open, it may not play.
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ScreenRecorder.shared.stop(saying: String(localized: "The Mac is going to sleep, so the recording is being stopped."))
            }
        }
    }

    private func stopWatching() {
        watch?.invalidate()
        watch = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
    }

    private func looked(free: Int64?) {
        guard isRecording, !stopping else { return }
        switch Self.look(free: free, elapsed: Date().timeIntervalSince(began), reminded: reminded) {
        case .nothing:
            break
        case .remind(let minutes):
            reminded = minutes / Int(Self.remindEvery / 60)
            Tones.play(.status)
            Announcer.say(String(localized: "Still recording: \(minutes) minutes so far. Use the same command again to stop."))
        case .stopForDisk:
            log("Screen recording: the disk is nearly full; stopping.")
            stop(saying: String(localized: "The disk is nearly full, so the recording is being stopped."))
        }
    }

    /// Movies, VoiceOver Audio Split Recordings, in the user's real home folder (the
    /// app's own container has a Movies folder of its own, which nobody would find).
    nonisolated static var folder: URL {
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("VoiceOver Audio Split Recordings", isDirectory: true)
    }

    /// "Recording 2026-10-28 at 09.15.32.mov".
    nonisolated static func fileName(at date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Recording \(format.string(from: date)).mov"
    }

    func toggle() { isRecording ? stop() : start() }

    func start() {
        guard !isRecording, !starting else { return }
        guard #available(macOS 15.0, *) else {
            return Announcer.say(String(localized: "Recording the screen needs macOS 15 or later."))
        }
        starting = true
        Task {
            defer { starting = false }
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                let url = Self.folder.appendingPathComponent(Self.fileName(at: Date()))
                let microphone = Preferences.shared.recordMicrophone
                let recording = try await RecordingSession.start(to: url, microphone: microphone) { saved in
                    Task { @MainActor in ScreenRecorder.shared.finished(saved) }
                }
                session = recording
                isRecording = true
                startWatching()
                log("Screen recording started.")
                Tones.play(.status)
                // Said each time, so a recording never includes your voice (or leaves it out) by surprise.
                Announcer.say(microphone ? String(localized: "Recording, with your microphone. Use the same command again to stop.")
                                         : String(localized: "Recording, without your microphone. Use the same command again to stop."))
            } catch let failure as RecordingFailure {
                log("Screen recording couldn't start: \(failure.message)")
                Announcer.say(failure.message)
            } catch {
                log("Screen recording couldn't start: \(error.localizedDescription)")
                Announcer.say(String(localized: "Recording couldn't start. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording, then try again."))
            }
        }
    }

    func stop(saying message: String = String(localized: "Stopping the recording.")) {
        guard isRecording else { return }
        // Pressing the key again while the movie is being finished mustn't stop it twice:
        // the second stop would fail, and report a good recording as a bad one.
        guard !stopping else { return Announcer.say(String(localized: "Still saving the recording.")) }
        stopping = true
        stopWatching()
        Announcer.say(message)
        if #available(macOS 15.0, *), let recording = session as? RecordingSession {
            Task { await recording.stop() }
        }
    }

    /// Quitting while recording: finish the movie first (up to a few seconds), or the
    /// file is left unplayable.
    func stopForQuit() {
        guard isRecording, #available(macOS 15.0, *), let recording = session as? RecordingSession else { return }
        let done = DispatchSemaphore(value: 0)
        // Stopped a moment ago: a second stop fails, which counted as the end, and the app
        // quit while the movie was still being closed.
        let alreadyStopping = stopping
        Task.detached {
            if alreadyStopping { await recording.finished() } else { await recording.stop() }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 4)
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.folder)
    }

    private func finished(_ saved: Result<URL, Error>) {
        session = nil
        isRecording = false
        stopping = false
        stopWatching()
        switch saved {
        case .success(let url):
            log("Screen recording saved.")
            Tones.play(.device)
            Announcer.say(String(localized: "Recording saved as \(url.deletingPathExtension().lastPathComponent), in Movies, VoiceOver Audio Split Recordings."))
        case .failure(let error):
            log("Screen recording failed: \(error.localizedDescription)")
            Announcer.say(String(localized: "The recording stopped with a problem, and may not have been saved."))
        }
    }
}

struct RecordingFailure: Error { let message: String }

@available(macOS 15.0, *)
private final class RecordingSession: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private let url: URL
    private let done: (Result<URL, Error>) -> Void
    private var reported = false

    private init(url: URL, done: @escaping (Result<URL, Error>) -> Void) {
        self.url = url
        self.done = done
    }

    static func start(to url: URL, microphone: Bool, done: @escaping (Result<URL, Error>) -> Void) async throws -> RecordingSession {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw RecordingFailure(message: String(localized: "Recording the screen needs permission. Allow VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording."))
        }
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw RecordingFailure(message: String(localized: "No screen found."))
        }
        let scale = await MainActor.run {
            NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID }?
                .backingScaleFactor ?? 2
        }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(CGFloat(display.width) * scale)
        configuration.height = Int(CGFloat(display.height) * scale)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.showsCursor = true
        configuration.capturesAudio = true
        configuration.sampleRate = 48000
        configuration.channelCount = 2
        configuration.captureMicrophone = microphone
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let recordingConfiguration = SCRecordingOutputConfiguration()
        recordingConfiguration.outputURL = url
        recordingConfiguration.outputFileType = .mov
        recordingConfiguration.videoCodecType = .h264

        // The session is the stream's and the output's delegate, and keeps both alive.
        let session = RecordingSession(url: url, done: done)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: session)
        let output = SCRecordingOutput(configuration: recordingConfiguration, delegate: session)
        session.stream = stream
        session.output = output
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        return session
    }

    func stop() async {
        do {
            try await stream?.stopCapture()
        } catch {
            report(.failure(error))
        }
        // Wait for the file to be finished, so a caller that's about to quit can.
        await finished()
        // Ten seconds on and still no word either way: say so rather than wait for good.
        // Left at that, the recorder stayed "still saving" until the app was restarted.
        if !reported { report(.failure(RecordingFailure(message: "the recording was not finished in time"))) }
    }

    /// Returns once the file is finished or has failed, or after ten seconds.
    func finished() async {
        for _ in 0..<200 where !reported { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func report(_ result: Result<URL, Error>) {
        guard !reported else { return }
        reported = true
        done(result)
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { report(.success(url)) }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) { report(.failure(error)) }
    func stream(_ stream: SCStream, didStopWithError error: any Error) { report(.failure(error)) }
}
