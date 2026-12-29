// Assistant.swift — AI features using Claude:
//   * Describe image: a picture of what is under the VoiceOver cursor, described
//     in detail, with follow-up questions (like JAWS Picture Smart AI)
//   * Ask: questions about using the Mac and VoiceOver (like FS Companion)
// Calls the Claude Messages API over HTTPS (there is no official Swift SDK).
// The API key is kept in the Keychain. Pictures are only sent after the user
// allows it once in the window.

import AppKit
import ImageIO
import os
import ScreenCaptureKit
import Security
import SwiftUI

// MARK: - API key

enum APIKey {
    private static let service = "com.fullcircleat.VoiceOverAudioSplit.anthropic"

    static var current: String? {
        // Never under tests. To the keychain the test copy is another app, so reading the key
        // the installed app saved puts a keychain question on the developer's screen, and the
        // test waits for the answer. It did, twice, on 7 December 2026, when a test first
        // made the Settings window's view, which asks whether a key is saved.
        guard !UnderTests.isOn else { return nil }
        keychainReads.withLock { $0 += 1 }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// How often the keychain has been asked for the key. A test holds this at nothing:
    /// "no key" alone is also what a keychain without one answers.
    static let keychainReads = OSAllocatedUnfairLock(initialState: 0)

    /// Whether a key is saved, remembered once asked. Windows ask this each time they are
    /// drawn (the assistant's on every letter typed into it), and the keychain is another
    /// process that can be slow, or waiting on a question of its own: it is asked once, and
    /// again after the key is changed here.
    private static let remembered = OSAllocatedUnfairLock<Bool?>(initialState: nil)

    static var isSet: Bool {
        if let known = remembered.withLock({ $0 }) { return known }
        // Only whether there is one, not the key: macOS asks its keychain question for the
        // secret itself, never for this. Reading the key here put that question up when
        // Settings opened in another kind of copy of the app, with the main thread waiting
        // for the answer and the watchdog about to call the app hung.
        guard !UnderTests.isOn else { return false }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        let found = SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
        remembered.withLock { $0 = found }
        return found
    }

    /// Saves the key, or removes it when empty. False when the Keychain refused it:
    /// "Key saved" was said all the same, and the next request failed for no clear reason.
    @discardableResult
    static func save(_ key: String) -> Bool {
        // Nor is the keychain changed under tests (see `current`).
        guard !UnderTests.isOn else { return true }
        defer { remembered.withLock { $0 = nil } }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        let deleted = SecItemDelete(base as CFDictionary)
        // "Key removed" was said of a key that macOS had refused to remove.
        guard !key.isEmpty else {
            if !isGone(deleted) { log("The API key could not be removed: Keychain error \(deleted).") }
            return isGone(deleted)
        }
        var item = base
        item[kSecValueData as String] = Data(key.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess { log("The API key could not be saved: Keychain error \(status).") }
        return status == errSecSuccess
    }

    /// Whether a key is gone after asking for its removal: removed now, or never there.
    static func isGone(_ status: OSStatus) -> Bool { status == errSecSuccess || status == errSecItemNotFound }

    /// What is said after Save Key.
    static func savedMessage(_ saved: Bool) -> String {
        saved ? String(localized: "Key saved") : String(localized: "The key could not be saved in your Keychain.")
    }
}

// MARK: - Claude

enum Claude {
    struct Failure: Error { let message: String }

    static let model = "claude-opus-5-5"

    static let system = """
    You help a blind Mac user who uses the VoiceOver screen reader. Your answers are read aloud, so write plain \
    text: no markdown, headings, bullets, tables or emoji. Put the most important information first and keep \
    answers short unless more detail is asked for.

    When given an image, describe what it shows. Read any text in it exactly. Describe layout or colors only when \
    they matter for understanding it. If it is part of an app, say what the control or content is and what it is \
    for.

    For questions about using a Mac, explain keyboard steps using VoiceOver commands. VO means Control and Option \
    held together. Mention when a step needs a setting turned on first.
    """

    /// Sends the conversation and returns the assistant's full content blocks
    /// (to append to the conversation unchanged) and its spoken text.
    static func hasImage(_ message: [String: Any]) -> Bool {
        guard let blocks = message["content"] as? [Any] else { return false }
        return blocks.contains { ($0 as? [String: Any])?["type"] as? String == "image" }
    }

    static func send(_ messages: [[String: Any]], system: String = Claude.system) async throws -> (content: [Any], text: String) {
        // The AI on this Mac, when chosen (or when there's no key): nothing leaves the Mac.
        if AI.usesOnDevice { return try await OnDeviceAI.send(messages, system: system) }
        guard let key = APIKey.current, !key.isEmpty else {
            throw Failure(message: AI.notReadyMessage)
        }
        // A picture taken for the AI on this Mac (which asks no permission) must not go
        // to Anthropic later, say with a follow-up after the provider changed.
        if !Preferences.shared.allowImageUpload, messages.contains(where: hasImage) {
            throw Failure(message: String(localized: "This conversation has a picture in it, and sending pictures to Anthropic isn't allowed in Settings. Start a new one, or allow it in Settings."))
        }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        // On a safety decline, the API retries on a fallback model in the same call.
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        // Answer in the language the Mac is set to, unless the user writes in another.
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        let language = Locale(identifier: "en").localizedString(forLanguageCode: code) ?? "English"
        let body: [String: Any] = [
            "model": model, "max_tokens": 16000,
            "system": system + "\n\nWrite any text for the user in \(language) unless the user writes in another language.",
            "messages": messages,
            "output_config": ["effort": "medium"], "fallbacks": "default",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Net.data(for: request)
        } catch {
            throw Failure(message: String(localized: "Couldn't reach Anthropic. Check your internet connection."))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else {
            let detail = ((json["error"] as? [String: Any])?["message"] as? String).map { " \($0)" } ?? ""
            log("Claude request failed with status \(status).")
            switch status {
            case 401: throw Failure(message: String(localized: "The API key was not accepted. Check it in Settings."))
            case 429: throw Failure(message: String(localized: "Too many requests right now. Try again in a minute."))
            case 500...: throw Failure(message: String(localized: "Anthropic's service had a problem. Try again shortly."))
            default: throw Failure(message: String(localized: "The request failed.\(detail)"))
            }
        }
        if json["stop_reason"] as? String == "refusal" {
            throw Failure(message: String(localized: "The request was declined."))
        }
        let content = json["content"] as? [Any] ?? []
        let text = content.compactMap { block -> String? in
            guard let block = block as? [String: Any], block["type"] as? String == "text" else { return nil }
            return block["text"] as? String
        }.joined(separator: "\n\n")
        return (content, answer(text, stopReason: json["stop_reason"] as? String))
    }

    /// The answer as said and shown. One that ran into the length limit stops in the
    /// middle of a sentence, and was read out as if it were whole.
    static func answer(_ text: String, stopReason: String?) -> String {
        guard !text.isEmpty else { return String(localized: "No answer was returned.") }
        guard stopReason == "max_tokens" else { return text }
        return text + "\n\n" + String(localized: "The answer stops here: it reached the longest an answer can be. Ask for the rest to go on.")
    }
}

// MARK: - Screen capture

enum ScreenPicture {
    struct Failure: Error { let message: String }

    /// Whether a picture may be taken with the cursor as found: with VoiceOver on, only when
    /// its cursor was found and is large enough to be an item. So for the AI in the cloud
    /// since 9 December 2026, and since 28 December for the one on this Mac as well: that
    /// sends nothing, but it described the whole screen, or the item the cursor had been on
    /// before, as "what the cursor is on".
    /// With VoiceOver off there is no cursor, and the picture is of the whole screen, as
    /// the consent text says.
    static func maySend(cursor: CGRect?, voiceOverOn: Bool) -> Bool {
        guard voiceOverOn else { return true }
        guard let cursor else { return false }
        return cursor.width >= 8 && cursor.height >= 8
    }

    /// A PNG of the item under the VoiceOver cursor, or of the main screen if
    /// VoiceOver isn't available.
    ///
    /// `leavesTheMac` is for a picture that goes to the AI in the cloud. The user agreed
    /// to send "the item under your VoiceOver cursor". Until the audit of 9 December 2026
    /// a cursor that couldn't be found (VoiceOver resting from the app's questions, which
    /// with speech history on is most of the time, or refusing AppleScript) widened the
    /// picture to the whole display, every window on it, and that was sent in its place
    /// with the words "It is what my VoiceOver cursor is on". Now VoiceOver is asked
    /// whatever it was asked lately, and with no cursor nothing is taken and nothing sent.
    ///
    /// With it comes whether that item is a picture by itself: a photo, an image on a page.
    static func underVoiceOverCursor(leavesTheMac: Bool = false) async throws -> (png: Data, isPhoto: Bool) {
        let content = try await onScreen()
        let cursor = await Task.detached { VoiceOverText.cursorBoundsNow() }.value
        guard maySend(cursor: cursor, voiceOverOn: NSWorkspace.shared.isVoiceOverEnabled) else {
            throw Failure(message: leavesTheMac
                ? String(localized: "VoiceOver's cursor couldn't be found, so no picture was taken and nothing was sent. Try again in a moment.")
                : String(localized: "VoiceOver's cursor couldn't be found, so no picture was taken. Try again in a moment."))
        }
        // Asked while the picture is taken: the cursor may be elsewhere afterwards.
        async let isPhoto = Task.detached { cursor.map { AutoDescribe.isPicture(under: $0) } ?? false }.value
        let image = try await taken(of: cursor, from: content)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure(message: String(localized: "Couldn't capture the screen."))
        }
        return (png, await isPhoto)
    }

    /// What is on the screen, to take pictures of. Fails without the permission for it.
    private static func onScreen() async throws -> SCShareableContent {
        do {
            return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw Failure(message: String(localized: "Allow screen recording for VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording. Then try again."))
        }
    }

    /// A picture of the place the cursor is at, for a picture that stays on the Mac: as the
    /// screen gave it. For the model it goes through `plain`.
    static func taken(of cursor: CGRect) async throws -> CGImage {
        try await taken(of: cursor, from: try await onScreen())
    }

    /// The same picture as an ordinary file would hold it. What the screen hands over is a
    /// view of its own memory, in the display's colors. Up to 1.4.9 every picture was made
    /// into a PNG and read again before the model saw it. 1.4.10 left that out to save time,
    /// and descriptions of things that were not there were reported the same day. Whether
    /// this was why could not be shown; it costs a few thousandths of a second for a photo
    /// in a grid, so it is back.
    static func plain(_ image: CGImage) -> CGImage {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              let source = CGImageSourceCreateWithData(png as CFData, nil) else { return image }
        return CGImageSourceCreateImageAtIndex(source, 0, nil) ?? image
    }

    private static func taken(of cursor: CGRect?, from content: SCShareableContent) async throws -> CGImage {
        // VoiceOver reports top-left based screen coordinates, like ScreenCaptureKit.
        let display = content.displays.first { cursor.map($0.frame.intersects) ?? false }
            ?? content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays.first
        guard let display else { throw Failure(message: String(localized: "No screen found.")) }

        let configuration = SCStreamConfiguration()
        var area = CGRect(x: 0, y: 0, width: display.width, height: display.height)
        if let cursor, cursor.width >= 8, cursor.height >= 8 {
            area = cursor.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
                .intersection(CGRect(x: 0, y: 0, width: display.width, height: display.height))
        }
        configuration.sourceRect = area
        let scale = await MainActor.run { backingScale(of: display.displayID) }
        configuration.width = Int(area.width * scale)
        configuration.height = Int(area.height * scale)
        // Leave this app's own windows out of the picture.
        let me = ProcessInfo.processInfo.processIdentifier
        let filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == me },
                                     exceptingWindows: [])
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// The pixel scale of one display (2 for most Retina screens), not just the main one.
    @MainActor
    private static func backingScale(of displayID: CGDirectDisplayID) -> CGFloat {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }
        return screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// A picture made small enough to send: at most 2576 pixels on its long side, as
    /// JPEG. A full 5K screen as PNG is over the API's 5 MB limit for one image.
    /// Returns the type too: if it can't be converted, the PNG is sent as a PNG.
    static func forUpload(_ png: Data) -> (data: Data, type: String) {
        guard let jpeg = jpeg(from: png) else { return (png, "image/png") }
        return (jpeg, "image/jpeg")
    }

    private static func jpeg(from png: Data) -> Data? {
        guard let source = NSBitmapImageRep(data: png)?.cgImage else { return nil }
        let longest = CGFloat(max(source.width, source.height))
        let scale = min(1, 2576 / longest)
        let width = Int(CGFloat(source.width) * scale), height = Int(CGFloat(source.height) * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    /// A picture of a window or screen, with where it is on screen (points, origin top left,
    /// the same space CGEvent mouse positions use) and the app that owns it.
    struct Capture {
        let image: CGImage
        let frame: CGRect
        let processID: pid_t?
        /// The window pictured, so a later click can check it's still there; nil for a whole screen.
        var windowID: CGWindowID?
    }

    /// A PNG of the front window of the app in front (leaving out this app's own windows).
    /// `ofNoOther`: with none there, no picture, rather than one of the window behind it.
    static func frontWindow(ofNoOther: Bool = false) async throws -> Data {
        let capture = try await frontWindowCapture(ofNoOther: ofNoOther)
        guard let png = NSBitmapImageRep(cgImage: capture.image).representation(using: .png, properties: [:]) else {
            throw Failure(message: String(localized: "Couldn't capture the window."))
        }
        return png
    }

    /// The front window of the app in front, with its frame (leaving out this app's own windows).
    static func frontWindowCapture(ofNoOther: Bool = false) async throws -> Capture {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            throw Failure(message: String(localized: "Allow screen recording for VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording. Then try again."))
        }
        let me = ProcessInfo.processInfo.processIdentifier
        // If this app's window is in front, the app used before it.
        let front = await MainActor.run {
            let app = NSWorkspace.shared.frontmostApplication
            return app?.processIdentifier == me ? Controller.shared.lastUsedApp?.processIdentifier : app?.processIdentifier
        }
        let candidates = content.windows.filter { window in
            window.frame.width > 100 && window.frame.height > 100 && window.owningApplication?.processID != me
        }
        guard let index = choice(among: candidates.map { (owner: $0.owningApplication?.processID, layer: $0.windowLayer) }, front: front, ofNoOther: ofNoOther) else {
            throw Failure(message: String(localized: "No window to read."))
        }
        return try await capture(candidates[index], displays: content.displays)
    }

    /// Which window to picture. On-screen windows are listed front to back: the front app's
    /// frontmost ordinary one, or one it keeps on top of the others, as video players do.
    /// Only failing that, and only where it is allowed, the frontmost of any other app: for a
    /// player kept on top, the mail or the bank page behind it was described as the video,
    /// and with Claude chosen it was sent.
    static func choice(among windows: [(owner: pid_t?, layer: Int)], front: pid_t?, ofNoOther: Bool) -> Int? {
        if let front {
            if let own = windows.firstIndex(where: { $0.owner == front && $0.layer == 0 }) { return own }
            if let floating = windows.firstIndex(where: { $0.owner == front && (1..<20).contains($0.layer) }) { return floating }
        }
        return ofNoOther ? nil : windows.firstIndex { $0.layer == 0 }
    }

    /// One window by its ID, as it looks now: nil when it's no longer on screen (closed,
    /// minimized, or on another desktop).
    static func windowCapture(_ windowID: CGWindowID) async throws -> Capture? {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }
        return try await capture(window, displays: content.displays)
    }

    private static func capture(_ window: SCWindow, displays: [SCDisplay]) async throws -> Capture {
        let configuration = SCStreamConfiguration()
        let displayID = displays.first { $0.frame.intersects(window.frame) }?.displayID ?? CGMainDisplayID()
        let scale = await MainActor.run { backingScale(of: displayID) }
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        // The picture must be exactly the window's frame, or every position worked out from it
        // is off: no shadow around it, not cut where the window runs off the screen, and no
        // pointer drawn over the text.
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration)
        return Capture(image: image, frame: window.frame, processID: window.owningApplication?.processID, windowID: window.windowID)
    }

