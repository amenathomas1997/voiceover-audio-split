// Helpers.swift — help for the VoiceOver learning curve and for getting bugs fixed:
//   * VoiceOver commands: a searchable list of VoiceOver's own keyboard commands
//     (type "heading" or "rotor" and hear the keys)
//   * Report a bug to Apple: gathers the Mac's details with the user's
//     description into a report for Feedback Assistant or Apple's accessibility email

import AppKit
import Combine
import SwiftUI

/// True while the app only hosts its unit tests (Xcode starts it for that). The tests run on
/// the developer's own Mac, often while it is in use, in another app, with VoiceOver on. So
/// under tests the app says nothing aloud, plays its sounds silently and puts no window on
/// the screen: announcements stop in `Announcer`, sounds are muted in `Tones`, and windows
/// are shown with `putOnScreen`, which does nothing here. (On 4 December 2026 a test's "Keep
/// This Sound Setting?" window came up in the middle of the developer's screen and was
/// dismissed a third of a second later by something other than the test, which then failed.)
enum UnderTests {
    static let isOn = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    #if DEBUG
    /// The development copy's settings as they were before a run of the tests, which change
    /// some of them. Written when a run begins and put back when it ends (QuietTestRun).
    static let keptSettings: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("settings-before-tests.plist")
    }()

    /// Still there at an ordinary start: the run was stopped part way. They are put back
    /// now, before any setting is read. (They were put back at the next run, however much
    /// later, over everything that had been changed since.)
    ///
    /// Not while the tests are running in another copy, whose settings these are: opened then,
    /// the development copy put them back too soon, and the tests' own stayed at the end.
    static func putSettingsBackAtStart() {
        guard let name = Bundle.main.bundleIdentifier,
              NSRunningApplication.runningApplications(withBundleIdentifier: name).allSatisfy({ $0.processIdentifier == getpid() }) else { return }
        putSettingsBack()
    }

    static func putSettingsBack(from file: URL = keptSettings, into name: String? = Bundle.main.bundleIdentifier) {
        guard let name, let kept = NSDictionary(contentsOf: file) as? [String: Any] else { return }
        UserDefaults.standard.setPersistentDomain(kept, forName: name)
        try? FileManager.default.removeItem(at: file)
    }
    #endif
}

/// Shown at the top of a window that takes keys, for as long as macOS doesn't allow it:
/// what is wrong and a button that opens the place to put it right.
struct KeysPermissionNotice: View {
    @State private var granted = Hotkeys.KeysPermission.isGranted()
    private let look = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if !granted {
                Section(String(localized: "Keys aren't allowed yet")) {
                    Text(Hotkeys.KeysPermission.needed)
                    Button(String(localized: "Open Accessibility Settings")) { NSWorkspace.shared.open(Hotkeys.KeysPermission.settings) }
                }
            }
        }
        .onReceive(look) { _ in
            guard !Away.isAway else { return }
            let now = Hotkeys.KeysPermission.isGranted()
            if now != granted { granted = now }
        }
    }
}

extension NSWindow {
    /// Puts the window on the screen: taking the keyboard, or only showing itself. The app's
    /// own windows are shown through here and nowhere else (file dialogs and alerts wait for
    /// an answer and are never reached by a test; the debug self-checks show their own).
    func putOnScreen(takingKeyboard: Bool) {
        guard !UnderTests.isOn else { return }
        if takingKeyboard { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    }
}

/// Windows are kept and reused, which keeps their position but means SwiftUI's onDisappear
/// never ran when the window closed, so cameras, tests and timers kept going. Now the
/// window's content is let go when it closes, and a fresh view is put in when it's shown
/// again: onDisappear and onAppear run as the user expects.
enum ReusableWindow {
    static func show(_ existing: NSWindow?, title: String, view: some View) -> NSWindow {
        let window = existing ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = title
            // Resizable: the tall windows (Settings, Lessons, the setup guide) did not fit
            // a display set to larger text, and could not be made smaller.
            window.styleMask = [.titled, .closable, .resizable]
            window.isReleasedWhenClosed = false
            fit(window)
            window.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak window] _ in
                window?.contentViewController = nil
            }
            return window
        }()
        if existing != nil, window.contentViewController == nil {
            window.contentViewController = NSHostingController(rootView: view)
            fit(window)
        }
        // (Not under tests: coming to the front would take the keyboard from the app in use.)
        if !UnderTests.isOn { NSApp.activate() }
        window.putOnScreen(takingKeyboard: true)
        return window
    }

    /// A size no larger than the screen has room for.
    static func fitted(_ size: NSSize, into visible: NSSize) -> NSSize {
        NSSize(width: min(size.width, visible.width), height: min(size.height, visible.height))
    }

    private static func fit(_ window: NSWindow) {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame.size else { return }
        let size = fitted(window.frame.size, into: visible)
        guard size != window.frame.size else { return }
        window.setContentSize(window.contentRect(forFrameRect: NSRect(origin: .zero, size: size)).size)
    }
}

