// SoundSafety.swift — "Keep this sound setting?" Like changing the screen resolution:
// after a change that could leave you unable to hear (the output device, one-ear mode,
// ear balance, the volume limit, the hearing profile, the layout, call audio, ducking,
// the speech device, or a preset chosen by hand), a small window asks whether to keep
// it. Return keeps it; Escape, or doing nothing for 60 seconds, puts everything back the
// way it was. Going back doesn't depend on hearing anything, so a change that took your
// sound away undoes itself. Asked while you're in another app (the change was made with a
// key or by voice), the window doesn't take the keyboard: the shortcut modifier with Return
// or Escape answers it from wherever you are. Everyday keys (speech louder, speech left) and presets that
// switch automatically with the app in front don't ask.

import AppKit
import SwiftUI

final class SoundSafety: ObservableObject {
    static let shared = SoundSafety()
    /// How long to wait before going back (shorter only in the debug self-check).
    nonisolated(unsafe) static var seconds = 60

    /// What changed, while waiting for an answer.
    @Published private(set) var changes: [String] = []
    @Published private(set) var secondsLeft = 0
    var isWaiting: Bool { !restores.isEmpty }

    /// How to put back each setting that changed, by key; only the first change of each
    /// counts, so going back returns to how things were before any of them.
    /// A restore tells, on the main thread, whether it worked: a device may have gone.
    private var restores: [(key: String, restore: (@escaping (Bool) -> Void) -> Void)] = []
    private var quiet = 0
    private var reverting = false
    private var settle: DispatchWorkItem?
    private var timer: Timer?
    private var panel: NSPanel?
    private var closeObserver: NSObjectProtocol?
    /// Unit tests change settings all the time; the check only runs in them when a test asks.
    /// (Its window is made but stays off the screen then, and nothing is said: `UnderTests`.)
    var runsInTests = false

    /// Notes a change about to be kept or undone. `restore` puts back the value from before.
    func note(_ key: String, _ name: String, restore: @escaping () -> Void) {
        note(key, name, restoreThen: { done in
            restore()
            done(true)
        })
    }

    /// The same, for a setting that takes a moment to put back, or may not go back at all.
    func note(_ key: String, _ name: String, restoreThen restore: @escaping (@escaping (Bool) -> Void) -> Void) {
        guard Thread.isMainThread, quiet == 0, !reverting, Preferences.shared.confirmSoundChanges,
              !UnderTests.isOn || runsInTests else { return }
        if !restores.contains(where: { $0.key == key }) { restores.append((key, restore)) }
        if !changes.contains(name) { changes.append(name) }
        // Wait until the changes stop (a preset changes several settings, a stepper several
        // steps), then ask once.
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.ask() }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
        if panel != nil { secondsLeft = Self.seconds } // Another change: the full minute again.
    }

    /// Runs changes that shouldn't ask, such as automatic presets and settings import.
    func withoutAsking(_ body: () -> Void) {
        quiet += 1
        defer { quiet -= 1 }
        body()
    }

    func keep() {
        guard !changes.isEmpty else { return }
        finish()
        Tones.play(.preset)
        Announcer.say(String(localized: "Sound setting kept."))
    }

    func undo() {
        guard !restores.isEmpty else { return }
        // Said once everything has answered, and the window is gone.
        var waiting = restores.count + 1, allBack = true
        let answered = { (back: Bool) in
            if !back { allBack = false }
            waiting -= 1
            guard waiting == 0 else { return }
            Tones.play(.device)
            Announcer.say(allBack ? String(localized: "Sound setting undone. Everything is back as it was.")
                          : String(localized: "The output device from before isn't there any more, so the sound stays where it is now."))
            log(allBack ? "Sound safety: changes undone." : "Sound safety: the earlier output device is gone.")
        }
        reverting = true
        // Newest first, so a setting changed twice ends up as it was at the start.
        for item in restores.reversed() { item.restore(answered) }
        reverting = false
        finish()
        answered(true)
    }

    /// Forgets a waiting change without keeping or undoing it (for tests).
    func discard() { finish() }

    private func finish() {
        settle?.cancel()
        timer?.invalidate()
        timer = nil
        restores = []
        changes = []
        Hotkeys.clearAnswer(of: "sound")
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        let panel = panel
        self.panel = nil
        panel?.close()
    }

    private func ask() {
        guard !changes.isEmpty else { return }
        secondsLeft = Self.seconds
        if panel == nil { show() }
        let list = ListFormatter.localizedString(byJoining: changes)
        Tones.play(.status)
        Hotkeys.setAnswer(for: "sound") { [weak self] keep in keep ? self?.keep() : self?.undo() }
        if panel?.isKeyWindow == true {
            Announcer.say(String(localized: "You changed \(list). Keep this sound setting? Press Return to keep it, or Escape to go back. If you do nothing, it goes back in \(Self.seconds) seconds."))
        } else {
            // The keyboard is still in the app being used: the answer goes through the shortcut key.
            let key = Preferences.shared.modifier.title
            Announcer.say(String(localized: "You changed \(list). Keep this sound setting? Press \(key) Return to keep it, or \(key) Escape to go back. If you do nothing, it goes back in \(Self.seconds) seconds."))
        }
        timer?.invalidate()
        // In every run loop mode: while a dialog or the app's menu was open the countdown
        // stood still, and a change that took the sound away didn't undo itself.
        let countdown = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(countdown, forMode: .common)
        timer = countdown
    }

    private func tick() {
        secondsLeft -= 1
        if secondsLeft == 15 {
            Announcer.say(panel?.isKeyWindow == true
                ? String(localized: "Going back in 15 seconds, unless you press Return to keep it.")
                : String(localized: "Going back in 15 seconds, unless you press \(Preferences.shared.modifier.title) Return to keep it."))
        }
        if secondsLeft <= 0 { undo() }
    }

    private func show() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 190),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = String(localized: "Keep This Sound Setting?")
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: SoundSafetyView())
        panel.center()
        // Made from this app's own windows or menu, the question takes the keyboard as any
        // dialog would. Made with a key or by voice from another app, it only shows itself:
        // taking the keyboard there sent whatever was being typed, Return included, to this
        // window, which could keep or undo the change by accident.
        panel.putOnScreen(takingKeyboard: NSApp.isActive)
        log("Sound safety: asking \(NSApp.isActive ? "with" : "without") the keyboard.")
        self.panel = panel
        // Closing the window counts as going back, the safe choice. (finish() closes it
        // itself after removing this observer, so keep and undo don't come back here.)
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, self.panel === panel else { return }
            self.undo()
        }
    }
}

private struct SoundSafetyView: View {
    @ObservedObject var safety = SoundSafety.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "You changed \(ListFormatter.localizedString(byJoining: safety.changes))."))
                .font(.headline)
            // (Its accessibility label used to be fixed at the full time: with 12 seconds
            // left, VoiceOver still read "goes back in 60 seconds".)
            Text(String(localized: "Keep this sound setting? If you do nothing, it goes back in \(safety.secondsLeft) seconds."))
                .accessibilityAddTraits(.updatesFrequently)
            HStack {
                Spacer()
                Button(String(localized: "Go Back")) { safety.undo() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Keep")) { safety.keep() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
