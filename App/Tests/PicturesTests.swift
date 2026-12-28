// PicturesTests.swift — what counts as a picture for the automatic image descriptions.
// The windows here are made up, after what Photos showed of itself on 7 December 2026
// (macOS 27.3): no other app is asked anything.

import AppKit
import XCTest
@testable import VoiceOverAudioSplit

final class PicturesTests: XCTestCase {
    /// A made-up control.
    private struct Thing {
        var role = kAXGroupRole
        var saidAs = "group"
        var attributes: [String] = []
        var frame: CGRect?
        var parts: [Thing] = []
        var name = ""
    }

    /// How the rules look at the made-up controls, counting what they ask.
    private var asked = 0
    private var looks: Pictures.Looks<Thing> {
        Pictures.Looks(role: { self.asked += 1; return $0.role },
                       saidAs: { self.asked += 1; return $0.saidAs },
                       attributes: { self.asked += 1; return $0.attributes },
                       frame: { self.asked += 1; return $0.frame },
                       parts: { self.asked += 1; return $0.parts })
    }

    private func find(in thing: Thing, at point: CGPoint) -> Thing? {
        Pictures.find(in: thing, at: point, by: looks)?.image
    }

    private func middle(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    /// A photo in Photos' grid: a group with nothing inside that calls itself an image.
    private func gridPhoto(_ name: String, _ frame: CGRect) -> Thing {
        Thing(saidAs: Pictures.imageWord, attributes: ["AXDescription", Pictures.imageMark, "AXIdentifier"], frame: frame, name: name)
    }

    func testAnImageIsAPictureAndAnIconIsNot() {
        let big = CGRect(x: 100, y: 100, width: 300, height: 200)
        XCTAssertEqual(find(in: Thing(role: kAXImageRole, saidAs: "image", frame: big, name: "beach"), at: middle(big))?.name, "beach")
        let small = CGRect(x: 100, y: 100, width: 32, height: 32)
        XCTAssertNil(find(in: Thing(role: kAXImageRole, saidAs: "image", frame: small), at: middle(small)))
        XCTAssertNil(find(in: Thing(role: kAXImageRole, saidAs: "image", frame: nil), at: .zero), "a picture with no place is left alone")
    }

    func testAPhotoInThePhotosGridIsAPicture() {
        let frame = CGRect(x: 427, y: 146, width: 229, height: 305)
        let found = Pictures.find(in: gridPhoto("beach", frame), at: middle(frame), by: looks)
        XCTAssertEqual(found?.image.name, "beach")
        XCTAssertEqual(found?.frame, frame)
        // The same photo as an icon-sized thumbnail is skipped.
        let tiny = CGRect(x: 427, y: 146, width: 48, height: 48)
        XCTAssertNil(find(in: gridPhoto("beach", tiny), at: middle(tiny)))
    }

    func testAPictureIsKnownByItsWordInAnyCase() {
        let frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        let shouted = Thing(saidAs: Pictures.imageWord.uppercased(), frame: frame, name: "loud")
        XCTAssertEqual(find(in: shouted, at: middle(frame))?.name, "loud")
    }

    func testOnAMacInAnotherLanguageThePictureIsKnownByItsMark() {
        // Photos says "immagine" where this app, which has no Italian, would say "image".
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let photo = Thing(saidAs: "immagine", attributes: [Pictures.imageMark], frame: frame, name: "foto")
        XCTAssertEqual(find(in: photo, at: middle(frame))?.name, "foto")
    }

    func testAPlainGroupTextAndAFieldAreNotPictures() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        XCTAssertNil(find(in: Thing(frame: frame), at: middle(frame)))
        // Text is never one, whatever else it says of itself, and isn't asked further.
        asked = 0
        XCTAssertNil(find(in: Thing(role: kAXStaticTextRole, saidAs: Pictures.imageWord, attributes: [Pictures.imageMark], frame: frame), at: middle(frame)))
        XCTAssertEqual(asked, 1, "only its role was asked")
        XCTAssertNil(find(in: Thing(role: kAXTextFieldRole, saidAs: "text field", frame: frame), at: middle(frame)))
    }

    func testThePhotoInPhotosLargeViewIsFoundInsideItsGroup() {
        // As Photos shows a single photo: a group holding the image (which gives the
        // window's place as its own), a small badge, a line of text and a button.
        let group = CGRect(x: 613, y: 123, width: 501, height: 668)
        let canvas = Thing(frame: group, parts: [
            Thing(role: kAXImageRole, saidAs: "image", frame: CGRect(x: 156, y: 71, width: 1200, height: 720), name: "photo"),
            Thing(role: kAXImageRole, saidAs: "image", frame: CGRect(x: 626, y: 139, width: 18, height: 11), name: "badge"),
            Thing(role: kAXStaticTextRole, saidAs: "text", frame: CGRect(x: 643, y: 137, width: 30, height: 16)),
            Thing(role: kAXButtonRole, saidAs: "badge", frame: CGRect(x: 1103, y: 132, width: 2, height: 2)),
        ])
        XCTAssertEqual(find(in: canvas, at: middle(group))?.name, "photo")
        // And from the group around that one, with its buttons.
        let around = Thing(frame: CGRect(x: 156, y: 123, width: 1200, height: 668), parts: [
            Thing(role: kAXButtonRole, saidAs: "button", frame: CGRect(x: 834, y: 729, width: 60, height: 24)),
            canvas,
        ])
        XCTAssertEqual(find(in: around, at: middle(group))?.name, "photo")
    }

