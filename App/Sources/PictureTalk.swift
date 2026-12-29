// PictureTalk.swift — the longer description that comes with a key, and the questions asked
// about it afterwards, with the AI on this Mac. That model makes up writing it can't make
// out (see PictureWords.swift): of a letter too small to read it said that the library is
// open "between nine and ten every day", and asked what a record's label says it gave five
// titles that are not on it. So before it is asked, macOS' text recognition reads the
// picture, and what it finds decides how the question is put (28 December 2026):
//
// - Writing that can be read, as on nearly every button, dialog and window: the model
//   answers freely, as it always did, and is given the words.
// - Writing that can't be read, or none found: it only says what it sees, and the words
//   that can be read are added to it. So it is for every photo, too: beside a title that
//   is read well there can be handwriting that recognition doesn't notice at all.
// - A question whose answer would have to be read there is not put to it at all.
// - A question about anything else on such a picture is answered in a set form, as the
//   description is. (Asked freely with "never say what it says" beside it, "Tell me more"
//   still brought a made-up date, opening hours and a signature; found the same day.)

import AppKit
import os

enum PictureTalk {
    /// What the picture is of.
    enum Kind: Sendable {
        case underCursor, screen, video
        /// Under the cursor too, and a picture by itself: a photo, an image on a web page.
        case photo

        var question: String {
            switch self {
            case .underCursor, .photo: "Describe this picture. It is what the user's VoiceOver cursor is on. Say only what you can clearly see."
            case .screen: "Describe this picture of the user's screen. Say only what you can clearly see."
            case .video: "Describe what is happening in this picture, a frame from a video the user is watching. Don't describe the video player's controls. Say only what you can clearly see."
            }
        }
    }

    /// What a question about a picture asks for.
    enum Asked: Equatable, Sendable {
        /// Something only the writing in it tells.
        case reading
        /// Only for more: "Tell me more", "Describe it in detail".
        case more
        /// Something to be seen: a color, a person, a place.
        case seeing
    }

    /// How a message about a picture is answered.
    enum Way: Equatable, Sendable {
        /// By the model, freely, with these words from the picture.
        case freely(words: String)
        /// By the model, which only says what it sees.
        case look
        /// By the model, which says what it sees of what was asked, and nothing of the writing.
        case withoutWriting
        /// With this, since the model would make it up.
        case say(String)
    }

    /// `lines` is nil when the writing could not be read in time.
    static func way(isDescription: Bool, isPhoto: Bool = false, lines: [PictureWords.Line]?, asked: () async -> Asked) async -> Way {
        if !isPhoto, let lines, PictureWords.isReadable(lines) { return .freely(words: PictureWords.joined(lines, upTo: mostGiven).text) }
        if isDescription { return .look }
        switch await asked() {
        case .more: return .look
        case .seeing: return .withoutWriting
        case .reading: break
        }
        guard let lines else { return .say(notYet) }
        let read = PictureWords.joined(lines, upTo: PictureWords.mostWhenAsked).text
        if !read.isEmpty { return .say(String(localized: "What I can read in it is: \(read). There may be more that is too small or too unclear to read.")) }
        return .say(lines.isEmpty ? String(localized: "I can't find any writing in it that I can read. If there is some, make the picture larger, and describe it again.")
                                  : String(localized: "The writing in it is too small or too unclear to read. Make the picture larger, and describe it again."))
    }

    static var notYet: String { String(localized: "Its writing can't be read yet. Try again in half a minute.") }

    /// As much of a window full of text as the model is given beside the conversation.
    static let mostGiven = 3000