extension View {
    /// The size a window opens at, for a window whose content scrolls: the user can make
    /// it shorter, down to 400 points, or larger.
    func windowSize(width: CGFloat, height: CGFloat) -> some View {
        frame(minWidth: width, idealWidth: width, maxWidth: .infinity,
              minHeight: min(height, 400), idealHeight: height, maxHeight: .infinity)
    }

    /// The look of the notes that explain a control: the ordinary text colour, a little
    /// smaller than the text around them. (They were 10-point grey, about 3.9 to 1 on a
    /// light window where 4.5 to 1 is needed at that size, and they are the only
    /// explanation most settings have.)
    func helpText() -> some View {
        font(.callout)
    }

    /// An explanation that VoiceOver has as a hint and the eye below the control. As a
    /// hint alone it was nowhere on the screen; as a line of its own for VoiceOver too, a
    /// list of thirty lessons would have sixty stops.
    func shownHint(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            accessibilityHint(words)
            if !words.isEmpty { Text(words).helpText().accessibilityHidden(true) }
        }
    }
}

/// Controls side by side that go on to a further row when there is no room for all of them
/// in one. A row of buttons in an `HStack` shares out what room there is, and each name is
/// cut short with three dots. Pictures of the windows showed it on 9 December 2026: in
/// German the Audio Hub's "30 Sekunden zurück" and "30 Sekunden vor" both read "30 Sekund…",
/// and in French the Doc Reader's rows ran past both edges of the window. VoiceOver read
/// every name in full all along, so only looking could find it. The controls keep the
/// order they are written in, for the eye and for VoiceOver alike.
struct WrappingRow: SwiftUI.Layout {   // (The app's own `Layout` is the sound layout.)
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    /// Which controls go on which row: as many as fit, and at least one.
    static func rows(widths: [CGFloat], available: CGFloat, spacing: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [], used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if let last = rows.indices.last, used + spacing + width <= available {
                rows[last].append(index)
                used += spacing + width
            } else {
                rows.append([index])
                used = width
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let placed = place(subviews, available: proposal.width ?? .infinity)
        return CGSize(width: placed.map(\.frame.maxX).max() ?? 0, height: placed.map(\.frame.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for item in place(subviews, available: bounds.width) {
            subviews[item.index].place(at: CGPoint(x: bounds.minX + item.frame.minX, y: bounds.minY + item.frame.minY),
                                       proposal: ProposedViewSize(item.frame.size))
        }
    }

    /// Where each control goes, measured from the top left corner. A control wider than
    /// the room there is has a row to itself, and is told how much room that is.
    private func place(_ subviews: Subviews, available: CGFloat) -> [(index: Int, frame: CGRect)] {
        let sizes = subviews.map { subview -> CGSize in
            let ideal = subview.sizeThatFits(.unspecified)
            return ideal.width <= available ? ideal : subview.sizeThatFits(ProposedViewSize(width: available, height: nil))
        }
        var placed: [(index: Int, frame: CGRect)] = [], y: CGFloat = 0
        for row in Self.rows(widths: sizes.map(\.width), available: available, spacing: spacing) {
            let height = row.map { sizes[$0].height }.max() ?? 0
            var x: CGFloat = 0
            for index in row {
                let size = sizes[index]
                placed.append((index, CGRect(x: x, y: y + (height - size.height) / 2, width: size.width, height: size.height)))
                x += size.width + spacing
            }
            y += height + rowSpacing
        }
        return placed
    }
}

/// A slider with its name before it, with room for the name as it is written and a fixed
/// length for the slider. (Given one width for the two together, "Velocidad de lectura"
/// left the Doc Reader's slider 28 points to move in.) The name is the slider's own, shown
/// by the slider itself, so VoiceOver is told what it always was.
struct NamedSlider<Value: BinaryFloatingPoint>: View where Value.Stride: BinaryFloatingPoint {
    let name: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    var length: CGFloat = 110

    var body: some View {
        Slider(value: $value, in: range) { Text(name) }
            .frame(width: NamedSliderWidth.of(name: name, length: length))
    }
}

enum NamedSliderWidth {
    /// The name as wide as it is written, a gap, and the slider's length.
    static func of(name: String, length: CGFloat) -> CGFloat {
        ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width) + 8 + length
    }
}
import CoreAudio
import SwiftUI

// MARK: - VoiceOver commands

struct VoiceOverCommand: Identifiable, Hashable {
    let id = UUID()
    let task: String
    let keys: String
    let group: String
}

enum VoiceOverCommands {
    /// By group, in the order the groups first come.
    static func grouped(_ commands: [VoiceOverCommand]) -> [(group: String, commands: [VoiceOverCommand])] {
        commands.reduce(into: []) { groups, command in
            if let index = groups.firstIndex(where: { $0.group == command.group }) { groups[index].commands.append(command) }
            else { groups.append((command.group, [command])) }
        }
    }

    /// Common commands with the default VoiceOver keys. VO means Control and Option
    /// held together (or Caps Lock, if set in VoiceOver Utility).
    static let all: [VoiceOverCommand] = [
        // General
        .init(task: String(localized: "Turn VoiceOver on or off"), keys: String(localized: "Command F5"), group: String(localized: "General")),
        .init(task: String(localized: "Stop speaking"), keys: String(localized: "Control"), group: String(localized: "General")),
        .init(task: String(localized: "Open the VoiceOver Help menu"), keys: String(localized: "VO H"), group: String(localized: "General")),
        .init(task: String(localized: "Open the Commands menu, a searchable list of every command"), keys: String(localized: "VO H, then H"), group: String(localized: "General")),
        .init(task: String(localized: "Keyboard Help: hear what any key does without doing it"), keys: String(localized: "VO K, Escape to stop"), group: String(localized: "General")),
        .init(task: String(localized: "Open VoiceOver Utility (settings)"), keys: String(localized: "VO F8"), group: String(localized: "General")),
        .init(task: String(localized: "Lock or unlock the VO keys, so you don't have to hold them"), keys: String(localized: "VO Semicolon"), group: String(localized: "General")),
        // Moving around
        .init(task: String(localized: "Move to the next item"), keys: String(localized: "VO Right Arrow"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Move to the previous item"), keys: String(localized: "VO Left Arrow"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Interact with a group (go inside it)"), keys: String(localized: "VO Shift Down Arrow"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Stop interacting with a group (go back out)"), keys: String(localized: "VO Shift Up Arrow"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Press or activate the item"), keys: String(localized: "VO Space"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Open the rotor (headings, links, landmarks and more)"), keys: String(localized: "VO U"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Item Chooser: a searchable list of items in the window"), keys: String(localized: "VO I"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Find text"), keys: String(localized: "VO F"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Go to the top of the window"), keys: String(localized: "VO Home (VO Fn Left Arrow on laptops)"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Go to the bottom of the window"), keys: String(localized: "VO End (VO Fn Right Arrow on laptops)"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Go to the menu bar"), keys: String(localized: "VO M"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Go to the menu extras (icons at the right of the menu bar)"), keys: String(localized: "VO M, twice"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Go to the Dock"), keys: String(localized: "VO D"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Application Chooser: switch between open apps"), keys: String(localized: "VO F1, twice"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Window Chooser: switch between an app's windows"), keys: String(localized: "VO F2, twice"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Move the VoiceOver cursor to the keyboard focus"), keys: String(localized: "VO Shift F4"), group: String(localized: "Moving around")),
        .init(task: String(localized: "Move the keyboard focus to the VoiceOver cursor"), keys: String(localized: "VO Command F4"), group: String(localized: "Moving around")),
        // Reading
        .init(task: String(localized: "Read everything from the VoiceOver cursor onward"), keys: String(localized: "VO A"), group: String(localized: "Reading")),
        .init(task: String(localized: "Read the current word"), keys: String(localized: "VO W"), group: String(localized: "Reading")),
        .init(task: String(localized: "Read the current line"), keys: String(localized: "VO L"), group: String(localized: "Reading")),
        .init(task: String(localized: "Read the current paragraph"), keys: String(localized: "VO P"), group: String(localized: "Reading")),
        .init(task: String(localized: "Describe the item in the VoiceOver cursor"), keys: String(localized: "VO F3"), group: String(localized: "Reading")),
        .init(task: String(localized: "Copy the last thing VoiceOver said to the clipboard"), keys: String(localized: "VO Shift C"), group: String(localized: "Reading")),
        // Web
        .init(task: String(localized: "Next heading"), keys: String(localized: "VO Command H (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Next link"), keys: String(localized: "VO Command L (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Next form control, such as a text field or button"), keys: String(localized: "VO Command J (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Next table"), keys: String(localized: "VO Command T (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Next list"), keys: String(localized: "VO Command X (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Next graphic"), keys: String(localized: "VO Command G (add Shift for previous)"), group: String(localized: "Web")),
        .init(task: String(localized: "Turn Quick Nav on or off (arrow keys move by item)"), keys: String(localized: "Left Arrow and Right Arrow together"), group: String(localized: "Web")),
        .init(task: String(localized: "Turn single-key Quick Nav on or off (H for headings and so on)"), keys: String(localized: "VO Q"), group: String(localized: "Web")),
    ]

    static func search(_ query: String) -> [VoiceOverCommand] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return all }
        return all.filter { command in
            let text = "\(command.task) \(command.keys) \(command.group)".lowercased()
            return words.allSatisfy(text.contains)
        }
    }
}

// MARK: - What a search box found, said aloud

/// Says what a search box found, a moment after the typing stops. The line under the
/// field ("3 windows. Press Return…") changed on screen and nothing was said: VoiceOver
/// does not read a text because it changed, so the user did not know what Return would do.
final class SearchResultSpeaker {
    static let pause: TimeInterval = 0.9
    private var work: DispatchWorkItem?

    func say(_ text: String) {
        work?.cancel()
        let item = DispatchWorkItem { Announcer.say(text) }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: item)
    }

    func cancel() {
        work?.cancel()
        work = nil
    }
}

enum SearchWords {
    /// "3 commands. The first is Scan and read."
    static func commands(count: Int, first: String?) -> String {
        guard let first, count > 0 else { return String(localized: "No matching commands") }
        return count == 1 ? String(localized: "1 command: \(first)")
                          : String(localized: "\(count) commands. The first is \(first)")
    }