    func testOfSeveralPicturesTheOneUnderTheCursorIsTaken() {
        let left = CGRect(x: 0, y: 0, width: 200, height: 200), right = CGRect(x: 220, y: 0, width: 200, height: 200)
        let holder = Thing(frame: CGRect(x: 0, y: 0, width: 420, height: 200), parts: [
            Thing(role: kAXImageRole, saidAs: "image", frame: left, name: "left"),
            Thing(role: kAXImageRole, saidAs: "image", frame: right, name: "right"),
        ])
        XCTAssertEqual(find(in: holder, at: middle(right))?.name, "right")
        XCTAssertEqual(find(in: holder, at: middle(left))?.name, "left")
    }

    func testACellWithAPhotoBesideItsTextStillCounts() {
        // The middle of the cursor is on the text; the photo is elsewhere in the cell.
        let text = CGRect(x: 0, y: 0, width: 400, height: 300), photo = CGRect(x: 420, y: 0, width: 120, height: 120)
        let cell = Thing(role: kAXCellRole, saidAs: "cell", frame: CGRect(x: 0, y: 0, width: 540, height: 300), parts: [
            Thing(role: kAXImageRole, saidAs: "image", frame: CGRect(x: 0, y: 0, width: 20, height: 20), name: "icon"),
            Thing(role: kAXStaticTextRole, saidAs: "text", frame: text),
            Thing(role: kAXImageRole, saidAs: "image", frame: photo, name: "photo"),
        ])
        XCTAssertEqual(find(in: cell, at: middle(text))?.name, "photo", "the icon before it is passed over")
    }

    /// As in the log of 28 December 2026: the cursor was on Photos' whole grid, and the
    /// photo in its middle was announced with a description of all of it.
    func testThePhotoInTheMiddleOfAGridIsNotWhatTheCursorIsOn() {
        let photo = CGRect(x: 645, y: 340, width: 203, height: 305), grid = CGRect(x: 200, y: 0, width: 1093, height: 982)
        for role in [kAXGroupRole, kAXListRole, kAXImageRole] { XCTAssertFalse(Pictures.isOn(photo, cursor: grid, in: role), role) }
        XCTAssertTrue(Pictures.isOn(photo, cursor: photo, in: kAXImageRole))
        XCTAssertTrue(Pictures.isOn(photo, cursor: photo.insetBy(dx: -6, dy: -30), in: kAXGroupRole), "a frame and a caption around it")
        // Photos' large view: the photo is larger than the group the cursor is on.
        XCTAssertTrue(Pictures.isOn(CGRect(x: 156, y: 71, width: 1200, height: 720), cursor: CGRect(x: 613, y: 123, width: 501, height: 668), in: kAXGroupRole))
        // A thumbnail in a row, and a photo above its text.
        XCTAssertTrue(Pictures.isOn(CGRect(x: 0, y: 0, width: 80, height: 80), cursor: CGRect(x: 0, y: 0, width: 900, height: 90), in: kAXGroupRole))
        XCTAssertTrue(Pictures.isOn(CGRect(x: 0, y: 0, width: 300, height: 200), cursor: CGRect(x: 0, y: 0, width: 300, height: 700), in: kAXGroupRole))
        // One item with a small photo beside much text still counts.
        XCTAssertTrue(Pictures.isOn(CGRect(x: 420, y: 0, width: 120, height: 120), cursor: CGRect(x: 0, y: 0, width: 540, height: 300), in: kAXCellRole))
        XCTAssertFalse(Pictures.isOn(photo, cursor: CGRect(x: 2000, y: 0, width: 100, height: 100), in: kAXCellRole), "somewhere else")
    }

    func testAListGivesOnlyThePhotoUnderTheCursor() {
        let first = CGRect(x: 0, y: 0, width: 300, height: 200), second = CGRect(x: 320, y: 0, width: 300, height: 200)
        let section = Thing(role: kAXListRole, saidAs: "section", frame: CGRect(x: 0, y: 0, width: 620, height: 200),
                            parts: [gridPhoto("first", first), gridPhoto("second", second)])
        XCTAssertEqual(find(in: section, at: middle(second))?.name, "second")
        XCTAssertNil(find(in: section, at: CGPoint(x: 310, y: 100)), "between two photos, neither is under the cursor")
        // A list inside a list, as Photos has them, and the group around both.
        let collection = Thing(role: kAXListRole, saidAs: "collection", frame: section.frame, parts: [section])
        XCTAssertEqual(find(in: collection, at: middle(first))?.name, "first")
        XCTAssertEqual(find(in: Thing(frame: section.frame, parts: [collection]), at: middle(second))?.name, "second")
    }

