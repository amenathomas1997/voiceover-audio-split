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

// MARK: - The strips of words

/// The strips that show words over the screen, stacked from its edge: VoiceOver's captions,
/// then a call's, then what the Mac's own voice says. Each begins where the words of the one
/// before end, and all of them go to the top with "Show captions at the top". (Each had a
/// fixed place, right for one line: at a large size they covered each other.) Main thread.
enum Strips {
    enum Strip: Int, CaseIterable {
        case captions, call, words

        /// The most of the screen's height it takes.
        var share: CGFloat { self == .call ? 0.4 : 0.5 }
    }

    static let gap: CGFloat = 12
    private static var panels: [Strip: NSPanel] = [:]
    private static var heights: [Strip: CGFloat] = [:]
    private static var settling: [Strip: DispatchWorkItem] = [:]

    /// Where a strip's window goes. It is clear and lets clicks through; only the words have
    /// a background, and they take as much of it as they need.
    static func frame(of strip: Strip, in visible: NSRect, atTop: Bool, heights: [Strip: CGFloat]) -> NSRect {
        let before = Strip.allCases.filter { $0.rawValue < strip.rawValue }.compactMap { heights[$0] }.reduce(0) { $0 + $1 + gap }
        let width = strip == .words ? min(visible.width * 0.8, 1100) : visible.width * 0.9
        let height = min(visible.height * strip.share, max(120, visible.height - 40 - before))
        return NSRect(x: visible.midX - width / 2, y: atTop ? visible.maxY - 20 - before - height : visible.minY + 20 + before,
                      width: width, height: height)
    }

    /// Shows a strip's window in its place.
    static func show(_ strip: Strip, nameForVoiceOver: String? = nil, view: some View) -> NSPanel? {
        guard let screen = NSScreen.main else { return nil }
        let panel = overlayWindow(place(of: strip, on: screen), nameForVoiceOver: nameForVoiceOver)
        panel.contentView = NSHostingView(rootView: view)
        panels[strip] = panel
        panel.putOnScreen(takingKeyboard: false)
        return panel
    }

    static func hide(_ strip: Strip) {
        settling[strip]?.cancel()
        settling[strip] = nil
        panels[strip]?.orderOut(nil)
        panels[strip] = nil
        heights[strip] = nil
        place()
    }

    private static func place(of strip: Strip, on screen: NSScreen) -> NSRect {
        frame(of: strip, in: screen.visibleFrame, atTop: Preferences.shared.captionsAtTop,
              heights: heights.filter { panels[$0.key]?.screen == screen })
    }

    /// Moves the strips to where they belong now.
    static func place() {
        for (strip, panel) in panels {
            guard let screen = panel.screen ?? NSScreen.main else { continue }
            let frame = place(of: strip, on: screen)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
        }
    }

    /// The words of a strip are this tall now. The next strip makes room at once, and comes
    /// back only when they have stayed shorter a while: not up and down at every phrase.
    static func report(_ strip: Strip, height: CGFloat) {
        settling[strip]?.cancel()
        settling[strip] = nil
        guard panels[strip] != nil, height != heights[strip] else { return }
        if height > heights[strip] ?? 0 {
            heights[strip] = height
            // (Not while the window that reports it is being laid out.)
            return DispatchQueue.main.async { place() }
        }
        let work = DispatchWorkItem {
            guard panels[strip] != nil else { return }
            heights[strip] = height
            place()
        }
        settling[strip] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }
}

/// A strip's words, at the end of its window that is nearest the edge of the screen.
struct StripWords<Words: View>: View {
    let strip: Strips.Strip
    /// Given the height there is.
    @ViewBuilder var words: (CGFloat) -> Words
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
        GeometryReader { space in
            VStack(spacing: 0) {
                if !preferences.captionsAtTop { Spacer(minLength: 0) }
                words(space.size.height)
                    .background {
                        GeometryReader { own in
                            Color.clear
                                .onAppear { Strips.report(strip, height: own.size.height) }
                                .onChange(of: own.size.height) { _, height in Strips.report(strip, height: height) }
                        }
                    }
                if preferences.captionsAtTop { Spacer(minLength: 0) }
            }
        }
        .onChange(of: preferences.captionsAtTop) { Strips.place() }
    }
}

