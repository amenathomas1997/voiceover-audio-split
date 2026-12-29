// Hotkeys.swift — a right-hand modifier (Right Option by default) + a command key,
// anywhere on the Mac. Which key runs which command is in Commands.swift and can
// be changed in Settings; digits 1 to 9 apply presets. After the layer key, the
// next key on its own runs its command (slash lists them, Escape cancels).
// The left-hand key of the same kind is left alone, so for example Left Option +
// arrows still move by word in text.
// Needs Accessibility permission (System Settings > Privacy & Security).
//
// Every key pressed on the Mac passes through the listener here before it reaches
// VoiceOver or any app, so the listener has a thread of its own. On the main thread
// (where it used to be) each key waited for whatever the app was doing at that
// moment, and VoiceOver felt slow; when the main thread was stuck, macOS switched
// the listener off and the shortcuts were gone until the app was restarted.

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import os

enum Hotkeys {
    private enum Action: Equatable {
        case command(Command)
        case preset(Int)
        case user(UUID)
        case layerHelp
    }

    private static func action(for keyCode: Int64) -> Action? {
        if let command = KeyMap.commandForKey[keyCode] { return .command(command) }
        if let user = KeyMap.userCommandForKey[keyCode] { return .user(user) }
        return Key.presetDigits[keyCode].map(Action.preset)
    }

    /// After the layer key, the next key on its own (within a few seconds) runs its command.
    nonisolated(unsafe) private static var layerUntil: Date?

    /// Device-dependent modifier bits (IOLLEvent.h): which physical key is down.
    private static func bits(for modifier: ShortcutModifier) -> (flag: CGEventFlags, right: UInt64, left: UInt64) {
        switch modifier {
        case .option: (.maskAlternate, 0x40, 0x20)
        case .command: (.maskCommand, 0x10, 0x08)
        case .control: (.maskControl, 0x2000, 0x01)
        case .shift: (.maskShift, 0x04, 0x02)
        }
    }

    typealias KeyObserver = (Int64, CGEventFlags, NSEvent?) -> Bool

    /// What the key thread needs to know, set from the main thread.
    private struct Shared {
        var modifier = ShortcutModifier.option
        var observer: KeyObserver?
        var answerWaiting = false
        var layerWaits = false
        /// The app's own menu is open: the keys are the menu's for now.
        var menuOpen = false
        /// The observer only works in this app's own windows, and whether the app is in front.
        var observerNeedsThisApp = false
        var appInFront = false

        /// Whether a key should be shown to the observer at all.
        var asksObserver: Bool { Hotkeys.asksObserver(set: observer != nil, needsThisApp: observerNeedsThisApp, appInFront: appInFront) }
    }

    /// Whether a key is shown to the observer: there is one, and it isn't one that only
    /// works in this app while another app is in front. Apart from the lock, for the tests.
    static func asksObserver(set: Bool, needsThisApp: Bool, appInFront: Bool) -> Bool {
        set && (!needsThisApp || appInFront)
    }
    private static let shared = OSAllocatedUnfairLock<Shared>(uncheckedState: Shared())

    /// The listener, and the two notes below it, belong to the key thread alone.
    nonisolated(unsafe) private static var tap: CFMachPort?
    /// Keys whose press was taken as a shortcut; their release is taken too, so
    /// VoiceOver and other apps never see half of a keystroke.
    nonisolated(unsafe) private static var swallowedKeys = Set<Int64>()
    /// The right-hand key that starts a shortcut. Set on the main thread when the setting changes.
    static var modifier: ShortcutModifier {
        get { shared.withLockUnchecked { $0.modifier } }
        set { shared.withLockUnchecked { $0.modifier = newValue } }
    }
    /// How long the layer key waits for the command's key. It was four seconds, and what
    /// was pressed after them went to the app in front, without a word. The layer is there
    /// for whoever can't hold two keys at once, and may well be slow.
    static let layerSeconds: TimeInterval = 20
    /// Whether it waits until a key is pressed, however long that takes (a setting).
    static var layerWaits: Bool {
        get { shared.withLockUnchecked { $0.layerWaits } }
        set { shared.withLockUnchecked { $0.layerWaits = newValue } }
    }