    /// The whole screen the front window is on (or the main screen), leaving out this app's windows.
    static func screenCapture() async throws -> Capture {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw Failure(message: String(localized: "Allow screen recording for VoiceOver Audio Split in System Settings, Privacy and Security, Screen and System Audio Recording. Then try again."))
        }
        let me = ProcessInfo.processInfo.processIdentifier
        let front = await MainActor.run {
            let app = NSWorkspace.shared.frontmostApplication
            return app?.processIdentifier == me ? Controller.shared.lastUsedApp?.processIdentifier : app?.processIdentifier
        }
        let frontWindow = content.windows.first { $0.windowLayer == 0 && $0.owningApplication?.processID == front }
        let display = content.displays.first { display in frontWindow.map { display.frame.intersects($0.frame) } ?? false }
            ?? content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays.first
        guard let display else { throw Failure(message: String(localized: "No screen found.")) }
        let configuration = SCStreamConfiguration()
        let scale = await MainActor.run { backingScale(of: display.displayID) }
        configuration.width = Int(CGFloat(display.width) * scale)
        configuration.height = Int(CGFloat(display.height) * scale)
        let filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == me },
                                     exceptingWindows: [])
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return Capture(image: image, frame: display.frame, processID: front)
    }
}

// MARK: - Window

