// AutoDescribe.swift — describe images automatically: when the VoiceOver cursor lands on
// a picture (a photo in Photos, an image on a web page), the AI on this Mac describes it,
// without a key press, and then says what can be done with it (PictureActions.swift). It
// makes going through a photo album much quicker. Only the on-device model is used, so
// pictures are never sent anywhere for this. Small icons are skipped, a picture already
// described is repeated from memory when it still looks the same, and moving on before a
// description is ready cancels it. What counts as a picture, and as the same picture, is
// in Pictures.swift. What its writing says is read apart from the model (PictureWords.swift).
//
// The work starts the moment the cursor lands. Until 28 December 2026 the cursor had to
// rest for a second first, and only then was the picture taken and the model asked, which
// takes about another second: more than half of the time was waiting for nothing. What
// the rest was good for, a picture that was still sliding or fading in, is now seen to by
// a second look while the model is at work (`steady`).

import AppKit
import os

enum AutoDescribe {
    private static let queue = DispatchQueue(label: "VoiceOverAudioSplit.auto-describe")
    nonisolated(unsafe) private static var timer: DispatchSourceTimer?
    /// The picture the cursor is on, and since when.
    nonisolated(unsafe) private static var candidate: (key: String, since: Date)?
    /// The picture last described, so resting on it doesn't repeat it.
    nonisolated(unsafe) private static var described: String?
    /// Recent descriptions, by picture, to say again at once: each with how the picture
    /// looked, since two pictures can go by the same key (see Pictures.swift).
    /// `writing` is what was read in it: two slides of the same make look the same, and
    /// what the first one says was said of the second.
    nonisolated(unsafe) private static var cache: [String: (look: [UInt8], detail: [UInt8]?, text: String, writing: String)] = [:]
    nonisolated(unsafe) private static var cacheOrder: [String] = []
    nonisolated(unsafe) private static var permissionWarned = false
    /// The description being worked on, cancelled when the cursor moves on.
    nonisolated(unsafe) private static var work: Task<Void, Never>?

    /// Nothing is said sooner than this after the cursor landed, however quickly it is
    /// known (a picture from memory): someone moving fast is not talked to at every step.
    static let soonest: TimeInterval = 0.5
    /// While the model works, the picture is looked at again after this long, and as many
    /// times as it goes on changing, up to `mostLooks` looks in all.
    static let lookAgainAfter: TimeInterval = 0.3
    static let mostLooks = 4
    /// Smaller than this (in points, either way) counts as an icon, not a picture.
    static let minimumSide = Pictures.minimumSide

    /// How often the setting is looked at again while the model isn't ready: after a login
    /// or an update of macOS it can take minutes, and descriptions stayed off until a
    /// setting was changed.
    static let modelAskedAgainAfter: TimeInterval = 60
    nonisolated(unsafe) private static var waitingForModel = false