    /// Until when the next key belongs to the layer.
    static func layerEnds(waits: Bool, from now: Date = Date()) -> Date { waits ? .distantFuture : now.addingTimeInterval(layerSeconds) }

    /// Whether a key pressed with the layer open is no layer key: it is held with Command,
    /// Control or Option, other than the app's own modifier, or with the VO keys.
    static func leavesLayer(_ flags: CGEventFlags, own modifier: ShortcutModifier, capsLockHeld held: Bool = KeyCombo.capsLockHeld) -> Bool {
        let others = CGEventFlags([.maskCommand, .maskControl, .maskAlternate]).subtracting(bits(for: modifier).flag)
        return !flags.intersection(others).isEmpty || KeyCombo.isVO(flags, capsLockHeld: held)
    }

    /// On the key thread: the layer is open, and says so when its time is up.
    private static func openLayer(waits: Bool) {
        let until = layerEnds(waits: waits)
        layerUntil = until
        guard !waits else { return }
        let end = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + layerSeconds, 0, 0, 0) { _ in
            // (Not if it was used, or opened again since.)
            guard layerUntil == until else { return }
            layerUntil = nil
            MainRunLoop.perform { Announcer.say(String(localized: "Layer cancelled")) }
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), end, .commonModes)
    }

    /// While set (VoiceOver lessons and practice, the typing trainer), sees every key press
    /// first, with the key event for its characters; returning true takes the key. Set it
    /// on the main thread; it is asked there too.
    static var keyObserver: KeyObserver? {
        get { shared.withLockUnchecked { $0.observer } }
        set {
            shared.withLockUnchecked {
                $0.observer = newValue
                $0.observerNeedsThisApp = false
            }
            keyObserverGeneration &+= 1
            keyObserverIsBrief = false
            // Whoever had the keys can notice it no longer does (Screen OCR leaves its mode).
            NotificationCenter.default.post(name: observerChanged, object: nil)
        }
    }
    /// While set (a sound change waiting to be kept or undone), the shortcut modifier with
    /// Return answers yes and with Escape answers no, wherever the keyboard is. That way
    /// the question doesn't have to take the keyboard away from the app being used.
    /// Set and called on the main thread.
    nonisolated(unsafe) static var answer: ((Bool) -> Void)? {
        didSet {
            let waiting = answer != nil
            shared.withLockUnchecked { $0.answerWaiting = waiting }
        }
    }
    /// Whose question the answer keys belong to ("" for nobody's): a sound change to keep
    /// or undo, or a question asked aloud. Main thread.
    nonisolated(unsafe) private(set) static var answerOwner = ""

    /// Gives the answer keys to `owner`'s question.
    static func setAnswer(for owner: String, _ handler: @escaping (Bool) -> Void) {
        answerOwner = owner
        answer = handler
    }

    /// Lets go of the answer keys, if they are still this owner's.
    static func clearAnswer(of owner: String) {
        guard answerOwner == owner else { return }
        answerOwner = ""
        answer = nil
    }

    /// Whether the app's own menu, opened with its key, is up. While it is, the app's
    /// shortcuts are not taken: the keys are the menu's, and a shortcut then is most likely
    /// a finger that slipped. (Seen on 8 December 2026 in the log of the developer's Mac:
    /// the key for Report a Bug to Apple, which is beside the menu's key, came six tenths
    /// of a second after the menu's key, and its window opened underneath the open menu,
    /// to be found later among "windows I never asked for". The menu's own key pressed a
    /// second time opened a second menu on top of the first.) Only the menu opened with the
    /// key is counted, because that one is put back in one certain place (see `popUpMenu`).
    /// Set on the main thread.
    static var menuIsOpen: Bool {
        get { shared.withLockUnchecked { $0.menuOpen } }
        set { shared.withLockUnchecked { $0.menuOpen = newValue } }
    }

    /// Set, after taking the keys, by an observer that only works in one of this app's own
    /// windows (the lessons, practice, the typing trainer). While another app is in front
    /// such an observer isn't asked at all, so the keys typed there go straight on. Without
    /// this, a lessons window left open in the background sent every key pressed on the Mac
    /// by way of this app's main thread, for as long as the window stayed open.
    /// Set on the main thread.
    static var keyObserverOnlyInThisApp: Bool {
        get { shared.withLockUnchecked { $0.observerNeedsThisApp } }
        set {
            watchAppInFront()
            let inFront = NSApplication.shared.isActive
            shared.withLockUnchecked {
                $0.observerNeedsThisApp = newValue
                $0.appInFront = inFront
            }
        }
    }

    nonisolated(unsafe) private static var watchingAppInFront = false

    /// Keeps the key thread told whether this app is the one in front.
    private static func watchAppInFront() {
        guard !watchingAppInFront else { return }
        watchingAppInFront = true
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            shared.withLockUnchecked { $0.appInFront = true }
        }
        center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            shared.withLockUnchecked { $0.appInFront = false }
        }
    }

    /// How long a key waits for an observer on the main thread before it goes on to the app
    /// in front. Longer than this and typing itself would feel held up.
    static let observerPatience: TimeInterval = 0.25
    /// How much longer a key waits once an observer has begun looking at it. An observer
    /// answers in well under a thousandth of a second; one that takes this long is stuck,
    /// and the key goes on to the app in front rather than wait on it without end.
    static let observerLimit: TimeInterval = 0.5
    /// Posted whenever the observer is set or cleared.
    static let observerChanged = Notification.Name("VoiceOverAudioSplit.keyObserverChanged")
    /// Set, after taking the keys, by an observer that only waits a few seconds for one key
    /// (the resource monitor's digit): another feature may take over from it.
    nonisolated(unsafe) static var keyObserverIsBrief = false
    /// Changes each time the observer is set, so a short-lived observer (the resource monitor's
    /// digit) clears only itself, never a lesson that took over meanwhile.
    nonisolated(unsafe) private(set) static var keyObserverGeneration = 0

    static var isTrusted: Bool { AXIsProcessTrusted() }

    nonisolated(unsafe) private static var started = false

    /// Listens on a thread of its own, which waits for as long as macOS doesn't allow it.
    /// Asks for nothing itself: see KeysAtLaunch.swift. Call on the main thread.
    static func start() {
        guard !started else { return }
        started = true
        let thread = Thread { run() }
        thread.name = "VoiceOverAudioSplit.keys"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    // MARK: Windows that take keys

    /// The lessons, VoiceOver Practice and the Typing Trainer take every key through the
    /// listener, and the listener exists only once macOS allows it (the Accessibility
    /// permission). Without it they asked for keys that could never arrive and said
    /// nothing: a beginner pressed Return at the welcome and nothing happened. For the
    /// tests, `isGranted` stands in for the real permission.
    enum KeysPermission {
        nonisolated(unsafe) static var isGranted: () -> Bool = { Hotkeys.isTrusted }

        static var needed: String {
            String(localized: "This takes the keys you press, and macOS hasn't allowed that yet, so no key here would be answered. In this window, choose Open Accessibility Settings and turn on VoiceOver Audio Split. Then come back and start again.")
        }

        static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

        /// True when keys will be taken. If not, says what to do (after `seconds`, so a
        /// window that has just opened can say its name first).
        static func check(sayAfter seconds: TimeInterval = 0) -> Bool {
            guard !isGranted() else { return true }
            if seconds > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { Announcer.say(needed) }
            } else {
                Announcer.say(needed)
            }
            return false
        }
    }

    /// Whether a key is shown to the observer at all: not one that works in the app's own
    /// windows while a menu or pop-up is being tracked there.
    static func observerSeesKey(needsThisApp: Bool, menuTracking: Bool) -> Bool { !(needsThisApp && menuTracking) }

    /// A repeat goes where the key's first press went.
    static func takesRepeat(firstPressTaken: Bool) -> Bool { firstPressTaken }

    // MARK: Secure keyboard entry

    /// Follows whether another app holds secure keyboard entry. While one does (a password
    /// being typed, Terminal's Secure Keyboard Entry, an app that forgot to let go), macOS
    /// gives no key to any listener: every shortcut is dead, Right Option keys type symbols,
    /// and the listener still says it is on. Apart from the clock, for the tests.
    struct SecureTyping {
        /// Looks, ten seconds apart, before anything is said: a password takes a moment to type.
        static let patience = 3
        /// Said again no sooner than this, however often it comes and goes.
        static let quietFor: TimeInterval = 3600
        private var looks = 0
        private var saidAt: TimeInterval?
        private(set) var paused = false

        enum Change: Equatable { case none, paused(say: Bool), back }

        mutating func look(secure: Bool, now: TimeInterval) -> Change {
            guard secure else {
                looks = 0
                guard paused else { return .none }
                paused = false
                return .back
            }
            looks += 1
            guard looks >= Self.patience, !paused else { return .none }
            paused = true
            let say = saidAt.map { now - $0 >= Self.quietFor } ?? true
            if say { saidAt = now }
            return .paused(say: say)
        }
    }

    /// The app holding secure keyboard entry, or nil when none does or it is this app (its
    /// own key field in Settings) or the lock screen.
    static func secureTypingHolder() -> (pid: pid_t, name: String?)? {
        guard IsSecureEventInputEnabled() else { return nil }
        // macOS says who in the session's description. The key isn't documented, so its
        // absence is only "some app".
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let pid = (session?["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value ?? 0
        if pid == getpid() { return nil }
        if (session?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue == true { return nil }
        let app = pid > 0 ? NSRunningApplication(processIdentifier: pid) : nil
        if app?.bundleIdentifier == "com.apple.loginwindow" { return nil }
        return (pid, app?.localizedName)
    }

    static func secureTypingMessage(holder name: String?) -> String {
        if let name, !name.isEmpty {
            return String(localized: "Keyboard shortcuts are paused: \(name) is holding secure keyboard entry, which keeps every key from other apps. They come back when it lets go.")
        }
        return String(localized: "Keyboard shortcuts are paused: another app is holding secure keyboard entry, which keeps every key from other apps. They come back when it lets go.")
    }

    /// For the diagnostics report. No app is named there.
    static var secureTypingSummary: String {
        secureTypingHolder() == nil ? "no" : "yes: shortcuts are paused for as long as it lasts"
    }

    /// The key thread: makes the listener, waiting for permission if it has to, then serves it.
    private static func run() {
        var waiting = false
        while !installTap() {
            if !waiting { log("Waiting for Accessibility permission.") }
            waiting = true
            Thread.sleep(forTimeInterval: 2)
        }
        // macOS switches a listener off when the app is slow to answer, and says so only
        // through the listener itself. Looked at every few seconds as well, a listener that
        // stayed off is found and switched back on. (On this thread, so it still happens
        // while the main thread is busy.)
        var stillOff = false
        var secureTyping = SecureTyping()
        let check = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 10, 10, 0, 0) { _ in
            // Another app holding secure keyboard entry leaves the listener on and deaf.
            // Said once it has lasted half a minute, with the user there to hear it.
            let holder = Away.isAway ? nil : secureTypingHolder()
            switch secureTyping.look(secure: holder != nil, now: ProcessInfo.processInfo.systemUptime) {
            case .paused(let say):
                log("Shortcuts are paused: another app holds secure keyboard entry.")
                if say { MainRunLoop.perform { if Preferences.shared.announceAppTrouble { Announcer.say(secureTypingMessage(holder: holder?.name)) } } }
            case .back: log("Shortcuts are back: secure keyboard entry was let go.")
            case .none: break
            }
            guard let tap, !CGEvent.tapIsEnabled(tap: tap) else {
                stillOff = false
                return
            }
            CGEvent.tapEnable(tap: tap, enable: true)
            // Said once, not every ten seconds for as long as it won't come back on (the
            // Accessibility permission taken away while the app runs).
            if !stillOff { log("The shortcut listener was off; switched back on.") }
            stillOff = true
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), check, .commonModes)
        CFRunLoopRun()
    }

    /// Whether the calling thread is the one the listener runs on. For the self-check.
    static var onKeyThread: Bool { Thread.current.name == "VoiceOverAudioSplit.keys" }

    /// Makes the listener on the calling thread, which must be the key thread.
    private static func installTap() -> Bool {
        guard tap == nil else { return true }
        // Not tried before macOS allows it. It can't work then, and it was tried every two
        // seconds, which might make macOS ask by itself.
        guard isTrusted else { return false }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        // Listen at the hardware level, ahead of other listeners: VoiceOver also
        // reads keys there, and in places where its Quick Nav letter keys are on it
        // would otherwise take keys such as D and X before this app sees them.
        // Fall back to the session level if the hardware level isn't allowed.
        var level = "hardware"
        var created = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: { _, type, event, _ in Hotkeys.handle(type, event) },
                                        userInfo: nil)
        if created == nil {
            level = "session"
            created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: { _, type, event, _ in Hotkeys.handle(type, event) },
                                        userInfo: nil)
        }
        guard let newTap = created else { return false }
        tap = newTap
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0), .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        log("Listening for shortcuts at the \(level) level.")
        return true
    }

    /// Asks an observer about a key. Observers work with the app's windows, so they're asked
    /// on the main thread; if that thread is busy for longer than a key should ever wait, the
    /// key goes on to the app in front and the observer isn't asked about it after all.
    private static func ask(_ observer: @escaping KeyObserver, _ keyCode: Int64, _ event: CGEvent) -> Bool {
        enum Stage { case waiting, asking, givenUp }
        final class Answer: @unchecked Sendable { var taken = false }
        let stage = OSAllocatedUnfairLock(initialState: Stage.waiting)
        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        let flags = event.flags
        nonisolated(unsafe) let copy = event.copy()
        // Through the main run loop, so the answer comes while a menu or dialog is open too.
        MainRunLoop.perform {
            let go = stage.withLock { stage -> Bool in
                guard stage == .waiting else { return false }
                stage = .asking
                return true
            }
            guard go else { return }
            // With a menu or a pop-up open, its keys are its own. A window's observer (the
            // lessons, practice, the typing trainer) only checked that its window was in
            // front, which it still is: Return in the Student pop-up answered the lessons'
            // welcome and started a lesson for the wrong student, and Escape ended the
            // welcome instead of closing the menu.
            let needsThisApp = shared.withLockUnchecked { $0.observerNeedsThisApp }
            if observerSeesKey(needsThisApp: needsThisApp, menuTracking: RunLoop.main.currentMode == .eventTracking) {
                answer.taken = observer(keyCode, flags, copy.flatMap { NSEvent(cgEvent: $0) })
            }
            done.signal()
        }
        if done.wait(timeout: .now() + observerPatience) == .success { return answer.taken }
        let givenUp = stage.withLock { stage -> Bool in
            guard stage == .waiting else { return false }
            stage = .givenUp
            return true
        }
        if givenUp {
            log("A key went on without its lesson or practice seeing it: the app was busy.")
            return false
        }
        // It is being asked this very moment: its answer is on the way. Not waited for
        // without end, though: every key on the Mac is behind this one.
        if done.wait(timeout: .now() + observerLimit) == .success { return answer.taken }
        log("A key went on while its lesson or practice was still looking at it.")
        return false
    }

    private static func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables slow or idle taps; switch it straight back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        #if DEBUG
        if event.getIntegerValueField(.eventSourceUserData) == checkMark {
            if type == .keyDown { checkSeen?(onKeyThread) }
            return nil
        }
        #endif
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            return swallowedKeys.remove(keyCode) != nil ? nil : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        // A repeat goes where the key's first press went. One whose first press was taken
        // is taken too, so it doesn't reach VoiceOver or type into the app (and so a held
        // layer key doesn't cancel the layer). One whose first press went to the app stays
        // the app's until the key is let go, whatever is pressed beside it: hold Left Arrow
        // in a virtual machine or a remote desktop and then press Right Option, and the
        // repeats used to match a shortcut, the key was taken from then on, its release
        // with it, and the other machine had a key stuck down. (Nothing was ever done on a
        // repeat. Found in the audit of 9 December 2026.)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if isRepeat { return Self.takesRepeat(firstPressTaken: swallowedKeys.contains(keyCode)) ? nil : Unmanaged.passUnretained(event) }

        let state = shared.withLockUnchecked { $0 }
        if state.asksObserver, let observer = state.observer, !isRepeat, ask(observer, keyCode, event) {
            swallowedKeys.insert(keyCode)
            return nil
        }

        // Layer: take the next key press, the app's own modifier still held or not. One with
        // another modifier is a shortcut of the app in front or of VoiceOver: the layer was
        // given up, and in the twenty seconds it stays open "Command S" silenced VoiceOver
        // and saved nothing. That ends the layer, with a tone, and the key goes on. (No words:
        // they would cut off what VoiceOver says for that key.)
        if let until = layerUntil {
            layerUntil = nil
            if until > Date(), leavesLayer(event.flags, own: state.modifier) {
                log("Layer closed by another app's shortcut.")
                MainRunLoop.perform { Tones.play(.quieter) }
            } else if until > Date() {
                swallowedKeys.insert(keyCode)
                // Slash by where it is on a US keyboard, and by what types one on this keyboard.
                let slash = keyCode == Key.slash || KeyboardLayout.typesSlash(keyCode, shift: event.flags.contains(.maskShift))
                let action: Action? = keyCode == Key.escape ? nil : slash ? .layerHelp : action(for: keyCode)
                log("Layer key: \(keyCode)")
                MainRunLoop.perform {
                    if let action, action != .command(.layer) { perform(action) } else { Announcer.say(String(localized: "Layer cancelled")) }
                }
                return nil
            }
        }

        let flags = event.flags
        let (flag, rightBit, leftBit) = bits(for: state.modifier)
        let otherModifiers = CGEventFlags([.maskCommand, .maskControl, .maskShift, .maskAlternate]).subtracting(flag)
        if state.answerWaiting, keyCode == Key.returnKey || keyCode == Key.escape,
           flags.contains(flag), flags.rawValue & rightBit != 0, flags.rawValue & leftBit == 0,
           flags.intersection(otherModifiers).isEmpty {
            swallowedKeys.insert(keyCode)
            if !isRepeat {
                log("Shortcut: answer \(keyCode == Key.returnKey ? "yes" : "no")")
                MainRunLoop.perform { answer?(keyCode == Key.returnKey) }
            }
            return nil
        }
        guard let action = action(for: keyCode),
              flags.contains(flag),
              flags.rawValue & rightBit != 0,
              flags.rawValue & leftBit == 0,
              flags.intersection(otherModifiers).isEmpty
        else {
            // Passed on whole: forget any old taken press of this key whose release was missed
            // (for example in a password field), so this release reaches the app.
            swallowedKeys.remove(keyCode)
            return Unmanaged.passUnretained(event)
        }

        // Swallow the key either way so held keys don't type into the focused app.
        swallowedKeys.insert(keyCode)
        // With the app's own menu open, the key is taken and nothing is done: see `menuIsOpen`.
        if state.menuOpen {
            if !isRepeat { log("Shortcut: \(action) not taken: the app's menu is open.") }
            return nil
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            log("Shortcut: \(action)")
            if action == .command(.layer) { openLayer(waits: state.layerWaits) }
            // A command may open the menu or a dialog: never as a job of the main queue.
            MainRunLoop.perform { perform(action) }
        }
        return nil
    }

    #if DEBUG
    /// Marks the self-check's own key presses, so the listener takes them and no app sees them.
    static let checkMark: Int64 = 0x564F4153
    /// Called on the key thread when a marked key arrives; says whether it came on that thread.
    nonisolated(unsafe) static var checkSeen: ((Bool) -> Void)?
    /// Whether the listener exists yet. For the self-check.
    static var isListening: Bool { tap != nil }
    #endif

    private static func perform(_ action: Action) {
        // In input help, every key except input help itself says what it does instead.
        if InputHelp.isOn && action != .command(.inputHelp) {
            switch action {
            case .command(let command): InputHelp.describe(command.title, key: KeyMap.key(for: command)?.name)
            case .preset(let number):
                let presets = Preferences.shared.presets
                InputHelp.describe(number <= presets.count ? String(localized: "Preset \(presets[number - 1].name)")
                                                           : String(localized: "Preset \(number), not set up"),
                                   key: "\(number)")
            case .user(let id):
                InputHelp.describe(Preferences.shared.userCommands.first { $0.id == id }?.name ?? String(localized: "Your command"), key: nil)
            case .layerHelp: InputHelp.describe(String(localized: "Lists the layer keys"), key: String(localized: "Slash"))
            }
            return
        }
        switch action {
        case .command(let command): Controller.shared.run(command)
        case .preset(let number): Controller.shared.applyPreset(number: number)
        case .user(let id): UserCommands.run(id)
        case .layerHelp: Announcer.say(KeyMap.spokenList)
        }
    }
}
