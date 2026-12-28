// DoItForMe.swift — "find the Submit button", "go to the search field", "press
// Play": Claude reads the names of the controls in the front window and picks the
// one asked for. The VoiceOver cursor is moved there, so the user stays in charge.
// Pressing always needs a confirmation first, and Claude is told never to choose
// pressing for anything that sends, buys, posts or deletes.
// The names and roles of the front window's controls are sent, and the text the window
// shows (static text, cells, headings are listed by their text), only when asked; what
// has been typed into a field is left out.

import AppKit
import SwiftUI

final class DoItModel: ObservableObject {
    static let shared = DoItModel()

    @Published var request = ""
    @Published var busy = false
    @Published var log: [String] = []
    /// A control waiting for the user to confirm pressing it.
    @Published var pendingPress: String?

    /// The app that was in front when the window opened: the one to act on.
    var target: NSRunningApplication?
    /// Asked by voice, with no window open: a press is confirmed by a spoken yes.
    var fromVoice = false
    private var pendingElement: AXUIElement?
    /// The app looked in for the request being worked on. (`target` can change meanwhile.)
    private var working: NSRunningApplication?
    /// The app the waiting control belongs to.
    private var pendingApp: NSRunningApplication?
    /// When the offer had been read out: an offer is good for a while, not for ever.
    private var pendingSince = Date.distantPast
    /// How long an offered press can still be confirmed, counted from the end of the
    /// spoken offer. (It was one minute from before the offer was read out: someone
    /// reading it by braille, or listening slowly, pressed Return and heard "Cancelled".
    /// The press itself still checks that the control is the one that was offered.)
    static let offerSeconds: TimeInterval = 300

    static func offerIsGood(since: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(since) < offerSeconds
    }

    static var expiredMessage: String {
        String(localized: "That offer is more than \(Int(offerSeconds / 60)) minutes old, so nothing was pressed. Ask again.")
    }

    static let system = """
    You help a blind Mac user who uses the VoiceOver screen reader to find and use controls in an app. You get the \
    user's request and a numbered list of the controls in the app's front window, as "[number] role: name". \
    Choose the single control that best fits the request.

    Reply with only a JSON object and nothing else: {"element": number or null, "action": "move" or "press" or \
    "none", "say": "one or two short sentences for the user"}.

    Use "move" to put the VoiceOver cursor on the control; this is the default. Use "press" only when the user \
    clearly asks to press, click, open, play or activate something. Never use "press" for a control that sends, \
    submits, buys, pays, posts, deletes or signs in: use "move" and say what the control does instead. If nothing \
    fits, use "none" with a null element and say what you looked for and what the window does have. The "say" text \
    is read aloud: plain text, no markdown.
    """

    func run() {
        let request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy else { return }
        let voice = fromVoice
        fromVoice = false
        guard !request.isEmpty else { return }
        guard Hotkeys.isTrusted else { return note(String(localized: "Allow keyboard shortcuts in Settings first; this uses the same permission.")) }
        guard AX.reach != .refused else { return note(AX.refusedMessage) }
        guard let target, !target.isTerminated else { return note(String(localized: "Open the app first, then choose Do It for Me.")) }
        fromVoice = voice
        working = target
        busy = true
        forgetPress()
        log.append(String(localized: "You: \(request)"))
        Announcer.say(String(localized: "Looking"))
        let pid = target.processIdentifier
        Task.detached {
            let app = AX.application(pid)
            guard let window = AX.element(app, kAXFocusedWindowAttribute) ?? AX.element(app, kAXMainWindowAttribute) else {
                return await self.finish(String(localized: "That app has no window open."))
            }
            let controls = Self.controls(in: window)
            guard !controls.isEmpty else { return await self.finish(String(localized: "No controls were found in that window.")) }
            let list = controls.enumerated().map { "[\($0.offset)] \($0.element.line)" }.joined(separator: "\n")
            do {
                let reply = try await Claude.send([["role": "user", "content": "Request: \(request)\n\nControls:\n\(list)"]],
                                                  system: Self.system)
                guard let choice = Choice(reply.text) else { return await self.finish(String(localized: "The answer couldn't be understood. Try asking another way.")) }
                let element = choice.element.flatMap { $0 >= 0 && $0 < controls.count ? controls[$0].element : nil }
                await self.act(choice, on: element, named: choice.element.flatMap { $0 >= 0 && $0 < controls.count ? controls[$0].line : nil })
            } catch let failure as Claude.Failure {
                await self.finish(failure.message)
            } catch {
                await self.finish(String(localized: "The request failed."))
            }
        }
    }

