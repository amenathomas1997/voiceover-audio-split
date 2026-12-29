// AudioHub.swift — one keyboard-friendly place to find and play audio, like
// SuperNova Connect:
//   * Radio: internet radio stations from the free Radio Browser directory
//   * Podcasts: Apple's podcast directory, then each show's episodes
//   * Audiobooks: free public-domain books from LibriVox, chapter by chapter
//   * News: headlines from RSS feeds, read aloud
// No accounts or keys. The hub plays through this app, whose own sound can't be
// captured (that would feed back), so it isn't moved by the split; it does go
// quiet in quiet mode and follows the speech and other-sounds balance. One-ear
// mode, the ear balance and the hearing profile reach it through HubSound.swift.

import AVFoundation
import SwiftUI

enum HubSource: String, CaseIterable, Identifiable {
    case radio, podcasts, audiobooks, news

    var id: String { rawValue }

    var title: String {
        switch self {
        case .radio: String(localized: "Radio")
        case .podcasts: String(localized: "Podcasts")
        case .audiobooks: String(localized: "Audiobooks")
        case .news: String(localized: "News")
        }
    }
}

struct HubItem: Identifiable, Hashable {
    enum Kind: Hashable {
        /// Plays this address.
        case audio(URL)
        /// Opens a feed of episodes or chapters.
        case feed(URL)
        /// A headline: read its summary aloud.
        case headline(String)
    }

    let id = UUID()
    let title: String
    let detail: String
    let kind: Kind
}

// MARK: - RSS

/// A minimal RSS reader: item titles, summaries and audio enclosures.
final class RSSFeed: NSObject, XMLParserDelegate {
    struct Item: Equatable {
        var title = ""
        var summary = ""
        var audio: URL?
    }

    private var items: [Item] = []
    private var current: Item?
    private var text = ""

