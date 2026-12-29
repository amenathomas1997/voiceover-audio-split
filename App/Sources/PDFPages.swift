// PDFPages.swift — what Scan and Read, the Doc Reader and Make a File Accessible all need
// to know of a file before they read it: whether a PDF is locked, whether a page is a
// picture of text with only a stamp or a "Scanned with ..." line as real text, and how
// many pictures a file holds (faxes and office scanners make TIFFs with one for each page).

import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

enum PDFPages {
    /// Said for a PDF that needs a password. Its pages open, but without their text: such a
    /// statement was said to hold none, and the Doc Reader sent the user on to Scan and
    /// Read, which said the same (28 December 2026).
    static var lockedMessage: String {
        String(localized: "This PDF needs a password to open, so it can't be read.") + " "
            + String(localized: "Open it with its password and save a copy without one, or ask for an unlocked copy.")
    }

    static func isLocked(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf" && PDFDocument(url: url)?.isLocked == true
    }

    /// A page with fewer letters than this may be a scan with a stamp or a footer on it.
    static let fewLetters = 100

    static func letters(in text: String) -> Int { text.reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) } }

    /// Whether the text of a page is likely in a picture on it: hardly any text of its own,
    /// and pictures with at least a pixel for each point of the page (72 to an inch; the
    /// coarsest fax has more). Added up, since some scanners cut a page into strips.
    static func isLikelyScan(letters: Int, pictures: [(width: Int, height: Int)], page: CGSize) -> Bool {
        guard letters < fewLetters else { return false }
        if letters == 0 { return true }
        return isCovered(by: pictures, page: page)
    }

    static func isLikelyScan(_ page: PDFPage) -> Bool {
        let letters = letters(in: page.string ?? "")
        guard letters < fewLetters else { return false }
        return isLikelyScan(letters: letters, pictures: pictures(on: page), page: page.bounds(for: .mediaBox).size)
    }

    /// Whether the pictures on a page are about as large as the page: a page of a scan, not
    /// an illustration on an empty one.
    static func isCovered(by pictures: [(width: Int, height: Int)], page: CGSize) -> Bool {
        pictures.reduce(0.0) { $0 + Double($1.width) * Double($1.height) } >= Double(page.width * page.height)
    }

    /// The size, in pixels, of every picture a page draws.
    static func pictures(on page: PDFPage) -> [(width: Int, height: Int)] {
        // What a page draws with can stand with the group of pages it belongs to, which is
        // where some programs put it for all of them.
        var node = page.pageRef?.dictionary, levels = 0
        while let dictionary = node, levels < 20 {
            var resources: CGPDFDictionaryRef?, parent: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources { return pictures(in: resources, depth: 0) }
            node = CGPDFDictionaryGetDictionary(dictionary, "Parent", &parent) ? parent : nil
            levels += 1
        }
        return []
    }

    /// The pictures among what is drawn with, those inside a drawing of its own included: many
    /// scanners wrap the page's picture in one.
    private static func pictures(in resources: CGPDFDictionaryRef, depth: Int) -> [(width: Int, height: Int)] {
        var objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return [] }
        var found: [(width: Int, height: Int)] = []
        CGPDFDictionaryApplyBlock(objects, { _, object, _ in
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let about = CGPDFStreamGetDictionary(stream) else { return true }
            var name: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(about, "Subtype", &name), let name else { return true }
            var width: CGPDFInteger = 0, height: CGPDFInteger = 0, inside: CGPDFDictionaryRef?
            switch String(cString: name) {
            case "Image":
                if CGPDFDictionaryGetInteger(about, "Width", &width), CGPDFDictionaryGetInteger(about, "Height", &height) { found.append((width, height)) }
            case "Form":
                if depth < 3, CGPDFDictionaryGetDictionary(about, "Resources", &inside), let inside { found += pictures(in: inside, depth: depth + 1) }
            default: break
            }
            return true
        }, nil)
        return found
    }

    /// A page as a picture, for the text recognition.
    static func picture(of page: PDFPage) -> CGImage? {
        page.thumbnail(of: CGSize(width: 2000, height: 2600), for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// A box on a page as it lies when the page is turned the way it is shown (`turn` in
    /// degrees, clockwise). Both are shares of the page, counted from the bottom left. A
    /// PDF gives the boxes of its lines as if the page were not turned: on one turned on
    /// its side, how long a line is was taken for how high its letters are.
    static func turned(_ box: CGRect, by turn: Int) -> CGRect {
        switch ((turn % 360) + 360) % 360 {
        case 90: CGRect(x: box.minY, y: 1 - box.maxX, width: box.height, height: box.width)
        case 180: CGRect(x: 1 - box.maxX, y: 1 - box.maxY, width: box.width, height: box.height)
        case 270: CGRect(x: 1 - box.maxY, y: box.minX, width: box.height, height: box.width)
        default: box
        }
    }
}

enum PictureFile {
    /// What `work` makes of each picture in a file, one after another: all the pages of a
    /// TIFF, and the one picture of anything else (the others in a HEIC or a GIF are
    /// bursts, small copies and the steps of an animation). Stops when `goOn` says no.
    static func each<Result>(in url: URL, while goOn: () -> Bool = { true }, _ work: (CGImage) -> Result) -> [Result] {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .tiff) == true,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 1 {
            var results: [Result] = [], last: CGImage?
            for index in 0..<CGImageSourceGetCount(source) where goOn() {
                autoreleasepool {
                    guard let picture = picture(index, of: source) else { return }
                    // Some hold the same page again at smaller sizes. (The same page: by its
                    // size alone a till receipt after a letter was left out, without a word.)
                    if let last, isSmallerCopy(picture, of: last) { return }
                    last = picture
                    results.append(work(picture))
                }
            }
            return results
        }
        guard goOn(), let picture = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        return [work(picture)]
    }

    static func isSmallerCopy(_ picture: CGImage, of page: CGImage) -> Bool {
        guard picture.width * 10 <= page.width * 6, page.height > 0, picture.height > 0 else { return false }
        let shape = Double(page.width) / Double(page.height), its = Double(picture.width) / Double(picture.height)
        guard abs(shape - its) <= shape * 0.03, let one = Pictures.fingerprint(of: page), let other = Pictures.fingerprint(of: picture) else { return false }
        return Pictures.alike(one, other)
    }

    /// One picture of a file at its full size, turned upright if the file says so.
    private static func picture(_ index: Int, of source: CGImageSource) -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 20_000]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) ?? CGImageSourceCreateImageAtIndex(source, index, nil)
    }
}