struct AssistantTurn: Identifiable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

final class AssistantModel: ObservableObject {
    static let shared = AssistantModel()

    @Published var turns: [AssistantTurn] = []
    @Published var busy = false
    @Published var waitingForImageConsent = false
    /// Shows the window. Called only after the picture is taken: opening the window
    /// earlier would move the VoiceOver cursor away from the image.
    var showWindow: (() -> Void)?
    /// The API conversation, appended to only (never edited), so earlier turns stay valid.
    private var messages: [[String: Any]] = []
    /// What the picture in the conversation is of.
    private var picture = PictureTalk.Kind.underCursor
    /// The answer being waited for, and the number of the conversation it belongs to. New
    /// Conversation ends it: the old answer was said in the new conversation, and the old
    /// picture went along with its next question.
    private var work: Task<Void, Never>?
    private var conversation = 0

    /// Describing a picture starts a conversation of its own for the model. What was said
    /// before stays in the window, above it: one press used to empty it, for good.
    func newConversation(keepingWhatIsShown: Bool = false) {
        work?.cancel()
        work = nil
        conversation += 1
        busy = false
        if !keepingWhatIsShown { turns = [] }
        messages = []
    }

    /// Notes for the model that a picture was asked about and not described. The window goes
    /// on to offer a follow-up question, and that was put to the model without a picture and
    /// without a word about it: "What color is it?" was answered all the same.
    static func afterFailure(of message: [String: Any]) -> [[String: Any]] {
        let reply = Claude.hasImage(message) ? "I could not describe the picture this time."
            : "No picture could be taken, so I have not seen anything. If you ask about it, I can only say that."
        return [message, ["role": "assistant", "content": [["type": "text", "text": reply]]]]
    }

