// Extras.swift — smaller tools NVDA users rely on:
//   * Beeps mode: while VoiceOver is silenced, a short beep each time it would
//     have spoken, so changes are noticed without speech
//   * Clipboard announcements: hear what was just copied
//   * Audio mouse: a tone that follows the pointer (pitch for up and down,
//     left and right in the ears), for drawing, maps and finding things
//   * Translate: on-device translation of the clipboard or the item under the
//     VoiceOver cursor (Apple's Translation framework, macOS 15 or later)

import AppKit
import AVFoundation
import SwiftUI
import Translation

// MARK: - Beeps mode

enum BeepMode {
    private static var timer: Timer?
    private static var wasSpeaking = false

    /// Runs only while VoiceOver is silenced and beeps are on.
    static func update(active: Bool) {
        if active && timer == nil {
            Mixer.speechActivity = false
            timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
                let speaking = Mixer.speechActivity
                Mixer.speechActivity = false
                // Not for the silent copy of the app's own announcement: the Mac's voice
                // is saying those words aloud.
                if speaking && !wasSpeaking && Date() >= Announcer.silentCopyUntil { Tones.play(.beep) }
                wasSpeaking = speaking
            }
        } else if !active {
            timer?.invalidate()
            timer = nil
        }
    }
}

// MARK: - Clipboard announcements

enum ClipboardWatcher {
    private static var timer: Timer?
    private static var lastCount = NSPasteboard.general.changeCount
    private static var announce = false
    private static let reader = DispatchQueue(label: "VoiceOverAudioSplit.clipboard", qos: .utility)

    /// Also feeds the clipboard history (ClipboardHistory.swift), so the clipboard is watched by one timer.
    static func update(enabled: Bool) {
        announce = enabled
        let needed = enabled || ClipboardHistory.shared.isEnabled
        if needed && timer == nil {
            lastCount = NSPasteboard.general.changeCount
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                let count = NSPasteboard.general.changeCount
                guard count != lastCount else { return }
                lastCount = count
                // Read off the main thread. What was copied is fetched from the app that
                // copied it, which can take a long time (a big range of a spreadsheet); on the
                // main thread, which also carries the keyboard shortcuts, typing froze meanwhile.
                reader.async {
                    // Password managers mark what they copy as concealed: never read that aloud.
                    // (Nor what's marked as passing through, such as a text expander's snippet.)
                    let types = (NSPasteboard.general.types ?? []).map(\.rawValue)
                    if Clipboard.isSecret(types: types) || types.contains("org.nspasteboard.TransientType") { return }
                    let text = NSPasteboard.general.string(forType: .string)
                    let description = Clipboard.describe()
                    DispatchQueue.main.async {
                        // Copied again meanwhile: that one is on its way.
                        guard NSPasteboard.general.changeCount == count else { return }
                        if let text { ClipboardHistory.shared.record(text) }
                        guard announce else { return }
                        let shown = description.count > 120 ? String(description.prefix(120)) + "…" : description
                        Announcer.say(String(localized: "Copied: \(shown)"))
                    }
                }
            }
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    /// After the clipboard history is turned on or off.
    static func refresh() { update(enabled: announce) }
}

// MARK: - Audio mouse

enum AudioMouse {
    private static let player = LiveTone("audio-mouse")
    private static var monitors: [Any] = []
    private static var on = false
    /// Counts switches on, so the answer from an earlier one is ignored.
    private static var run = 0
    // Read by the audio thread.
    nonisolated(unsafe) private static var frequency: Double = 440
    nonisolated(unsafe) private static var pan: Double = 0
    nonisolated(unsafe) private static var targetLevel: Double = 0
    nonisolated(unsafe) private static var level: Double = 0
    nonisolated(unsafe) private static var phase: Double = 0
    private static var fadeWork: DispatchWorkItem?
    /// With the pointer still for this long the sound engine is stopped; the next movement
    /// starts it again. It used to run, writing silence, for as long as Audio Mouse was on.
    static let idleSeconds: TimeInterval = 8
    private static var restWork: DispatchWorkItem?
    private(set) static var resting = false