    @MainActor
    private func act(_ choice: Choice, on element: AXUIElement?, named name: String?) {
        guard let element, choice.action != "none" else { return finish(choice.say) }
        if choice.action == "press" {
            pendingElement = element
            pendingApp = working
            pendingPress = name
            busy = false
            log.append(choice.say)
            // The control is named from the app itself, not from the AI's answer, and first,
            // so what's about to be pressed is always heard, whatever the AI said.
            let named = String(localized: "The control is \(name ?? "").")
            pendingSince = Date().addingTimeInterval(Announcer.speakingSeconds(named + " " + choice.say))
            if fromVoice {
                fromVoice = false
                return VoiceCommand.shared.askYesNo(named + " " + choice.say + " " + String(localized: "Press it?"),
                                                    otherwise: { [weak self] in self?.forgetPress() }) { [weak self] in self?.confirmPress() }
            }
            Announcer.say(named + " " + choice.say + " " + String(localized: "Press Return to press it, or Escape to cancel."))
            return
        }
        fromVoice = false
        busy = false
        log.append(choice.say)
        moveThere(element, saying: choice.say)
    }

    /// Brings the app back to the front and puts the VoiceOver cursor on the control.
    private func moveThere(_ element: AXUIElement, saying text: String) {
        NSApp.hide(nil)
        working?.activate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) {
            let moved = AX.moveVoiceOverCursor(to: element)
            DispatchQueue.main.async {
                Announcer.say(moved ? text : text + " " + String(localized: "VoiceOver couldn't be moved there."))
            }
        }
    }

    func confirmPress() {
        guard let element = pendingElement, let app = pendingApp, let offered = pendingPress, !app.isTerminated else { return cancelPress() }
        guard Self.offerIsGood(since: pendingSince) else {
            forgetPress()
            return note(Self.expiredMessage)
        }
        forgetPress()
        NSApp.hide(nil)
        app.activate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
            // What was offered is what gets pressed: a page can rename or replace a control
            // after its name has been read out.
            guard Self.line(for: element) == offered else {
                return DispatchQueue.main.async { self.note(String(localized: "That control has changed, so nothing was pressed. Ask again.")) }
            }
            // A slow app can report "couldn't complete" after the press already happened;
            // only press through VoiceOver when the control has no press action at all.
            let result = AX.pressResult(element)
            let pressed = result == .success || result == .cannotComplete
                || ([.actionUnsupported, .attributeUnsupported].contains(result)
                    && AX.moveVoiceOverCursor(to: element) && VoiceOverText.run("tell vo cursor to perform action") != nil)
            // (In the window's "What happened" as well: these were only spoken.)
            DispatchQueue.main.async {
                self.note(pressed ? String(localized: "Pressed") : String(localized: "It couldn't be pressed"))
            }
        }
    }

    func cancelPress() {
        forgetPress()
        note(String(localized: "Cancelled"))
    }

    /// Drops an offered press without a word: the request changed, the window opened again,
    /// a spoken "no" or no answer. A declined press must not fire on a later Return.
    func forgetPress() {
        pendingElement = nil
        pendingApp = nil
        pendingPress = nil
    }

    @MainActor
    private func finish(_ text: String) {
        busy = false
        fromVoice = false
        note(text)
    }

    private func note(_ text: String) {
        log.append(text)
        Announcer.say(text)
    }

    /// The controls worth naming: anything with a name, plus buttons, fields and
    /// links without one, which are described by role and position.
    struct Control {
        let element: AXUIElement
        let line: String
    }

    static let actionable: Set<String> = [
        kAXButtonRole, kAXTextFieldRole, kAXTextAreaRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole,
        kAXMenuButtonRole, kAXComboBoxRole, kAXSliderRole, kAXTabGroupRole, "AXLink", kAXCellRole, kAXRowRole,
        kAXImageRole, "AXHeading", kAXStaticTextRole, "AXSearchField", kAXDisclosureTriangleRole, kAXIncrementorRole,
    ]

    static let editable: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"]

    static func controls(in window: AXUIElement) -> [Control] {
        var result: [Control] = []
        // Finding the elements has its own time limit; naming them starts a new one. (Sharing
        // one, a slow page used it all up being walked and nothing was left to name.)
        let elements = AX.descendants(of: window, limit: 4000)
        let deadline = Date().addingTimeInterval(8)
        for element in elements where result.count < 400 && Date() < deadline {
            if let line = line(for: element) { result.append(Control(element: element, line: line)) }
        }
        return result
    }

    /// How a control is listed and read out, "role: name", or nil for one not worth listing.
    static func line(for element: AXUIElement) -> String? {
        let role = AX.string(element, kAXRoleAttribute)
        guard actionable.contains(role) else { return nil }
        // A field is named by its label or placeholder, never by what's typed in it.
        let text = oneLine(editable.contains(role) ? AX.label(element) : AX.text(element))
        if role == kAXStaticTextRole && text.count < 2 { return nil }
        let roleName = oneLine(AX.string(element, kAXRoleDescriptionAttribute))
        return "\(roleName.isEmpty ? role : roleName): \(text.isEmpty ? "(no name)" : text)"
    }

    /// A name on one line. The list is one control per line, so a name with a line break in
    /// it (a web page can give its controls any name) could pass itself off as another
    /// control, or as part of the request.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// Claude's choice, from the JSON in its reply.
    struct Choice {
        let element: Int?
        let action: String
        let say: String

        init?(_ text: String) {
            guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end,
                  let json = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any],
                  let action = json["action"] as? String else { return nil }
            element = json["element"] as? Int
            self.action = ["move", "press", "none"].contains(action) ? action : "none"
            // One or two sentences were asked for; more than that isn't read out.
            say = String((json["say"] as? String ?? "").prefix(400))
        }
    }
}