    /// Starts or stops watching the VoiceOver cursor, to match the setting. On the main thread.
    static func update(enabled: Bool) {
        // The pictures are found by asking the app under the cursor.
        let enabled = enabled && Edition.readsOtherApps
        let on = enabled && OnDeviceAI.canSeeImages
        if enabled, !on, !waitingForModel, OnDeviceAI.mayBecomeReady {
            waitingForModel = true
            DispatchQueue.main.asyncAfter(deadline: .now() + modelAskedAgainAfter) {
                waitingForModel = false
                update(enabled: Preferences.shared.autoDescribeImages)
            }
        }
        if on && timer == nil {
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 0.5, repeating: .milliseconds(350))
            source.setEventHandler { check() }
            source.resume()
            timer = source
            PictureWords.reader.prepare()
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

    /// A picture under the cursor.
    private struct Found {
        var key: String
        var frame: CGRect
        /// The cursor around it: what is pictured.
        var cursor: CGRect
        /// The names of what can be done with it, as macOS gives them.
        var actions: [String]
    }

    /// Where the cursor was at the last look, what was found there, and when that was asked.
    nonisolated(unsafe) private static var lastLook: (bounds: CGRect, picture: Found?, asked: Date)?
    /// With the cursor resting in one place, the app under it is asked again this often.
    static let askAgain: TimeInterval = 3

    /// What the cursor is on, asking the app under it only when the cursor has moved (or
    /// every few seconds while it rests): three times a second it was asked about the
    /// element, its role, its children and each child's role, moved or not.
    private static func picture(under bounds: CGRect) -> Found? {
        let now = Date()
        if let lastLook, lastLook.bounds == bounds, now.timeIntervalSince(lastLook.asked) < askAgain { return lastLook.picture }
        // Within the budget of the app under the cursor (see Sparing). While it rests, a
        // cursor that hasn't moved is still on what it was on, and one that has is looked
        // at again at the next check.
        var found: Found?
        let target = NSWorkspace.shared.frontmostApplication.map { Sparing.key($0.processIdentifier) } ?? "nothing in front"
        let known = lastLook?.picture
        guard Sparing.ask(target, { found = AX.element(atMiddleOf: bounds).flatMap { picture(at: $0, cursor: bounds, known: known) } }) else {
            return lastLook.flatMap { $0.bounds == bounds ? $0.picture : nil }
        }
        lastLook = (bounds, found, now)
        return found
    }

    /// The picture for an answer about the cursor. `nil` when there is nothing to be made of
    /// it: VoiceOver was at rest from the app's questions for so long that where the cursor
    /// is isn't known. That was taken for a cursor that had left the picture, and when the
    /// next answer came, the same picture was described once more.
    private static func now(_ cursor: VoiceOverText.Cursor) -> Found?? {
        switch cursor {
        case .notKnown: return .none
        case .nowhere:
            lastLook = nil
            return .some(nil)
        case .at(let bounds): return .some(picture(under: bounds))
        }
    }

    private static func check() {
        guard !Away.isAway else { return }
        guard let found = NSWorkspace.shared.isVoiceOverEnabled ? now(VoiceOverText.cursor()) : .some(nil) else { return }
        guard let picture = found else {
            candidate = nil
            described = nil
            cancelWork()
            return
        }
        if candidate?.key != picture.key {
            cancelWork()
            candidate = (picture.key, Date())
        }
        guard let candidate, described != picture.key else { return }
        described = picture.key
        describe(picture, landed: candidate.since)
    }

    /// On the queue: starts describing `picture`, which the cursor landed on at `landed`.
    private static func describe(_ picture: Found, landed: Date) {
        let key = picture.key
        let known = cache[key]
        log("Auto describe: a picture of \(Int(picture.frame.width)) by \(Int(picture.frame.height)) points under a cursor of \(Int(picture.cursor.width)) by \(Int(picture.cursor.height)).")
        work = Task {
            do {
                // The picture is of the place the key was made for: the cursor isn't asked
                // for again, since by now it may be on the next one.
                let first = try await ScreenPicture.taken(of: picture.cursor)
                guard !Task.isCancelled else { return }
                let look = Pictures.fingerprint(of: first) ?? [], detail = Pictures.detail(of: first)
                // Nothing of the picture itself: only whether there was one to describe.
                log("Auto describe: took \(first.width) by \(first.height) pixels, brightness \(look.min() ?? 0) to \(look.max() ?? 0).")
                // From memory only when it is the same picture to look at: another photo
                // can stand in the same place under the same name.
                var isKnown = false
                if let known, Pictures.alike(known.look, look) {
                    isKnown = Pictures.sameInDetail(known.detail, detail)
                    if !isKnown { isKnown = await isSame(writing: known.writing, in: first) ?? false }
                }
                if let known, isKnown {
                    log("Auto describe: said from memory.")
                    try await wait(until: soonest, after: landed)
                    guard await stillThere(picture) else { return }
                    queue.async { finish(known.text, for: picture) }
                    return
                }
                let (words, seen) = try await steady(first, again: { try await ScreenPicture.taken(of: picture.cursor) },
                                                    fingerprint: Pictures.fingerprint, stillFits: { words, asked, now in
                    // Something small has changed: is it the writing? (Another slide of the
                    // same design was described with the words of the one before.)
                    if Pictures.sameInDetail(Pictures.detail(of: asked), Pictures.detail(of: now)) { return true }
                    return await isSame(writing: words.writing, in: now) ?? true
                }) { try await Self.words(for: $0) }
                try await wait(until: soonest, after: landed)
                guard await stillThere(picture) else { return }
                queue.async {
                    if words.isComplete { remember(words.text, writing: words.writing, look: seen.look, detail: Pictures.detail(of: seen.picture), for: key) }
                    log(String(format: "Auto describe: ready %.1f seconds after the cursor landed.", Date().timeIntervalSince(landed)))
                    finish(words.text, for: picture)
                }
            } catch is CancellationError {
                // The cursor moved on.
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
                guard !Task.isCancelled else { return }
                let reason = (error as? Claude.Failure)?.message
                log("Auto describe failed: \(reason ?? error.localizedDescription)")
                queue.async {
                    guard candidate?.key == key, let text = failureText(reason: reason, for: key) else { return }
                    say(text)
                }
            }
        }
    }

    /// Whether a picture that looks much like one described before says the same, too. Nil
    /// when it can't be read. (Also when nothing was read in the first: a blank slide stood
    /// for the next one, with writing on it.)
    private static func isSame(writing: String, in picture: CGImage) async -> Bool? {
        guard let lines = await PictureWords.reader.read(ScreenPicture.plain(picture)) else { return nil }
        return Self.writing(of: lines) == writing
    }

    /// What is compared of the writing in a picture: the words that can be believed.
    static func writing(of lines: [PictureWords.Line]) -> String { lines.filter(\.isClear).map(\.text).joined(separator: "\n") }

    /// Whether the cursor is still on `picture`, asked of VoiceOver now and once for each
    /// description. What `check` knows is up to a third of a second old, and a
    /// description of the photo before is worse than none.
    private static func stillThere(_ picture: Found) async -> Bool {
        let cursor = await Task.detached { VoiceOverText.cursorBoundsNow() }.value
        guard !Task.isCancelled else { return false }
        if isStill(on: picture.cursor, now: cursor) { return true }
        log("Auto describe: the cursor had moved on, so nothing was said.")
        // Should it be back on this one by the next check, it is described afresh.
        queue.async { if candidate?.key == picture.key { described = nil } }
        return false
    }

    /// Whether a cursor at `now` is on what it was on at `place`: the middle of each lies in
    /// the other, and they are about the same size. (Not to the point: VoiceOver's answer
    /// can differ by a hair. The size, because a whole grid can have its middle on the photo
    /// in its middle.) A cursor that VoiceOver doesn't tell is taken to be where it was.
    static func isStill(on place: CGRect, now: CGRect?) -> Bool {
        guard let now else { return true }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { max(a, b) <= min(a, b) * 1.25 + 4 }
        return place.contains(CGPoint(x: now.midX, y: now.midY)) && now.contains(CGPoint(x: place.midX, y: place.midY))
            && near(place.width, now.width) && near(place.height, now.height)
    }

    /// Which actions were said lately, so an album doesn't repeat them at every photo.
    nonisolated(unsafe) private static var actionsSaid = PictureActions.Said()

    /// On the queue: says a description, and what can be done with the picture. Only if
    /// the cursor is still on it.
    private static func finish(_ text: String, for picture: Found) {
        guard candidate?.key == picture.key else { return }
        guard Preferences.shared.sayPictureActions else { return say(text) }
        say(PictureActions.announcement(text, then: actionsSaid.due(PictureActions.sentence(for: .init(names: picture.actions)))))
    }

    /// The model's words for a picture that may still be sliding or fading in when it is
    /// first taken. The model starts at once; meanwhile the picture is taken again, and if
    /// it has changed, the model is asked afresh about the new one. When it holds still,
    /// which is nearly always, that costs no time: the model takes longer than the look.
    /// Once the words are there, one last look makes sure that they are about what is there
    /// now: a grid that scrolls late put another photo in the same place.
    /// `stillFits` is asked when that look seems the same: whether the words still fit.
    /// Returns the words, how the picture they are about looked, and the picture itself.
    static func steady<Picture: Sendable, Answer: Sendable>(_ first: Picture, lookAgainAfter: TimeInterval = lookAgainAfter,
                                          again: () async throws -> Picture, fingerprint: (Picture) -> [UInt8]?,
                                          stillFits: (Answer, Picture, Picture) async -> Bool = { _, _, _ in true },
                                          words: @escaping @Sendable (Picture) async throws -> Answer) async throws -> (words: Answer, seen: (look: [UInt8], picture: Picture)) {
        var look = fingerprint(first) ?? [], shown = first
        let asked = OSAllocatedUnfairLock(initialState: Task { try await words(first) })
        return try await withTaskCancellationHandler {
            var looks = 1, holdsStill = false
            while true {
                if holdsStill || looks >= mostLooks {
                    let last = asked.withLock { $0 }
                    // Cancelled while a new one was being asked for: that one is not left running.
                    if Task.isCancelled { last.cancel() }
                    let text = try await last.value
                    guard looks < mostLooks else { return (text, (look, shown)) }
                    if let now = try? await again(), let newer = fingerprint(now) {
                        var fits = Pictures.alike(look, newer)
                        if fits { fits = await stillFits(text, shown, now) }
                        guard !fits, !Task.isCancelled else { return (text, (look, shown)) }
                        log("Auto describe: the picture had changed by the time the words were there; asked again.")
                        looks += 1
                        look = newer
                        shown = now
                        asked.withLock { $0 = Task { try await words(now) } }
                        continue
                    }
                    return (text, (look, shown))
                }
                try? await Task.sleep(nanoseconds: UInt64(lookAgainAfter * 1_000_000_000))
                looks += 1
                // A second look that fails is no reason to give up the first.
                guard !Task.isCancelled, let now = try? await again(), let newer = fingerprint(now),
                      !Pictures.alike(look, newer) else {
                    holdsStill = true
                    continue
                }
                look = newer
                shown = now
                asked.withLock { old in
                    old.cancel()
                    old = Task { try await words(now) }
                }
            }
        } onCancel: {
            asked.withLock { $0.cancel() }
        }
    }

    /// Waits until `seconds` after `landed`, if that is still to come.
    private static func wait(until seconds: TimeInterval, after landed: Date) async throws {
        let left = seconds - Date().timeIntervalSince(landed)
        if left > 0 { try await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
    }

    static let prompt = """
    Describe this picture for a blind person. Say only what you can clearly see: don't guess at what is small or unclear. \
    Don't start with "This image" or "The picture".
    """

    /// What is said about a picture: what the model sees in it, and beside that its writing,
    /// read by something that doesn't make words up (PictureWords.swift).
    static func words(for picture: CGImage) async throws -> Words {
        let plain = ScreenPicture.plain(picture)
        async let reading = PictureWords.reader.read(plain)
        let seen = try await OnDeviceAI.look(at: plain, asking: prompt)
        let lines = await reading
        return Words(text: PictureWords.said(scene: seen.scene, hasWriting: seen.hasWriting, lines: lines ?? []), isComplete: lines != nil || !seen.hasWriting,
                     writing: writing(of: lines ?? []))
    }

    /// What is said about a picture, and whether its writing could be read. If not, it is
    /// said but not remembered: the next time on that picture it is read.
    struct Words: Sendable {
        var text: String
        var isComplete: Bool
        /// The writing found in the picture, whether or not the model saw any: it is what a
        /// second look at the picture is compared with.
        var writing = ""
    }

    /// Whether what the cursor is on is a picture by itself, for the longer description,
    /// which the user asked for with a key. Not on the main thread.
    static func isPicture(under cursor: CGRect, readsOtherApps: Bool = Edition.readsOtherApps) -> Bool {
        // A copy that can't ask what the control is takes all that is as big as a picture
        // for one: of a photo the model is never to answer freely (PictureTalk).
        guard readsOtherApps else { return isPictureSized(cursor.size) }
        guard let element = AX.element(atMiddleOf: cursor) else { return false }
        return picture(at: element, cursor: cursor, known: nil) != nil
    }

    /// The picture under the cursor, when `element` is the control in its middle: what
    /// counts as one is in Pictures.swift. What can be done with it is asked only once,
    /// not each time the resting cursor is looked at again (`known`).
    private static func picture(at element: AXUIElement, cursor: CGRect, known: Found?) -> Found? {
        let pid = AX.pid(element)
        guard pid != getpid(), let found = Pictures.find(in: element, at: CGPoint(x: cursor.midX, y: cursor.midY), by: asking),
              Pictures.isOn(found.frame, cursor: cursor, in: AX.string(element, kAXRoleAttribute)) else { return nil }
        let key = key(pid: pid, frame: found.frame, name: AX.text(found.image))
        let actions = known?.key == key ? known?.actions : nil
        return Found(key: key, frame: found.frame, cursor: cursor, actions: actions ?? self.actions(of: found.image, under: element))
    }

    /// What can be done with a picture: of the picture itself, of the control the cursor is
    /// on, and of the link, button or cell right around it, which is what VO Space presses.
    private static func actions(of image: AXUIElement, under element: AXUIElement) -> [String] {
        var names = AX.actionNames(image)
        if !CFEqual(image, element) { names += AX.actionNames(element) }
        if let around = AX.parent(image), Pictures.holders.contains(AX.string(around, kAXRoleAttribute)) { names += AX.actionNames(around) }
        return names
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

    private static func remember(_ text: String, writing: String, look: [UInt8], detail: [UInt8]?, for key: String) {
        if cache[key] == nil { cacheOrder.append(key) }
        cache[key] = (look, detail, text, writing)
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
}