    static func windows(count: Int, first: String?) -> String {
        guard let first, count > 0 else { return String(localized: "No matching windows") }
        return count == 1 ? String(localized: "1 window: \(first)")
                          : String(localized: "\(count) windows. The first is \(first)")
    }
}

struct VoiceOverCommandsView: View {
    @State private var query = ""
    @State private var speaker = SearchResultSpeaker()
    @FocusState private var searchFocused: Bool

    private var results: [VoiceOverCommand] { VoiceOverCommands.search(query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(String(localized: "Search, for example heading, rotor or menu"), text: $query)
                .focused($searchFocused)
                .onSubmit {
                    speaker.cancel()
                    if let first = results.first { Announcer.say(String(localized: "\(first.task): \(first.keys)")) }
                    else { Announcer.say(String(localized: "No matching commands")) }
                }
            Text(results.isEmpty ? String(localized: "No matching commands") : String(localized: "\(results.count) commands"))
                .font(.caption)
                .accessibilityAddTraits(.updatesFrequently)
            List {
                // The groups were only in what VoiceOver says of each row.
                ForEach(VoiceOverCommands.grouped(results), id: \.group) { group, commands in
                    Section {
                        ForEach(commands) { command in
                            Text("\(command.task): \(command.keys)")
                                .accessibilityLabel("\(command.task). \(command.keys).")
                        }
                    } header: {
                        Text(group).foregroundStyle(.primary).accessibilityAddTraits(.isHeader)
                    }
                }
            }
            Text(String(localized: "VO means Control and Option held together. These are VoiceOver's default keys. VoiceOver's own Commands menu (VO H, then H) lists every command, including any you have changed."))
                .helpText()
        }
        .padding()
        .frame(width: 600, height: 560)
        .onAppear { searchFocused = true }
        .onChange(of: query) {
            guard !query.isEmpty else { return speaker.cancel() }
            speaker.say(SearchWords.commands(count: results.count, first: results.first.map { "\($0.task): \($0.keys)" }))
        }
        .onDisappear { speaker.cancel() }
    }
}

// MARK: - Bug report

enum BugReport {
    /// The Mac's details to include in a report.
    static var details: String {
        var model = [CChar](repeating: 0, count: 256)
        var size = model.count
        sysctlbyname("hw.model", &model, &size, nil, 0)
        let info = Bundle.main.infoDictionary ?? [:]
        return """
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Mac model: \(String(cString: model))
        VoiceOver running: \(NSWorkspace.shared.isVoiceOverEnabled ? "yes" : "no")
        Sound output: \(AudioSystem.known.outputKind)
        Reported with VoiceOver Audio Split \(info["CFBundleShortVersionString"] as? String ?? "") \
        (\(info["CFBundleVersion"] as? String ?? ""))
        """
    }