    enum ImageTarget {
        /// The item under the VoiceOver cursor; the window opens with the answer.
        case voiceOverCursor
        /// The front window, for a video: the answer is spoken without opening a
        /// window, so the video keeps the focus. Follow-ups work in the Assistant window.
        case video
    }

    /// Starts a new conversation about a picture of the screen.
    func describeImage(_ target: ImageTarget = .voiceOverCursor) {
        // One request at a time, so a second press can't mix two conversations.
        guard !busy else { return Announcer.say(String(localized: "Still working on the last request")) }
        guard AI.isReady else { return Announcer.say(AI.notReadyMessage) }
        // On the Mac, nothing is sent, so there's nothing to allow.
        guard Preferences.shared.allowImageUpload || AI.usesOnDevice else {
            waitingForImageConsent = true
            showWindow?()
            Announcer.say(String(localized: "Describing images sends a picture of your screen to Anthropic. Choose Allow in the window to continue."))
            return
        }
        waitingForImageConsent = false
        newConversation(keepingWhatIsShown: true)
        busy = true
        Announcer.say(String(localized: "Describing"))
        let opensWindow = target == .voiceOverCursor
        // With VoiceOver off there is no cursor, and the picture is of the whole screen.
        let voiceOverOn = NSWorkspace.shared.isVoiceOverEnabled
        picture = !opensWindow ? .video : voiceOverOn ? .underCursor : .screen
        // While the picture is taken, so that it is ready when that is done.
        if AI.usesOnDevice { PictureWords.reader.prepare() }
        let mine = conversation
        work = Task { @MainActor in
            do {
                let png: Data
                let request: String
                switch target {
                case .voiceOverCursor:
                    let taken = try await ScreenPicture.underVoiceOverCursor(leavesTheMac: !AI.usesOnDevice)
                    guard mine == conversation else { return }
                    png = taken.png
                    if taken.isPhoto { picture = .photo }
                    request = voiceOverOn ? String(localized: "Describe this. It is what my VoiceOver cursor is on.")
                                          : String(localized: "Describe this. It is my whole screen.")
                    turns.append(AssistantTurn(fromUser: true, text: voiceOverOn ? String(localized: "Describe the item under the VoiceOver cursor.")
                                                                                 : String(localized: "Describe the whole screen.")))
                case .video:
                    png = try await ScreenPicture.frontWindow(ofNoOther: true)
                    guard mine == conversation else { return }
                    request = String(localized: "This is a frame from a video I'm watching. In two or three sentences, describe what is happening right now, and read any text on screen. Don't describe the video player's controls.")
                    turns.append(AssistantTurn(fromUser: true, text: String(localized: "What's happening in the video?")))
                }
                if opensWindow { showWindow?() }
                // Resizing a big screen picture takes a moment: not on the main thread.
                let upload = await Task.detached { ScreenPicture.forUpload(png) }.value
                guard mine == conversation else { return }
                let content: [[String: Any]] = [
                    ["type": "image", "source": ["type": "base64", "media_type": upload.type,
                                                 "data": upload.data.base64EncodedString()]],
                    ["type": "text", "text": request],
                ]
                await send(content)
            } catch {
                guard mine == conversation else { return }
                if opensWindow { showWindow?() }
                messages += Self.afterFailure(of: ["role": "user", "content": [["type": "text", "text": "Describe the picture on my screen."]]])
                finish((error as? ScreenPicture.Failure)?.message ?? String(localized: "Couldn't capture the screen."))
            }
        }
    }

