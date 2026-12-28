// LowVision.swift — on-screen aids for people who use speech and sight together:
//   * Captions: a floating large-print strip showing what VoiceOver says
//     (built on speech history)
//   * Focus frame: a thick, high-visibility frame that follows the VoiceOver cursor
// Both float above other windows, ignore the mouse, and are left out of screen
// pictures so they never appear in image descriptions.

import AppKit
import SwiftUI

/// A panel for the eye only: to VoiceOver it isn't there, unless it is given a name.
///
/// Its words were always hidden from VoiceOver, but the panel itself was not, and macOS
/// calls a panel of this kind a "system dialog". So VoiceOver could say those words, with
/// nothing to be found there, each time one came up: at every start with the captions or
/// the focus frame left on, whenever the frame came back after the cursor was lost, and,
/// from 1.4.8 on, at every announcement VoiceOver doesn't take, which is all of them until
/// "Allow VoiceOver to be controlled with AppleScript" is on. (A tester took the app off
/// the Mac for it, 28 December 2026.) With all three of these the window isn't listed, and
/// macOS doesn't tell a screen reader that one was opened.
final class OverlayPanel: NSPanel {
    /// Set for the one panel VoiceOver has something to read in, the call captions: a
    /// braille display can follow them. It is then an ordinary window with a name.
    var nameForVoiceOver: String? {
        didSet {
            title = nameForVoiceOver ?? ""
            setAccessibilitySubrole(.standardWindow)
        }
    }

    override func isAccessibilityElement() -> Bool { nameForVoiceOver != nil && super.isAccessibilityElement() }
    override func isAccessibilityHidden() -> Bool { nameForVoiceOver == nil || super.isAccessibilityHidden() }
    override func accessibilityChildren() -> [Any]? { nameForVoiceOver == nil ? [] : super.accessibilityChildren() }
}

/// A borderless window that floats above everything on every Space and lets clicks through.
func overlayWindow(_ frame: NSRect, nameForVoiceOver: String? = nil) -> NSPanel {
    let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    if let nameForVoiceOver { panel.nameForVoiceOver = nameForVoiceOver }
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.sharingType = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    // A question about what is under it goes to the app underneath, as a click does.
    ScreenPlace.letsClicksThrough(panel)
    return panel
}

// MARK: - Captions

enum Captions {
    private static var panel: NSPanel?

    static var isShowing: Bool { panel != nil }

    static func show() {
        guard panel == nil, let screen = NSScreen.main else { return }
        // Captions come from speech history, so it runs while they show. The user's own
        // "Keep speech history" is left as they set it: trying captions once used to
        // switch it on for good, without a word.
        SpeechHistory.shared.update(enabled: true)
        let panel = overlayWindow(frame(in: screen.visibleFrame, atTop: Preferences.shared.captionsAtTop))
        panel.contentView = NSHostingView(rootView: CaptionView())
        panel.putOnScreen(takingKeyboard: false)
        self.panel = panel
    }

    /// Where the strip's window goes: nine tenths of the screen's width and up to half
    /// its height, at the bottom or the top. The window is clear and lets clicks through;
    /// only the words have a background, and they take as much of it as they need.
    static func frame(in visible: NSRect, atTop: Bool) -> NSRect {
        let width = visible.width * 0.9
        let height = visible.height / 2
        return NSRect(x: visible.midX - width / 2, y: atTop ? visible.maxY - height - 20 : visible.minY + 20,
                      width: width, height: height)
    }

    /// How many lines of `textSize` fit in a strip `height` tall. The text keeps the size
    /// the user chose. (It used to be drawn at as little as half that size to fit three
    /// lines into a fixed strip: at size 96, anything longer than one line was shrunk.)
    static func lines(textSize: CGFloat, height: CGFloat) -> Int {
        // (A size of 0, from a damaged settings file, ended the app here at every start.)
        guard textSize >= 1, height.isFinite else { return 1 }
        return max(1, Int((height - 24) / (textSize * 1.25)))
    }

    /// Moves the strip after the position setting changes.
    static func place() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        panel.setFrame(frame(in: screen.visibleFrame, atTop: Preferences.shared.captionsAtTop), display: true)
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
        SpeechHistory.shared.update(enabled: Preferences.shared.speechHistory)
    }
}

private struct CaptionView: View {
    @ObservedObject var history = SpeechHistory.shared
    @ObservedObject var preferences = Preferences.shared

    var body: some View {
        GeometryReader { space in
            VStack {
                if !preferences.captionsAtTop { Spacer(minLength: 0) }
                Text(history.phrases.first?.text ?? String(localized: "Captions are on"))
                    .font(.system(size: CGFloat(preferences.captionSize), weight: .semibold))
                    .foregroundStyle(preferences.readingTheme.foreground)
                    .lineLimit(Captions.lines(textSize: CGFloat(preferences.captionSize), height: space.size.height))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(preferences.readingTheme.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true) // VoiceOver already said it.
                if preferences.captionsAtTop { Spacer(minLength: 0) }
            }
        }
        .onChange(of: preferences.captionsAtTop) { Captions.place() }
    }
}

// MARK: - What the Mac's own voice says, on screen

