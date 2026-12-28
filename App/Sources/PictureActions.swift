// PictureActions.swift — what can be done with the picture under the VoiceOver cursor,
// said after its automatic description (AutoDescribe.swift): press it, open its shortcut
// menu, the actions its app offers for it (Favorite, Delete), and this app's own key for a
// longer description that can be asked about. Only what that picture really has is named.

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

    /// What is said after the description: a short sentence for each thing that can be
    /// done. `describeKey` is this app's key for describing in more detail, if it has one.
    static func sentences(for offer: Offer, describeKey: String?) -> String {
        var said: [String] = []
        if offer.canPress { said.append(String(localized: "VO Space presses it.")) }
        if offer.hasMenu { said.append(String(localized: "VO Shift M opens its menu.")) }
        if !offer.own.isEmpty {
            let names = offer.own.joined(separator: ", ")
            said.append(offer.more
                ? String(localized: "VO Command Space has actions: \(names), and more.")
                : String(localized: "VO Command Space has actions: \(names)."))
        }
        if let describeKey {
            said.append(String(localized: "\(describeKey) describes it in more detail, and you can ask about it."))
        }
        return said.joined(separator: " ")
    }

    /// The key for Describe Image as it is spoken, or nil when the user gave it none.
    static var describeKey: String? {
        KeyMap.key(for: .describeImage).map { "\(Preferences.shared.modifier.title) \($0.name)" }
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
