// PictureActions.swift — what can be done with the picture under the VoiceOver cursor,
// said after its automatic description (AutoDescribe.swift): press it, open its shortcut
// menu, and the actions its app offers for it (Favorite, Delete). Only what that picture
// really has is named, in a few words, and not again for every photo of an album.

import AppKit

enum PictureActions {
    /// What a control offers, from the names macOS gives for its actions.
    struct Offer: Equatable {
        var canPress = false
        var hasMenu = false
        /// The app's own actions, as VoiceOver's Actions menu lists them.
        var own: [String] = []
        /// More of them than are named here.
        var more = false

        /// At most this many of the app's own actions are read out: a message in Messages
        /// has more than ten, and the Actions menu has them all.
        static let mostNamed = 4

        /// `names` are of the picture first, then of what it is in (a link around it, the
        /// cell it stands in): each action counts once.
        init(names: [String] = []) {
            for name in names {
                switch name {
                case kAXPressAction: canPress = true
                case kAXShowMenuAction: hasMenu = true
                default:
                    guard let own = Self.ownName(name), !self.own.contains(own) else { continue }
                    if self.own.count < Self.mostNamed { self.own.append(own) } else { more = true }
                }
            }
        }

        /// The name in what macOS gives for an app's own action: "Name:Favorite", and on
        /// lines after it the target and the selector. Nil for macOS' own ("AXRaise").
        static func ownName(_ name: String) -> String? {
            let mark = "Name:"
            guard name.hasPrefix(mark) else { return nil }
            let first = name.dropFirst(mark.count).prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
            return first.isEmpty ? nil : String(first.prefix(40))
        }
    }

    /// What is said after the description: the names of the things that can be done, and
    /// nothing else. In 1.4.10 each came with the key for it, and this app's own key for a
    /// longer description after that, a dozen seconds of speech on every photo: it drowned
    /// out the description it stood behind.
    static func sentence(for offer: Offer) -> String {
        var names: [String] = []
        if offer.canPress { names.append(String(localized: "press", comment: "One of the things that can be done with a picture, in a list after \"Actions:\"")) }
        if offer.hasMenu { names.append(String(localized: "menu", comment: "One of the things that can be done with a picture, in a list after \"Actions:\": open its shortcut menu")) }
        names += offer.own
        guard !names.isEmpty else { return "" }
        let list = names.joined(separator: ", ")
        return offer.more ? String(localized: "Actions: \(list), and more.") : String(localized: "Actions: \(list).")
    }

    /// Which actions were said, and when. Every photo of an album offers the same ones, so
    /// they are said with the first and not again for a while; a picture that offers
    /// something else (a video that can be played) has its own said.
    struct Said {
        static let againAfter: TimeInterval = 600
        private var last: [String: Date] = [:]

        /// `sentence` if it is due, otherwise nothing.
        mutating func due(_ sentence: String, now: Date = Date()) -> String {
            guard !sentence.isEmpty else { return "" }
            last = last.filter { now.timeIntervalSince($0.value) < Self.againAfter }
            guard last[sentence] == nil else { return "" }
            last[sentence] = now
            return sentence
        }
    }

    /// The description, then the actions: one announcement, since a second would cut the
    /// first one off.
    static func announcement(_ description: String, then actions: String) -> String {
        guard !actions.isEmpty else { return description }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let ended = text.last.map { ".!?…。！？".contains($0) || ($0 == "\"" || $0 == "”" || $0 == "»" || $0 == "“") } ?? true
        return text + (ended ? " " : ". ") + actions
    }
}
