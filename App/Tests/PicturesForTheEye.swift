// PicturesForTheEye.swift — pictures of the app's windows, for someone who can see to look at.
// The developer is blind, and VoiceOver reads a label in full even where the screen cuts it
// off. Text that does not fit, or that is hard to read, is found only by looking. These
// tests draw windows into pictures without showing them (nothing comes on the screen and
// nothing is said) and attach the pictures to the test run. They are skipped unless asked for
// (PICTURES=1 for the light look alone, PICTURES=looks for the dark look too):
//
//   TEST_RUNNER_PICTURES=1 xcodebuild test -project App/VoiceOverAudioSplit.xcodeproj \
//       -scheme VoiceOverAudioSplit -destination 'platform=macOS' -testLanguage de \
//       -only-testing:VoiceOverAudioSplitTests/PicturesForTheEye -resultBundlePath Pictures.xcresult
//   xcrun xcresulttool export attachments --path Pictures.xcresult --output-path pictures
//
// Only views that ask macOS for nothing when they appear are drawn here: no camera, no
// microphone, no clipboard, no keychain, no reading of other apps. Nor a window that
// would show what the user said, copied or asked (Speech History, Clipboard History, the
// Assistant): the pictures are for someone else's eyes.
//
// What the pictures cannot show, and what still needs a look at the real windows:
// - Increase Contrast. It follows the Mac's own setting and not the window's appearance:
//   pictures made with the high-contrast appearances came out the same, byte for byte, as
//   the plain ones (9 December 2026), so those looks are not made.
// - The Settings sidebar as it is on the screen. A window that is not on the screen draws
//   the selected row as a black bar and the other rows' names fainter than they are.
// - The keyboard's focus ring, anything that moves, menus and what opens from a button.

import AppKit
import SwiftUI
import XCTest
@testable import VoiceOverAudioSplit

final class PicturesForTheEye: XCTestCase {
    /// How a window is dressed.
    private enum Look: String, CaseIterable {
        case light, dark

        var appearance: NSAppearance.Name { self == .light ? .aqua : .darkAqua }
    }

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PICTURES"] != nil,
                          "Pictures are made only when asked for: see the top of this file.")
    }

    override func tearDown() {
        SettingsNavigation.shared.category = .general
        super.tearDown()
    }

    /// Light alone, or every look when asked for.
    private var looks: [Look] {
        ProcessInfo.processInfo.environment["PICTURES"] == "looks" ? Look.allCases : [.light]
    }

    /// Settings, one category after another.
    func testSettings() {
        for category in SettingsCategory.allCases {
            SettingsNavigation.shared.category = category
            draw(SettingsView(), named: "settings-\(category.number)-\(category.rawValue)", looks: looks)
        }
    }

    /// The windows with the most text in them that ask macOS for nothing.
    func testOtherWindows() {
        draw(SetupGuideView {}, named: "setup-guide", looks: looks)
        draw(HearingProfileView(), named: "hearing-profile", looks: looks)
        draw(AudioHubView(), named: "audio-hub", looks: looks)
        draw(DocReaderView(), named: "doc-reader", looks: looks, width: 1100, tallest: 640)
        draw(DocReaderView(), named: "doc-reader-narrow", looks: looks, width: 620, tallest: 640)
        draw(VoiceOverCommandsView(), named: "voiceover-commands", looks: looks, tallest: 900)
        draw(RemindersView(), named: "timers-and-reminders", looks: looks)
        draw(DocumentCheckView(), named: "document-check", looks: looks)
        draw(LessonsView(), named: "lessons", looks: looks)
        draw(PracticeView(), named: "practice", looks: looks)
        draw(TypingTrainerView(), named: "typing-trainer", looks: looks)
        draw(TutorialView(), named: "tutorial", looks: looks)
        draw(BugReportView(), named: "bug-report", looks: looks)
        draw(TranslateView(), named: "translate", looks: looks)
        draw(CompareView(), named: "compare-text", looks: looks)
        draw(TextCheckerView(), named: "text-checker", looks: looks)
        draw(ResearchView(), named: "research", looks: looks)
    }

    // MARK: -

    /// Draws the view at its own width in a window tall enough to show what would
    /// otherwise scroll, cuts the empty part off the bottom, and attaches the picture in
    /// pieces short enough to be looked at without shrinking them.
    private func draw(_ view: some View, named name: String, looks: [Look],
                      width: CGFloat? = nil, tallest: CGFloat = 6400) {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        for look in looks {
            let host = NSHostingView(rootView: view)
            let size = NSSize(width: width ?? max(host.fittingSize.width, 420), height: tallest)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
                                  backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: look.appearance)
            window.contentView = host
            window.setContentSize(size)
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))

            // One pixel to a point: sharp enough to read, and a third of the size.
            let wide = Int(host.bounds.width), high = Int(host.bounds.height)
            guard wide > 0, high > 0,
                  let page = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8,
                                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                XCTFail("No picture could be made of \(name)")
                continue
            }
            page.size = host.bounds.size
            // The window's own background first: the view leaves it to the window, and a
            // picture without it shows white there, in dark too.
            let appearance = NSAppearance(named: look.appearance) ?? host.effectiveAppearance
            appearance.performAsCurrentDrawingAppearance {
                if let context = NSGraphicsContext(bitmapImageRep: page) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = context
                    NSColor.windowBackgroundColor.setFill()
                    NSRect(origin: .zero, size: host.bounds.size).fill()
                    NSGraphicsContext.restoreGraphicsState()
                }
                host.cacheDisplay(in: host.bounds, to: page)
            }
            guard let whole = page.cgImage else {
                XCTFail("No picture could be made of \(name)")
                continue
            }
            let used = Self.usedHeight(of: page)
            let piece = 1400
            var top = 0, number = 1
            while top < used {
                let height = min(piece, used - top)
                if let part = whole.cropping(to: CGRect(x: 0, y: top, width: wide, height: height)),
                   let png = NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:]) {
                    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                    attachment.name = "\(language)-\(name)-\(look.rawValue)-\(number)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
                top += height
                number += 1
            }
            window.contentView = nil
            window.close()
        }
    }

    /// The height down to the last row that differs from the bottom row: what is below is
    /// empty window. At least 200, so a picture is never nothing.
    private static func usedHeight(of page: NSBitmapImageRep) -> Int {
        guard let data = page.bitmapData else { return page.pixelsHigh }
        let rowBytes = page.bytesPerRow, wide = page.pixelsWide, high = page.pixelsHigh
        let last = data + (high - 1) * rowBytes
        var row = high - 2
        while row > 200 {
            let here = data + row * rowBytes
            var differs = false
            var column = 0
            while column < wide {
                let at = column * 4
                if abs(Int(here[at]) - Int(last[at])) > 3 || abs(Int(here[at + 1]) - Int(last[at + 1])) > 3
                    || abs(Int(here[at + 2]) - Int(last[at + 2])) > 3 {
                    differs = true
                    break
                }
                column += 2
            }
            if differs { break }
            row -= 1
        }
        return min(high, row + 24)
    }
}