    static var isOn: Bool { on }

    static func toggle() {
        isOn ? stop() : start()
    }

    private static let render: AVAudioSourceNodeRenderBlock = { _, _, frameCount, bufferList in
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        let step = 2 * Double.pi * frequency / 44100
        for frame in 0..<Int(frameCount) {
            // Glide the volume, so the tone fades in and out without clicks.
            level += (targetLevel - level) * 0.002
            let sample = sin(phase) * level
            phase += step
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
            let left = Float(sample * min(1, 1 - pan)), right = Float(sample * min(1, 1 + pan))
            if buffers.count >= 2 {
                buffers[0].mData?.assumingMemoryBound(to: Float.self)[frame] = left
                buffers[1].mData?.assumingMemoryBound(to: Float.self)[frame] = right
            }
        }
        return noErr
    }

    private static func start() {
        on = true
        run += 1
        let thisRun = run
        // The tone starts off the main thread; the rest waits to hear that it's playing.
        player.start(channels: 2, peak: 0.1, render: render, done: { playing in
            guard on, run == thisRun else { return }
            guard playing else {
                on = false
                player.stop()
                return Announcer.say(String(localized: "Audio mouse couldn't start"))
            }
            follow()
        })
    }

    private static func follow() {
        let handler: (NSEvent) -> Void = { _ in moved() }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: {
            handler($0)
            return $0
        }) {
            monitors.append(local)
        }
        Announcer.say(String(localized: "Audio mouse on. Higher means nearer the top of the screen; left and right follow your ears."))
    }

    private static func stop() {
        on = false
        restWork?.cancel()
        resting = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        player.stop()
        Announcer.say(String(localized: "Audio mouse off"))
    }

    /// Stops the engine while the pointer is still, and starts it at the next movement.
    private static func restWhenStill() {
        if resting {
            resting = false
            let thisRun = run
            player.start(channels: 2, peak: 0.1, render: render, done: { playing in
                // Not started: the next movement tries again.
                if on, run == thisRun, !playing { resting = true }
            })
        }
        restWork?.cancel()
        let work = DispatchWorkItem {
            guard on else { return }
            resting = true
            player.stop()
        }
        restWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + idleSeconds, execute: work)
    }

    private static func moved() {
        restWhenStill()
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let frame = screen?.frame else { return }
        let position = tone(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
        frequency = position.frequency
        pan = position.pan
        targetLevel = 0.1
        // Fade out half a second after the pointer stops.
        fadeWork?.cancel()
        let work = DispatchWorkItem { targetLevel = 0 }
        fadeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Bottom of the screen 200 Hz, top 1600 Hz (evenly spaced in pitch); left -1 to right 1.
    static func tone(x: Double, y: Double) -> (frequency: Double, pan: Double) {
        let clampedY = min(max(y, 0), 1), clampedX = min(max(x, 0), 1)
        return (200 * pow(8, clampedY), clampedX * 2 - 1)
    }
}

// MARK: - Translate

enum TranslateLanguages {
    /// Languages offered as targets, by code.
    static let all: [(code: String, name: String)] = [
        ("en", String(localized: "English")), ("es", String(localized: "Spanish")), ("fr", String(localized: "French")), ("de", String(localized: "German")), ("it", String(localized: "Italian")),
        ("pt", String(localized: "Portuguese")), ("nl", String(localized: "Dutch")), ("pl", String(localized: "Polish")), ("ru", String(localized: "Russian")), ("uk", String(localized: "Ukrainian")),
        ("tr", String(localized: "Turkish")), ("ar", String(localized: "Arabic")), ("hi", String(localized: "Hindi")), ("zh-Hans", String(localized: "Chinese, Simplified")),
        ("zh-Hant", String(localized: "Chinese, Traditional")), ("ja", String(localized: "Japanese")), ("ko", String(localized: "Korean")), ("th", String(localized: "Thai")),
        ("vi", String(localized: "Vietnamese")), ("id", String(localized: "Indonesian")),
    ]
}

final class TranslateModel: ObservableObject {
    static let shared = TranslateModel()

    @Published var source = ""
    @Published var result = ""
    /// What went wrong, shown in the window. (It was spoken once and nowhere to be read.)
    @Published var status = ""
    /// Bumped to ask the view to run a translation.
    @Published var request = 0
    /// The language of the translation shown. (Marked with the choice in the menu, a Spanish
    /// text was read by a French voice once French was chosen. Kept here with the text: the
    /// window's own notes are gone when it is closed, and the text is there again.)
    @Published var resultLanguage = ""

    /// A problem: said, and left in the window.
    func report(_ problem: String) {
        status = problem
        Announcer.say(problem)
    }

    /// The translation with its language marked, so that VoiceOver can read it with a
    /// voice for that language and braille can use that language's table.
    static func marked(_ text: String, language: String) -> AttributedString {
        var marked = AttributedString(text)
        marked.languageIdentifier = language
        return marked
    }

    func loadClipboard(then: (() -> Void)? = nil) {
        Clipboard.take { [self] taken in
            switch taken {
            case .text(let text): source = text; status = ""
            case .secret: source = ""; report(Clipboard.secretNotice)
            case .nothing: source = ""; report(String(localized: "The clipboard has no text"))
            }
            then?()
        }
    }

    /// What the VoiceOver cursor was on when the window was opened. Asked for by the button
    /// itself, it was the button's own name: with VoiceOver the cursor has to be on it.
    var noted = ""

    func useNotedItem() {
        source = noted
        if noted.isEmpty { report(String(localized: "Nothing was under the VoiceOver cursor when this window opened.")) } else { translate() }
    }

    func translate() {
        guard !source.isEmpty else { return }
        request += 1
    }
}

struct TranslateView: View {
    var body: some View {
        if #available(macOS 15, *) {
            TranslateContent()
        } else {
            Text(String(localized: "Translation needs macOS 15 or later."))
                .padding()
                .frame(width: 400, height: 120)
        }
    }
}

