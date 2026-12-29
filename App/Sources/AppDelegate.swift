// AppDelegate.swift — VoiceOver Audio Split runs as a menu bar app with no
// Dock icon. Its menu (VoiceOver: VO-M twice for menu extras) mirrors the
// keyboard shortcuts and opens the Settings and Setup Guide windows.

import AppKit
import CoreAudio
import os
import Speech
import SwiftUI
import UserNotifications
import WebKit

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    #if DEBUG
    /// For the Keep Audio Awake self-check: how many audio threads the watchdog could see.
    nonisolated(unsafe) static var audioThreadsWhileAwake = 0
    #endif
    private var statusItem: NSStatusItem!
    /// Said once per launch when the menu bar has no room for the icon.
    private var saidIconHidden = false
    private let controller = Controller.shared
    private let preferences = Preferences.shared
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var historyWindow: NSWindow?
    private var assistantWindow: NSWindow?
    private var researchWindow: NSWindow?
    private var docReaderWindow: NSWindow?
    private var scanWindow: NSWindow?
    private var audioHubWindow: NSWindow?
    private var compareWindow: NSWindow?
    private var textCheckerWindow: NSWindow?
    private var commandsWindow: NSWindow?
    private var bugReportWindow: NSWindow?
    private var paletteWindow: NSWindow?
    private var tutorialWindow: NSWindow?
    private var translateWindow: NSWindow?
    private var labelWindow: NSWindow?
    private var doItWindow: NSWindow?
    private var documentCheckWindow: NSWindow?
    private var brailleWindow: NSWindow?
    private var hearingWindow: NSWindow?
    private var remindersWindow: NSWindow?
    private var clipboardWindow: NSWindow?
    private var switcherWindow: NSWindow?
    private var objectFinderWindow: NSWindow?
    private var resourceWindow: NSWindow?
    private var screenOCRWindow: NSWindow?
    private var practiceWindow: NSWindow?
    private var typingWindow: NSWindow?
    private var lessonsWindow: NSWindow?

    static func main() {
        #if DEBUG
        if !UnderTests.isOn { UnderTests.putSettingsBackAtStart() }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    /// A menu-bar app shows no menu bar, but Command C, V, X, A and Z in text fields
    /// still need an Edit menu to reach them.
    private static func editMenu() -> NSMenu {
        let main = NSMenu()
        let edit = NSMenu(title: String(localized: "Edit"))
        let items: [(String, Selector, String, NSEvent.ModifierFlags)] = [
            (String(localized: "Undo"), Selector(("undo:")), "z", .command),
            (String(localized: "Redo"), Selector(("redo:")), "z", [.command, .shift]),
            (String(localized: "Cut"), #selector(NSText.cut(_:)), "x", .command),
            (String(localized: "Copy"), #selector(NSText.copy(_:)), "c", .command),
            (String(localized: "Paste"), #selector(NSText.paste(_:)), "v", .command),
            (String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a", .command),
        ]
        for (title, action, key, modifiers) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            edit.addItem(item)
        }
        let editItem = NSMenuItem(title: edit.title, action: nil, keyEquivalent: "")
        editItem.submenu = edit
        // Command W closes and Command M minimizes any of the app's windows, as everywhere else.
        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(NSMenuItem(title: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        window.addItem(NSMenuItem(title: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        let windowItem = NSMenuItem(title: window.title, action: nil, keyEquivalent: "")
        windowItem.submenu = window
        main.addItem(NSMenuItem()) // The app menu's place.
        main.addItem(editItem)
        main.addItem(windowItem)
        return main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Under unit tests the app only hosts the test bundle: no menu, audio or shortcuts.
        if UnderTests.isOn { return }
        #if DEBUG
        if CommandLine.arguments.contains("--check-online") { return checkOnline() }
        // Draws some of the app's own windows to picture files, for the App Store page.
        // Each window draws itself, so nothing else on the screen is captured.
        // Run with: open -n <app> --args --screenshots
        if CommandLine.arguments.contains("--screenshots") {
            Task { @MainActor in
                // Beside the screen recordings, in Movies: a folder the app may write to and other tools may read.
                let folder = ScreenRecorder.folder.appendingPathComponent("App Store Screenshots", isDirectory: true)
                try? FileManager.default.removeItem(at: folder)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                DocReaderModel.shared.load("""
                Welcome to Doc Reader

                Doc Reader shows any document in large print, in the colors you find easiest to read, and highlights each word as it is spoken.

                Open a text, Word or PDF file, a web page you saved, or whatever is on the clipboard. Space starts and stops reading. The arrow keys move by paragraph.
                """)
                let shots: [(String, () -> NSWindow?)] = [
                    ("settings", { self.showSettings(); return self.settingsWindow }),
                    ("doc-reader", { self.showDocReader(); return self.docReaderWindow }),
                    ("audio-hub", { self.showAudioHub(); return self.audioHubWindow }),
                    ("palette", { self.showPalette(); return self.paletteWindow }),
                    ("commands", { self.showVoiceOverCommands(); return self.commandsWindow }),
                    ("hearing", { self.showHearingProfile(); return self.hearingWindow }),
                ]
                for (name, open) in shots {
                    guard let window = open() else {
                        log("Check: screenshot \(name): no window")
                        continue
                    }
                    window.appearance = NSAppearance(named: .aqua)
                    // Wide enough for the Doc Reader's buttons to show their names in full.
                    if window === self.docReaderWindow { window.setContentSize(NSSize(width: 1100, height: 640)) }
                    try? await Task.sleep(for: .seconds(2))
                    guard let frame = window.contentView?.superview ?? window.contentView,
                          let image = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
                    frame.cacheDisplay(in: frame.bounds, to: image)
                    try? image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
                    log("Check: screenshot \(name) = \(image.pixelsWide) by \(image.pixelsHigh)")
                    window.close()
                }
                log("Check: screenshots in \(folder.path)")
                NSApp.terminate(nil)
            }
            return
        }
        // A window of this app's own whose sixty labels report a change a hundred times a
        // second, none of them a progress bar, as Mail's message list does. Logs how many
        // notifications came, how few questions were asked about them, and that the window's
        // app was left alone. The window takes no keyboard and nothing is played or said.
        // Run with: open -g -n <app> --args --check-chatty
        if CommandLine.arguments.contains("--check-chatty") {
            let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 420, height: 260),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Chatty check"
            var fields: [NSTextField] = []
            for index in 0..<60 {
                let field = NSTextField(labelWithString: "\(index)")
                field.frame = NSRect(x: 10 + (index % 10) * 40, y: 10 + (index / 10) * 40, width: 36, height: 20)
                window.contentView?.addSubview(field)
                fields.append(field)
            }
            window.orderFront(nil)
            FrontAppEvents.checkPID = getpid()
            let saved = preferences.progressTones
            preferences.progressTones = true
            FrontAppEvents.update()
            // Listening is set up; with the setting off again, nothing is played.
            preferences.progressTones = false
            log("Check: chatty listening, accessibility allowed = \(Hotkeys.isTrusted)")
            var sent = 0
            let timer = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
                let field = fields[sent % fields.count]
                field.stringValue = "\(sent)"
                NSAccessibility.post(element: field, notification: .valueChanged)
                sent += 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [preferences] in
                timer.invalidate()
                log("Check: chatty sent \(sent) changes; tones: \(FrontAppEvents.summary); all: \(Sparing.summary)")
                preferences.progressTones = saved
                NSApp.terminate(nil)
            }
            return
        }
        // Progress bar tones and indentation tones, tried on a window of this app's own: a
        // progress bar that fills and a text view whose cursor moves down indented lines.
        // Logs what was heard through the accessibility interface. No tones are played.
        if CommandLine.arguments.contains("--check-awareness") {
            let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 420, height: 260),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Awareness check"
            let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 220, width: 380, height: 20))
            bar.isIndeterminate = false
            bar.minValue = 0
            bar.maxValue = 100
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x: 20, y: 20, width: 380, height: 180)
            let text = scroll.documentView as! NSTextView
            let lines = ["func a() {", "    let x = 1", "        if x > 0 {", "\t\t\treturn", "", "    }", "}"]
            text.string = lines.joined(separator: "\n")
            window.contentView?.addSubview(bar)
            window.contentView?.addSubview(scroll)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(text)
            let heard = OSAllocatedUnfairLock(initialState: [String]())
            FrontAppEvents.onCheck = { event in heard.withLock { $0.append(event) } }
            FrontAppEvents.checkPID = getpid()
            let saved = (preferences.progressTones, preferences.indentTones)
            preferences.progressTones = true
            preferences.indentTones = true
            FrontAppEvents.update()
            // Listening is set up; with the settings off again, nothing is played.
            preferences.progressTones = false
            preferences.indentTones = false
            log("Check: awareness listening, accessibility allowed = \(Hotkeys.isTrusted)")
            for step in 1...10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(step) * 0.2) { bar.doubleValue = Double(step * 10) }
            }
            var offset = 0
            for (index, line) in lines.enumerated() {
                let location = offset
                DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(index) * 0.3) {
                    text.setSelectedRange(NSRange(location: location, length: 0))
                }
                offset += (line as NSString).length + 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.5) { [preferences] in
                let events = heard.withLock { $0 }
                log("Check: awareness heard \(events.count) events: \(events.joined(separator: "; "))")
                (preferences.progressTones, preferences.indentTones) = saved
                NSApp.terminate(nil)
            }
            return
        }
        // Watching a window, tried quietly on whatever window is in front: takes its picture,
        // then the same window again by its ID, and logs line counts and timings. No text
        // is logged and nothing is said.
        if CommandLine.arguments.contains("--check-screen-watch") {
            Task { @MainActor in
                do {
                    let began = Date()
                    let first = try await ScreenPicture.frontWindowCapture()
                    let pictured = Date()
                    let before = await Task.detached { ScreenOCRLayout.recognize(first.image).map(\.text) }.value
                    log("Check: screen watch first look: \(before.count) lines, window ID known = \(first.windowID != nil), picture \(Int(pictured.timeIntervalSince(began) * 1000)) ms, reading \(Int(Date().timeIntervalSince(pictured) * 1000)) ms")
                    try await Task.sleep(for: .seconds(2))
                    let again = Date()
                    let second = try await first.windowID.asyncMap { try await ScreenPicture.windowCapture($0) } ?? nil
                    let after = await Task.detached { second.map { ScreenOCRLayout.recognize($0.image).map(\.text) } ?? [] }.value
                    log("Check: screen watch second look by ID: found = \(second != nil), \(after.count) lines, \(ScreenWatchLogic.newLines(before: before, now: after).count) new, \(Int(Date().timeIntervalSince(again) * 1000)) ms")
                    // Straight away again: an unchanged window should give no new lines.
                    let third = try await first.windowID.asyncMap { try await ScreenPicture.windowCapture($0) } ?? nil
                    let last = await Task.detached { third.map { ScreenOCRLayout.recognize($0.image).map(\.text) } ?? [] }.value
                    log("Check: screen watch third look, at once: \(last.count) lines, \(ScreenWatchLogic.newLines(before: after, now: last).count) new")
                    let gone = try await ScreenPicture.windowCapture(4_000_000_000)
                    log("Check: screen watch, a window that isn't there: found = \(gone != nil)")
                } catch let failure as ScreenPicture.Failure {
                    log("Check: screen watch failed: \(failure.message)")
                } catch {
                    log("Check: screen watch failed: \(error)")
                }
                NSApp.terminate(nil)
            }
            return
        }
        // Starts a made-as-it-plays tone that is silent (the light detector, audio mouse,
        // object finder and listening test all play through the same player): logs whether
        // the sound engine started, how long that took, and that sound was being made.
        if CommandLine.arguments.contains("--check-tone") {
            let tone = LiveTone("check")
            let began = Date()
            nonisolated(unsafe) var frames = 0
            tone.start(channels: 2, render: { _, _, count, buffers in
                frames += Int(count)
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
                return noErr
            }, done: { playing in
                log("Check: tone playing = \(playing), after \(Int(Date().timeIntervalSince(began) * 1000)) ms")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    log("Check: tone frames made in two seconds = \(frames)")
                    tone.stop()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
                }
            })
            log("Check: tone start returned after \(Int(Date().timeIntervalSince(began) * 1000)) ms")
            DispatchQueue.main.asyncAfter(deadline: .now() + 40) {
                log("Check: tone still not started after 40 seconds")
                NSApp.terminate(nil)
            }
            return
        }
        // Says nothing aloud: logs when the VoiceOver that is running was started, as the app
        // can tell from inside its sandbox, and whether it takes that for a start made while
        // the screen was locked. Run with: open -g -n <app> --args --check-voiceover-start
        if CommandLine.arguments.contains("--check-voiceover-start") {
            DispatchQueue.global(qos: .userInitiated).async {
                let started = Announcer.voiceOverStarted()
                log("Check: VoiceOver started = \(started?.formatted(date: .omitted, time: .standard) ?? "can't tell"), own start = \(Announcer.startDate(of: getpid())?.formatted(date: .omitted, time: .standard) ?? "can't tell"), started while locked (as this run saw) = \(Announcer.voiceOverStartedWhileLocked)")
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        // Builds the split for a few seconds with everything turned down to nothing: logs
        // that starting didn't hold up the main thread, that sound passed through, and that
        // stopping put things back. Run with: open -g -n <app> --args --check-split
        // Add --built-in to build it on the Mac's own speakers (silently) instead of the
        // current output, for when that one is asleep.
        if CommandLine.arguments.contains("--check-split") {
            Mixer.state = Mixer.State(quietAll: true, speechMuted: true)
            if CommandLine.arguments.contains("--built-in") {
                Splitter.checkOutput = outputDevices().first {
                    readValue($0.id, kAudioDevicePropertyTransportType, default: UInt32(0)) == kAudioDeviceTransportTypeBuiltIn
                }?.id
                log("Check: split on the built-in output = \(Splitter.checkOutput != nil)")
            }
            let splitter = Splitter(configuration: SplitConfiguration(speechDeviceUID: nil, callMode: .split,
                                                                      callAppPrefixes: [], appRuleIDs: []))
            let began = Date()
            splitter.start()
            log("Check: split start returned after \(Int(Date().timeIntervalSince(began) * 1000)) ms")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                let before = Splitter.renders
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    log("Check: split sources = \(Mixer.sources.count), sound passing = \(Splitter.renders != before), rate = \(Int(Mixer.sampleRate)), stereo pair = \(Mixer.mainStereo.left) and \(Mixer.mainStereo.right)")
                    log("Check: split timing = \(Splitter.timing().summary)")
                    let stopping = Date()
                    splitter.stopAndWait(seconds: 3)
                    log("Check: split stopped after \(Int(Date().timeIntervalSince(stopping) * 1000)) ms")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        log("Check: after stopping, sources = \(Mixer.sources.count)")
                        NSApp.terminate(nil)
                    }
                }
            }
            return
        }
        // Posts a notification filed quietly, then an ordinary one, and logs whether each put
        // a banner on the screen (a banner is what VoiceOver reads aloud).
        if CommandLine.arguments.contains("--check-quiet-notification") {
            Task { @MainActor in
                func banners() -> [String] {
                    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                    return windows.filter { ($0[kCGWindowOwnerName as String] as? String)?.contains("Notification") == true }
                        .map { window in
                            let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
                            return "\(bounds["Width"] ?? 0)x\(bounds["Height"] ?? 0)"
                        }
                }
                let center = UNUserNotificationCenter.current()
                let settings = await center.notificationSettings()
                log("Check: notifications authorized = \(settings.authorizationStatus.rawValue), alert style = \(settings.alertStyle.rawValue)")
                var posted: [String] = []
                for (name, level) in [("quiet", UNNotificationInterruptionLevel.passive), ("ordinary", .active)] {
                    let before = banners()
                    let content = UNMutableNotificationContent()
                    content.title = "Check"
                    content.body = "\(name) notification"
                    content.interruptionLevel = level
                    let id = UUID().uuidString
                    posted.append(id)
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                    var seen = Set<String>()
                    for _ in 0..<16 {
                        try? await Task.sleep(for: .milliseconds(250))
                        seen.formUnion(banners())
                    }
                    log("Check: \(name) notification: windows before \(before), seen after \(seen.sorted())")
                    try? await Task.sleep(for: .seconds(6))
                }
                let delivered = await center.deliveredNotifications().filter { posted.contains($0.request.identifier) }.count
                log("Check: \(delivered) of 2 are in Notification Center")
                center.removeDeliveredNotifications(withIdentifiers: posted)
                NSApp.terminate(nil)
            }
            return
        }
        // The AI on this Mac: a question, a picture, and Do It for Me's control choice.
        if CommandLine.arguments.contains("--check-ai") {
            Task { @MainActor in
                log("Check: on-device AI available = \(OnDeviceAI.isAvailable), sees images = \(OnDeviceAI.canSeeImages), used = \(AI.usesOnDevice)")
                let question = try? await Claude.send([["role": "user", "content": "How do I open the rotor with VoiceOver?"]])
                log("Check: AI answer = \(question?.text.prefix(200) ?? "failed")")
                let image = NSImage(size: NSSize(width: 600, height: 300), flipped: false) { rect in
                    NSColor.systemYellow.setFill(); rect.fill()
                    ("EXIT" as NSString).draw(at: NSPoint(x: 200, y: 100), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 96)])
                    return true
                }
                if let png = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]) {
                    let picture = try? await Claude.send([["role": "user", "content": [
                        ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": png.base64EncodedString()]],
                        ["type": "text", "text": "Describe this."]]]])
                    log("Check: AI picture = \(picture?.text.prefix(200) ?? "failed")")
                }
                // As an automatic description says it: the large sign is read out, the small
                // print must not be made up.
                PictureWords.reader.prepare()
                for size in [96.0, 7.0, 96.0] {
                    let sign = NSImage(size: NSSize(width: 176, height: 132), flipped: false) { rect in
                        NSColor.white.setFill(); rect.fill()
                        ("WET PAINT" as NSString).draw(in: rect.insetBy(dx: 12, dy: 12), withAttributes: [.font: NSFont.boldSystemFont(ofSize: size / 4)])
                        return true
                    }
                    guard let picture = sign.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                    let began = Date(), words = try? await AutoDescribe.words(for: picture)
                    log("Check: automatic description, letters of \(Int(size)) in \(picture.width) by \(picture.height) pixels, \(String(format: "%.1f", Date().timeIntervalSince(began))) s = \(words?.text ?? "failed")\(words?.isComplete == false ? " (without its writing)" : "")")
                }
                // The longer description and questions about it, of a sign that can be read
                // and of one that can't: nothing on the small one may be told.
                for size in [40.0, 5.0] {
                    let sign = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
                        NSColor.systemYellow.setFill(); rect.fill()
                        ("Opens Friday\nat 7:45" as NSString).draw(in: rect.insetBy(dx: 16, dy: 16), withAttributes: [.font: NSFont.boldSystemFont(ofSize: size)])
                        return true
                    }
                    guard let png = sign.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]) else { continue }
                    var talk: [[String: Any]] = []
                    for question in ["Describe this. It is what my VoiceOver cursor is on.", "When does it open?", "What color is it?", "Tell me more."] {
                        let text: [String: Any] = ["type": "text", "text": question]
                        let image: [String: Any] = ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": png.base64EncodedString()]]
                        talk.append(["role": "user", "content": talk.isEmpty ? [image, text] : [text]])
                        let began = Date(), reply = try? await PictureTalk.send(talk, about: .underCursor)
                        log("Check: letters of \(Int(size)), \(question) \(String(format: "%.1f", Date().timeIntervalSince(began))) s = \(reply?.text ?? "failed")")
                        talk.append(["role": "assistant", "content": reply?.content ?? []])
                    }
                }
                let choice = try? await Claude.send([["role": "user", "content": "Request: the search field\n\nControls:\n[0] button: Back\n[1] search field: Search\n[2] link: Help"]],
                                                    system: DoItModel.system)
                log("Check: AI control choice = \(choice?.text.prefix(200) ?? "failed")")
                NSApp.terminate(nil)
            }
            return
        }
        // The resource monitor: logs every part, as spoken.
        if CommandLine.arguments.contains("--check-resources") {
            SystemStatus.start()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                log("Check: resources summary = \(await ResourceMonitor.summary())")
                for detail in ResourceMonitor.Detail.allCases {
                    log("Check: resources \(detail.title) = \(await ResourceMonitor.detail(detail))")
                }
                NSApp.terminate(nil)
            }
            return
        }
        // Screen OCR of the front window: logs the lines found and where the first one is.
        if CommandLine.arguments.contains("--check-screen-ocr") {
            Task { @MainActor in
                do {
                    let capture = try await ScreenPicture.frontWindowCapture()
                    let lines = ScreenOCRLayout.recognize(capture.image)
                    log("Check: screen OCR frame = \(capture.frame), \(lines.count) lines, picture \(capture.image.width) x \(capture.image.height), see-through margin (left, right, top, bottom) = \(Self.margins(of: capture.image))")
                    for line in lines.prefix(12) {
                        log("Check: screen OCR line \(line.id) at \(ScreenOCRLayout.screenRect(line.box, in: capture.frame)): \(line.text) [\(line.words.count) words]")
                    }
                } catch {
                    log("Check: screen OCR failed: \(error)")
                }
                NSApp.terminate(nil)
            }
            return
        }
        // Records the screen for a few seconds: logs where it was saved.
        if CommandLine.arguments.contains("--check-recording") {
            Task { @MainActor in
                ScreenRecorder.shared.start()
                try? await Task.sleep(for: .seconds(5))
                log("Check: recording = \(ScreenRecorder.shared.isRecording)")
                ScreenRecorder.shared.stop()
                try? await Task.sleep(for: .seconds(3))
                let files = (try? FileManager.default.contentsOfDirectory(at: ScreenRecorder.folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
                let newest = files.max { $0.lastPathComponent < $1.lastPathComponent }
                let size = (try? newest?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                log("Check: recording saved = \(newest?.lastPathComponent ?? "none"), \(size) bytes")
                NSApp.terminate(nil)
            }
            return
        }
        // Opens the microphone as voice commands do, for a few seconds, saying nothing.
        // Read beside the system's Bluetooth log (bluetoothd's "coexChanged" lines: hfp is
        // call mode), it shows whether Bluetooth headphones were put into call mode, which
        // cuts their sound. With --ask it first asks for the microphone, where that has
        // never been answered; otherwise it never puts a question on a busy screen.
        if CommandLine.arguments.contains("--check-microphone") {
            func run() {
                guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                    log("Check: microphone: not allowed for this copy (status \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)), so nothing was opened")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
                    return
                }
                // With --wired it opens the first USB microphone instead (a headset's on its
                // USB receiver); with --long it listens for twelve seconds, time to say a sentence.
                let seconds: TimeInterval = CommandLine.arguments.contains("--long") ? 12 : 4
                let wired = CommandLine.arguments.contains("--wired")
                guard CommandLine.arguments.contains("--cue") else {
                    return VoiceCommand.checkOpening(seconds: seconds, wired: wired) { NSApp.terminate(nil) }
                }
                // With --cue the Mac's own voice says when to speak and when the check is
                // over, for whoever runs it without looking at a clock. (The Mac's own
                // voice, not VoiceOver: this copy has no permission to ask VoiceOver, and
                // must not put that question on the screen.) The microphone is opened once
                // the cue has been said, so the cue is not what gets measured.
                let cue = "Microphone check, \(wired ? "the headset's microphone" : "the Mac's own microphone"). "
                    + "Say: Audio Split, what time is it. Keep saying it until you hear: done."
                Announcer.sayWithSystemVoice(cue)
                DispatchQueue.main.asyncAfter(deadline: .now() + Announcer.speakingSeconds(cue) + 1) {
                    VoiceCommand.checkOpening(seconds: seconds, wired: wired) {
                        Announcer.sayWithSystemVoice("Done.")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { NSApp.terminate(nil) }
                    }
                }
            }
            if CommandLine.arguments.contains("--ask"), AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { run() } }
            } else {
                run()
            }
            return
        }
        // Starts voice commands as at launch with them on: logs whether listening started.
        if CommandLine.arguments.contains("--check-voice") {
            AudioSystem.queue.async {
                log("Check: speech recognition allowed = \(SFSpeechRecognizer.authorizationStatus() == .authorized), microphone allowed = \(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized), built-in microphone = \(VoiceCommand.builtInMicrophone() != nil)")
            }
            // Only where both are already allowed: this check must never put a permission
            // question on the screen of someone who is busy with something else.
            guard SFSpeechRecognizer.authorizationStatus() == .authorized,
                  AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                log("Check: voice commands: not allowed for this copy yet, so nothing was tried")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
                return
            }
            VoiceCommand.shared.update(enabled: true)
            // The microphone opens off the main thread, so listening begins a moment later.
            for seconds in [2.0, 6, 20] {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                    log("Check: voice commands listening = \(VoiceCommand.shared.isListening), after \(Int(seconds)) seconds")
                    guard seconds == 20 else { return }
                    VoiceCommand.shared.update(enabled: false)
                    NSApp.terminate(nil)
                }
            }
            return
        }
        // Changes a sound setting and does nothing: logs that it asked, then went back.
        if CommandLine.arguments.contains("--check-sound-safety") {
            SoundSafety.seconds = 5
            let preferences = Preferences.shared
            preferences.confirmSoundChanges = true
            let before = preferences.oneEar
            // With --in-background, as when the change is made with a key from another app:
            // this app steps back first, and the question mustn't take the keyboard.
            let wait = CommandLine.arguments.contains("--in-background") ? 2.0 : 0
            if wait > 0 { NSApp.deactivate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                log("Check: app active before the change = \(NSApp.isActive)")
                preferences.oneEar = before == .left ? .right : .left
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 2.5) {
                let window = NSApp.windows.contains { $0.title == String(localized: "Keep This Sound Setting?") && $0.isVisible }
                let key = NSApp.keyWindow?.title == String(localized: "Keep This Sound Setting?")
                let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
                log("Check: sound safety asking = \(SoundSafety.shared.isWaiting), window shown = \(window), app active = \(NSApp.isActive), window has the keyboard = \(key), shortcut answers = \(Hotkeys.answer != nil), app in front = \(front == "VoiceOver Audio Split" ? "this one" : "another")")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 9) {
                log("Check: sound safety went back = \(preferences.oneEar == before), still waiting = \(SoundSafety.shared.isWaiting)")
                NSApp.terminate(nil)
            }
            return
        }
        // The keyboard listener keeps answering while the main thread is busy. Sends key
        // presses of its own, marked so that the listener takes them and no app ever sees
        // them: first with the main thread free, then with it held for three seconds. Logs
        // how long each took to arrive. Needs Accessibility permission for this copy.
        if CommandLine.arguments.contains("--check-keys") {
            Hotkeys.start()
            DispatchQueue.global(qos: .userInitiated).async {
                var waited = 0.0
                while !Hotkeys.isListening && waited < 8 {
                    Thread.sleep(forTimeInterval: 0.25)
                    waited += 0.25
                }
                guard Hotkeys.isListening else {
                    log("Check: keys: no listener after \(Int(waited)) seconds (this copy needs Accessibility permission)")
                    return DispatchQueue.main.async { NSApp.terminate(nil) }
                }
                let seen = DispatchSemaphore(value: 0)
                let onKeyThread = OSAllocatedUnfairLock(initialState: true)
                Hotkeys.checkSeen = { there in
                    if !there { onKeyThread.withLock { $0 = false } }
                    seen.signal()
                }
                // F20: a key nothing uses, in case the listener didn't take it after all.
                func press() -> String {
                    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0x5A, keyDown: true),
                          let up = CGEvent(keyboardEventSource: nil, virtualKey: 0x5A, keyDown: false) else { return "no event" }
                    down.setIntegerValueField(.eventSourceUserData, value: Hotkeys.checkMark)
                    up.setIntegerValueField(.eventSourceUserData, value: Hotkeys.checkMark)
                    let sent = DispatchTime.now()
                    down.post(tap: .cghidEventTap)
                    let arrived = seen.wait(timeout: .now() + 4) == .success
                    let took = Double(DispatchTime.now().uptimeNanoseconds - sent.uptimeNanoseconds) / 1_000_000
                    up.post(tap: .cghidEventTap)
                    Thread.sleep(forTimeInterval: 0.15)
                    return arrived ? String(format: "%.1f", took) : "lost"
                }
                Thread.sleep(forTimeInterval: 0.5)
                let free = (0..<5).map { _ in press() }
                DispatchQueue.main.async {
                    log("Check: keys: holding the main thread for three seconds")
                    Thread.sleep(forTimeInterval: 3)
                }
                Thread.sleep(forTimeInterval: 0.4)
                let held = (0..<5).map { _ in press() }
                log("Check: keys: milliseconds to arrive, main thread free = \(free.joined(separator: ", ")); main thread held = \(held.joined(separator: ", ")); on the key thread = \(onKeyThread.withLock { $0 })")
                // A lesson or the typing trainer is asked about a key on the main thread, and
                // can take it. With the main thread held, the key goes on after a quarter of
                // a second and the observer is never asked about it. (These presses are not
                // marked, so they go the way real keys do.)
                let asked = OSAllocatedUnfairLock(initialState: (count: 0, onMain: true))
                DispatchQueue.main.sync {
                    Hotkeys.keyObserver = { keyCode, _, _ in
                        // Only the check's own key (F20): someone typing while it runs isn't counted.
                        guard keyCode == 0x5A else { return false }
                        asked.withLock { state in
                            state.count += 1
                            if !Thread.isMainThread { state.onMain = false }
                        }
                        return true
                    }
                }
                func plainPress() {
                    CGEvent(keyboardEventSource: nil, virtualKey: 0x5A, keyDown: true)?.post(tap: .cghidEventTap)
                    Thread.sleep(forTimeInterval: 0.1)
                    CGEvent(keyboardEventSource: nil, virtualKey: 0x5A, keyDown: false)?.post(tap: .cghidEventTap)
                }
                plainPress()
                Thread.sleep(forTimeInterval: 0.4)
                let free1 = asked.withLock { $0 }
                DispatchQueue.main.async { Thread.sleep(forTimeInterval: 1.5) }
                Thread.sleep(forTimeInterval: 0.2)
                plainPress()
                Thread.sleep(forTimeInterval: 2.2)
                let after = asked.withLock { $0 }
                DispatchQueue.main.sync { Hotkeys.keyObserver = nil }
                log("Check: keys: observer asked with the main thread free = \(free1.count) time(s), on the main thread = \(free1.onMain); asked about the key pressed while the main thread was held = \(after.count > free1.count)")
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        // The watchdog: holds the main thread for good, and expects the app to start itself
        // again within a quarter of a minute. The new copy logs that it was started, and quits.
        if CommandLine.arguments.contains("--check-watchdog") {
            UserDefaults.standard.removeObject(forKey: "watchdogRestartedAt")
            // A sandboxed app can't hand its new copy any arguments, so a note is left for it.
            UserDefaults.standard.set(true, forKey: "watchdogCheck")
            Watchdog.start(patience: 10)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                log("Check: watchdog: holding the main thread for good")
                while true { Thread.sleep(forTimeInterval: 1) }
            }
            return
        }
        if UserDefaults.standard.bool(forKey: "watchdogCheck") {
            UserDefaults.standard.removeObject(forKey: "watchdogCheck")
            let reason = UserDefaults.standard.string(forKey: "watchdogReason") ?? "none"
            UserDefaults.standard.removeObject(forKey: "watchdogReason")
            log("Check: watchdog: this copy was started by the last one's watchdog, reason = \(reason)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            return
        }
        // Keep Audio Awake: sends silence to the output in use for three seconds, and logs
        // that it ran and then stopped. Nothing is heard.
        // A saved sound setting outside its range, as an imported settings file could hold:
        // the first run saves one and quits; the second must start (it used to end as it
        // started), with the number back in range, and puts the old one back.
        // Run twice with: open -n <app> --args --check-settings-load
        if CommandLine.arguments.contains("--check-settings-load") {
            let defaults = UserDefaults.standard
            if let before = defaults.object(forKey: "settingsLoadCheck") as? Int {
                log("Check: settings load: started with ducking saved as 40; it was read as \(preferences.duckingAmount)")
                defaults.removeObject(forKey: "settingsLoadCheck")
                defaults.set(before, forKey: "duckingAmount")
            } else {
                defaults.set(preferences.duckingAmount, forKey: "settingsLoadCheck")
                defaults.set(40, forKey: "duckingAmount")
                log("Check: settings load: ducking saved as 40, out of its range of 3 to 30; run again")
            }
            CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
            return
        }
        // Whether macOS lets the app read other apps' controls, and what the window switcher
        // then finds. Until the app carried the sandbox exception for the accessibility
        // server, the answer was "refused" and no windows, with the permission granted.
        // Run with: open -n <app> --args --check-other-apps
        if CommandLine.arguments.contains("--check-other-apps") {
            AX.checkReach { reach in
                let windows = WindowSwitcher.windows()
                log("Check: other apps: accessibility allowed = \(AXIsProcessTrusted()), their controls can be read = \(reach.rawValue), the window switcher finds \(windows.count) windows in \(Set(windows.map(\.pid)).count) other apps")
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        // Three short beeps, then a look after their player has been stopped: the sounds must
        // still be held. A player frees a sound when it is stopped, and the sound system
        // reading a freed one ended the app two seconds after a wake (21 November 2026).
        // Run with: open -n <app> --args --check-tones-kept
        if CommandLine.arguments.contains("--check-tones-kept") {
            for beat in 0..<3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(beat) * 0.3) {
                    Tones.beep(frequency: 660, seconds: 0.05)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                Tones.countKept { count in
                    log("Check: tones kept: \(count) of 3 sounds still held, well after their player stopped; the app is still here")
                    NSApp.terminate(nil)
                }
            }
            return
        }
        // A question about a place inside one of this app's own windows, asked off the main
        // thread the way automatic image descriptions ask what is under the VoiceOver cursor.
        // It used to be answered inside the app on the asking thread, where SwiftUI ended the
        // app (three crashes from a TestFlight tester, November 2026). Two small windows show
        // for a moment without taking the keyboard. The place in the app's own window must
        // come back as "nothing found", and the last line must say the app is still here.
        // Run with: open -n <app> --args --check-own-window
        if CommandLine.arguments.contains("--check-own-window") {
            checkOwnWindow()
            return
        }
        // A background thread works flat out for forty seconds, with the stretch the watchdog
        // looks at cut from ten minutes to fifteen seconds: the log must say "High processor
        // use" once, then name that thread as the busiest. Nothing is restarted.
        // Run with: open -g -n <app> --args --check-processor
        if CommandLine.arguments.contains("--check-processor") {
            Watchdog.start()
            Watchdog.watchProcessor(over: 15)
            let spinner = Thread {
                let until = Date().addingTimeInterval(40)
                var sum = 0.0
                while Date() < until { for step in 1...200_000 { sum += Double(step).squareRoot() } }
                log("Check: processor: the busy thread has finished (\(sum > 0))")
            }
            spinner.name = "check-spinner"
            spinner.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 46) {
                log("Check: processor: \(Performance.highUseSummary)")
                NSApp.terminate(nil)
            }
            return
        }
        // Twenty-five seconds of solid work on the main thread, with the watchdog's patience
        // at ten: slow isn't stuck, and the app must still be here at the end.
        // Run with: open -n <app> --args --check-watchdog-working
        if CommandLine.arguments.contains("--check-watchdog-working") {
            Watchdog.start(patience: 10)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let began = Date()
                var sum = 0.0
                while Date().timeIntervalSince(began) < 25 { for i in 1...100_000 { sum += sin(Double(i)) } }
                log("Check: watchdog and a working main thread: still here after 25 seconds of work (\(sum.isFinite))")
                NSApp.terminate(nil)
            }
            return
        }
        // Twenty-five seconds inside a loop of its own, started from a main-queue job (what
        // the menu opened with its shortcut used to be), with the watchdog's patience at ten:
        // the app must still be here at the end. Run with: open -n <app> --args --check-watchdog-modal
        if CommandLine.arguments.contains("--check-watchdog-modal") {
            Watchdog.start(patience: 10)
            DispatchQueue.main.async {
                var viaRunLoop = 0, viaQueue = 0
                let ticker = DispatchSource.makeTimerSource(queue: .global())
                ticker.schedule(deadline: .now() + 1, repeating: 1)
                ticker.setEventHandler {
                    MainRunLoop.perform { viaRunLoop += 1 }
                    DispatchQueue.main.async { viaQueue += 1 }
                }
                ticker.resume()
                let began = Date()
                while Date().timeIntervalSince(began) < 25 {
                    CFRunLoopRunInMode(CFRunLoopMode(RunLoop.Mode.modalPanel.rawValue as CFString), 1, false)
                }
                ticker.cancel()
                log("Check: watchdog and a modal loop: still here after 25 seconds; jobs run through the main run loop = \(viaRunLoop), through the main queue = \(viaQueue)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            }
            return
        }
        if CommandLine.arguments.contains("--check-keep-awake") {
            KeepAudioAwake.update(enabled: true)
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                let running = KeepAudioAwake.isRunning(), passes = KeepAudioAwake.passes
                KeepAudioAwake.update(enabled: false)
                Thread.sleep(forTimeInterval: 1)
                let after = KeepAudioAwake.passes
                Thread.sleep(forTimeInterval: 1)
                log("Check: keep awake: running = \(running), passes of silence in three seconds = \(passes), still running after it was turned off = \(KeepAudioAwake.isRunning()), passes after that = \(KeepAudioAwake.passes - after), audio threads seen by the watchdog while it ran = \(Self.audioThreadsWhileAwake)")
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                Self.audioThreadsWhileAwake = Watchdog.audioThreadTimes().count
            }
            return
        }
        // Run with VOAS_CAPTION_PIDS set to a process playing speech: logs the captions it hears.
        if CommandLine.arguments.contains("--check-captions") {
            CallCaptions.shared.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                log("Check: captions = \((CallCaptions.shared.lines + [CallCaptions.shared.partial]).joined(separator: " | "))")
                CallCaptions.shared.stop()
                // Like every other check, this one quits by itself: it used to stay running.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            }
            return
        }
        // For a Mac where VoiceOver is on and its AppleScript setting is off, which can't be
        // arranged from here. Two announcements five seconds apart, with the wait before
        // telling cut from a minute to three seconds: the Mac's voice says both, and after
        // the second it must explain why it is the Mac's voice. The log says so too.
        // Run with: open -g -n <app> --args --check-refusal-notice
        if CommandLine.arguments.contains("--check-refusal-notice") {
            Announcer.checkRefusal(patience: 3)
            Announcer.say("Test copy, first announcement.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Announcer.say("Test copy, second announcement.") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
                log("Check: refusal notice: VoiceOver on = \(NSWorkspace.shared.isVoiceOverEnabled), announcements to VoiceOver = \(Announcer.voiceOverSummary)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { NSApp.terminate(nil) }
            return
        }
        // Captions with the wait for a sign of a call cut from fifteen minutes to eight
        // seconds. With no call they must turn themselves off and say so. Run again with
        // VOAS_CAPTION_PIDS set to a process that has sound running (afplay with a silent
        // file will do): that counts as a call, and they must still be on at the end.
        // Run with: open -g -n <app> --args --check-captions-quiet
        if CommandLine.arguments.contains("--check-captions-quiet") {
            CallCaptions.shared.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                log("Check: captions quiet: on after 5 seconds = \(CallCaptions.shared.isRunning)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                log("Check: captions quiet: on after 20 seconds = \(CallCaptions.shared.isRunning), last said = \(Announcer.lastText)")
                CallCaptions.shared.stop()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            }
            return
        }
        #endif
        // First, before anything that could hold the main thread up: an app that sticks
        // while it starts (the sound system slow to answer at login) is started again too.
        Watchdog.start()
        Performance.noteLaunch()
        NSApp.mainMenu = Self.editMenu()
        connectAssistant()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "headphones", accessibilityDescription: "VoiceOver Audio Split")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        #if DEBUG
        // Logs what the menu bar did with the icon, then quits. Run with: open -n <app> --args --check-status-item
        if CommandLine.arguments.contains("--check-status-item") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
                let window = statusItem.button?.window
                log("Check: status item visible = \(statusItemIsVisible), frame = \(window?.frame ?? .zero), window visible = \(window?.isVisible ?? false), occlusion visible = \(window?.occlusionState.contains(.visible) ?? false), screen = \(NSScreen.main?.frame ?? .zero), notch = \(NSScreen.main?.auxiliaryTopLeftArea != nil)")
                NSApp.terminate(nil)
            }
            return
        }
        #endif
        // MacBook Pros with a notch hide the status items that don't fit, silently. At
        // login, with every menu bar app starting at once, this one is often among them,
        // so the app seems not to have started. Say so once the bar has settled, and
        // again when the screens change (a display unplugged takes the room away).
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.checkStatusItemVisible() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.checkStatusItemVisible() }
        }

        // The shortcuts before the rest: they have a thread of their own, and don't wait
        // for the sound to be set up.
        KeyboardLayout.watch() // Keys are named as this keyboard has them.
        Diagnostics.readLastWords()
        Hotkeys.start()
        Hotkeys.KeysPermission.atLaunch()
        Away.start()
        controller.restore()
        Watchdog.reportRestart()
        // Whether macOS lets the app read other apps' controls: known before it is needed.
        AX.checkReach()
        if !preferences.finishedSetup { showSetupGuide() }
        Updater.shared.startAutomaticChecks()
        Reminders.shared.start()
        MeetingHelpers.start()
        #if DEBUG
        if CommandLine.arguments.contains("--self-test") { selfTest() }
        // An ordinary start, looked at after six seconds, then an ordinary quit: what was set
        // up, and whether the main thread was caught waiting on the sound system or another
        // app while it started. Run with: open -n <app> --args --check-launch
        if CommandLine.arguments.contains("--check-launch") {
            let began = Date()
            MainRunLoop.perform { log("Check: launch: the main thread was free \(Int(Date().timeIntervalSince(began) * 1000)) ms after starting up") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [self] in
                log("Check: launch: menu bar item made = \(statusItem != nil), listening for keys = \(Hotkeys.isListening), output devices known = \(AudioSystem.known.outputs.count), output = \(AudioSystem.known.outputKind), capture = \(Mixer.sources.count) sources, other apps' controls can be read = \(AX.reach.rawValue), nobody at the Mac = \(Away.isAway) (macOS says the screen is locked = \(Away.screenIsLocked().map(String.init) ?? "doesn't say")), slow calls made on the main thread = \(MainThreadRule.summary)")
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    #if DEBUG
    /// Shows a SwiftUI window like Settings and a click-through one like the focus frame,
    /// then asks about both from a background thread, as the features that follow the
    /// VoiceOver cursor do. The app must still be here at the end; if a question is answered
    /// inside the app on that thread and SwiftUI stops it, the check says so and leaves with
    /// code 86 instead of a crash report.
    private func checkOwnWindow() {
        guard let screen = NSScreen.screens.first else { return NSApp.terminate(nil) }
        let window = NSWindow(contentRect: NSRect(x: 80, y: 300, width: 360, height: 200), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.title = "Own window check"
        window.isReleasedWhenClosed = false
        // The kinds of controls Settings has: SwiftUI draws several of them with AppKit's
        // own views, and it is asking about those off the main thread that stops the app.
        window.contentView = NSHostingView(rootView: Form {
            Text(verbatim: "Own window check")
            TextField(String("A text field"), text: .constant(""))
            Toggle(String("A switch"), isOn: .constant(true))
            Slider(value: .constant(0.5)) { Text(verbatim: "A slider") }
            Picker(String("A choice"), selection: .constant(1)) {
                Text(verbatim: "One").tag(1)
                Text(verbatim: "Two").tag(2)
            }
            Button(action: {}) { Text(verbatim: "A button") }
        }.padding().frame(width: 360, height: 200))
        window.orderFrontRegardless()
        // Over the Apple menu. It holds a plain button, which would answer if it were asked:
        // "nothing found" under it means the question went past it, to the app underneath
        // (a sandboxed copy is refused there, which also reads as nothing found).
        let overlay = overlayWindow(NSRect(x: screen.frame.minX, y: screen.frame.maxY - 60, width: 200, height: 60))
        overlay.contentView = NSButton(title: "Lets clicks through", target: nil, action: nil)
        // Places are counted from the top left, as accessibility and VoiceOver give them.
        func place(_ frame: NSRect) -> CGRect {
            CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        }
        let inside = place(window.frame), under = CGRect(x: 4, y: 2, width: 40, height: 22)
        signal(SIGTRAP) { _ in
            let line = "Check: own window: ENDED BY A TRAP: a question was answered inside the app, off the main thread\n"
            _ = line.withCString { write(STDERR_FILENO, $0, strlen($0)) }
            _exit(86)
        }
        func say(_ line: String) {
            log(line)
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }
        func describe(_ element: AXUIElement?) -> String {
            guard let element else { return "nothing found" }
            let owner = AX.pid(element)
            return owner == getpid() ? "one of THIS APP'S OWN controls" : "a control of \(NSRunningApplication(processIdentifier: owner)?.localizedName ?? "another app")"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let allowed = AXIsProcessTrusted()
            DispatchQueue.global(qos: .userInitiated).async {
                say("Check: own window: accessibility allowed = \(allowed)")
                say("Check: own window: a place on the screen, before anything of this app's covers it: whose = \(ScreenPlace.whose(CGPoint(x: under.midX, y: under.midY))), \(describe(AX.element(atMiddleOf: under)))")
                DispatchQueue.main.async {
                    overlay.orderFrontRegardless()
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) {
                        say("Check: own window: the same place, under a window of this app's that lets clicks through: whose = \(ScreenPlace.whose(CGPoint(x: under.midX, y: under.midY))), \(describe(AX.element(atMiddleOf: under)))")
                        say("Check: own window: asking about a place inside a window of this app's: whose = \(ScreenPlace.whose(CGPoint(x: inside.midX, y: inside.midY)))")
                        say("Check: own window: inside it: \(describe(AX.element(atMiddleOf: inside))); answered by this app itself off the main thread = \(ScreenPlace.answeredHereCount) times")
                        // Kept until here, so both windows are on the screen for the questions.
                        DispatchQueue.main.async {
                            window.close()
                            overlay.close()
                            say("Check: own window: the app is still here")
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }
    }

    /// How many pixels in from each edge the picture is see-through, at mid height and mid
    /// width. A window pictured with its shadow has a wide margin; pictured to its frame, none.
    private static func margins(of image: CGImage) -> [Int] {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func solid(_ x: Int, _ y: Int) -> Bool { pixels[(y * width + x) * 4 + 3] == 255 }
        return [
            (0..<width).first { solid($0, height / 2) } ?? -1,
            (0..<width).reversed().first { solid($0, height / 2) }.map { width - 1 - $0 } ?? -1,
            (0..<height).first { solid(width / 2, $0) } ?? -1,
            (0..<height).reversed().first { solid(width / 2, $0) }.map { height - 1 - $0 } ?? -1,
        ]
    }

    /// Development builds only: checks text recognition and the online services
    /// without starting shortcuts, audio capture or VoiceOver scripting (so no
    /// permission prompts), logs the results, and quits.
    /// Run with: open -a <app> --args --check-online
    private func checkOnline() {
        Task { @MainActor in
            let image = NSImage(size: NSSize(width: 900, height: 200), flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()
                (String(localized: "Scan and Read works on this Mac") as NSString).draw(
                    at: NSPoint(x: 40, y: 80), withAttributes: [.font: NSFont.systemFont(ofSize: 48)])
                return true
            }
            let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
            log("Check: OCR = \(TextRecognition.text(in: cgImage))")
            log("Check: Downloads folder readable = \(SystemEvents.latestDownload() != nil)")
            log("Check: scripts folder = \(UserCommands.scriptsFolder?.lastPathComponent ?? "unavailable")")
            log("Check: \(Performance.summary())")
            // Packages named vocheck-*.pkg in Downloads are copied to the temporary Update folder
            // and checked there, the way a downloaded update is.
            let updates = FileManager.default.temporaryDirectory.appendingPathComponent("Update")
            try? FileManager.default.createDirectory(at: updates, withIntermediateDirectories: true)
            if let downloads = SystemEvents.downloadsFolder {
                for name in (try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []
                where name.hasPrefix("vocheck-") && name.hasSuffix(".pkg") {
                    try? FileManager.default.removeItem(at: updates.appendingPathComponent(name))
                    try? FileManager.default.copyItem(at: downloads.appendingPathComponent(name), to: updates.appendingPathComponent(name))
                }
            }
            for package in (try? FileManager.default.contentsOfDirectory(at: updates, includingPropertiesForKeys: nil)) ?? []
            where package.pathExtension == "pkg" {
                let report = UpdateCheck.signatureReport(of: package)
                log("Check: update \(package.lastPathComponent) report = \(report != nil), trusted = \(report.map(UpdateCheck.isTrusted) ?? false)")
            }
            let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            web.loadHTMLString(PracticeWebPage.html, baseURL: nil)
            for _ in 0..<40 where web.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .milliseconds(300))
            let headings = (try? await web.evaluateJavaScript("document.querySelectorAll('h1,h2').length")) as? Int
            log("Check: practice web page headings = \(headings ?? -1)")
            AudioSystem.queue.async {
                log("Check: voice command on-device = \(SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.supportsOnDeviceRecognition ?? false), built-in microphone = \(VoiceCommand.builtInMicrophone() != nil)")
            }
            log("Check: permissions = \(Permission.allCases.map { "\($0.rawValue) \($0.status())" }.joined(separator: ", "))")
            log("Check: camera in use = \(SensorWatch.cameraInUse()), microphone apps = \(SensorWatch.appsUsingMicrophone().count)")
            if let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/3017620422003.json?fields=product_name,brands,quantity"),
               let data = try? await Net.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                log("Check: product lookup = \(CodeReader.productDescription(json["product"] as? [String: Any]) ?? "not found")")
            }
            let report = Diagnostics.report()
            log("Check: diagnostics report \(report.count) characters, log included = \(report.contains("Check: OCR"))")
            let hub = AudioHub.shared
            for (query, source) in [("jazz", HubSource.radio), ("accessibility", .podcasts), ("pride", .audiobooks), ("", .news)] {
                let found = (try? await hub.find(query, in: source)) ?? []
                log("Check: \(source.title) = \(found.count) results, first: \(found.first?.title ?? "none")")
                if source == .audiobooks, case .feed(let url)? = found.first?.kind,
                   let data = try? await Net.data(from: url, limit: Net.feedLimit) {
                    log("Check: first audiobook chapters = \(RSSFeed.parse(data).filter { $0.audio != nil }.count)")
                }
            }
            NSApp.terminate(nil)
        }
    }

    /// Development builds only: tries the Mac-wide controls inside the sandbox
    /// and puts everything back. Run with: open -a <app> --args --self-test
    private func selfTest() {
        AudioSystem.queue.async {
            log("Self-test: playing = \(AudioSystem.appsPlaying())")
            log("Self-test: output devices = \(outputDevices().map(\.name))")
        }
        // Lengths and counts only: never log what was copied or spoken.
        log("Self-test: clipboard description length = \(Clipboard.describe().count)")
        DispatchQueue.global().async {
            log("Self-test: item under VoiceOver cursor length = \(VoiceOverText.itemUnderCursor()?.count ?? -1)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            log("Self-test: speech history phrases = \(SpeechHistory.shared.phrases.count)")
        }
        AudioSystem.queue.asyncAfter(deadline: .now() + 1) {
            log("Self-test: system status parts = \(SystemStatus.summary().components(separatedBy: ". ").count)")
        }
        log("Self-test: text analyzer = \(TextAnalyzer.analyze("This  is is a test (with a problem .\nSecond line "))")
        log("Self-test: command keys = \(KeyMap.commandForKey.count) of \(Command.offered.count)")
        Task {
            for (query, source) in [("accessibility", ResearchSource.definition), ("VoiceOver", .wikipedia), ("Chicago", .weather)] {
                let answer = await Research.lookUp(query, in: source)
                log("Self-test: \(source.title) = \(answer.prefix(70))")
            }
        }
        AudioSystem.queue.async {
            let original = defaultOutputDevice()
            let picked = AudioSystem.nextOutputDevice()
            log("Self-test: next output = \(picked ?? "failed")")
            // Check the choice survives automatic switching, then put everything back.
            AudioSystem.queue.asyncAfter(deadline: .now() + 5) {
                let held = outputDevices().first { $0.id == defaultOutputDevice() }?.name
                log("Self-test: output after 5 seconds = \(held ?? "unknown") (held: \(held == picked))")
                AudioSystem.releaseHold()
                AudioSystem.setDefaultOutput(original)
                AudioSystem.queue.asyncAfter(deadline: .now() + 0.5) {
                    log("Self-test: output restored = \(defaultOutputDevice() == original)")
                }
            }
            let wasMuted = AudioSystem.isMicMuted
            log("Self-test: mic toggle = \(AudioSystem.toggleMicrophone()), muted now = \(AudioSystem.isMicMuted)")
            if AudioSystem.isMicMuted != wasMuted { _ = AudioSystem.toggleMicrophone() }
            log("Self-test: mic restored = \(AudioSystem.isMicMuted == wasMuted)")
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                guard let id = app.bundleIdentifier else { continue }
                let matched = audioProcesses().filter { belongs($0, to: id, appPIDs: pids(of: id)) }.map(\.bundleID)
                if !matched.isEmpty { log("Self-test: \(id) audio comes from \(matched)") }
            }
        }
        // What the main thread was caught waiting on while all of that ran: should be none.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            log("Self-test: slow calls made on the main thread = \(MainThreadRule.summary)")
        }
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        ScreenRecorder.shared.stopForQuit()
        Tutorial.shared.putSplitBackForQuit()
        controller.stopForQuit()
    }

    /// Opening the app again (Spotlight, Finder, Launchpad) shows Settings. This
    /// matters when the menu bar is full and macOS hides the menu bar item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// Whether the menu bar icon is really on screen. An item the menu bar has no
    /// room for keeps its window, but the window isn't shown.
    var statusItemIsVisible: Bool {
        guard let window = statusItem?.button?.window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
            && NSScreen.screens.contains { $0.frame.intersects(window.frame) }
    }

    /// Says once that the icon is hidden, after two misses fifteen seconds apart, so a
    /// menu bar still settling after login can't cause a false alarm.
    private func checkStatusItemVisible(confirming: Bool = false) {
        // Behind a locked screen or a sleeping display nothing is visible, and nobody listens.
        // A menu bar set to hide itself is no news either.
        guard !Away.isAway else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.checkStatusItemVisible() }
            return
        }
        guard !UserDefaults.standard.bool(forKey: "_HIHideMenuBar") else { return }
        let visible = statusItemIsVisible
        log("Menu bar icon visible: \(visible), at \(statusItem?.button?.window?.frame ?? .zero)")
        guard !visible, !saidIconHidden, preferences.announceAppTrouble else { return }
        guard confirming else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.checkStatusItemVisible(confirming: true) }
            return
        }
        saidIconHidden = true
        if let key = KeyMap.key(for: .menu) {
            Announcer.say(String(localized: "The VoiceOver Audio Split icon can't be seen in the menu bar right now. The app is running: press \(preferences.modifier.title) \(key.name) to open its menu."))
        } else {
            Announcer.say(String(localized: "The VoiceOver Audio Split icon can't be seen in the menu bar right now. The app is running: choose a key for Open the Menu in Settings, Keys."))
        }
    }

    var paletteIsOpen: Bool { paletteWindow?.isVisible ?? false }

    /// Shows the app's menu where the pointer is, for the menu shortcut. Works
    /// even when the menu bar item is hidden behind the notch or a full menu bar.
    func popUpMenu() {
        // The menu stays up until something is chosen, which for someone reading it with
        // VoiceOver can be minutes: whoever asked for it, it is never opened as a job of the
        // main queue (see MainRunLoop).
        MainRunLoop.perform { [self] in
            let menu = NSMenu()
            menuNeedsUpdate(menu)
            NSApp.activate()
            // While the menu is up the app's shortcuts are not taken (see Hotkeys.menuIsOpen).
            // Put back the moment `popUp` returns, however the menu was closed: a note left
            // standing would stop every shortcut.
            Hotkeys.menuIsOpen = true
            defer { Hotkeys.menuIsOpen = false }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    // MARK: - Windows

    /// Shows Settings: on `category` when one is given, otherwise where it was left.
    private func showSettings(_ category: SettingsCategory? = nil) {
        if let category { SettingsNavigation.shared.category = category }
        settingsWindow = show(settingsWindow, title: String(localized: "VoiceOver Audio Split Settings"), view: SettingsView())
    }

    /// Opens the assistant. To describe an image, the picture is taken first and
    /// the model opens the window afterwards, so VoiceOver's cursor stays on the image.
    func showAssistant(describingImage: Bool) {
        let model = AssistantModel.shared
        connectAssistant()
        if describingImage { model.describeImage() } else { model.showWindow?() }
    }

    /// Lets the assistant open its window, also when it's started by a shortcut (describe video).
    private func connectAssistant() {
        AssistantModel.shared.showWindow = { [weak self] in
            guard let self else { return }
            self.assistantWindow = self.show(self.assistantWindow, title: String(localized: "Assistant"), view: AssistantView())
        }
    }

    func showDocReader() {
        docReaderWindow = show(docReaderWindow, title: String(localized: "Doc Reader"), view: DocReaderView())
        docReaderWindow?.styleMask.insert(.resizable)
    }

    func showScan() {
        scanWindow = show(scanWindow, title: String(localized: "Scan and Read"), view: ScanView())
    }

    func showAudioHub() {
        audioHubWindow = show(audioHubWindow, title: String(localized: "Audio Hub"), view: AudioHubView())
    }

    func showPalette() {
        paletteWindow = show(paletteWindow, title: String(localized: "Command Palette"), view: CommandPaletteView { [weak self] in
            self?.paletteWindow?.close()
            // Give the keyboard back to the app that was in front. The command chosen runs a
            // moment later and may speak, as VoiceOver says where the keyboard landed.
            Announcer.keyboardIsGoingBack()
            NSApp.hide(nil)
        })
    }

    func showTutorial() {
        tutorialWindow = show(tutorialWindow, title: String(localized: "Tutorial"), view: TutorialView())
    }

    /// Notes what the VoiceOver cursor is on before the window takes focus, to translate it.
    /// `then` is for what needs the window: it opens a moment after this returns.
    func showTranslate(then: (() -> Void)? = nil) {
        let open = { [weak self] in
            guard let self else { return }
            translateWindow = show(translateWindow, title: String(localized: "Translate"), view: TranslateView())
            then?()
        }
        // Back in this app already, the item noted before stays.
        guard NSWorkspace.shared.isVoiceOverEnabled, !NSApp.isActive else { return open() }
        DispatchQueue.global(qos: .userInitiated).async {
            // Chosen in the app's menu, the cursor is still on the menu item for a moment.
            var item = "", looks = 0
            repeat {
                if looks > 0 { Thread.sleep(forTimeInterval: 0.3) }
                item = VoiceOverText.itemUnderCursor()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                looks += 1
            } while looks < 4 && item.hasPrefix(Command.translate.title)
            DispatchQueue.main.async { [item] in
                TranslateModel.shared.noted = item
                open()
            }
        }
    }

    /// Notes the control under the VoiceOver cursor before the window takes focus.
    func showLabelEditor() {
        guard AX.reach != .refused else { return Announcer.say(AX.refusedMessage) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let captured = CustomLabels.capture()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let editor = LabelEditor.shared
                editor.pending = captured?.signature
                editor.spoken = captured?.spoken ?? ""
                editor.text = ""
                self.labelWindow = self.show(self.labelWindow, title: String(localized: "Custom Labels"),
                                             view: LabelEditorView { [weak self] in
                                                 self?.labelWindow?.close()
                                                 NSApp.hide(nil)
                                             })
            }
        }
    }

    func showDoItForMe() {
        // Act on the last app used, never this one (the palette or Settings may be in front).
        DoItModel.shared.target = controller.lastUsedApp
        // A press offered the last time the window was open isn't still on offer.
        DoItModel.shared.forgetPress()
        doItWindow = show(doItWindow, title: String(localized: "Do It for Me"), view: DoItForMeView())
    }

    func showDocumentCheck() {
        documentCheckWindow = show(documentCheckWindow, title: String(localized: "Document Accessibility Check"), view: DocumentCheckView())
    }

    func showReminders() {
        remindersWindow = show(remindersWindow, title: String(localized: "Timers and Reminders"), view: RemindersView())
    }

    func showClipboardHistory() {
        clipboardWindow = show(clipboardWindow, title: String(localized: "Clipboard History"), view: ClipboardHistoryView())
    }

    func showWindowSwitcher() {
        // The list is every other app's windows, as those apps name them.
        guard AX.reach != .refused else { return Announcer.say(AX.refusedMessage) }
        switcherWindow = show(switcherWindow, title: String(localized: "Switch to a Window"), view: WindowSwitcherView { [weak self] in
            self?.switcherWindow?.close()
            NSApp.hide(nil)
        })
    }

    func showScreenOCR() {
        screenOCRWindow = show(screenOCRWindow, title: String(localized: "Screen OCR"), view: ScreenOCRView())
    }

    func showResourceMonitor() {
        resourceWindow = show(resourceWindow, title: String(localized: "Resource Monitor"), view: ResourceMonitorView())
    }

    func showObjectFinder() {
        objectFinderWindow = show(objectFinderWindow, title: String(localized: "Find an Object"), view: ObjectFinderView())
    }

    /// Leaving a meeting asks first, by voice when voice commands are listening, or in a dialog.
    @MainActor
    func confirmLeaveMeeting() {
        let question = MeetingHelpers.leaveNeedsConfirmation
        func askInADialog() {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = question
            alert.addButton(withTitle: String(localized: "Leave"))
            alert.addButton(withTitle: String(localized: "Stay"))
            // Escape is "Stay": without it, with macOS's keyboard navigation off (as it
            // comes), the only key that answered this question was Return, which leaves.
            alert.buttons[1].keyEquivalent = "\u{1b}"
            if alert.runModal() == .alertFirstButtonReturn { MeetingHelpers.leave(confirmed: true) }
        }
        guard VoiceCommand.shared.isListening else { return askInADialog() }
        // (Not by voice with the call on loudspeakers: someone in it could say yes.)
        VoiceGuard.check { atRisk in
            if atRisk { return askInADialog() }
            VoiceCommand.shared.askYesNo(question) { MeetingHelpers.leave(confirmed: true) }
        }
    }

    func showHearingProfile() {
        hearingWindow = show(hearingWindow, title: String(localized: "Hearing Profile"), view: HearingProfileView())
    }

    func showBraille() {
        brailleWindow = show(brailleWindow, title: String(localized: "Save as Braille"), view: BrailleView())
    }

    func showPractice() {
        let isNew = practiceWindow == nil
        practiceWindow = show(practiceWindow, title: String(localized: "VoiceOver Practice"), view: PracticeView())
        PracticeModel.shared.window = practiceWindow
        if isNew, let practiceWindow { whenClosed(practiceWindow) { PracticeModel.shared.stop() } }
    }

    func showLessons() {
        let isNew = lessonsWindow == nil
        lessonsWindow = show(lessonsWindow, title: String(localized: "VoiceOver Lessons"), view: LessonsView())
        LessonRunner.shared.window = lessonsWindow
        if isNew, let lessonsWindow { whenClosed(lessonsWindow) { LessonRunner.shared.stop() } }
        // Spoken welcome: on your own or with a trainer, then the next lesson.
        LessonRunner.shared.welcome()
    }

    func showTypingTrainer() {
        let isNew = typingWindow == nil
        typingWindow = show(typingWindow, title: String(localized: "Typing Trainer"), view: TypingTrainerView())
        TypingTrainer.shared.window = typingWindow
        if isNew, let typingWindow { whenClosed(typingWindow) { TypingTrainer.shared.stop() } }
    }

    /// Practice and the trainer take keys while they run; closing their window must
    /// always give the keys back. (SwiftUI's onDisappear doesn't fire for a closed window
    /// that is kept for reuse.)
    private func whenClosed(_ window: NSWindow, _ action: @escaping () -> Void) {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            action()
        }
    }

    func showCompare() {
        compareWindow = show(compareWindow, title: String(localized: "Compare Text"), view: CompareView())
    }

    func showTextChecker() {
        textCheckerWindow = show(textCheckerWindow, title: String(localized: "Text Checker"), view: TextCheckerView())
    }

    func showVoiceOverCommands() {
        commandsWindow = show(commandsWindow, title: String(localized: "VoiceOver Commands"), view: VoiceOverCommandsView())
    }

    func showBugReport() {
        bugReportWindow = show(bugReportWindow, title: String(localized: "Report a Bug to Apple"), view: BugReportView())
    }

    func showResearch() {
        researchWindow = show(researchWindow, title: String(localized: "Research It"), view: ResearchView())
    }

    func showHistory() {
        historyWindow = show(historyWindow, title: String(localized: "Speech History"), view: HistoryView())
    }

    func showSetupGuide() {
        setupWindow = show(setupWindow, title: String(localized: "Set Up VoiceOver Audio Split"), view: SetupGuideView { [weak self] in
            self?.preferences.finishedSetup = true
            self?.setupWindow?.close()
        })
    }

    /// Brings an existing window forward, or creates it. Menu bar apps must
    /// activate themselves for a window to take keyboard focus.
    private func show(_ existing: NSWindow?, title: String, view: some View) -> NSWindow {
        ReusableWindow.show(existing, title: title, view: view)
    }

    // MARK: - Menu (rebuilt each time it opens so checkmarks are current)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let side = controller.activeSide

        // The split, at the top: what's used most. Everything else is grouped in submenus
        // (VoiceOver: Right Arrow opens a submenu, Left Arrow closes it).
        let status = NSMenuItem(title: controller.describeSplit(), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        add(to: menu, String(localized: "Speech Left"), command: .speechLeft, checked: side == .left) { $0.setSide(.left) }
        add(to: menu, String(localized: "Speech Right"), command: .speechRight, checked: side == .right) { $0.setSide(.right) }
        add(to: menu, String(localized: "Audio Split Off"), checked: side == nil) { $0.setSide(nil) }
        add(to: menu, String(localized: "What's On"), command: .status) { $0.announceStatus() }
        let balance = NSMenuItem(title: Controller.describe(balance: controller.balance), action: nil, keyEquivalent: "")
        balance.isEnabled = false
        menu.addItem(balance)
        add(to: menu, String(localized: "Speech Louder"), command: .speechLouder) { [preferences] in
            $0.changeBalance(by: preferences.balanceStep)
        }
        add(to: menu, String(localized: "Other Sounds Louder"), command: .othersLouder) { [preferences] in
            $0.changeBalance(by: -preferences.balanceStep)
        }
        add(to: menu, String(localized: "Quiet Everything But VoiceOver"), command: .quiet, checked: controller.quietAll) { $0.toggleQuiet() }
        add(to: menu, String(localized: "Command Palette…"), command: .commandPalette) { $0.run(.commandPalette) }
        menu.addItem(.separator())

        // Sound and devices
        let sound = submenu(in: menu, String(localized: "Sound and Devices"))
        let layoutMenu = submenu(in: sound, String(localized: "Layout"))
        for layout in Layout.allCases {
            add(to: layoutMenu, layout.title, checked: preferences.layout == layout) { [preferences] controller in
                preferences.layout = layout
                DispatchQueue.main.async { controller.announceStatus() }
            }
        }
        add(to: sound, String(localized: "Reset Volume Balance")) { $0.resetBalance() }
        add(to: sound, String(localized: "Lower Other Sounds While VoiceOver Speaks"), checked: preferences.ducking) { [preferences] _ in
            preferences.ducking.toggle()
            Announcer.say(preferences.ducking ? String(localized: "Other sounds lower while VoiceOver speaks") : String(localized: "Other sounds stay at the same volume"))
        }
        sound.addItem(.separator())
        let appName = controller.frontAppName ?? String(localized: "Front App")
        add(to: sound, String(localized: "\(appName) Louder"), command: .appLouder) { $0.changeFrontAppVolume(by: 3) }
        add(to: sound, String(localized: "\(appName) Quieter"), command: .appQuieter) { $0.changeFrontAppVolume(by: -3) }
        add(to: sound, String(localized: "Mute \(appName)"), command: .appMute, checked: controller.frontAppMuted) { $0.toggleFrontAppMute() }
        add(to: sound, String(localized: "What's Playing"), command: .playing) { $0.announcePlaying() }
        sound.addItem(.separator())
        add(to: sound, String(localized: "Next Output Device"), command: .device) { $0.nextOutputDevice() }
        add(to: sound, String(localized: "Mute Microphone"), command: .microphone, checked: AudioSystem.isMicMuted,
            onlyPartly: !AudioSystem.stillLive.isEmpty) { $0.toggleMicrophone() }
        add(to: sound, String(localized: "Microphone Check"), command: .micCheck) { $0.run(.micCheck) }
        add(to: sound, String(localized: "What's Using the Camera and Microphone"), command: .sensorStatus) { $0.run(.sensorStatus) }
        sound.addItem(.separator())
        let hearingMenu = submenu(in: sound, String(localized: "Hearing and Clarity"))
        toggle(in: hearingMenu, String(localized: "Speech Clarity Boost"), \.clarity, on: String(localized: "Speech clarity on"), off: String(localized: "Speech clarity off"))
        toggle(in: hearingMenu, String(localized: "Even Out Loud Media"), \.leveler, on: String(localized: "Loud media evened out"), off: String(localized: "Media leveling off"))
        toggle(in: hearingMenu, String(localized: "Volume Limit"), \.volumeLimit, on: String(localized: "Volume limit on"), off: String(localized: "Volume limit off"))
        add(to: hearingMenu, String(localized: "Hearing Profile…"), command: .hearingProfile, checked: preferences.hearingProfileOn) { $0.run(.hearingProfile) }
        hearingMenu.addItem(.separator())
        for choice in OneEar.allCases {
            add(to: hearingMenu, choice == .off ? String(localized: "Normal Stereo") : choice.title, checked: preferences.oneEar == choice) {
                [preferences] _ in
                preferences.oneEar = choice
                Announcer.say(choice == .off ? String(localized: "Normal stereo") : choice.title)
            }
        }
        add(to: sound, String(localized: "Audio Hub…"), command: .audioHub) { $0.run(.audioHub) }
        if let title = AudioHub.shared.nowPlaying {
            add(to: sound, AudioHub.shared.playing ? String(localized: "Pause \(title)") : String(localized: "Play \(title)"), command: .hubPlayPause) {
                _ in AudioHub.shared.togglePlay()
            }
        }

        // Presets
        let presetsMenu = submenu(in: menu, String(localized: "Presets"))
        for (index, preset) in preferences.presets.enumerated() {
            add(to: presetsMenu, preset.name, equivalent: index < 9 ? "\(index + 1)" : nil) { $0.applyPreset(preset) }
        }
        if !preferences.presets.isEmpty { presetsMenu.addItem(.separator()) }
        add(to: presetsMenu, String(localized: "Save or Edit Presets in Settings…")) { [weak self] _ in self?.showSettings(.appsAndPresets) }

        // Speech
        let speech = submenu(in: menu, String(localized: "Speech"))
        add(to: speech, String(localized: "Silence VoiceOver"), command: .silence, checked: controller.speechSilenced) { $0.toggleSilence() }
        add(to: speech, String(localized: "Beeps While VoiceOver Is Silenced"), command: .beepMode, checked: preferences.beepsWhenSilenced) {
            $0.run(.beepMode)
        }
        add(to: speech, String(localized: "Stop the Mac's Own Voice"), command: .stopSpeaking) { $0.run(.stopSpeaking) }
        add(to: speech, String(localized: "Read Item Under VoiceOver Cursor"), command: .readItem) { $0.readItem() }
        add(to: speech, String(localized: "Speech History…"), command: .history) { [weak self] _ in self?.showHistory() }
        add(to: speech, String(localized: "Say Clipboard"), command: .clipboard) { $0.sayClipboard() }
        add(to: speech, String(localized: "System Status"), command: .systemStatus) { $0.announceSystemStatus() }
        add(to: speech, String(localized: "Large-Print Captions"), command: .captions, checked: Captions.isShowing) { $0.toggleCaptions() }

        // Reading and text
        let reading = submenu(in: menu, String(localized: "Reading and Text"))
        add(to: reading, String(localized: "Doc Reader…"), command: .docReader) { $0.run(.docReader) }
        add(to: reading, String(localized: "Scan and Read…"), command: .scanAndRead) { $0.run(.scanAndRead) }
        add(to: reading, String(localized: "Read Text in Front Window"), command: .readWindow) { $0.run(.readWindow) }
        add(to: reading, String(localized: "Open Last Window Text in Doc Reader")) { _ in ScreenText.openInDocReader() }
        reading.addItem(.separator())
        add(to: reading, String(localized: "Check Clipboard Text…"), command: .analyzeText) { $0.analyzeClipboard() }
        add(to: reading, CompareModel.shared.original == nil ? String(localized: "Compare Text: Save Original") : String(localized: "Compare Text: Compare With Clipboard"),
            command: .compareText) { $0.run(.compareText) }
        add(to: reading, String(localized: "Translate…"), command: .translate) { $0.run(.translate) }
        reading.addItem(.separator())
        add(to: reading, String(localized: "Check a Document's Accessibility…"), command: .documentCheck) { $0.run(.documentCheck) }
        add(to: reading, String(localized: "Save as Braille…"), command: .brailleExport) { $0.run(.brailleExport) }
        add(to: reading, String(localized: "Make a Picture or PDF Accessible…"), command: .fileToPDF) { $0.run(.fileToPDF) }
        reading.addItem(.separator())
        add(to: reading, String(localized: "Focus Frame"), command: .focusFrame, checked: FocusFrame.isShowing) { $0.toggleFocusFrame() }

        // Camera
        let camera = submenu(in: menu, String(localized: "Camera"))
        add(to: camera, String(localized: "Read a Barcode or QR Code"), command: .codeReader, checked: CodeReader.isRunning) { $0.run(.codeReader) }
        add(to: camera, String(localized: "Read a Medicine Label"), command: .labelReader, checked: LabelReader.isRunning) { $0.run(.labelReader) }
        add(to: camera, String(localized: "Identify Money"), command: .moneyReader) { $0.run(.moneyReader) }
        add(to: camera, String(localized: "Identify a Color"), command: .colorIdentifier) { $0.run(.colorIdentifier) }
        add(to: camera, String(localized: "Light Detector"), command: .lightDetector, checked: LightDetector.isRunning) { $0.run(.lightDetector) }
        add(to: camera, String(localized: "Check Camera Framing"), command: .camera) { $0.checkCamera() }
        camera.addItem(.separator())
        add(to: camera, String(localized: "Find an Object…"), command: .objectFinder) { $0.run(.objectFinder) }
        add(to: camera, String(localized: "Scan Pages to an Accessible PDF…"), command: .scanToPDF) { $0.run(.scanToPDF) }

        // Calls and meetings
        let calls = submenu(in: menu, String(localized: "Calls and Meetings"))
        let captionsOn = MainActor.assumeIsolated { CallCaptions.shared.isRunning }
        add(to: calls, String(localized: "Call Captions"), command: .callCaptions, checked: captionsOn) { $0.run(.callCaptions) }
        add(to: calls, String(localized: "Read the Last Caption"), command: .readLastCaption) { $0.run(.readLastCaption) }
        add(to: calls, String(localized: "Copy the Call Transcript"), command: .copyCallTranscript) { $0.run(.copyCallTranscript) }
        calls.addItem(.separator())
        add(to: calls, String(localized: "Am I Muted?"), command: .meetingMuteStatus) { $0.run(.meetingMuteStatus) }
        add(to: calls, String(localized: "Mute or Unmute"), command: .meetingToggleMute) { $0.run(.meetingToggleMute) }
        add(to: calls, String(localized: "Camera On or Off"), command: .meetingToggleVideo) { $0.run(.meetingToggleVideo) }
        add(to: calls, String(localized: "Raise or Lower Hand"), command: .meetingToggleHand) { $0.run(.meetingToggleHand) }
        add(to: calls, String(localized: "Who's Talking?"), command: .meetingWhoIsTalking) { $0.run(.meetingWhoIsTalking) }
        add(to: calls, String(localized: "Open the Chat"), command: .meetingOpenChat) { $0.run(.meetingOpenChat) }
        add(to: calls, String(localized: "Read the Latest Chat Messages"), command: .meetingReadChat) { $0.run(.meetingReadChat) }
        add(to: calls, String(localized: "Read New Chat Messages as They Arrive"), command: .meetingChatAnnounce,
            checked: MeetingHelpers.chatAnnounceEnabled) { $0.run(.meetingChatAnnounce) }
        add(to: calls, String(localized: "Leave the Meeting…"), command: .meetingLeave) { $0.run(.meetingLeave) }

        // Assistant and research
        let assistant = submenu(in: menu, String(localized: "Assistant and Research"))
        add(to: assistant, String(localized: "Describe Image Under VoiceOver Cursor"), command: .describeImage) { $0.run(.describeImage) }
        add(to: assistant, String(localized: "Describe What's Happening in Video"), command: .describeVideo) { $0.run(.describeVideo) }
        add(to: assistant, String(localized: "Describe Images Automatically"), command: .autoDescribeImages,
            checked: preferences.autoDescribeImages) { $0.run(.autoDescribeImages) }
        add(to: assistant, String(localized: "Ask the Assistant…"), command: .assistant) { $0.run(.assistant) }
        add(to: assistant, String(localized: "Do It for Me…"), command: .doItForMe) { $0.run(.doItForMe) }
        add(to: assistant, String(localized: "Research It…"), command: .research) { $0.run(.research) }

        // VoiceOver help
        let help = submenu(in: menu, String(localized: "VoiceOver Help"))
        add(to: help, String(localized: "Restart VoiceOver"), command: .rescueVoiceOver) { $0.run(.rescueVoiceOver) }
        add(to: help, String(localized: "Keep Audio Awake (Prevents Clipped Words)"), checked: preferences.keepAudioAwake) { [preferences] _ in
            preferences.keepAudioAwake.toggle()
            Announcer.say(preferences.keepAudioAwake ? String(localized: "Keeping audio awake") : String(localized: "Audio can sleep"))
        }
        add(to: help, String(localized: "Find a VoiceOver Command…"), command: .voiceOverCommands) { $0.run(.voiceOverCommands) }
        help.addItem(.separator())
        add(to: help, String(localized: "Label Item Under VoiceOver Cursor…"), command: .customLabel) { $0.run(.customLabel) }
        add(to: help, String(localized: "Add a Place Marker"), command: .placeMarker) { $0.run(.placeMarker) }
        add(to: help, String(localized: "Next Place Marker"), command: .nextPlaceMarker) { $0.run(.nextPlaceMarker) }
        help.addItem(.separator())
        add(to: help, String(localized: "Listen for a Voice Command"), command: .listenForCommand) { $0.run(.listenForCommand) }
        add(to: help, String(localized: "Report a Bug to Apple…"), command: .reportBug) { $0.run(.reportBug) }

        // Learning
        let learning = submenu(in: menu, String(localized: "Learning"))
        add(to: learning, String(localized: "VoiceOver Lessons…"), command: .voiceOverLessons) { $0.run(.voiceOverLessons) }
        add(to: learning, String(localized: "Tutorial…"), command: .tutorial) { $0.run(.tutorial) }
        add(to: learning, String(localized: "Input Help"), command: .inputHelp, checked: InputHelp.isOn) { $0.run(.inputHelp) }
        add(to: learning, String(localized: "VoiceOver Practice…"), command: .practice) { $0.run(.practice) }
        add(to: learning, String(localized: "Typing Trainer…"), command: .typingTrainer) { $0.run(.typingTrainer) }
        learning.addItem(.separator())
        add(to: learning, String(localized: "Import a Lesson…"), command: .importLesson) { $0.run(.importLesson) }
        add(to: learning, String(localized: "Export Student Report…"), command: .exportStudentReport) { $0.run(.exportStudentReport) }

        // Everyday tools
        let tools = submenu(in: menu, String(localized: "Everyday Tools"))
        add(to: tools, String(localized: "Open Latest Download"), command: .openDownload) { $0.run(.openDownload) }
        add(to: tools, String(localized: "Audio Mouse"), command: .audioMouse, checked: AudioMouse.isOn) { $0.run(.audioMouse) }
        add(to: tools, String(localized: "Timers and Reminders…"), command: .reminders) { $0.run(.reminders) }
        add(to: tools, String(localized: "List Timers and Reminders"), command: .listReminders) { $0.run(.listReminders) }
        add(to: tools, String(localized: "Cancel the Last Timer or Reminder"), command: .cancelLastReminder) { $0.run(.cancelLastReminder) }
        add(to: tools, String(localized: "Clipboard History…"), command: .clipboardHistory) { $0.run(.clipboardHistory) }
        add(to: tools, String(localized: "Switch to a Window…"), command: .windowSwitcher) { $0.run(.windowSwitcher) }
        let recording = MainActor.assumeIsolated { ScreenRecorder.shared.isRecording }
        add(to: tools, recording ? String(localized: "Stop Recording the Screen") : String(localized: "Record the Screen"),
            command: .screenRecording, checked: recording) { $0.run(.screenRecording) }
        add(to: tools, String(localized: "Open the Recordings Folder")) { _ in MainActor.assumeIsolated { ScreenRecorder.shared.openFolder() } }
        add(to: tools, String(localized: "Resource Monitor"), command: .resourceMonitor) { $0.run(.resourceMonitor) }
        add(to: tools, String(localized: "Resource Monitor Window…")) { [weak self] _ in self?.showResourceMonitor() }
        tools.addItem(.separator())
        add(to: tools, String(localized: "Screen OCR: Front Window"), command: .screenOCR) { $0.run(.screenOCR) }
        add(to: tools, String(localized: "Screen OCR: Whole Screen")) { _ in
            MainActor.assumeIsolated { ScreenOCR.shared.capture(wholeScreen: true, thenNavigate: true) }
        }
        add(to: tools, String(localized: "Screen OCR Window…")) { [weak self] _ in self?.showScreenOCR() }
        add(to: tools, String(localized: "Watch the Front Window for Changes"), command: .watchWindow,
            checked: MainActor.assumeIsolated { ScreenWatch.shared.isWatching }) { $0.run(.watchWindow) }
        tools.addItem(.separator())
        add(to: tools, String(localized: "What's Next on My Calendar"), command: .whatsNext) { $0.run(.whatsNext) }
        add(to: tools, String(localized: "Open My Meeting's Link")) { _ in MainActor.assumeIsolated { Agenda.join() } }
        tools.addItem(.separator())
        add(to: tools, String(localized: "Progress Bar Tones"), command: .progressTones, checked: preferences.progressTones) { $0.run(.progressTones) }
        add(to: tools, String(localized: "Indentation Tones"), command: .indentTones, checked: preferences.indentTones) { $0.run(.indentTones) }
        add(to: tools, String(localized: "Say This Line's Indentation"), command: .sayIndentation) { $0.run(.sayIndentation) }

        if !preferences.userCommands.isEmpty {
            let yours = submenu(in: menu, String(localized: "Your Commands"))
            for command in preferences.userCommands {
                add(to: yours, command.name, equivalent: command.key.flatMap(Key.named)?.equivalent) { _ in
                    UserCommands.run(command.id)
                }
            }
        }
        menu.addItem(.separator())

        // App
        add(to: menu, String(localized: "Start at Login"), checked: controller.startsAtLogin) { $0.toggleStartAtLogin() }
        if !Hotkeys.isTrusted {
            add(to: menu, String(localized: "Allow Keyboard Shortcuts…")) { _ in
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        }
        let backup = submenu(in: menu, String(localized: "Backup and Diagnostics"))
        add(to: backup, String(localized: "Export Settings…"), command: .exportSettings) { $0.run(.exportSettings) }
        add(to: backup, String(localized: "Import Settings…"), command: .importSettings) { $0.run(.importSettings) }
        add(to: backup, String(localized: "Save a Diagnostics Report…"), command: .diagnostics) { $0.run(.diagnostics) }
        add(to: backup, String(localized: "App Performance"), command: .performance) { $0.run(.performance) }
        if !UpdateCheck.isStoreCopy {
            add(to: menu, String(localized: "Check for Updates…"), command: .checkForUpdates) { $0.run(.checkForUpdates) }
        }
        add(to: menu, String(localized: "Settings…")) { [weak self] _ in self?.showSettings() }
        add(to: menu, String(localized: "Setup Guide…")) { [weak self] _ in self?.showSetupGuide() }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit VoiceOver Audio Split"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        for item in menu.items { item.submenu?.dropIdleSeparators() }
    }

    private func submenu(in menu: NSMenu, _ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        item.submenu = submenu
        menu.addItem(item)
        return submenu
    }

    /// A checkmark item for an on/off setting, announcing the new state.
    private func toggle(in menu: NSMenu, _ title: String, _ setting: ReferenceWritableKeyPath<Preferences, Bool>,
                        on: String, off: String) {
        add(to: menu, title, checked: preferences[keyPath: setting]) { [preferences] _ in
            preferences[keyPath: setting].toggle()
            Announcer.say(preferences[keyPath: setting] ? on : off)
        }
    }

    /// Adds an item; a command shows its current shortcut (chosen modifier + key) beside it.
    private func add(to menu: NSMenu, _ title: String, command: Command? = nil, equivalent: String? = nil,
                     checked: Bool = false, onlyPartly: Bool = false, action: @escaping (Controller) -> Void) {
        guard command?.isOffered ?? true else { return }
        let item = ClosureMenuItem(title: title) { [controller] in action(controller) }
        // The mixed mark, which VoiceOver reads, for what is on in part.
        item.state = !checked ? .off : onlyPartly ? .mixed : .on
        if let key = equivalent ?? command.flatMap({ KeyMap.key(for: $0)?.equivalent }) {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = switch preferences.modifier {
            case .option: .option
            case .command: .command
            case .control: .control
            case .shift: .shift
            }
        }
        menu.addItem(item)
    }
}

extension NSMenu {
    /// Removes the lines that separate nothing: first, last, or right after another. They
    /// are left where a copy of the app doesn't have the commands beside them.
    func dropIdleSeparators() {
        for (index, item) in items.enumerated().reversed() where item.isSeparatorItem {
            if index == 0 || index == items.count - 1 || items[index - 1].isSeparatorItem { removeItem(at: index) }
        }
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError(String(localized: "not used")) }

    @objc private func run() {
        // The menu has closed and the keyboard is going back to the app in front: what
        // was chosen may speak, and VoiceOver is about to say where it landed (see Announcer).
        Announcer.keyboardIsGoingBack()
        // (A choice closes the menu, whoever else has or hasn't said so.)
        Hotkeys.menuIsOpen = false
        handler()
    }
}

#if DEBUG
private extension Optional {
    /// `map` for a closure that waits.
    func asyncMap<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}
#endif
