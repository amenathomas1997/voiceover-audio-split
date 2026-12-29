// AXTools.swift — reading other apps' controls through the macOS accessibility
// interface (the same one VoiceOver uses), for custom labels, place markers and
// "do it for me". Needs the Accessibility permission the shortcuts already use.
// Calls can be slow when an app is busy, so don't call from the main thread.

import AppKit
import ApplicationServices
import os

enum AX {
    /// How long to wait for an app to answer. The default is about six seconds per
    /// question, which would stall these features for minutes on a frozen app.
    static let timeout: Float = 1

    /// The time limit for every element this app asks about, set once. Set on an app's own
    /// element it covers only that one element: its windows and controls kept the six-second
    /// default, so walking a busy app's controls could take minutes.
    private static let limitEverything: Void = {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), timeout)
    }()

    /// An app's accessibility element, with the shorter timeout.
    static func application(_ pid: pid_t) -> AXUIElement {
        _ = limitEverything
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, timeout)
        return element
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// An app's windows: those it lists, then its main and focused windows when the list
    /// lacks them. The list holds only the windows on the Space in front (measured on
    /// 7 December 2026: none at all for an app on another Space, or with the user in a
    /// full-screen app), and the main and focused windows still answer from there. Asking
    /// the list alone, "mute me" answered "no meeting is open" from inside a meeting.
    static func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let listed = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success
            ? (value as? [AXUIElement] ?? []) : []
        return joined(listed, [element(app, kAXMainWindowAttribute), element(app, kAXFocusedWindowAttribute)])
    }

    /// `listed`, then each of `others` that isn't in it yet.
    static func joined(_ listed: [AXUIElement], _ others: [AXUIElement?]) -> [AXUIElement] {
        var all = listed
        for case let other? in others where !all.contains(where: { CFEqual($0, other) }) { all.append(other) }
        return all
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    /// The names of the attributes an element has.
    static func attributeNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    /// The control an element stands in.
    static func parent(_ element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// The names of what can be done with an element: macOS' own ("AXPress"), and the app's
    /// own ("Name:Favorite" and two more lines).
    static func actionNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    /// Screen frame, top-left based like VoiceOver's bounds.
    static func frame(_ element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success else { return nil }
        // Some apps return something other than a position or size here.
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero, extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: point, size: extent)
    }

    static func pid(_ element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    /// What a person would call the element: its title, description, value or help.
    static func text(_ element: AXUIElement) -> String {
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute] {
            let text = string(element, attribute).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return String(text.prefix(200)) }
        }
        return ""
    }

    /// What a field is called: its title, description, placeholder or help, but not its
    /// contents.
    static func label(_ element: AXUIElement) -> String {
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] {
            let text = string(element, attribute).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return String(text.prefix(200)) }
        }
        return ""
    }

    static func pressResult(_ element: AXUIElement) -> AXError {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    static func focus(_ element: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    // MARK: Whether other apps answer

    /// Whether macOS lets this app ask other apps about their controls at all.
    ///
    /// The sandbox refuses it unless the app carries an exception for the accessibility
    /// server (`com.apple.axserver`, in the entitlements). Up to 1.4.1 the app carried
    /// none: with the permission granted, every question to another app still failed at
    /// once, so the meeting commands, the window switcher, Do It for Me, custom labels,
    /// place markers and the progress tones found nothing, and none of them said why.
    /// Apple may refuse it again one day, so the features ask here first and say so.
    enum Reach: String {
        case unknown, yes, refused
    }

    /// What the answers of apps that are always running say. "Cannot complete" from every
    /// one of them is the sandbox's refusal: a single busy app would not be all of them.
    static func whetherOthersAnswer(trusted: Bool, answers: [AXError]) -> Reach {
        guard trusted, !answers.isEmpty else { return .unknown }
        if answers.contains(.success) { return .yes }
        return answers.allSatisfy { $0 == .cannotComplete } ? .refused : .unknown
    }

    private static let reachKnown = OSAllocatedUnfairLock(initialState: (reach: Reach.unknown, asked: Date.distantPast))
    private static let reachQueue = DispatchQueue(label: "VoiceOverAudioSplit.reach", qos: .utility)

    /// The last answer, for any thread. It is never asked for on the caller's thread (the
    /// main thread reads this); while it isn't a yes, it is asked for again in the
    /// background once it is a minute old.
    static var reach: Reach {
        guard Edition.readsOtherApps else { return .refused }
        let known = reachKnown.withLock { $0 }
        if known.reach != .yes, Date().timeIntervalSince(known.asked) > 60 { checkReach() }
        return known.reach
    }

    /// Asks the Finder and the Dock, which are always there, what they are. `done` hears
    /// the answer on a background queue.
    static func checkReach(then done: ((Reach) -> Void)? = nil) {
        reachQueue.async {
            // A copy signed without the exception doesn't ask: each question would only be
            // one more refusal in macOS' log.
            guard Edition.readsOtherApps else { done?(.refused); return }
            var answers: [AXError] = []
            for bundle in ["com.apple.finder", "com.apple.dock"] {
                guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { continue }
                var value: CFTypeRef?
                answers.append(AXUIElementCopyAttributeValue(application(app.processIdentifier), kAXRoleAttribute as CFString, &value))
            }
            let now = whetherOthersAnswer(trusted: AXIsProcessTrusted(), answers: answers)
            let before = reachKnown.withLock { known -> Reach in
                let before = known.reach
                known = (now, Date())
                return before
            }
            if now != before { log("Other apps' controls can be read: \(now.rawValue) (answers: \(answers.map(\.rawValue)))") }
            done?(now)
        }
    }

    /// What a feature says when macOS refuses.
    static var refusedMessage: String {
        guard Edition.readsOtherApps else {
            return String(localized: "This copy of VoiceOver Audio Split can't read other apps' controls, so it doesn't have this command.")
        }
        return String(localized: "macOS isn't letting VoiceOver Audio Split read other apps' controls, so this can't work right now. Save a diagnostics report from the menu and send it to us.")
    }

    /// The element in the middle of what the VoiceOver cursor is on.
    static func underVoiceOverCursor() -> AXUIElement? {
        guard let bounds = VoiceOverText.cursorBounds() else { return nil }
        return element(atMiddleOf: bounds)
    }

    /// The element in the middle of a rectangle on the screen. Off the main thread, nil
    /// when the place is in one of this app's own windows: see `ScreenPlace`.
    static func element(atMiddleOf bounds: CGRect) -> AXUIElement? {
        guard Edition.readsOtherApps else { return nil }
        var found: AXUIElement?
        let point = CGPoint(x: bounds.midX, y: bounds.midY)
        let onMain = Thread.isMainThread
        let asked: AXUIElement
        switch onMain ? ScreenPlace.anyone : ScreenPlace.whose(point) {
        case .thisApp:
            return nil
        case .app(let owner):
            asked = application(owner)
        case .anyone:
            asked = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(asked, timeout)
        }
        guard AXUIElementCopyElementAtPosition(asked, Float(point.x), Float(point.y), &found) == .success, let found
        else { return nil }
        // It should not happen (a window of this app's that opened in between): the answer
        // isn't handed on, since every further question about it would be answered the same way.
        if !onMain, pid(found) == getpid() {
            ScreenPlace.noteAnsweredHere()
            return nil
        }
        return found
    }

    /// The front app's focused window.
    static func frontWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = application(app.processIdentifier)
        return self.element(element, kAXFocusedWindowAttribute) ?? self.element(element, kAXMainWindowAttribute)
    }

    /// Every element below `root`, depth first, up to `limit` elements.
    /// Stops after `seconds` too, so a slow app can't hold things up for long.
    static func descendants(of root: AXUIElement, limit: Int = 6000, seconds: TimeInterval = 8) -> [AXUIElement] {
        MainThreadRule.check("walking another app's controls")
        var result: [AXUIElement] = []
        var stack = [root]
        let deadline = Date().addingTimeInterval(seconds)
        while let next = stack.popLast(), result.count < limit, Date() < deadline {
            result.append(next)
            stack.append(contentsOf: children(next).reversed())
        }
        return result
    }

    /// Moves the VoiceOver cursor to an element: scrolls it into view, puts the
    /// mouse pointer on it, and asks VoiceOver to follow the pointer.
    static func moveVoiceOverCursor(to element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, "AXScrollToVisible" as CFString)
        guard let frame = frame(element), frame.width > 0, frame.height > 0 else { return false }
        CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: frame.midY))
        return VoiceOverText.run("perform command \"move voiceover cursor to mouse pointer\"") != nil
    }
}