@available(macOS 15, *)
private struct TranslateContent: View {
    @ObservedObject var model = TranslateModel.shared
    @ObservedObject var preferences = Preferences.shared
    @State private var configuration: TranslationSession.Configuration?
    /// The language asked for last.
    @State private var asked = ""

    var body: some View {
        Form {
            Picker(String(localized: "Translate into"), selection: $preferences.translateTarget) {
                ForEach(TranslateLanguages.all, id: \.code) { Text($0.name).tag($0.code) }
            }
            Section(String(localized: "Text to translate")) {
                TextField(String(localized: "Text"), text: $model.source, axis: .vertical)
                WrappingRow {
                    Button(String(localized: "Use Clipboard")) { model.loadClipboard() }
                    Button(String(localized: "Use the Item VoiceOver Was On")) { model.useNotedItem() }
                    Button(String(localized: "Translate")) { model.translate() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.source.isEmpty)
                }
            }
            if !model.status.isEmpty { Text(model.status) }
            if !model.result.isEmpty {
                Section(String(localized: "Translation")) {
                    Text(TranslateModel.marked(model.result, language: model.resultLanguage)).textSelection(.enabled)
                    Button(String(localized: "Copy Translation")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.result, forType: .string)
                        Announcer.say(String(localized: "Copied"))
                    }
                }
            }
            Text(String(localized: "Translation runs on your Mac. The first time you use a language, your Mac may ask to download it."))
                .helpText()
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 480)
        .onChange(of: model.request) {
            // A new configuration (or invalidating the same one) runs the translation task again.
            asked = preferences.translateTarget
            let target = Locale.Language(identifier: asked)
            if configuration?.target == target { configuration?.invalidate() }
            else { configuration = TranslationSession.Configuration(source: nil, target: target) }
        }
        .translationTask(configuration) { session in
            let text = model.source, language = asked
            do {
                let response = try await session.translate(text)
                await MainActor.run {
                    model.resultLanguage = language
                    model.result = response.targetText
                    model.status = ""
                    Announcer.say(response.targetText)
                }
            } catch {
                await MainActor.run { model.report(String(localized: "Couldn't translate that. The language may need to be downloaded first.")) }
            }
        }
    }
}