    func testAPictureTooDeepIsNotLookedFor() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        var nest = gridPhoto("deep", frame)
        for _ in 0...Pictures.deepest { nest = Thing(frame: frame, parts: [nest]) }
        XCTAssertNil(find(in: nest, at: middle(frame)))
        // One level less and it is found.
        XCTAssertEqual(find(in: nest.parts[0], at: middle(frame))?.name, "deep")
    }

    func testOnlyTheFirstPartsOfABigGroupAreAsked() {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        let crowd = (0..<500).map { _ in Thing(role: kAXStaticTextRole, saidAs: "text", frame: CGRect(x: 900, y: 900, width: 10, height: 10)) }
        asked = 0
        XCTAssertNil(find(in: Thing(frame: frame, parts: crowd), at: middle(frame)))
        // Its role, word, attributes and parts, then a place and a role for each of the first parts.
        XCTAssertLessThanOrEqual(asked, 4 + 2 * Pictures.mostParts)
    }

    // MARK: - The same picture, or another

    /// A picture drawn for the test: `draw` gets a white sheet of the given size.
    private func drawn(width: Int = 400, height: Int = 300, _ draw: (CGContext, CGRect) -> Void) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let sheet = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(sheet)
        draw(context, sheet)
        return context.makeImage()!
    }

    private func darkLeftHalf(_ context: CGContext, _ sheet: CGRect) {
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: sheet.width / 2, height: sheet.height))
    }

    private func darkTopHalf(_ context: CGContext, _ sheet: CGRect) {
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: sheet.height / 2, width: sheet.width, height: sheet.height / 2))
    }

    func testTheSamePictureLooksAlikeEachTimeAndAtAnySize() throws {
        let once = try XCTUnwrap(Pictures.fingerprint(of: drawn(darkLeftHalf)))
        let again = try XCTUnwrap(Pictures.fingerprint(of: drawn(darkLeftHalf)))
        let larger = try XCTUnwrap(Pictures.fingerprint(of: drawn(width: 1200, height: 900, darkLeftHalf)))
        XCTAssertEqual(once.count, Pictures.fingerprintSide * Pictures.fingerprintSide)
        XCTAssertEqual(once, again)
        XCTAssertTrue(Pictures.alike(once, larger))
        // Half of it is dark and half light: the fingerprint is of the picture, not blank.
        XCTAssertLessThan(once.min() ?? 255, 60)
        XCTAssertGreaterThan(once.max() ?? 0, 200)
    }

    func testAnotherPictureDoesNotLookAlike() throws {
        let left = try XCTUnwrap(Pictures.fingerprint(of: drawn(darkLeftHalf)))
        let top = try XCTUnwrap(Pictures.fingerprint(of: drawn(darkTopHalf)))
        let blank = try XCTUnwrap(Pictures.fingerprint(of: drawn { _, _ in }))
        XCTAssertFalse(Pictures.alike(left, top))
        XCTAssertFalse(Pictures.alike(left, blank))
        XCTAssertFalse(Pictures.alike(top, blank))
    }

    func testASmallChangeInOneCornerIsAnotherPicture() throws {
        // Two shots of one scene with something added in a corner: a sixth of the sheet.
        let plain = try XCTUnwrap(Pictures.fingerprint(of: drawn(darkLeftHalf)))
        let changed = try XCTUnwrap(Pictures.fingerprint(of: drawn { context, sheet in
            self.darkLeftHalf(context, sheet)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: sheet.width * 0.6, y: 0, width: sheet.width * 0.4, height: sheet.height * 0.4))
        }))
        XCTAssertFalse(Pictures.alike(plain, changed))
    }

    func testTheWayTheScreenDrawsItEachTimeDoesNotMakeItAnotherPicture() {
        let one = [UInt8](repeating: 100, count: 256)
        XCTAssertTrue(Pictures.alike(one, one.map { $0 + 3 }), "a shade lighter all over")
        XCTAssertFalse(Pictures.alike(one, one.map { $0 + 12 }))
        XCTAssertFalse(Pictures.alike(one, Array(one.dropLast())), "of different sizes")
        XCTAssertFalse(Pictures.alike([], []), "nothing to go by is never the same picture")
    }

    func testTheSizeRuleIsTheOneAutoDescribeUses() {
        XCTAssertEqual(AutoDescribe.minimumSide, Pictures.minimumSide)
        XCTAssertEqual(AutoDescribe.isPictureSized(CGSize(width: 64, height: 64)), Pictures.isPictureSized(CGSize(width: 64, height: 64)))
        XCTAssertTrue(Pictures.isPictureSized(CGSize(width: 64, height: 64)))
        XCTAssertFalse(Pictures.isPictureSized(CGSize(width: 63, height: 400)))
    }
}