struct DoItForMeView: View {
    @ObservedObject var model = DoItModel.shared
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            Section {
                Text(String(localized: "Acting on: \(model.target?.localizedName ?? String(localized: "no app"))"))
                TextField(String(localized: "What should I find or press? For example, the search field, or press Play."), text: $model.request)
                    .focused($focused)
                    .onSubmit { model.pendingPress != nil ? model.confirmPress() : model.run() }
                    // A new request withdraws the old offer: Return must not press the earlier control.
                    .onChange(of: model.request) { _, _ in model.forgetPress() }
                Button(String(localized: "Do It")) { model.run() }
                    .disabled(model.busy || model.request.trimmingCharacters(in: .whitespaces).isEmpty)
                Text(AI.usesOnDevice
                     ? String(localized: "The AI on this Mac reads the names of the controls in that app's front window; nothing is sent anywhere. Nothing is pressed without your confirmation.")
                     : String(localized: "The names of the controls and the text shown in that app's front window are sent to Anthropic. Nothing is pressed without your confirmation."))
                    .helpText()
            }
            if let name = model.pendingPress {
                Section(String(localized: "Press \(name)?")) {
                    HStack {
                        Button(String(localized: "Press")) { model.confirmPress() }
                            .keyboardShortcut(.defaultAction)
                        Button(String(localized: "Cancel")) { model.cancelPress() }
                            .keyboardShortcut(.cancelAction)
                    }
                    Text(String(localized: "The offer stays good for \(Int(DoItModel.offerSeconds / 60)) minutes."))
                }
            }
            Section(String(localized: "What happened")) {
                ForEach(Array(model.log.enumerated().reversed()), id: \.offset) { Text($0.element) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 460)
        .onAppear { focused = true }
    }
}
