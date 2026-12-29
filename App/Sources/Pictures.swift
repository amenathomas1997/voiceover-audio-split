// Pictures.swift — what counts as a picture among another app's controls, for the
// automatic image descriptions (AutoDescribe.swift).
//
// Until 7 December 2026 a picture was a control whose role is "image", or a cell, group,
// link or button with such a control among its first parts. Photos doesn't fit that: a
// photo in its grid is a group with nothing inside, which only calls itself an image (its
// role in words is "image"), so resting on a photo there never brought a description.
// Now a control is a picture by its role, by the word for its role, or by the attribute
// macOS gives the controls it can describe as pictures; and among the parts of a group
// or a list, the part in the middle of the VoiceOver cursor is looked at first.
//
// The rules ask through `Looks`, so the tests can answer for a made-up window.
//
// The file also holds how two looks at a picture are compared (`fingerprint`, `alike`).
// What a control says of itself doesn't always tell two pictures apart: in Photos' large
// view every photo gives the same place, and two photos can give the same name.
// So a description is repeated from memory only for a picture that still looks the same.

import AppKit

enum Pictures {
    /// Smaller than this (in points, either way) counts as an icon, not a picture.
    static let minimumSide: CGFloat = 64

    /// Whether a size is a picture rather than an icon.
    static func isPictureSized(_ size: CGSize) -> Bool {
        size.width >= minimumSide && size.height >= minimumSide
    }

    /// What the rules ask of a control.
    struct Looks<Element> {
        var role: (Element) -> String
        /// The role in words, as VoiceOver says it: "image", "group".
        var saidAs: (Element) -> String
        /// The names of the control's attributes.
        var attributes: (Element) -> [String]
        /// Where it is on the screen, counted from the top left like VoiceOver's bounds.
        var frame: (Element) -> CGRect?
        var parts: (Element) -> [Element]
    }

    /// The word apps on this Mac use for an image's role ("image" in English), in small letters.
    static let imageWord = NSAccessibility.Role.image.description(with: nil)?.lowercased() ?? "image"

    /// An attribute macOS gives the controls it can describe as pictures, whatever their
    /// role and whatever the language: the last sign, for a Mac whose language isn't one
    /// of this app's (there the word above is this app's, not the other app's).
    static let imageMark = "AXEmbeddedImageDescription"

    /// The controls that can hold a picture, or be one under another role.
    static let holders: Set<String> = [kAXCellRole, kAXGroupRole, "AXLink", kAXButtonRole]

    /// Of those, the ones that are one item. A group can be a whole window of photos.
    static let singleItems: Set<String> = [kAXCellRole, "AXLink", kAXButtonRole]

    /// Of a holder, this many parts are looked at (a group can hold hundreds); of a list,
    /// where the pictures are the parts themselves, more.
    static let mostParts = 24
    static let mostPartsOfAList = 64

    /// How far below the control in the middle of the cursor a picture is looked for: in
    /// Photos a photo is three below the group around its grid (a collection, a section,
    /// the photo). Only the part under the cursor is followed down, so it stays cheap.
    static let deepest = 3

    /// Whether a control is a picture by what it says of itself. Text, fields and the
    /// like never are, so they aren't asked the further questions.
    static func isImage<Element>(_ element: Element, role: String, by looks: Looks<Element>) -> Bool {
        if role == kAXImageRole { return true }
        guard holders.contains(role) else { return false }
        if looks.saidAs(element).lowercased() == imageWord { return true }
        return looks.attributes(element).contains(imageMark)
    }

    /// The picture that `element` is or holds, with the place it gives for itself, when
    /// `point` is the middle of the VoiceOver cursor and `element` is what is there. Nil
    /// for anything that isn't a picture, and for pictures as small as icons.
    static func find<Element>(in element: Element, at point: CGPoint, by looks: Looks<Element>,
                              depth: Int = 0) -> (image: Element, frame: CGRect)? {
        let role = looks.role(element)
        if isImage(element, role: role, by: looks) {
            guard let frame = looks.frame(element), isPictureSized(frame.size) else { return nil }
            return (element, frame)
        }
        let isList = role == kAXListRole
        guard isList || holders.contains(role), depth < deepest else { return nil }
        let parts = Array(looks.parts(element).prefix(isList ? mostPartsOfAList : mostParts))
        // First the part the middle of the cursor is in: of several pictures, that is the
        // one the cursor is on.
        if let under = parts.first(where: { looks.frame($0)?.contains(point) ?? false }),
           let found = find(in: under, at: point, by: looks, depth: depth + 1) {
            return found
        }
        // Then, as before, a picture anywhere among a holder's parts (a cell with a photo
        // beside its text). Not for a list: with the cursor between two photos, neither
        // is under it.
        guard !isList else { return nil }
        for part in parts where looks.role(part) == kAXImageRole {
            if let frame = looks.frame(part) ?? looks.frame(element), isPictureSized(frame.size) { return (part, frame) }
        }
        return nil
    }

    /// Whether the VoiceOver cursor is on the picture found in its middle, and not on
    /// something that has it among many: on Photos' grid as a whole, the photo in the
    /// middle was found, and then the whole grid was described as if it were that photo
    /// (28 December 2026). A picture is as wide or as high as the cursor on it, or nearly:
    /// in a link just around it, in a row beside its text, in a card above it. In what is
    /// one item by its `role` (a cell, a link) it may also be smaller.
    static func isOn(_ picture: CGRect, cursor: CGRect, in role: @autoclosure () -> String) -> Bool {
        let seen = picture.intersection(cursor)
        guard !seen.isNull, cursor.width > 0, cursor.height > 0 else { return false }
        return seen.width >= cursor.width * 0.6 || seen.height >= cursor.height * 0.6 || singleItems.contains(role())
    }

    // MARK: - Telling two pictures apart by how they look

    /// The fingerprint is the picture's brightness on a grid this many squares each way.
    static let fingerprintSide = 16

    /// A small fingerprint of a picture: how bright it is in each square of a grid, from
    /// 0 to 255. The same picture caught twice, or at another size, gives nearly the same
    /// numbers; another picture doesn't.
    static func fingerprint(of image: CGImage) -> [UInt8]? { squares(of: image, side: fingerprintSide) }

    /// The same, fine enough to tell two slides apart that differ in a line of their text.
    static func detail(of image: CGImage) -> [UInt8]? { squares(of: image, side: detailSide) }
    static let detailSide = 128

    /// Whether two such looks show the same down to the writing. A picture that nothing has
    /// happened to is drawn the same each time; a few squares are for a cursor that blinks.
    static func sameInDetail(_ one: [UInt8]?, _ other: [UInt8]?) -> Bool {
        guard let one, let other, one.count == other.count, !one.isEmpty else { return false }
        return zip(one, other).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 16 ? 1 : 0) } <= 8
    }

    private static func squares(of image: CGImage, side: Int) -> [UInt8]? {
        var squares = [UInt8](repeating: 0, count: side * side)
        let drawn = squares.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            // On white, so that a see-through picture is the same each time.
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? squares : nil
    }

    /// Two fingerprints differ by at most this much a square, on average, when they are of
    /// the same picture (of 255: a little, for the way the screen draws it each time).
    static let sameWithin = 4.0

    /// Whether two fingerprints are of the same picture.
    static func alike(_ one: [UInt8], _ other: [UInt8]) -> Bool {
        guard one.count == other.count, !one.isEmpty else { return false }
        let apart = zip(one, other).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(apart) / Double(one.count) <= sameWithin
    }
}