/// Shows the words the Mac's own voice speaks, for about as long as they take to say.
/// They are the app's status messages when VoiceOver did not take them (it is off, or
/// refuses), and were spoken and nowhere to be seen: nothing for someone who is deaf or
/// hard of hearing and uses the app without VoiceOver. Main thread.
@MainActor
enum SpokenWords {
    private static var panel: NSPanel?
    private static var hiding: DispatchWorkItem?
    private static let model = SpokenWordsModel()

    /// How long the words stay: the time they take to say and a little more to read them.
    nonisolated static func seconds(for text: String) -> TimeInterval {
        max(5, Announcer.speakingSeconds(text) + 3)
    }

    static func show(_ text: String) {
        guard !UnderTests.isOn, let screen = NSScreen.main else { return }
        model.text = text
        if panel == nil {
            let width = min(screen.visibleFrame.width * 0.8, 1100)
            // Above the large-print captions when those show, so neither covers the other.
            let bottom = screen.visibleFrame.minY + (Captions.isShowing ? 280 : 20)
            let panel = overlayWindow(NSRect(x: screen.visibleFrame.midX - width / 2, y: bottom, width: width, height: 220))
            panel.contentView = NSHostingView(rootView: SpokenWordsView(model: model))
            self.panel = panel
        }
        panel?.putOnScreen(takingKeyboard: false)
        hiding?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                panel?.orderOut(nil)
                panel = nil
            }
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds(for: text), execute: work)
    }

    static func hide() {
        hiding?.cancel()
        hiding = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

final class SpokenWordsModel: ObservableObject {
    @Published var text = ""
}

private struct SpokenWordsView: View {
    @ObservedObject var model: SpokenWordsModel
    @ObservedObject var preferences = Preferences.shared

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            Text(model.text)
                // Half the caption size, and never small: these are sentences, not single phrases.
                .font(.system(size: max(20, CGFloat(preferences.captionSize) / 2), weight: .semibold))
                .foregroundStyle(preferences.readingTheme.foreground)
                .lineLimit(6)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(preferences.readingTheme.background.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true) // The words were just spoken; this is their copy for the eye.
        }
    }
}

// MARK: - Focus frame

enum FocusFrame {
    private static var panel: NSPanel?
    private static var timer: DispatchSourceTimer?
    private static var lastBounds: CGRect?

    static var isShowing: Bool { panel != nil }

    static func show() {
        guard panel == nil else { return }
        let panel = overlayWindow(.zero)
        panel.contentView = FrameView()
        self.panel = panel
        // VoiceOver has no "cursor moved" notification, so check its position a few times a second.
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "VoiceOverAudioSplit.focus-frame"))
        timer.schedule(deadline: .now(), repeating: .milliseconds(150))
        // The main thread hears of it only when the cursor has moved, not seven times a second.
        var told: CGRect??
        timer.setEventHandler {
            guard !Away.isAway else { return }
            let bounds = NSWorkspace.shared.isVoiceOverEnabled ? VoiceOverText.cursorBounds() : nil
            guard told != .some(bounds) else { return }
            told = .some(bounds)
            DispatchQueue.main.async { move(to: bounds) }
        }
        timer.resume()
        self.timer = timer
    }

    static func hide() {
        timer?.cancel()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        lastBounds = nil
    }

    /// Redraws with the current color and thickness.
    static func refresh() {
        panel?.contentView?.needsDisplay = true
        if let lastBounds { place(lastBounds) }
    }

    private static func move(to bounds: CGRect?) {
        guard let panel else { return }
        guard let bounds, bounds.width > 2, bounds.height > 2 else {
            panel.orderOut(nil)
            lastBounds = nil // So the frame comes back even if the cursor is in the same place.
            return
        }
        guard bounds != lastBounds else { return }
        let moved = lastBounds != nil
        lastBounds = bounds
        place(bounds)
        panel.putOnScreen(takingKeyboard: false)
        if moved && Preferences.shared.focusFrameFlash {
            panel.alphaValue = 0.3
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 1
            }
        }
    }

    /// VoiceOver gives top-left based screen coordinates; windows use bottom-left.
    private static func place(_ bounds: CGRect) {
        let margin = CGFloat(Preferences.shared.focusFrameThickness) + 4
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let frame = NSRect(x: bounds.minX - margin, y: screenHeight - bounds.maxY - margin,
                           width: bounds.width + margin * 2, height: bounds.height + margin * 2)
        panel?.setFrame(frame, display: true)
    }

    private final class FrameView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let preferences = Preferences.shared
            let thickness = CGFloat(preferences.focusFrameThickness)
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: thickness / 2 + 2, dy: thickness / 2 + 2),
                                    xRadius: 8, yRadius: 8)
            path.lineWidth = thickness
            // A thin dark outline keeps the frame visible on light and dark backgrounds.
            NSColor.black.withAlphaComponent(0.8).setStroke()
            let outline = path.copy() as! NSBezierPath
            outline.lineWidth = thickness + 4
            outline.stroke()
            color(preferences.focusFrameColor).setStroke()
            path.stroke()
        }

        private func color(_ choice: FrameColor) -> NSColor {
            switch choice {
            case .yellow: .systemYellow
            case .red: .systemRed
            case .magenta: .magenta
            case .cyan: .cyan
            case .green: .systemGreen
            case .orange: .systemOrange
            }
        }
    }
}