    /// Answers the last message of a conversation about a picture, in the shape Claude.send returns.
    static func send(_ messages: [[String: Any]], about kind: Kind) async throws -> (content: [Any], text: String) {
        guard let last = messages.last, let picture = picture(in: messages) else { return try await OnDeviceAI.send(messages, system: Claude.system) }
        let lines = await writing(in: picture)
        let question = OnDeviceAI.parts(of: [last]).compactMap { part -> String? in
            if case .text(let text) = part { return text }
            return nil
        }.joined(separator: "\n")
        // Not being able to tell counts as yes: a word too few is better than a made-up one.
        let isDescription = Claude.hasImage(last)
        let way = await way(isDescription: isDescription, isPhoto: kind == .photo, lines: lines) { (try? await OnDeviceAI.asked(by: question)) ?? .reading }
        let text: String
        switch way {
        case .freely(let words):
            text = try await OnDeviceAI.respond(parts(of: messages, with: words), instructions: OnDeviceAI.instructions(Claude.system, for: messages))
        case .withoutWriting:
            text = try await OnDeviceAI.seen(in: picture.image, asking: question, after: before(last: messages))
        case .look:
            let request = isDescription ? kind.question
                : before(last: messages) + "The user asks about this picture: \"\(question.prefix(500))\" Answer that from what you can clearly see, without repeating what you have already told them."
            let seen = try await OnDeviceAI.look(at: picture.image, asking: request, inDetail: true)
            let said = PictureWords.said(scene: seen.scene, hasWriting: seen.hasWriting, lines: lines ?? [], upTo: PictureWords.mostWhenAsked)
            text = lines == nil && seen.hasWriting ? PictureActions.announcement(said, then: notYet) : said
        case .say(let words):
            text = words
        }
        return ([["type": "text", "text": text]], text)
    }

    /// What was said about the picture so far, for a question that stands on it: after "Is
    /// there a dog?", "What is it doing?" went to the model without a word of what "it" is.
    static func before(last messages: [[String: Any]]) -> String {
        guard let shown = messages.lastIndex(where: Claude.hasImage), shown < messages.count - 1 else { return "" }
        var said: [String] = []
        for index in (shown + 1)..<(messages.count - 1) {
            let text = OnDeviceAI.parts(of: [messages[index]]).compactMap { part -> String? in
                if case .text(let text) = part { return text }
                return nil
            }.joined(separator: " ")
            guard !text.isEmpty else { continue }
            said.append((messages[index]["role"] as? String == "assistant" ? "You told them: " : "They asked: ") + "\"\(text.prefix(400))\"")
        }
        // (The newest few: "it" is what was spoken of last.)
        return said.isEmpty ? "" : "What was said about this picture before. " + said.suffix(5).joined(separator: " ") + "\n\n"
    }

    /// The conversation as always, with the words from the picture right before the last
    /// message. In a long talk the oldest text is left out first: right after the picture,
    /// the words went before anything else, and the rule about them, at their end, first.
    static func parts(of messages: [[String: Any]], with words: String) -> [OnDeviceAI.Part] {
        var parts = OnDeviceAI.parts(of: messages)
        let last = parts.lastIndex { if case .text = $0 { true } else { false } }
        parts.insert(.text("When you say what is written in the picture, use only these words, read by a text reader: \"\(words)\"."), at: last ?? parts.count)
        return OnDeviceAI.trimmed(parts)
    }

    /// The last picture of a conversation, and its data as the conversation holds it.
    private static func picture(in messages: [[String: Any]]) -> (image: CGImage, data: String)? {
        guard let message = messages.last(where: Claude.hasImage), let blocks = message["content"] as? [[String: Any]],
              let data = blocks.compactMap({ ($0["source"] as? [String: Any])?["data"] as? String }).first else { return nil }
        for part in OnDeviceAI.parts(of: [message]) { if case .image(let image) = part { return (image, data) } }
        return nil
    }

    /// What was read in the last picture: each question about it needs that again. Told by
    /// its data, not its looks: two dialogs can differ by a word and look the same.
    private static let known = OSAllocatedUnfairLock<(data: String, lines: [PictureWords.Line])?>(initialState: nil)

    private static func writing(in picture: (image: CGImage, data: String)) async -> [PictureWords.Line]? {
        if let before = known.withLock({ $0 }), before.data == picture.data { return before.lines }
        // Someone who pressed a key for it waits for the reader, but not for ever.
        guard let lines = await PictureWords.reader.read(picture.image, within: 4, gettingReadyWithin: 4) else { return nil }
        known.withLock { $0 = (picture.data, lines) }
        return lines
    }
}