    static func parse(_ data: Data) -> [Item] {
        let feed = RSSFeed()
        let parser = XMLParser(data: data)
        parser.delegate = feed
        parser.parse()
        return feed.items
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if element == "item" || element == "entry" { current = Item() }
        if element == "enclosure", let url = attributes["url"].flatMap(URL.init(string:)),
           attributes["type"]?.hasPrefix("audio") ?? true {
            current?.audio = url
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element {
        case "title": if current?.title.isEmpty == true { current?.title = value }
        case "description", "summary", "itunes:summary":
            if current?.summary.isEmpty == true { current?.summary = Self.plain(value) }
        case "item", "entry":
            if let current { items.append(current) }
            current = nil
        default: break
        }
    }

    /// Strips HTML tags and entities from a summary. Done by hand: the system HTML
    /// reader is slow and only safe on the main thread, and feeds have hundreds of items.
    static func plain(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else { return html }
        var text = html.replacingOccurrences(of: #"<(br|p|/p|li|div|/div)\b[^>]*>"#, with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
                        "&rsquo;": "\u{2019}", "&lsquo;": "\u{2018}", "&rdquo;": "\u{201D}", "&ldquo;": "\u{201C}",
                        "&mdash;": "\u{2014}", "&ndash;": "\u{2013}", "&hellip;": "\u{2026}"]
        for (entity, character) in entities { text = text.replacingOccurrences(of: entity, with: character) }
        // Numeric entities such as &#8217; and &#x2019;.
        let numeric = try! NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
        for match in numeric.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let digits = Range(match.range(at: 2), in: text),
                  let code = UInt32(text[digits], radix: match.range(at: 1).length > 0 ? 16 : 10),
                  let scalar = Unicode.Scalar(code) else { continue }
            text.replaceSubrange(whole, with: String(Character(scalar)))
        }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Hub

final class AudioHub: ObservableObject {
    static let shared = AudioHub()

    @Published var source = HubSource.radio
    @Published private(set) var results: [HubItem] = []
    @Published private(set) var status = String(localized: "Choose Radio, Podcasts, Audiobooks or News, then search.")
    @Published private(set) var nowPlaying: String?
    @Published private(set) var playing = false
    @Published var volume: Float = 0.8 { didSet { applyVolume() } }

    /// Made when something is first played, not at launch: the hub is set up with the rest
    /// of the app (the Controller hands it the mix), and most people never open it.
    private lazy var player = AVPlayer()
    private var hasPlayer = false
    /// From the mixer: other-sounds balance, and silence in quiet mode.
    private var mixGain: Float = 1

    // MARK: Searching

    /// The search or feed being loaded; a new one replaces it.
    private var loading: Task<Void, Never>?

    func search(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source == .news || !query.isEmpty else { return report(String(localized: "Type something to search for")) }
        report(String(localized: "Searching"))
        loading?.cancel()
        loading = Task { @MainActor in
            do {
                let found = try await find(query, in: source)
                // A newer search or feed replaced this one.
                guard !Task.isCancelled else { return }
                results = found
                report(found.isEmpty ? String(localized: "Nothing found") : String(localized: "\(found.count) results"))
            } catch {
                guard !Task.isCancelled else { return }
                report(String(localized: "Couldn't search. Check your internet connection."))
            }
        }
    }

    func find(_ query: String, in source: HubSource) async throws -> [HubItem] {
        switch source {
        case .radio:
            var url = URLComponents(string: "https://de1.api.radio-browser.info/json/stations/search")!
            url.queryItems = [.init(name: "name", value: query), .init(name: "limit", value: "40"),
                              .init(name: "hidebroken", value: "true"), .init(name: "order", value: "clickcount"),
                              .init(name: "reverse", value: "true")]
            let stations = try await json(url.encodedURL) as? [[String: Any]] ?? []
            return stations.compactMap { station in
                guard let name = station["name"] as? String,
                      let address = (station["url_resolved"] as? String).flatMap(URL.init(string:)) else { return nil }
                let detail = [station["country"] as? String, station["tags"] as? String]
                    .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
                return HubItem(title: name.trimmingCharacters(in: .whitespaces), detail: detail, kind: .audio(address))
            }
        case .podcasts:
            var url = URLComponents(string: "https://itunes.apple.com/search")!
            url.queryItems = [.init(name: "media", value: "podcast"), .init(name: "term", value: query),
                              .init(name: "limit", value: "30")]
            let shows = (try await json(url.encodedURL) as? [String: Any])?["results"] as? [[String: Any]] ?? []
            return shows.compactMap { show in
                guard let name = show["collectionName"] as? String,
                      let feed = (show["feedUrl"] as? String).flatMap(URL.init(string:)) else { return nil }
                return HubItem(title: name, detail: show["artistName"] as? String ?? "", kind: .feed(feed))
            }
        case .audiobooks:
            // LibriVox matches whole titles only; "^" means "title starts with". If no
            // title starts with the words, try them as an author's name instead.
            func books(_ field: String, _ value: String) async -> [[String: Any]] {
                var url = URLComponents(string: "https://librivox.org/api/feed/audiobooks/")!
                url.queryItems = [.init(name: field, value: value), .init(name: "format", value: "json"),
                                  .init(name: "extended", value: "1"), .init(name: "limit", value: "30")]
                return (try? await json(url.encodedURL) as? [String: Any])?["books"] as? [[String: Any]] ?? []
            }
            var found = await books("title", "^" + query)
            if found.isEmpty { found = await books("author", query) }
            return found.compactMap { book in
                guard let title = book["title"] as? String,
                      let feed = (book["url_rss"] as? String).flatMap(URL.init(string:)) else { return nil }
                let authors = (book["authors"] as? [[String: Any]] ?? []).map {
                    "\($0["first_name"] as? String ?? "") \($0["last_name"] as? String ?? "")"
                        .trimmingCharacters(in: .whitespaces)
                }
                return HubItem(title: title, detail: authors.joined(separator: ", "), kind: .feed(feed))
            }
        case .news:
            var headlines: [HubItem] = []
            for address in Preferences.shared.newsFeeds {
                // Web addresses only: a feed list can come from an imported settings file.
                guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
                let items = (try? await data(url)).map(RSSFeed.parse) ?? []
                headlines += items.prefix(15)
                    .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                    .map { HubItem(title: $0.title, detail: url.host() ?? "", kind: .headline($0.summary)) }
            }
            return headlines
        }
    }

    // MARK: Choosing

    func choose(_ item: HubItem) {
        switch item.kind {
        case .audio(let url): play(url, title: item.title)
        // In the window's status line as well as spoken: it was only spoken.
        case .headline(let summary): report(item.title + ". " + summary)
        case .feed(let url):
            report(String(localized: "Opening \(item.title)"))
            loading?.cancel()
            loading = Task { @MainActor in
                let feed = try? await data(url)
                // A big feed takes a moment to read: not on the main thread.
                let items = await Task.detached { feed.map(RSSFeed.parse) ?? [] }.value
                guard !Task.isCancelled else { return }
                results = items.compactMap { entry in
                    entry.audio.map { HubItem(title: entry.title, detail: item.title, kind: .audio($0)) }
                }
                report(results.isEmpty ? String(localized: "No episodes found") : String(localized: "\(item.title): \(results.count) episodes"))
            }
        }
    }

    // MARK: Playing

    private var itemStatus: NSKeyValueObservation?
    private var endObservers: [NSObjectProtocol] = []
    /// What is loaded, and whether it has played to its end or stopped working: Play then
    /// has to start it again, not only go on. (It said "Playing", and nothing played.)
    enum Ending { case none, finished, failed }
    private(set) var ending = Ending.none
    private var loaded: (url: URL, title: String)?

    private func playFailed(_ item: AVPlayerItem, saying message: String) {
        // One that was replaced meanwhile, or that both signs report.
        guard player.currentItem === item, ending != .failed else { return }
        ending = .failed
        playing = false
        // (Nothing plays, so there is no sound for a hearing setting to miss.)
        soundNote = nil
        // (The window went on showing "Now playing", with its name.)
        nowPlaying = nil
        report(message)
    }

    /// Something to play or pause, or that failed and can be tried again.
    var canPlay: Bool { nowPlaying != nil || ending == .failed }

    private func play(_ url: URL, title: String) {
        let item = AVPlayerItem(url: url)
        // Say when a station or episode can't play, instead of "Playing" and silence,
        // and notice when an episode ends.
        itemStatus = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                self?.playFailed(item, saying: String(localized: "\(title) can't be played right now. Try another one."))
            }
        }
        endObservers.forEach(NotificationCenter.default.removeObserver)
        endObservers = [
            NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                self?.playing = false
                self?.ending = .finished
                Announcer.say(String(localized: "Finished: \(title)"))
            },
            // A station that breaks off in the middle went quiet without a word.
            NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                self?.playFailed(item, saying: String(localized: "\(title) stopped: the connection was lost. Press Play to try again."))
            },
        ]
        ending = .none
        loaded = (url, title)
        hasPlayer = true
        itemNumber += 1
        shaper = nil
        soundState = .untouched
        lookingForTrack = false
        soundNote = nil
        player.replaceCurrentItem(with: item)
        applyVolume()
        shapeIfAsked(item)
        player.play()
        nowPlaying = title
        playing = true
        Tones.play(.status)
        Announcer.say(String(localized: "Playing \(title)"))
    }

    func togglePlay() {
        if !playing, ending == .failed, let loaded { return play(loaded.url, title: loaded.title) }
        guard nowPlaying != nil else { return Announcer.say(String(localized: "Nothing is playing. Open the audio hub to choose something.")) }
        if !playing, ending == .finished {
            ending = .none
            player.seek(to: .zero)
        }
        if playing { player.pause() } else { player.play() }
        playing.toggle()
        // (Whether the sound comes through the shaper can only be seen while it plays.)
        if playing, let shaper, shaper.passes == 0 { watchShaping() }
        Announcer.say(playing ? String(localized: "Playing") : String(localized: "Paused"))
    }

    func stop() {
        if hasPlayer {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        nowPlaying = nil
        playing = false
        itemNumber += 1
        shaper = nil
        soundState = .untouched
        lookingForTrack = false
        soundNote = nil
    }

    func skip(seconds: Double) {
        guard hasPlayer, let item = player.currentItem, item.duration.isNumeric else {
            return Announcer.say(String(localized: "This can't be skipped: it is live, or still loading."))
        }
        if seconds < 0 { ending = .none }
        let target = CMTimeAdd(player.currentTime(), CMTime(seconds: seconds, preferredTimescale: 600))
        player.seek(to: target)
    }

    /// Called by the Controller when the balance, quiet mode or the volume limit changes.
    /// `limit` is the limit's ceiling (1 is full volume), nil while the limit is off.
    func applyMix(othersGain: Float, quiet: Bool, limit: Float? = nil) {
        mixGain = quiet ? 0 : othersGain
        self.limit = limit
        applyVolume()
    }

    /// The volume limit's ceiling, nil while it is off.
    private var limit: Float?

    /// How loud the player is set. The app's own sound never passes through the limiter
    /// (an app can't capture itself without hearing itself twice), so a station played
    /// here came out at up to 0.8 of full volume whatever the limit: with the limit at
    /// 24 decibels down, about 20 decibels louder than anything else. Held at the ceiling,
    /// the hub can never be louder than the limit allows; it errs on the quiet side.
    static func playerVolume(volume: Float, mixGain: Float, limit: Float?) -> Float {
        min(volume * mixGain, limit ?? 1)
    }

    private func applyVolume() {
        if hasPlayer { player.volume = Self.playerVolume(volume: volume, mixGain: mixGain, limit: limit) }
    }

    // MARK: One ear, ear balance, hearing profile

    /// What is asked of the hub's sound now.
    private var sound = HubSoundSettings()
    /// On what is playing, once its sound track was found.
    private var shaper: HubSoundShaper?
    private var soundState = HubSoundState.untouched
    private var lookingForTrack = false
    /// Counts what was played, so a track found for an earlier one is not put on the next.
    private var itemNumber = 0
    /// Shown in the window, and said once, while a setting can't reach what is playing.
    @Published private(set) var soundNote: String?

    /// Called by the Controller with every change of settings. With nothing asked, the
    /// player is left exactly as it was before this existed.
    func applySound(_ settings: HubSoundSettings) {
        guard settings != sound else { return }
        sound = settings
        shaper?.apply(settings)
        if hasPlayer, let item = player.currentItem { shapeIfAsked(item) }
        noteSound()
    }

    private func shapeIfAsked(_ item: AVPlayerItem) {
        guard sound.changesSound, shaper == nil, soundState == .untouched, !lookingForTrack else { return }
        lookingForTrack = true
        lookForTrack(of: item, number: itemNumber, lastTry: false)
    }

    private func lookForTrack(of item: AVPlayerItem, number: Int, lastTry: Bool) {
        Task { @MainActor [weak self] in
            let lookup = await HubSoundShaper.soundTrack(of: item.asset)
            guard let self, number == self.itemNumber else { return }
            switch lookup {
            case .found(let track):
                let shaper = HubSoundShaper()
                shaper.apply(self.sound)
                if let mix = shaper.mix(for: track) {
                    item.audioMix = mix
                    self.shaper = shaper
                    self.soundState = .shaped(channels: 0)
                    self.watchShaping()
                } else {
                    self.soundState = .outOfReach
                }
            case .none:
                self.soundState = .outOfReach
            case .failed:
                // It couldn't be loaded. Most often nothing will play at all, and the
                // player says that itself ("can't be played right now"): a second
                // sentence about hearing settings would be wrong. If the player has it
                // playing after all a little later, the track is looked for once more.
                guard !lastTry else {
                    if item.status == .readyToPlay { self.soundState = .outOfReach }
                    break
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    guard let self, number == self.itemNumber else { return }
                    guard item.status == .readyToPlay else {
                        self.lookingForTrack = false
                        return
                    }
                    self.lookForTrack(of: item, number: number, lastTry: true)
                }
                return
            }
            self.lookingForTrack = false
            self.noteSound()
        }
    }

    /// Counts watches: a newer one ends the one before.
    private var watchNumber = 0

    /// Looks for a minute whether the sound really comes through the shaper: some
    /// streams name a sound track and then play past it. Begun when the shaper is put
    /// on, and again when playing resumes without a pass so far.
    private func watchShaping() {
        guard let shaper else { return }
        watchNumber += 1
        look(at: shaper, item: itemNumber, watch: watchNumber, last: player.currentTime().seconds, after: 2, misses: 0, looksLeft: 12)
    }

    /// One look. The sound is called out of reach after two looks in a row at which the
    /// player had played on without a pass (about ten seconds of playing), and that is
    /// taken back if a pass comes later.
    private func look(at shaper: HubSoundShaper, item: Int, watch: Int, last: Double, after delay: Double, misses: Int, looksLeft: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, item == self.itemNumber, watch == self.watchNumber, self.shaper === shaper else { return }
            let now = self.player.currentTime().seconds
            let verdict = HubSoundShaper.reached(passes: shaper.passes, playing: self.player.timeControlStatus == .playing,
                                                 moved: now - last)
            if verdict == true {
                // (The channels are what the player handed over: only now are they known.)
                self.soundState = .shaped(channels: shaper.channels)
                self.noteSound()
                return
            }
            let misses = verdict == false ? misses + 1 : misses
            if misses == 2, self.soundState != .outOfReach {
                self.soundState = .outOfReach
                self.noteSound()
            }
            guard looksLeft > 1 else { return }
            self.look(at: shaper, item: item, watch: watch, last: now, after: 5, misses: misses, looksLeft: looksLeft - 1)
        }
    }

    private func noteSound() {
        // (What could not be played has no sound for a setting to miss.)
        let failed = hasPlayer && player.currentItem?.status == .failed
        let note = failed ? nil : soundState.note(for: sound)
        guard note != soundNote else { return }
        soundNote = note
        if let note, nowPlaying != nil { Announcer.say(note) }
    }

    // MARK: Network

    /// Plain "http" addresses (common for podcast feeds) are tried over "https", since
    /// macOS only allows secure connections for app data.
    private func data(_ url: URL) async throws -> Data {
        func fetch(_ url: URL) async throws -> Data {
            var request = URLRequest(url: url)
            request.setValue("VoiceOverAudioSplit/1.0 (accessibility app)", forHTTPHeaderField: "User-Agent")
            return try await Net.data(for: request, limit: Net.feedLimit).0
        }
        if url.scheme?.lowercased() == "http", var secure = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            secure.scheme = "https"
            if let https = secure.url { return try await fetch(https) }
        }
        return try await fetch(url)
    }

    private func json(_ url: URL) async throws -> Any {
        try JSONSerialization.jsonObject(with: try await data(url))
    }

    private func report(_ message: String) {
        status = message
        Announcer.say(message)
    }
}

