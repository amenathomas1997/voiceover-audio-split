// QuickerPicturesTests.swift — automatic image descriptions start the moment the cursor
// lands, and say afterwards what can be done with the picture (28 December 2026). The
// model and the screen are never asked here: made-up ones stand in for them.

import os
import XCTest
@testable import VoiceOverAudioSplit

final class QuickerPicturesTests: XCTestCase {
    /// How a made-up picture looks: all squares the same.
    private func look(_ picture: Int) -> [UInt8] { Array(repeating: UInt8(picture * 40), count: 256) }

    private actor Asked {
        var pictures: [Int] = []
        var cancelled: [Int] = []
        func ask(_ picture: Int) { pictures.append(picture) }
        func cancel(_ picture: Int) { cancelled.append(picture) }
    }

    /// A model that takes `seconds`, and takes notice of being cancelled as Apple's does.
    private func model(_ asked: Asked, seconds: TimeInterval) -> @Sendable (Int) async throws -> String {
        { picture in
            await asked.ask(picture)
            do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) } catch {
                await asked.cancel(picture)
                throw error
            }
            return "words for \(picture)"
        }
    }

    func testTheModelIsAskedAtOnceAndASteadyPictureCostsNoTime() async throws {
        let asked = Asked(), began = Date()
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.05, again: { 1 }, fingerprint: look, words: model(asked, seconds: 0.4))
        XCTAssertEqual(answer.words, "words for 1")
        XCTAssertEqual(answer.seen.look, look(1))
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.8, "the second look runs beside the model, not after it")
        let pictures = await asked.pictures
        XCTAssertEqual(pictures, [1], "asked once")
    }

    /// A photo still sliding in: the words are about what it came to rest as.
    func testAPictureThatChangesIsAskedAboutAgain() async throws {
        let asked = Asked()
        var next = [2, 3, 3]
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.05, again: { next.removeFirst() }, fingerprint: look, words: model(asked, seconds: 0.3))
        XCTAssertEqual(answer.words, "words for 3")
        XCTAssertEqual(answer.seen.look, look(3), "remembered as it looked when it was described")
        let cancelled = await asked.cancelled
        XCTAssertEqual(Set(cancelled), [1, 2], "the model isn't left working on what is gone")
    }

    /// A moving picture never holds still: after a few looks it is described as it is.
    func testAMovingPictureIsNotLookedAtForever() async throws {
        let asked = Asked()
        var count = 1
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.02, again: { count = count % 5 + 1; return count }, fingerprint: look, words: model(asked, seconds: 0.1))
        let pictures = await asked.pictures
        XCTAssertLessThanOrEqual(pictures.count, AutoDescribe.mostLooks)
        XCTAssertEqual(answer.words, "words for \(count)")
    }

    /// The grid scrolled only while the model was at work: another photo is in the place
    /// now, and the words for the one before are not said.
    func testAPictureThatChangesLateIsAskedAboutAgain() async throws {
        let asked = Asked()
        var looks = 0
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.02, again: { looks += 1; return looks == 1 ? 1 : 2 }, fingerprint: look, words: model(asked, seconds: 0.2))
        XCTAssertEqual(answer.words, "words for 2")
        XCTAssertEqual(answer.seen.look, look(2))
        let pictures = await asked.pictures
        XCTAssertEqual(pictures, [1, 2])
    }

    /// The next slide of the same design looks the same from afar: its words are asked for.
    func testAnotherSlideOfTheSameDesignIsAskedAboutAgain() async throws {
        let asked = Asked()
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.02, again: { 2 }, fingerprint: { _ in Array(repeating: 40, count: 256) },
                                                   stillFits: { _, before, now in before == now }, words: model(asked, seconds: 0.05))
        XCTAssertEqual(answer.words, "words for 2")
        XCTAssertEqual(answer.seen.picture, 2)
    }

    func testAPhotoBesideIsNotTheSamePlace() {
        let place = CGRect(x: 100, y: 200, width: 132, height: 176)
        XCTAssertTrue(AutoDescribe.isStill(on: place, now: place))
        XCTAssertTrue(AutoDescribe.isStill(on: place, now: place.offsetBy(dx: 1, dy: -1)), "VoiceOver's answer can differ by a hair")
        XCTAssertFalse(AutoDescribe.isStill(on: place, now: place.offsetBy(dx: 140, dy: 0)), "the next photo")
        XCTAssertFalse(AutoDescribe.isStill(on: place, now: place.insetBy(dx: -400, dy: -300)), "the whole grid")
        XCTAssertTrue(AutoDescribe.isStill(on: place, now: nil), "not told: where it was")
    }

    /// What the model gets is the picture as an ordinary file holds it, unchanged to look at.
    func testThePictureForTheModelIsAPlainOne() throws {
        let row = 64 * 4 + 32
        var bytes = [UInt8](repeating: 0, count: row * 48)
        for y in 0..<48 { for x in 0..<64 { let at = y * row + x * 4; bytes[at] = UInt8(x * 4); bytes[at + 1] = UInt8(y * 5); bytes[at + 2] = 90; bytes[at + 3] = 255 } }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let screen = try XCTUnwrap(CGImage(width: 64, height: 48, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let plain = ScreenPicture.plain(screen)
        XCTAssertEqual([plain.width, plain.height], [64, 48])
        XCTAssertNotEqual(plain.bytesPerRow, row, "without the screen's own padding")
        XCTAssertTrue(Pictures.alike(try XCTUnwrap(Pictures.fingerprint(of: screen)), try XCTUnwrap(Pictures.fingerprint(of: plain))))
    }

    func testASecondLookThatFailsLeavesTheFirst() async throws {
        struct Dark: Error {}
        let answer = try await AutoDescribe.steady(1, lookAgainAfter: 0.02, again: { throw Dark() }, fingerprint: look, words: model(Asked(), seconds: 0.1))
        XCTAssertEqual(answer.words, "words for 1")
    }

    func testMovingOnStopsTheModel() async throws {
        let asked = Asked(), words = model(asked, seconds: 5), began = Date()
        let look = look
        let work = Task { try await AutoDescribe.steady(1, lookAgainAfter: 0.05, again: { 1 }, fingerprint: look, words: words) }
        try await Task.sleep(nanoseconds: 200_000_000)
        work.cancel()
        do {
            _ = try await work.value
            XCTFail("nothing should have come of it")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(began), 2)
        let cancelled = await asked.cancelled
        XCTAssertEqual(cancelled, [1])
    }

    /// The limit on the model's answer kept a cancelled request going, and the next picture
    /// waited behind it.
    func testALimitPassesOnThatItsCallerWasCancelled() async throws {
        let stopped = expectation(description: "the work was cancelled too")
        let began = Date()
        let caller = Task {
            try await TimeLimit.wait(seconds: 30) {
                do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { stopped.fulfill(); throw error }
            }
        }
        try await Task.sleep(nanoseconds: 100_000_000)
        caller.cancel()
        do {
            try await caller.value
            XCTFail("cancelled")
        } catch is CancellationError {}
        await fulfillment(of: [stopped], timeout: 2)
        XCTAssertLessThan(Date().timeIntervalSince(began), 3)
        // Cancelled before it began.
        let late = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await TimeLimit.wait(seconds: 30) { try await Task.sleep(nanoseconds: 20_000_000_000) }
        }
        do {
            try await late.value
            XCTFail("cancelled")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(began), 4)
    }

    func testAPictureGoesToTheModelWithoutTheListOfKeys() {
        let picture: [String: Any] = ["role": "user", "content": [["type": "image", "source": [:] as [String: Any]], ["type": "text", "text": "Describe this."]]]
        let question: [String: Any] = ["role": "user", "content": [["type": "text", "text": "How do I save it?"]]]
        XCTAssertEqual(OnDeviceAI.instructions("Be kind.", for: [picture]), "Be kind.")
        XCTAssertTrue(OnDeviceAI.instructions("Be kind.", for: [picture, question]).contains("VO U opens the rotor"), "a question afterwards has it")
    }

    // MARK: The writing in a picture

    private func line(_ text: String, height: Double = 14, letter: Double = 6) -> PictureWords.Line { .init(text: text, height: height, letterWidth: letter) }

    func testOnlyWritingThatCanBeReadIsReadOut() {
        let scene = "A record with a red label."
        XCTAssertEqual(PictureWords.said(scene: scene, hasWriting: false, lines: []), scene)
        XCTAssertEqual(PictureWords.said(scene: scene, hasWriting: true, lines: []), scene, "neither says more than it knows")
        XCTAssertEqual(PictureWords.said(scene: scene, hasWriting: false, lines: [line("HHHH")]), scene, "letters found in a fence")
        // As recognized in Photos' grid, where the label is six pixels high.
        let small = PictureWords.said(scene: scene, hasWriting: true, lines: [line("Made in Californio", height: 6, letter: 2.3)])
        XCTAssertTrue(small.hasPrefix(scene) && small.count > scene.count && !small.contains("Californio"), small)
        let large = PictureWords.said(scene: scene, hasWriting: true, lines: [line("1. Magic"), line("2. Revolution")])
        XCTAssertTrue(large.hasPrefix(scene) && large.contains("1. Magic, 2. Revolution"), large)
        XCTAssertFalse(line("Dear mentor.", height: 10, letter: 2.8).isClear, "a box too high for its letters")
        XCTAssertFalse(line("| — |").isClear, "no letters")
    }

    func testLongWritingIsCutShortAndSaysSo() {
        let lines = (1...30).map { line("Line number \($0) of a long letter.") }
        let all = PictureWords.said(scene: "A letter.", hasWriting: true, lines: lines)
        XCTAssertLessThan(all.count, PictureWords.most + 60)
        XCTAssertTrue(all.contains("Line number 1 of a long letter. Line number 2"), all)
        XCTAssertFalse(all.contains(".,") || all.contains(".."), all)
        let title = PictureWords.said(scene: "A poster.", hasWriting: true, lines: [line("SPRING FAIR")])
        XCTAssertNotEqual(title, PictureWords.said(scene: "A poster.", hasWriting: true, lines: [line("SPRING FAIR"), line("small print", height: 5, letter: 2)]), "says that there is more")
        XCTAssertLessThan(PictureWords.said(scene: "A page.", hasWriting: true, lines: [line(String(repeating: "word ", count: 200))]).count, PictureWords.most + 60)
    }

    /// macOS' own text recognition on a drawn sign: right when large, not believed when tiny.
    func testARealSignIsReadAndATinyOneIsNot() throws {
        func sign(_ size: CGFloat) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: 352, height: 264, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 352, height: 264))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("PLEASE KNOCK" as NSString).draw(at: CGPoint(x: 20, y: 120), withAttributes: [.font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: NSColor.black])
            return try XCTUnwrap(context.makeImage())
        }
        XCTAssertEqual(PictureWords.recognize(try sign(36)).filter(\.isClear).map(\.text), ["PLEASE KNOCK"])
        XCTAssertEqual(PictureWords.recognize(try sign(5)).filter(\.isClear), [])
    }

    /// Getting ready took 24 seconds the first time; the first photos waited for it.
    func testNothingWaitsForATextReaderThatIsGettingReady() async throws {
        let picture = try XCTUnwrap(PictureWords.sample())
        let hold = DispatchSemaphore(value: 0), asked = OSAllocatedUnfairLock(initialState: 0)
        let found = line("Ready")
        let reader = PictureWords.Reader { _ in
            asked.withLock { $0 += 1 }
            hold.wait()
            return [found]
        }
        let began = Date()
        for _ in 1...3 {
            let words = await reader.read(picture)
            XCTAssertNil(words, "not read, which is not the same as none")
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.5)
        hold.signal()
        for _ in 0..<200 where !reader.isReady { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(reader.isReady)
        XCTAssertEqual(asked.withLock { $0 }, 1, "got ready once, not for each photo")
        hold.signal()
        let words = await reader.read(picture)
        XCTAssertEqual(words, [found])
        // Ready, but slow for once.
        let late = Date(), none = await reader.read(picture, within: 0.1)
        XCTAssertNil(none)
        XCTAssertLessThan(Date().timeIntervalSince(late), 1)
        hold.signal()
    }

    func testTheWordItGetsReadyWithCanBeRead() throws {
        XCTAssertEqual(PictureWords.recognize(try XCTUnwrap(PictureWords.sample())).filter(\.isClear).map(\.text), ["Ready"])
    }

    // MARK: What can be done with the picture

    /// The form macOS gives an app's own action in, as Mail and Messages answer.
    private func own(_ name: String) -> String { "Name:\(name)\nTarget:0x0\nSelector:(null)" }

    func testOnlyWhatThePictureHasIsNamed() {
        let offer = PictureActions.Offer(names: ["AXPress", "AXShowMenu", "AXScrollToVisible", own("Favorite"), own("Delete"), own("Favorite"), "AXPress"])
        XCTAssertTrue(offer.canPress && offer.hasMenu)
        XCTAssertEqual(offer.own, ["Favorite", "Delete"], "each once, without macOS' own")
        XCTAssertFalse(offer.more)
        let said = PictureActions.sentence(for: offer)
        XCTAssertTrue(said.contains(", Favorite, Delete"), said)
        XCTAssertFalse(said.contains("Name:") || said.contains("AX") || said.contains("VO "), said)
        XCTAssertLessThan(said.count, 60, "a few words: in 1.4.10 the keys drowned out the description")
        XCTAssertEqual(PictureActions.sentence(for: .init(names: ["AXScrollToVisible"])), "", "nothing to do, nothing said")
    }

    /// Every photo of an album offers the same: said with the first, not with each.
    func testTheSameActionsAreNotRepeatedForEveryPhoto() {
        var said = PictureActions.Said()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(said.due("Actions: press, menu.", now: start), "Actions: press, menu.")
        for photo in 1...50 { XCTAssertEqual(said.due("Actions: press, menu.", now: start.addingTimeInterval(Double(photo) * 2)), "") }
        XCTAssertEqual(said.due("Actions: press, menu, Play.", now: start.addingTimeInterval(110)), "Actions: press, menu, Play.", "a video offers something else")
        XCTAssertEqual(said.due("Actions: press, menu.", now: start.addingTimeInterval(112)), "", "and the photo after it nothing new")
        XCTAssertEqual(said.due("", now: start), "")
        XCTAssertEqual(said.due("Actions: press, menu.", now: start.addingTimeInterval(PictureActions.Said.againAfter + 1)), "Actions: press, menu.")
    }

    func testALongListIsCutShortAndSaysSo() {
        let offer = PictureActions.Offer(names: (1...9).map { own("Action \($0)") })
        XCTAssertEqual(offer.own.count, PictureActions.Offer.mostNamed)
        XCTAssertTrue(offer.more)
        XCTAssertNotEqual(PictureActions.sentence(for: offer), PictureActions.sentence(for: .init(names: (1...4).map { own("Action \($0)") })))
    }

    func testNamesAreReadAsMacOSGivesThem() {
        XCTAssertEqual(PictureActions.Offer.ownName(own("Add to Album")), "Add to Album")
        XCTAssertNil(PictureActions.Offer.ownName("AXRaise"))
        XCTAssertNil(PictureActions.Offer.ownName("Name:\nTarget:0x0"))
    }

    func testTheActionsFollowTheDescriptionInOneAnnouncement() {
        XCTAssertEqual(PictureActions.announcement("A dog on a beach.", then: "Actions: press."), "A dog on a beach. Actions: press.")
        XCTAssertEqual(PictureActions.announcement("A dog on a beach", then: "Actions: press."), "A dog on a beach. Actions: press.")
        XCTAssertEqual(PictureActions.announcement("A sign: “Open”", then: "Actions: press."), "A sign: “Open” Actions: press.")
        XCTAssertEqual(PictureActions.announcement("A dog on a beach.", then: ""), "A dog on a beach.")
    }

    func testNothingIsSaidAtEveryStepOfSomeoneMovingFast() {
        XCTAssertGreaterThanOrEqual(AutoDescribe.soonest, 0.4)
        XCTAssertLessThan(AutoDescribe.soonest, 1, "sooner than the second it used to rest")
    }
}
