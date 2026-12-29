// PictureWords.swift — the writing in a picture that is described automatically
// (AutoDescribe.swift). The model on this Mac doesn't read letters it can't make out: it
// makes them up. A record's label in Photos' grid, really "Magic, Revolution, Boom!,
// Unbelievable", came out as "Refrin" and "Boute de Valeride", and telling the model not
// to guess, or that the writing is too small to read, changed nothing (28 December 2026).
// So the model only says what it sees and whether there is writing (OnDeviceAI.look), and
// what the writing says comes from macOS' text recognition, which reads the letters
// themselves, and only from letters large enough for it to be right.

import CoreGraphics
import CoreText
import Foundation
import os
import Vision

enum PictureWords {
    /// One line of writing as recognized, in the picture's own pixels.
    struct Line: Equatable, Sendable {
        var text: String
        var height: Double
        /// The line's width shared out among its letters. A short line's box is often too
        /// high for its letters; this isn't.
        var letterWidth: Double
        /// How sure the recognition is, from 0 to 1: it always gives its best guess.
        var confidence: Double = 1

        /// Whether it can be believed. Measured with letters and lists at the size of Photos'
        /// grid: from here up every line was right; below, "Riverside" became "Hoverside".
        /// And only what the recognition is sure of: of blurred words and handwriting, half
        /// of the lines it gave a confidence of 0.5 were wrong, and all it gave less (of 552
        /// pictures of words, 28 December 2026).
        var isClear: Bool {
            height >= 9 && letterWidth >= 4 && confidence > TextRecognition.sure && text.contains { $0.isLetter || $0.isNumber }
        }
    }

    /// The longest that is read out of itself. For more there is the key that describes a
    /// picture in full.
    static let most = 200

    /// What is said about a picture: what it shows, then its writing. Writing is only
    /// spoken of when the model saw some too: recognition finds letters in fences and
    /// leaves now and then.
    static func said(scene: String, hasWriting: Bool, lines: [Line], upTo most: Int = most) -> String {
        guard hasWriting, !lines.isEmpty else { return scene }
        let (text, isAll) = joined(lines, upTo: most)
        guard !text.isEmpty else { return PictureActions.announcement(scene, then: String(localized: "There is writing in it that is too small or too unclear to read.")) }
        return PictureActions.announcement(scene, then: isAll ? String(localized: "It says: \(text).") : String(localized: "It says: \(text), and more."))
    }

    /// The same for someone who asked for it with a key.
    static let mostWhenAsked = 1000

    /// Whether nearly all the writing in a picture can be read: then the model on this Mac
    /// reads it right too. (A window has a tiny word somewhere now and then.)
    static func isReadable(_ lines: [Line]) -> Bool {
        let all = lines.reduce(0) { $0 + $1.text.count }, clear = lines.filter(\.isClear).reduce(0) { $0 + $1.text.count }
        return all > 0 && Double(clear) >= Double(all) * 0.8
    }

    /// The lines that can be read, as one text without a mark at its end, and whether that
    /// is all there is.
    static func joined(_ lines: [Line], upTo most: Int) -> (text: String, isAll: Bool) {
        let clear = lines.filter(\.isClear).map(\.text)
        var text = "", taken = 0
        for line in clear {
            // The first line in any case, cut if need be.
            guard text.isEmpty || text.count + line.count < most else { break }
            if !text.isEmpty { text += text.last.map { ".,:;!?".contains($0) } == true ? " " : ", " }
            text += line.prefix(most)
            taken += 1
        }
        while let last = text.last, ".,:; ".contains(last) { text.removeLast() }
        return (text, taken == lines.count)
    }

    static let reader = Reader(recognize: recognize)

    /// macOS' text recognition, which has to be got ready. The first time in an app that
    /// took 24 seconds on the Mac this was found on: each photo waited two seconds for it,
    /// and then went without its writing (28 December 2026). So it is got ready as soon as
    /// automatic descriptions are on, and nothing waits for it until it is.
    final class Reader: @unchecked Sendable {
        private enum State { case asleep, waking, ready }
        private let state = OSAllocatedUnfairLock(initialState: State.asleep)
        private let recognize: @Sendable (CGImage) -> [Line]

        init(recognize: @escaping @Sendable (CGImage) -> [Line]) { self.recognize = recognize }

        var isReady: Bool { state.withLock { $0 == .ready } }

        /// Gets it ready in the background, once. A word is read for that, since a picture
        /// without one leaves half of it unprepared.
        func prepare() {
            let first = state.withLock { state -> Bool in
                guard state == .asleep else { return false }
                state = .waking
                return true
            }
            guard first else { return }
            DispatchQueue.global(qos: .utility).async { [self] in
                let began = Date()
                if let word = PictureWords.sample() { _ = recognize(word) }
                state.withLock { $0 = .ready }
                log(String(format: "Auto describe: the text reader is ready, after %.1f seconds.", Date().timeIntervalSince(began)))
            }
        }

        /// The writing in `picture`. Nil when it could not be read in time or at all yet,
        /// which is not the same as none. `gettingReadyWithin` is for someone who asked for
        /// it and waits: that long it may take to get ready.
        func read(_ picture: CGImage, within limit: TimeInterval = 1, gettingReadyWithin patience: TimeInterval = 0) async -> [Line]? {
            prepare()
            let began = Date()
            while !isReady, Date().timeIntervalSince(began) < patience, !Task.isCancelled { try? await Task.sleep(nanoseconds: 50_000_000) }
            guard isReady else {
                log("Auto describe: the text reader isn't ready yet, so any writing was left out.")
                return nil
            }
            do {
                return try await TimeLimit.wait(seconds: limit) { [recognize] in recognize(picture) }
            } catch is TimeLimit.Passed {
                log(String(format: "Auto describe: reading the writing took more than %.1f seconds, so it was left out.", limit))
            } catch {}
            return nil
        }
    }

    /// A word on white, to get the recognition ready with.
    static func sample() -> CGImage? {
        guard let context = CGContext(data: nil, width: 240, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 240, height: 80))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 36, nil)
        let word = NSAttributedString(string: "Ready", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 40, y: 26)
        CTLineDraw(CTLineCreateWithAttributedString(word), context)
        return context.makeImage()
    }

    @Sendable static func recognize(_ picture: CGImage) -> [Line] {
        let request = TextRecognition.request()
        try? VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
        return (request.results ?? []).compactMap { found in
            guard let best = found.topCandidates(1).first else { return nil }
            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Line(text: text, height: found.boundingBox.height * Double(picture.height),
                        letterWidth: found.boundingBox.width * Double(picture.width) / Double(text.count), confidence: Double(best.confidence))
        }
    }
}