    /// False when the question was not taken, so the window keeps what was typed: sent
    /// with Return while an answer was awaited, a follow-up vanished without a word.
    @discardableResult
    func ask(_ question: String) -> Bool {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return false }
        guard !busy else {
            Announcer.say(String(localized: "Still working on the last request"))
            return false
        }
        busy = true
        turns.append(AssistantTurn(fromUser: true, text: question))
        Announcer.say(String(localized: "Thinking"))
        work = Task { @MainActor in await send([["type": "text", "text": question]]) }
        return true
    }

    @MainActor
    private func send(_ content: [[String: Any]]) async {
        let message: [String: Any] = ["role": "user", "content": content]
        let mine = conversation
        do {
            let all = messages + [message]
            // The model on this Mac makes up writing it can't read, so that is seen to first.
            let reply = AI.usesOnDevice && all.contains(where: Claude.hasImage)
                ? try await PictureTalk.send(all, about: picture) : try await Claude.send(all)
            guard mine == conversation else { return }
            messages.append(message)
            messages.append(["role": "assistant", "content": reply.content])
            finish(reply.text)
        } catch {
            guard mine == conversation else { return }
            // With the picture kept, a further question is about it.
            if Claude.hasImage(message) { messages += Self.afterFailure(of: message) }
            finish((error as? Claude.Failure)?.message ?? String(localized: "The request failed."))
        }
    }

    private func finish(_ text: String) {
        turns.append(AssistantTurn(fromUser: false, text: text))
        busy = false
        Announcer.say(text)
    }
}

