// SettingsTests.swift — the Settings window's sidebar of categories. The window itself is
// never shown: its view is put in a window that stays off the screen, laid out, and sent keys.

import AppKit
import SwiftUI
import XCTest
@testable import VoiceOverAudioSplit

final class SettingsSidebarTests: XCTestCase {
    override func tearDown() {
        SettingsNavigation.shared.category = .general
        super.tearDown()
    }

    func testNineCategoriesEachWithATitleAPictureAndAKey() {
        let all = SettingsCategory.allCases
        XCTAssertEqual(all.count, 9, "Command-1 to Command-9: one digit each")
        XCTAssertEqual(all.first, .general, "Permissions, which a new user needs first, are in the category Settings opens on")
        XCTAssertEqual(all.map(\.number), Array(1...9))
        XCTAssertEqual(Set(all.map(\.title)).count, all.count, "no two categories share a name")
        for category in all {
            XCTAssertFalse(category.title.isEmpty)
            XCTAssertNotNil(NSImage(systemSymbolName: category.symbol, accessibilityDescription: nil),
                            "\(category.symbol) is one of the system's pictures")
        }
    }

    func testAJumpShowsTheCategoryAndIsCounted() {
        let navigation = SettingsNavigation()
        XCTAssertEqual(navigation.category, .general, "Settings opens on General")
        navigation.jump(to: .keys)
        XCTAssertEqual(navigation.category, .keys)
        XCTAssertEqual(navigation.jumps, 1)
        // Choosing in the sidebar isn't a jump: VoiceOver's cursor is already on the row.
        navigation.category = .sound
        XCTAssertEqual(navigation.jumps, 1)
    }

    func testEveryCategoryFitsTheSameWindow() {
        let (window, host) = hosted()
        let size = NSSize(width: SettingsView.sidebarWidth + 1 + SettingsView.sectionsWidth, height: 720)
        for category in SettingsCategory.allCases {
            SettingsNavigation.shared.category = category
            settle(host)
            XCTAssertEqual(host.fittingSize, size, "\(category.rawValue): the window keeps its size, whatever the category holds")
        }
        XCTAssertFalse(window.isVisible)
    }

    func testCommandAndADigitShowThatCategoryFromAnywhere() {
        let (window, host) = hosted()
        for category in SettingsCategory.allCases.reversed() {
            let jumps = SettingsNavigation.shared.jumps
            XCTAssertTrue(window.performKeyEquivalent(with: command(String(category.number), in: window)), "Command-\(category.number) is taken")
            settle(host)
            XCTAssertEqual(SettingsNavigation.shared.category, category)
            XCTAssertEqual(SettingsNavigation.shared.jumps, jumps + 1, "counted, so VoiceOver's cursor goes to the category's heading")
        }
        // A key that is no category's is left for whatever else wants it.
        XCTAssertFalse(window.performKeyEquivalent(with: command("0", in: window)))
        XCTAssertEqual(SettingsNavigation.shared.category, .general)
    }

    /// Only where VoiceOver is on, as it is on the developer's Mac: SwiftUI builds what
    /// VoiceOver reads only once something asks for it. On GitHub's runner nothing does, and
    /// the view then has no list to find (the test failed there on 7 December 2026).
    func testTheSidebarHasANameForVoiceOver() throws {
        try XCTSkipUnless(NSWorkspace.shared.isVoiceOverEnabled, "VoiceOver is off, so the view says nothing about itself")
        let (_, host) = hosted()
        var found: [String] = []
        outlines(in: host, depth: 0, into: &found)
        XCTAssertEqual(found, [String(localized: "Categories")], "one list, and VoiceOver says what it is a list of")
    }

    /// Making the Settings view asks whether an API key is saved. Under tests that never
    /// reaches the keychain: to the keychain the test copy is another app, and the question
    /// it shows would be on the developer's screen (see `APIKey.current`).
    func testTheKeychainIsLeftAloneUnderTests() {
        XCTAssertTrue(UnderTests.isOn)
        XCTAssertNil(APIKey.current)
        XCTAssertFalse(APIKey.isSet)
        // "No key" is also what a keychain without one says: what is held to is that it
        // was never asked, by this test or by any before it.
        _ = hosted()
        XCTAssertEqual(APIKey.keychainReads.withLock { $0 }, 0)
    }

    // MARK: -

    /// Settings in a window that is never shown, laid out as it would be on the screen.
    private func hosted() -> (NSWindow, NSHostingView<SettingsView>) {
        let host = NSHostingView(rootView: SettingsView())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        settle(host)
        return (window, host)
    }

    /// Lets the view take in a change, as a turn of the main run loop would on the screen.
    private func settle(_ host: NSView) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
    }

    private func command(_ key: String, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: key,
                         charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!
    }

    /// The names of the lists VoiceOver would find under `element`.
    private func outlines(in element: Any, depth: Int, into found: inout [String]) {
        guard depth < 12, let item = element as? NSAccessibilityProtocol else { return }
        if item.accessibilityRole() == .outline || item.accessibilityRole() == .table {
            found.append(item.accessibilityLabel() ?? "")
            return
        }
        for child in item.accessibilityChildren() ?? [] { outlines(in: child, depth: depth + 1, into: &found) }
    }
}
