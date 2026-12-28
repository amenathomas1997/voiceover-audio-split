// PictureWords.swift — the writing in a picture that is described automatically
// (AutoDescribe.swift). The model on this Mac doesn't read letters it can't make out: it
// makes them up. A record's label in Photos' grid, really "Magic, Revolution, Boom!,
// Unbelievable", came out as "Refrin" and "Boute de Valeride", and telling the model not
// to guess, or that the writing is too small to read, changed nothing (28 December 2026).
// So the model only says what it sees and whether there is writing (OnDeviceAI.look), and
// what the writing says comes from macOS' text recognition, which reads the letters
// themselves, and only from letters large enough for it to be right.

import CoreGraphics
import Foundation
import Vision

enum PictureWords {
    /// One line of writing as recognized, in the picture's own pixels.
    struct Line: Equatable, Sendable {
        var text: String
        var height: Double
        /// The line's width shared out among its letters. A short line's box is often too
        /// high for its letters; this isn't.
        var letterWidth: Double

        /// Whether it can be believed. Measured with letters and lists at the size of Photos'
        /// grid: from here up every line was right; below, "Riverside" became "Hoverside".
        var isClear: Bool { height >= 9 && letterWidth >= 4 && text.contains { $0.isLetter || $0.isNumber } }
    }

    /// The longest that is read out of itself. For more there is the key that describes a
    /// picture in full.
    static let most = 200

    /// What is said about a picture: what it shows, then its writing. Writing is only
    /// spoken of when the model saw some too: recognition finds letters in fences and
    /// leaves now and then.
    static func said(scene: String, hasWriting: Bool, lines: [Line]) -> String {
        guard hasWriting, !lines.isEmpty else { return scene }
        let clear = lines.filter(\.isClear).map(\.text)
        guard !clear.isEmpty else { return PictureActions.announcement(scene, then: String(localized: "There is writing in it that is too small to read.")) }
        var text = "", taken = 0
        for line in clear {
            // The first line in any case, cut if need be.
            guard text.isEmpty || text.count + line.count < most else { break }
            if !text.isEmpty { text += text.last.map { ".,:;!?".contains($0) } == true ? " " : ", " }
            text += line.prefix(most)
            taken += 1
        }
        while let last = text.last, ".,:; ".contains(last) { text.removeLast() }
        return PictureActions.announcement(scene, then: taken < lines.count ? String(localized: "It says: \(text), and more.") : String(localized: "It says: \(text)."))
    }

    /// The writing in `picture`, or nothing when that takes longer than `limit`: the first
    /// time after macOS has put it away, recognition can take many seconds to get ready,
    /// and the description is worth more than the wait. It is ready for the next picture.
    static func read(_ picture: CGImage, within limit: TimeInterval = 2) async -> [Line] {
        do {
            return try await TimeLimit.wait(seconds: limit) { recognize(picture) }
        } catch is TimeLimit.Passed {
            log("Auto describe: reading the writing took more than \(Int(limit)) seconds, so it was left out.")
        } catch {}
        return []
    }

    static func recognize(_ picture: CGImage) -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
        return (request.results ?? []).compactMap { found in
            guard let best = found.topCandidates(1).first else { return nil }
            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Line(text: text, height: found.boundingBox.height * Double(picture.height),
                        letterWidth: found.boundingBox.width * Double(picture.width) / Double(text.count))
        }
    }
}