struct AudioHubView: View {
    /// A source's name inside a phrase, as in "Search radio": in small letters, except in
    /// German, where a noun keeps its capital ("Radio durchsuchen", not "radio durchsuchen").
    static func withinAPhrase(_ name: String, language: String = Bundle.main.preferredLocalizations.first ?? "en") -> String {
        language.hasPrefix("de") ? name : name.lowercased()
    }

    @ObservedObject var hub = AudioHub.shared
    @ObservedObject var preferences = Preferences.shared
    @State private var query = ""
    @State private var selection: HubItem.ID?
    @State private var newFeed = ""
    @FocusState private var queryFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(String(localized: "Source"), selection: $hub.source) {
                ForEach(HubSource.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                TextField(hub.source == .news ? String(localized: "Filter headlines (optional)") : String(localized: "Search \(Self.withinAPhrase(hub.source.title))"),
                          text: $query)
                    .focused($queryFocused)
                    .onSubmit { hub.search(query) }
                Button(hub.source == .news ? String(localized: "Get Headlines") : String(localized: "Search")) { hub.search(query) }
                    .keyboardShortcut(.defaultAction)
            }
            Text(hub.status).font(.caption)
            List(hub.results, selection: $selection) { item in
                Text(item.detail.isEmpty ? item.title : "\(item.title), \(item.detail)")
                    .tag(item.id)
            }
            .onKeyPress(.return) {
                openSelection()
                return .handled
            }
            .accessibilityLabel(String(localized: "Results. Press Return to open or play."))
            WrappingRow {
                Button(String(localized: "Open or Play")) { openSelection() }.disabled(selection == nil)
                Button(hub.playing ? String(localized: "Pause") : String(localized: "Play")) { hub.togglePlay() }
                    .disabled(!hub.canPlay)
                Button(String(localized: "Back 30 Seconds")) { hub.skip(seconds: -30) }.disabled(hub.nowPlaying == nil)
                Button(String(localized: "Forward 30 Seconds")) { hub.skip(seconds: 30) }.disabled(hub.nowPlaying == nil)
                Button(String(localized: "Stop")) { hub.stop() }.disabled(hub.nowPlaying == nil)
                NamedSlider(name: String(localized: "Volume"), value: $hub.volume, range: 0...1)
            }
            if let title = hub.nowPlaying { Text(String(localized: "Now playing: \(title)")) }
            if let note = hub.soundNote { Text(note).helpText() }
            if hub.source == .news {
                DisclosureGroup(String(localized: "News feeds")) {
                    ForEach(preferences.newsFeeds, id: \.self) { feed in
                        HStack {
                            Text(feed)
                            Button(String(localized: "Remove")) {
                                preferences.newsFeeds.removeAll { $0 == feed }
                                Announcer.say(String(localized: "Removed"))
                            }
                            .accessibilityLabel(String(localized: "Remove \(feed)"))
                        }
                    }
                    HStack {
                        TextField(String(localized: "Add a feed address (RSS)"), text: $newFeed)
                        Button(String(localized: "Add")) {
                            let added = newFeed.trimmingCharacters(in: .whitespaces)
                            preferences.newsFeeds.append(added)
                            newFeed = ""
                            Announcer.say(String(localized: "Added \(added)"))
                        }
                        .disabled(URL(string: newFeed)?.scheme?.hasPrefix("http") != true)
                    }
                }
            }
        }
        .padding()
        .frame(width: 620, height: 560)
        .onAppear { queryFocused = true }
    }

    private func openSelection() {
        guard let item = hub.results.first(where: { $0.id == selection }) else { return }
        hub.choose(item)
    }
}
