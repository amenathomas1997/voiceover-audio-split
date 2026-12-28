// QuickerPicturesTests.swift — automatic image descriptions start the moment the cursor
// lands, and say afterwards what can be done with the picture (28 December 2026). The
// model and the screen are never asked here: made-up ones stand in for them.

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
        XCTAssertEqual(answer.look, look(1))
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
        XCTAssertEqual(answer.look, look(3), "remembered as it looked when it was described")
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
        XCTAssertEqual(answer.look, look(2))
        let pictures = await asked.pictures
        XCTAssertEqual(pictures, [1, 2])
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