    static func text(summary: String, steps: String, expected: String) -> String {
        """
        \(summary)

        Steps to reproduce:
        \(steps)

        What I expected:
        \(expected)

        \(details)
        """
    }
}

struct BugReportView: View {
    @State private var summary = ""
    @State private var steps = ""
    @State private var expected = ""

    private var report: String { BugReport.text(summary: summary, steps: steps, expected: expected) }

    var body: some View {
        Form {
            // Each field is named by its question, with the example as the grey text
            // inside it: VoiceOver gave the second field's name as "1. Open Safari. 2. …".
            Section(String(localized: "What happened?")) {
                TextField(String(localized: "What happened?"), text: $summary,
                          prompt: Text(String(localized: "For example: VoiceOver stops reading Safari search results")), axis: .vertical)
                    .labelsHidden()
            }
            Section(String(localized: "Steps to make it happen again")) {
                TextField(String(localized: "Steps to make it happen again"), text: $steps,
                          prompt: Text(String(localized: "1. Open Safari. 2. Search for something. 3. …")), axis: .vertical)
                    .labelsHidden()
            }
            Section(String(localized: "What should have happened?")) {
                TextField(String(localized: "What should have happened?"), text: $expected,
                          prompt: Text(String(localized: "Expected result")), axis: .vertical)
                    .labelsHidden()
            }
            Section(String(localized: "Details added automatically")) {
                Text(BugReport.details).textSelection(.enabled)
            }
            Section {
                if summary.isEmpty {
                    Text(String(localized: "Fill in What happened first. The three buttons below work once it has text."))
                }
                Button(String(localized: "Copy Report and Open Feedback Assistant")) {
                    copy()
                    NSWorkspace.shared.open(URL(string: "applefeedback://")!)
                    Announcer.say(String(localized: "Report copied. In Feedback Assistant, start a new report and paste it."))
                }
                .disabled(summary.isEmpty)
                Button(String(localized: "Email to Apple Accessibility")) {
                    var mail = URLComponents(string: "mailto:accessibility@apple.com")!
                    mail.queryItems = [.init(name: "subject", value: "VoiceOver bug: \(summary.prefix(80))"),
                                       .init(name: "body", value: report)]
                    if let url = mail.url { NSWorkspace.shared.open(url) }
                }
                .disabled(summary.isEmpty)
                Button(String(localized: "Copy Report")) {
                    copy()
                    Announcer.say(String(localized: "Report copied"))
                }
                .disabled(summary.isEmpty)
                Text(String(localized: "Feedback Assistant reports reach Apple's engineers directly. Apple's accessibility team also reads email to accessibility@apple.com. You can also share the bug with the community on AppleVis."))
                    .helpText()
            }
        }
        .formStyle(.grouped)
        .windowSize(width: 600, height: 640)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }
}