struct AssistantView: View {
    @ObservedObject var model = AssistantModel.shared
    @ObservedObject var preferences = Preferences.shared
    @State private var question = ""
    @State private var key = ""
    @State private var askingForNew = false
    @FocusState private var questionFocused: Bool

    var body: some View {
        Form {
            if !APIKey.isSet && !AI.usesOnDevice {
                Section(String(localized: "Anthropic API key")) {
                    Text(String(localized: "The assistant and image descriptions use Claude. Paste an API key from console.anthropic.com. It is stored in your Mac's Keychain. Requests are billed to that account."))
                    SecureField(String(localized: "API key"), text: $key)
                    Button(String(localized: "Save key")) {
                        let saved = APIKey.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
                        if saved { key = "" }
                        Announcer.say(APIKey.savedMessage(saved))
                    }
                    .disabled(key.isEmpty)
                }
            }
            if model.waitingForImageConsent {
                Section(String(localized: "Allow image descriptions?")) {
                    Text(String(localized: "To describe an image, a picture of the item under your VoiceOver cursor is sent to Anthropic. With VoiceOver off, it is a picture of the whole screen. Describing a video sends a picture of the front window, and identifying money a camera picture. A picture is sent only when you ask. You can turn this off in Settings."))
                    Button(String(localized: "Allow")) {
                        preferences.allowImageUpload = true
                        model.waitingForImageConsent = false
                        Announcer.say(String(localized: "Allowed. Go back to the image and press the describe shortcut again."))
                    }
                    Button(String(localized: "Not Now")) { model.waitingForImageConsent = false }
                }
            }
            Section(String(localized: "Conversation")) {
                if model.turns.isEmpty {
                    Text(String(localized: "Ask about using your Mac or VoiceOver, or press the describe-image shortcut on a picture."))
                }
                ForEach(model.turns) { turn in
                    Text(turn.fromUser ? String(localized: "You: \(turn.text)") : String(localized: "Assistant: \(turn.text)"))
                        .textSelection(.enabled)
                }
                if model.busy { Text(String(localized: "Thinking…")) }
            }
            Section {
                TextField(model.turns.isEmpty ? String(localized: "Your question") : String(localized: "Follow-up question"), text: $question, axis: .vertical)
                    .focused($questionFocused)
                    .onSubmit(send)
                HStack {
                    Button(String(localized: "Ask"), action: send)
                        .keyboardShortcut(.defaultAction)
                        .disabled(question.isEmpty || model.busy)
                    Button(String(localized: "New Conversation…")) { askingForNew = true }
                        .disabled(model.turns.isEmpty)
                    .alert(String(localized: "Start a new conversation?"), isPresented: $askingForNew) {
                        Button(String(localized: "New Conversation"), role: .destructive) { startAfresh() }
                        Button(String(localized: "Cancel"), role: .cancel) {}
                    } message: {
                        Text(String(localized: "This one is removed. It is kept nowhere else."))
                    }
                    Button(String(localized: "Stop Speaking")) { Announcer.stop() }
                }
            }
        }
        .formStyle(.grouped)
        .windowSize(width: 560, height: 620)
        .onAppear { questionFocused = true }
    }

    private func startAfresh() {
        model.newConversation()
        Announcer.say(String(localized: "New conversation"))
        questionFocused = true
    }

    private func send() {
        if model.ask(question) { question = "" }
    }
}
