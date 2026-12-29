// Labels.swift — two features JAWS and NVDA users rely on:
//   * Custom labels: name a control that has no name (an "unlabeled button"), and
//     the name is spoken whenever the VoiceOver cursor lands on it
//   * Place markers: mark a spot on a web page (or in an app), and jump back to
//     it later with one key
// Both are saved in the settings, so they survive restarts and settings export.

import AppKit
import SwiftUI

struct CustomLabel: Codable, Hashable, Identifiable {
    var id = UUID()
    var label: String
    var appName: String
    var element: ElementSignature
}

struct PlaceMarker: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// A web address without the query ("youtube.com/watch"), or "app:" and a bundle ID.
    var page: String
    var element: ElementSignature
}

// MARK: - Custom labels

enum CustomLabels {
    private static var timer: DispatchSourceTimer?
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.labels")
    nonisolated(unsafe) private static var lastBounds: CGRect?
    nonisolated(unsafe) private static var labels: [CustomLabel] = []
    /// The label last spoken, so scrolling with the cursor on the same control doesn't repeat it.
    nonisolated(unsafe) private static var lastSpoken: UUID?

    /// Watches the VoiceOver cursor while any label exists.
    static func update(_ labelled: [CustomLabel]) {
        let current = Edition.readsOtherApps ? labelled : []
        queue.async { labels = current }
        if !current.isEmpty && timer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.5, repeating: .milliseconds(300))
            timer.setEventHandler { check() }
            timer.resume()
            self.timer = timer
        } else if current.isEmpty, let running = timer {
            running.cancel()
            timer = nil
        }
    }

    private static func check() {
        guard NSWorkspace.shared.isVoiceOverEnabled, !Away.isAway,
              let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return }
        guard labels.contains(where: { $0.element.bundleID == front }) else {
            // Coming back to the labelled control after another app says its label again.
            lastSpoken = nil
            lastBounds = nil
            return
        }
        guard let bounds = VoiceOverText.cursorBounds(), bounds != lastBounds else { return }
        // The app under the cursor is asked what the control is, within its budget (see
        // Sparing); while it rests, the place counts as not looked at yet.
        var signature: ElementSignature?
        let target = NSWorkspace.shared.frontmostApplication.map { Sparing.key($0.processIdentifier) } ?? front
        guard Sparing.ask(target, { signature = AX.underVoiceOverCursor().flatMap(ElementSignature.init) }) else { return }
        lastBounds = bounds
        let match = signature.flatMap { signature in
            labels.first { $0.element.matches(signature) }
        }
        defer { lastSpoken = match?.id }
        guard let match, match.id != lastSpoken else { return }
        // Let VoiceOver start describing the control first, and look once more: by then the
        // cursor may be on the next control, whose name this would seem to be.
        queue.asyncAfter(deadline: .now() + 0.3) {
            guard VoiceOverText.cursorBoundsNow() == bounds else {
                if lastSpoken == match.id { lastSpoken = nil }
                return
            }
            DispatchQueue.main.async {
                // With VoiceOver silenced the label goes to braille only, like all that
                // VoiceOver says: the Mac's voice is there for this app's answers.
                Controller.shared.speechSilenced ? Announcer.sayThroughVoiceOverOnly(match.label) : Announcer.say(match.label)
            }
        }
    }

    /// The control under the VoiceOver cursor, for labelling. Nil when there is none.
    static func capture() -> (signature: ElementSignature, spoken: String)? {
        guard Hotkeys.isTrusted, let element = AX.underVoiceOverCursor(), let signature = ElementSignature(element),
              signature.bundleID != Bundle.main.bundleIdentifier else { return nil }
        return (signature, VoiceOverText.itemUnderCursor() ?? signature.role)
    }
}

/// The label window's state: the control waiting for a label.
final class LabelEditor: ObservableObject {
    static let shared = LabelEditor()
    @Published var pending: ElementSignature?
    @Published var spoken = ""
    @Published var text = ""
}

struct LabelEditorView: View {
    @ObservedObject var editor = LabelEditor.shared
    @ObservedObject var preferences = Preferences.shared
    var close: () -> Void