// MARK: - Captions

enum Captions {
    private static var panel: NSPanel?

    static var isShowing: Bool { panel != nil }

    static func show() {
        guard panel == nil, NSScreen.main != nil else { return }
        // Captions come from speech history, so it runs while they show. The user's own
        // "Keep speech history" is left as they set it: trying captions once used to
        // switch it on for good, without a word.
        SpeechHistory.shared.update(enabled: true)
        panel = Strips.show(.captions, view: CaptionView())
    }

    /// Where the strip's window goes: nine tenths of the screen's width and up to half
    /// its height, at the bottom or the top.
    static func frame(in visible: NSRect, atTop: Bool) -> NSRect {
        Strips.frame(of: .captions, in: visible, atTop: atTop, heights: [:])
    }

    /// How many lines of `textSize` fit in a strip `height` tall. The text keeps the size
    /// the user chose. (It used to be drawn at as little as half that size to fit three
    /// lines into a fixed strip: at size 96, anything longer than one line was shrunk.)
    static func lines(textSize: CGFloat, height: CGFloat) -> Int {
        // (A size of 0, from a damaged settings file, ended the app here at every start.)
        guard textSize >= 1, height.isFinite else { return 1 }
        return max(1, Int((height - 24) / (textSize * 1.25)))
    }

    static func hide() {
        Strips.hide(.captions)
        panel = nil
        SpeechHistory.shared.update(enabled: Preferences.shared.speechHistory)
    }
}

private struct CaptionView: View {
    @ObservedObject var history = SpeechHistory.shared
    @ObservedObject var preferences = Preferences.shared

    var body: some View {
        StripWords(strip: .captions) { height in
            Text(history.phrases.first?.text ?? String(localized: "Captions are on"))
                .font(.system(size: CGFloat(preferences.captionSize), weight: .semibold))
                .foregroundStyle(preferences.readingTheme.foreground)
                .lineLimit(Captions.lines(textSize: CGFloat(preferences.captionSize), height: height))
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(preferences.readingTheme.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true) // VoiceOver already said it.
        }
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
        guard !UnderTests.isOn else { return }
        model.text = text
        if panel == nil { panel = Strips.show(.words, view: SpokenWordsView(model: model)) }
        panel?.putOnScreen(takingKeyboard: false)
        hide(after: seconds(for: text))
    }

    /// Takes the words away, once the voice has finished: a scanned page is spoken for
    /// minutes, and its words were gone after half a minute.
    private static func hide(after seconds: TimeInterval) {
        hiding?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { Announcer.macVoiceIsSpeaking ? hide(after: 2) : hide() }
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    static func hide() {
        hiding?.cancel()
        hiding = nil
        guard panel != nil else { return }
        Strips.hide(.words)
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
        // Half the caption size, and never small: these are sentences, not single phrases.
        let size = max(20, CGFloat(preferences.captionSize) / 2)
        StripWords(strip: .words) { height in
            Text(model.text)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(preferences.readingTheme.foreground)
                .lineLimit(Captions.lines(textSize: size, height: height))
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
    private static var lastFlash = Date.distantPast

    static func mayFlash(last: Date, now: Date) -> Bool { now.timeIntervalSince(last) >= 0.5 }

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
        // At most twice a second: with VO Right Arrow held down it was six or seven times.
        if moved, Preferences.shared.focusFrameFlash, Self.mayFlash(last: lastFlash, now: Date()) {
            lastFlash = Date()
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
            // Always the same, as the reading themes' yellow: the Mac's own get dark with
            // Increase Contrast on, and hard to tell from the frame's dark outline.
            case .yellow: NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
            case .red: NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
            case .magenta: .magenta
            case .cyan: .cyan
            case .green: NSColor(srgbRed: 0.16, green: 0.8, blue: 0.25, alpha: 1)
            case .orange: NSColor(srgbRed: 1, green: 0.58, blue: 0, alpha: 1)
            }
        }
    }
}