/// Whose window a place on the screen is in, for a question about what is there.
///
/// A question about a place inside one of this app's own windows is never sent anywhere:
/// macOS answers it inside the app, on the thread that asked. AppKit and SwiftUI only
/// allow that on the main thread, and SwiftUI stops the app when it finds itself anywhere
/// else. That ended the app three times for a TestFlight tester in November 2026, with
/// automatic image descriptions on and the VoiceOver cursor in one of the app's windows.
/// So off the main thread the app first looks at whose window the place is in.
enum ScreenPlace: Equatable {
    /// None of this app's windows is there: macOS finds the app that is.
    case anyone
    /// One of this app's own windows is in front there. Not to be asked off the main thread.
    case thisApp
    /// Another app's window is in front of one of this app's: that app is asked itself.
    case app(pid_t)

    /// A window as the window server lists it. Bounds are counted from the top left of the
    /// main screen, as accessibility and VoiceOver give places.
    struct Window {
        var owner: pid_t
        var number: Int
        var layer: Int
        var bounds: CGRect
        var alpha: Double = 1
    }

    /// From the Dock's level up, other apps' windows are the system's furniture: the Dock,
    /// Notification Center, the menu bar and VoiceOver's own cursor each have a window
    /// that covers the whole screen, and none of them answers for what is under it.
    static let furnitureLayer = Int(CGWindowLevelForKey(.dockWindow))

