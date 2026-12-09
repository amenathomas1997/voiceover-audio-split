// AutoDescribe.swift — describe images automatically: when the VoiceOver cursor rests on
// a picture for a second (a photo in Photos, an image on a web page), the AI on this Mac
// describes it, without a key press. It makes going through a photo album much quicker.
// Only the on-device model is used, so pictures are never sent anywhere for this. Small
// icons are skipped, a picture already described is repeated from memory when it still
// looks the same, and moving on before a description is ready cancels it. What counts as
// a picture, and as the same picture, is in Pictures.swift.

import AppKit
import ImageIO

enum AutoDescribe {
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.auto-describe")
    nonisolated(unsafe) private static var timer: DispatchSourceTimer?
    /// The picture the cursor is on, and since when.
    nonisolated(unsafe) private static var candidate: (key: String, since: Date)?
    /// The picture last described, so resting on it doesn't repeat it.
    nonisolated(unsafe) private static var described: String?
    /// Recent descriptions, by picture, to say again at once: each with how the picture
    /// looked, since two pictures can go by the same key (see Pictures.swift).
    nonisolated(unsafe) private static var cache: [String: (look: [UInt8], text: String)] = [:]
    nonisolated(unsafe) private static var cacheOrder: [String] = []
    nonisolated(unsafe) private static var permissionWarned = false
    /// The description being worked on, cancelled when the cursor moves on.
    nonisolated(unsafe) private static var work: Task<Void, Never>?

    /// How long the cursor rests on a picture before it's described.
    static let delay: TimeInterval = 1
    /// Smaller than this (in points, either way) counts as an icon, not a picture.
    static let minimumSide = Pictures.minimumSide