    var body: some View {
        Form {
            if let pending = editor.pending {
                Section(String(localized: "Label this item")) {
                    Text(String(localized: "VoiceOver says: \(editor.spoken)"))
                    TextField(String(localized: "Label"), text: $editor.text)
                        .onSubmit { save(pending) }
                    Button(String(localized: "Save label")) { save(pending) }
                        .disabled(editor.text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section(String(localized: "Your labels")) {
                if preferences.customLabels.isEmpty {
                    Text(String(localized: "No labels yet. Put the VoiceOver cursor on an unlabeled control and choose Label Item in the menu."))
                }
                ForEach(preferences.customLabels) { label in
                    HStack {
                        Text(String(localized: "\(label.label), in \(label.appName)"))
                        Spacer()
                        Button(String(localized: "Delete \(label.label)")) {
                            preferences.customLabels.removeAll { $0.id == label.id }
                            Announcer.say(String(localized: "Removed"))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 420)
    }

    private func save(_ signature: ElementSignature) {
        let text = editor.text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let appName = NSRunningApplication.runningApplications(withBundleIdentifier: signature.bundleID).first?.localizedName
            ?? signature.bundleID
        preferences.customLabels.removeAll { $0.element.matches(signature) }
        preferences.customLabels.append(CustomLabel(label: text, appName: appName, element: signature))
        editor.pending = nil
        editor.text = ""
        Announcer.say(String(localized: "Saved label \(text)"))
        close()
    }
}

// MARK: - Place markers

enum PlaceMarkers {
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.place-markers")
    nonisolated(unsafe) private static var nextIndex: [String: Int] = [:]

    /// The current page: the front browser tab's address, or the front app.
    static func currentPage() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication, let bundleID = app.bundleIdentifier else { return nil }
        if let script = SitePresets.browsers[bundleID] {
            // In a browser, markers belong to the page; if the address can't be read, don't guess.
            guard let address = AppleScriptRunner.run(script, target: bundleID, logErrors: false), !address.isEmpty else { return nil }
            return page(for: address)
        }
        return "app:" + bundleID
    }

    /// "https://www.example.com/news/today?id=4#top" becomes "example.com/news/today".
    static func page(for address: String) -> String {
        guard let url = URL(string: address), let host = url.host() else { return address }
        let site = SitePresets.normalize(host)
        let path = url.path()
        return path.isEmpty || path == "/" ? site : site + path
    }

    static func add() {
        queue.async {
            guard Hotkeys.isTrusted else { return say(String(localized: "Allow keyboard shortcuts in Settings first; place markers use the same permission.")) }
            guard AX.reach != .refused else { return say(AX.refusedMessage) }
            guard let page = currentPage() else { return say(addressUnavailable) }
            guard let element = AX.underVoiceOverCursor(), let signature = ElementSignature(element) else {
                return say(String(localized: "No item under the VoiceOver cursor"))
            }
            let spoken = (VoiceOverText.itemUnderCursor() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = String((spoken.isEmpty ? signature.text : spoken).prefix(80))
            DispatchQueue.main.async {
                let markers = Preferences.shared.placeMarkers
                Preferences.shared.placeMarkers = markers + [PlaceMarker(name: name, page: page, element: signature)]
                let count = markers.filter { $0.page == page }.count + 1
                Announcer.say(String(localized: "Place marker \(count) added: \(name)"))
            }
        }
    }

    /// Moves the VoiceOver cursor to the next place marker on this page.
    static func next() {
        let markers = Preferences.shared.placeMarkers
        queue.async {
            guard AX.reach != .refused else { return say(AX.refusedMessage) }
            guard let page = currentPage() else { return say(addressUnavailable) }
            let here = markers.filter { $0.page == page }
            guard !here.isEmpty else { return say(String(localized: "No place markers on this page. Add one with Add a Place Marker.")) }
            let index = (nextIndex[page] ?? 0) % here.count
            nextIndex[page] = index + 1
            let marker = here[index]
            guard let window = AX.frontWindow(),
                  let element = find(marker.element, in: window), AX.moveVoiceOverCursor(to: element) else {
                return say(String(localized: "Couldn't find place marker \(marker.name) on this page"))
            }
            say(String(localized: "Place marker \(index + 1) of \(here.count)"))
        }
    }

    /// The element matching a signature: same identifier or text first, then the same place.
    static func find(_ signature: ElementSignature, in window: AXUIElement) -> AXUIElement? {
        // The walk has a time limit of its own; so have the questions asked of each control
        // after it, or an app that stops answering part-way holds every later place-marker
        // command for as long as it takes to ask about every control, a second at a time.
        let deadline = Date().addingTimeInterval(20)
        var candidates: [(AXUIElement, ElementSignature)] = []
        for element in AX.descendants(of: window) {
            guard Date() < deadline else { break }
            guard AX.string(element, kAXRoleAttribute) == signature.role, let found = ElementSignature(element) else { continue }
            candidates.append((element, found))
        }
        // Of several controls with the same name (three Reply buttons), the one nearest the saved spot.
        func distance(_ other: ElementSignature) -> Int { abs(other.x - signature.x) + abs(other.y - signature.y) }
        let same = candidates.filter { $0.1.matches(signature) }
            .ifEmpty(candidates.filter { !signature.text.isEmpty && $0.1.text.caseInsensitiveCompare(signature.text) == .orderedSame })
        return same.min { distance($0.1) < distance($1.1) }?.0
    }

    private static func say(_ text: String) {
        DispatchQueue.main.async { Announcer.say(text) }
    }

    private static var addressUnavailable: String {
        String(localized: "Couldn't read this page's address. In System Settings, Privacy and Security, Automation, let VoiceOver Audio Split control your browser.")
    }
}

private extension Array {
    func ifEmpty(_ other: @autoclosure () -> [Element]) -> [Element] { isEmpty ? other() : self }
}

struct PlaceMarkersSection: View {
    @ObservedObject var preferences = Preferences.shared

    var body: some View {
        Section(String(localized: "Custom labels and place markers")) {
            Text(String(localized: "Label an unlabeled control, and its label is spoken whenever VoiceOver lands on it. Place markers save a spot on a web page to jump back to. Both are in the menu and the command palette, and can be given keys."))
                .helpText()
            Text(String(localized: "\(preferences.customLabels.count) labels, \(preferences.placeMarkers.count) place markers"))
            ForEach(preferences.placeMarkers) { marker in
                HStack {
                    Text(String(localized: "\(marker.name), on \(marker.page)"))
                    Spacer()
                    Button(String(localized: "Delete place marker \(marker.name)")) {
                        preferences.placeMarkers.removeAll { $0.id == marker.id }
                        Announcer.say(String(localized: "Removed"))
                    }
                }
            }
            Button(String(localized: "Manage labels…")) { Controller.shared.run(.customLabel) }
        }
    }
}