    /// Whose `point` is, given the windows on the screen from front to back.
    /// `clickThrough` holds the numbers of this app's windows that let clicks through (the
    /// focus frame and the captions): a question passes through them as a click does.
    static func whose(_ point: CGPoint, among windows: [Window], me: pid_t, clickThrough: Set<Int>) -> ScreenPlace {
        let there = windows.filter { $0.alpha > 0 && $0.bounds.contains(point) }
        func isMine(_ window: Window) -> Bool { window.owner == me && !clickThrough.contains(window.number) }
        guard there.contains(where: isMine) else { return .anyone }
        for window in there {
            if isMine(window) { return .thisApp }
            if window.owner != me, (0..<furnitureLayer).contains(window.layer) { return .app(window.owner) }
        }
        return .thisApp
    }

    /// Whose `point` is right now. Asks the window server only, so any thread may call it.
    static func whose(_ point: CGPoint) -> ScreenPlace {
        whose(point, among: windowsOnScreen(), me: getpid(), clickThrough: clickThrough.withLock { $0 })
    }

    /// The windows on the screen now, from front to back.
    static func windowsOnScreen() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let owner = entry[kCGWindowOwnerPID as String] as? Int,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let frame = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: frame) else { return nil }
            return Window(owner: pid_t(owner), number: number, layer: entry[kCGWindowLayer as String] as? Int ?? 0,
                          bounds: bounds, alpha: entry[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    private static let clickThrough = OSAllocatedUnfairLock(initialState: Set<Int>())

    /// Tells this about a window of the app's that lets clicks through. Main thread.
    static func letsClicksThrough(_ window: NSWindow) {
        let number = window.windowNumber
        guard number > 0 else { return }
        clickThrough.withLock { _ = $0.insert(number) }
    }

    private static let answeredHere = OSAllocatedUnfairLock(initialState: 0)

    /// How often a question asked off the main thread was answered by this app itself all
    /// the same. Should stay at none; the diagnostics report shows it.
    static var answeredHereCount: Int { answeredHere.withLock { $0 } }

    static func noteAnsweredHere() {
        let first = answeredHere.withLock { count -> Bool in
            count += 1
            return count == 1
        }
        if first { logger.fault("A question about a place on the screen was answered by this app itself, off the main thread") }
    }
}

/// Recognizes the same control again later, even without a name: by app, role,
/// identifier or text, and otherwise by where it sits in its window.
struct ElementSignature: Codable, Hashable {
    var bundleID: String
    var role: String
    var identifier: String
    var text: String
    var windowTitle: String
    /// Position and size in its window, in points.
    var x: Int, y: Int, width: Int, height: Int

    init(bundleID: String, role: String, identifier: String = "", text: String = "", windowTitle: String = "",
         frame: CGRect = .zero) {
        self.bundleID = bundleID
        self.role = role
        self.identifier = identifier
        self.text = text
        self.windowTitle = windowTitle
        x = Int(frame.minX.rounded()); y = Int(frame.minY.rounded())
        width = Int(frame.width.rounded()); height = Int(frame.height.rounded())
    }

    init?(_ element: AXUIElement) {
        guard let app = NSRunningApplication(processIdentifier: AX.pid(element)), let bundleID = app.bundleIdentifier else { return nil }
        let window = AX.element(element, kAXWindowAttribute)
        var frame = AX.frame(element) ?? .zero
        if let window, let windowFrame = AX.frame(window) {
            frame.origin = CGPoint(x: frame.minX - windowFrame.minX, y: frame.minY - windowFrame.minY)
        }
        let identifier = AX.string(element, kAXIdentifierAttribute)
        self.init(bundleID: bundleID, role: AX.string(element, kAXRoleAttribute),
                  identifier: identifier.isEmpty ? AX.string(element, "AXDOMIdentifier") : identifier,
                  text: AX.text(element), windowTitle: window.map { AX.string($0, kAXTitleAttribute) } ?? "", frame: frame)
    }

    /// Whether `other` is the same control. Identifiers and text are trusted first;
    /// a control with neither must be in the same place in a window with the same title.
    func matches(_ other: ElementSignature) -> Bool {
        guard bundleID == other.bundleID, role == other.role else { return false }
        if !identifier.isEmpty || !other.identifier.isEmpty { return identifier == other.identifier }
        if !text.isEmpty || !other.text.isEmpty { return text == other.text }
        return windowTitle == other.windowTitle && abs(x - other.x) <= 6 && abs(y - other.y) <= 6
            && abs(width - other.width) <= 6 && abs(height - other.height) <= 6
    }
}