    /// Starts or stops watching the VoiceOver cursor, to match the setting.
    static func update(enabled: Bool) {
        let on = enabled && OnDeviceAI.canSeeImages
        if on && timer == nil {
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 0.5, repeating: .milliseconds(350))
            source.setEventHandler { check() }
            source.resume()
            timer = source
        } else if !on, let running = timer {
            running.cancel()
            timer = nil
            queue.async { candidate = nil; described = nil; lastLook = nil }
        }
    }

    /// Whether a size is a picture rather than an icon.
    static func isPictureSized(_ size: CGSize) -> Bool { Pictures.isPictureSized(size) }

    /// Identifies a picture by its app, place and name, so the same one isn't described twice.
    static func key(pid: pid_t, frame: CGRect, name: String) -> String {
        "\(pid)|\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))|\(name)"
    }

    /// Where the cursor was at the last look, what was found there, and when that was asked.
    nonisolated(unsafe) private static var lastLook: (bounds: CGRect, picture: (key: String, frame: CGRect)?, asked: Date)?
    /// With the cursor resting in one place, the app under it is asked again this often.
    static let askAgain: TimeInterval = 3

    /// What the cursor is on, asking the app under it only when the cursor has moved (or
    /// every few seconds while it rests): three times a second it was asked about the
    /// element, its role, its children and each child's role, moved or not.
    private static func pictureUnderCursor() -> (key: String, frame: CGRect)? {
        guard let bounds = VoiceOverText.cursorBounds() else {
            lastLook = nil
            return nil
        }
        let now = Date()
        if let lastLook, lastLook.bounds == bounds, now.timeIntervalSince(lastLook.asked) < askAgain { return lastLook.picture }
        // Within the budget of the app under the cursor (see Sparing). While it rests, a
        // cursor that hasn't moved is still on what it was on, and one that has is looked
        // at again at the next check.
        var found: (key: String, frame: CGRect)?
        let target = NSWorkspace.shared.frontmostApplication.map { Sparing.key($0.processIdentifier) } ?? "nothing in front"
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        guard Sparing.ask(target, { found = AX.element(atMiddleOf: bounds).flatMap { picture(at: $0, middle: middle) } }) else {
            return lastLook.flatMap { $0.bounds == bounds ? $0.picture : nil }
        }
        lastLook = (bounds, found, now)
        return found
    }

    private static func check() {
        guard !Away.isAway else { return }
        guard NSWorkspace.shared.isVoiceOverEnabled, let picture = pictureUnderCursor() else {
            candidate = nil
            described = nil
            cancelWork()
            return
        }
        let now = Date()
        guard let current = candidate, current.key == picture.key else {
            candidate = (picture.key, now)
            cancelWork()
            return
        }
        guard now.timeIntervalSince(current.since) >= delay, described != picture.key else { return }
        described = picture.key
        let key = picture.key
        let known = cache[key]
        log("Auto describe: a picture of \(Int(picture.frame.width)) by \(Int(picture.frame.height)) points under the cursor.")
        work = Task {
            do {
                let png = try await ScreenPicture.underVoiceOverCursor()
                // The picture is taken where the cursor is now: if it has moved on since
                // the check, this isn't the picture the key names.
                guard !Task.isCancelled, stillOn(key), let image = cgImage(png) else { return }
                let look = Pictures.fingerprint(of: image) ?? []
                // From memory only when it is the same picture to look at: another photo
                // can stand in the same place under the same name.
                if let known, Pictures.alike(known.look, look) {
                    log("Auto describe: said from memory.")
                    queue.async { if candidate?.key == key { say(known.text) } }
                    return
                }
                let text = try await OnDeviceAI.respond([.text(prompt), .image(image)], instructions: Claude.system)
                guard !Task.isCancelled else { return }
                queue.async {
                    remember(text, look: look, for: key)
                    // Said only if the cursor is still on that picture.
                    if candidate?.key == key { say(text) }
                }
            } catch let failure as ScreenPicture.Failure {
                queue.async {
                    guard !permissionWarned else { return }
                    permissionWarned = true
                    say(failure.message)
                }
            } catch {
                // The model declined, failed or gave no answer in time. Only logged, a
                // failed description could not be told from something that isn't a
                // picture. Said once per picture; the reason, once.
                let reason = (error as? Claude.Failure)?.message
                log("Auto describe failed: \(reason ?? error.localizedDescription)")
                guard !Task.isCancelled else { return }
                queue.async {
                    guard candidate?.key == key, let text = failureText(reason: reason, for: key) else { return }
                    say(text)
                }
            }
        }
    }

    static let prompt = """
    Describe this picture for a blind person in one or two short sentences. Start with the main subject. \
    Read any text in it. Don't start with "This image" or "The picture".
    """

    /// The picture under the cursor, when `element` is the control in its middle: what
    /// counts as one is in Pictures.swift.
    private static func picture(at element: AXUIElement, middle: CGPoint) -> (key: String, frame: CGRect)? {
        let pid = AX.pid(element)
        guard pid != getpid(), let found = Pictures.find(in: element, at: middle, by: asking) else { return nil }
        return (key(pid: pid, frame: found.frame, name: AX.text(found.image)), found.frame)
    }

    /// How the picture rules ask another app's controls.
    private static var asking: Pictures.Looks<AXUIElement> {
        Pictures.Looks(role: { AX.string($0, kAXRoleAttribute) },
                       saidAs: { AX.string($0, kAXRoleDescriptionAttribute) },
                       attributes: AX.attributeNames,
                       frame: AX.frame,
                       parts: AX.children)
    }

    private static func cancelWork() {
        work?.cancel()
        work = nil
        // Not described after all: coming back to it describes it then.
        described = nil
    }

    /// Whether the cursor is still on the picture a key names.
    private static func stillOn(_ key: String) -> Bool {
        queue.sync { candidate?.key == key }
    }

    private static func remember(_ text: String, look: [UInt8], for key: String) {
        if cache[key] == nil { cacheOrder.append(key) }
        cache[key] = (look, text)
        if cacheOrder.count > 100 { cache[cacheOrder.removeFirst()] = nil }
    }

    /// Pictures whose description failed and was said so, and whether the reason has been
    /// given. Queue only.
    nonisolated(unsafe) private static var failed: Set<String> = []
    nonisolated(unsafe) private static var reasonGiven = false

    /// What to say when a picture could not be described: nil when this picture's
    /// failure was said before. The reason is given the first time only, so going
    /// through an album with the model unavailable is not the same long sentence each time.
    static func failureText(reason: String?, for key: String) -> String? {
        guard failed.insert(key).inserted else { return nil }
        if failed.count > 200 { failed = [key] }
        let short = String(localized: "Couldn't describe this picture.")
        guard let reason, !reasonGiven else { return short }
        reasonGiven = true
        return short + " " + reason
    }

    /// For the tests.
    static func forgetFailures() {
        failed = []
        reasonGiven = false
    }

    private static func say(_ text: String) {
        DispatchQueue.main.async { Announcer.say(text) }
    }

    private static func cgImage(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
