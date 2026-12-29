// DocReader.swift — a large-print reading window, like SuperNova's Doc Reader:
// text is shown in big, high-contrast type and read aloud, with the word being
// spoken highlighted. Step by sentence or paragraph; open text, Word, RTF, HTML
// and PDF files, or read the clipboard.

import AVFoundation
import NaturalLanguage
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    /// The yellow of the reading themes, always the same. The Mac's own turns brown with
    /// Increase Contrast on, for white backgrounds: on black that was 4 to 1, where this
    /// has nearly 14.
    static let readingYellow = Color(red: 1, green: 0.8, blue: 0)
}

/// Where the lines of a paragraph in the Doc Reader are, and how far apart.
enum ReaderLines {
    /// From the top of one line to the top of the next, at `percent` of the text's size.
    /// Never closer together than the letters are tall.
    static func pitch(size: CGFloat, percent: Int) -> CGFloat { max(natural(size), size * CGFloat(percent) / 100) }

    static func natural(_ size: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size)
        return font.ascender - font.descender + font.leading
    }

    /// Between two paragraphs: one and a half times what is between two lines.
    static func paragraphGap(size: CGFloat, percent: Int) -> CGFloat {
        1.5 * pitch(size: size, percent: percent) - natural(size)
    }

    /// Where each line of `text` begins, when it is `width` wide.
    static func starts(of text: String, size: CGFloat, width: CGFloat) -> [Int] {
        let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size)]))
        let length = (text as NSString).length
        var starts: [Int] = [], at = 0
        while at < length {
            starts.append(at)
            at += max(1, CTTypesetterSuggestLineBreak(setter, at, Double(max(width, size))))
        }
        return starts.isEmpty ? [0] : starts
    }

    /// How far down in a paragraph the window should begin, so that the line at `y` and the
    /// next are seen; nil when they are already. `top` is where it began last, nil for a
    /// paragraph it has not been at. It used to go to the middle of the paragraph at each
    /// word: of one taller than the window, the beginning and the end were never shown
    /// while they were read, and scrolling by hand was undone a word later.
    static func top(for y: CGFloat, line: CGFloat, height: CGFloat, view: CGFloat, from top: CGFloat?) -> CGFloat? {
        let last = max(0, height - view)
        if let top, y >= top, y + 2 * line <= top + view || top >= last { return nil }
        return min(max(0, y - view / 4), last)
    }
}

extension ReadingTheme {
    var foreground: Color {
        switch self {
        case .blackOnWhite, .blackOnYellow: .black
        case .whiteOnBlack: .white
        case .yellowOnBlack: .readingYellow
        }
    }

    var background: Color {
        switch self {
        case .blackOnWhite: .white
        case .whiteOnBlack, .yellowOnBlack: .black
        case .blackOnYellow: .readingYellow
        }
    }

    /// Highlight for the word being spoken: the reverse of the text colors.
    var highlightForeground: Color { background }
    var highlightBackground: Color { foreground }
}

/// Splits text into paragraphs and sentences, as UTF-16 ranges of the whole text.
struct TextLayout {
    let paragraphs: [NSRange]
    let sentences: [NSRange]

    init(_ text: String) {
        let ns = text as NSString
        var paragraphs: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { value, range, _, _ in
            if let value, !value.trimmingCharacters(in: .whitespaces).isEmpty { paragraphs.append(range) }
        }
        self.paragraphs = paragraphs
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        sentences = tokenizer.tokens(for: text.startIndex..<text.endIndex).map { NSRange($0, in: text) }
    }

    /// The start of the range after (or before) the one containing `offset`.
    static func step(_ ranges: [NSRange], from offset: Int, by delta: Int) -> Int? {
        guard !ranges.isEmpty else { return nil }
        let current = ranges.lastIndex { $0.location <= offset } ?? 0
        let target = current + delta
        guard ranges.indices.contains(target) else { return nil }
        return ranges[target].location
    }
}

final class DocReaderModel: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    /// The language a document is written in, when that is clear and it is not the
    /// system's own: "fr" for a French document on an English Mac. Nil leaves the voice
    /// the user chose for their own language alone.
    static func otherLanguage(of text: String, system: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        guard let found = recognizer.dominantLanguage,
              (recognizer.languageHypotheses(withMaximum: 1)[found] ?? 0) >= 0.8 else { return nil }
        let code = found.rawValue
        let own = system.split(separator: "-").first.map(String.init) ?? system
        return code.split(separator: "-").first.map(String.init) == own ? nil : code
    }

    static let shared = DocReaderModel()

    @Published private(set) var text = ""
    @Published private(set) var layout = TextLayout("")
    /// The word being spoken, in the whole text.
    @Published private(set) var highlight: NSRange?
    @Published private(set) var speaking = false
    @Published private(set) var paused = false
    /// The text's language, when it is another than the Mac's own: for the voice that reads
    /// it, and marked in the text, so that VoiceOver reads it with one of that language too.
    @Published private(set) var language: String?
    /// True while a file, or a long text, is being read off the main thread.
    @Published private(set) var loading = false

    /// Counts loads, so one overtaken by a newer one is dropped.
    private var generation = 0
    /// Texts longer than this (in bytes) are split into paragraphs and sentences off the
    /// main thread. A book takes seconds, and the menu, the shortcuts' answers and every
    /// window would wait for it.
    static let quickLength = 60_000

    private let synthesizer = AVSpeechSynthesizer()
    /// Where the current utterance starts in the whole text.
    private var utteranceStart = 0
    /// Where reading would continue from.
    private var position = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Shows `newText`. A short text is there when this returns; a long one is laid out
    /// off the main thread first. `done` is called on the main thread once it shows.
    /// How many loads ended after a newer one had begun, and were dropped. A test waits
    /// on this, not on a fixed time.
    private(set) var droppedLoads = 0

    func load(_ newText: String, then done: (() -> Void)? = nil) {
        stop()
        generation += 1
        guard newText.utf8.count > Self.quickLength else {
            loading = false
            show(newText, TextLayout(newText))
            done?()
            return
        }
        let mine = generation
        loading = true
        let notice = StillWorking(String(localized: "Still opening…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let layout = TextLayout(newText)
            DispatchQueue.main.async {
                notice.done()
                guard mine == self.generation else {
                    self.droppedLoads += 1
                    return
                }
                self.loading = false
                self.show(newText, layout)
                done?()
            }
        }
    }

    private func show(_ newText: String, _ newLayout: TextLayout) {
        text = newText
        layout = newLayout
        position = 0
        highlight = nil
        language = Self.otherLanguage(of: newText, system: Locale.preferredLanguages.first ?? "en")
    }

    func loadClipboard() {
        Clipboard.take { [self] taken in
            guard case .text(let string) = taken else {
                return Announcer.say(taken == .secret ? Clipboard.secretNotice : String(localized: "The clipboard has no text"))
            }
            load(string) { [self] in
                Announcer.say(String(localized: "Clipboard loaded. \(layout.paragraphs.count) paragraphs."))
            }
        }
    }

    /// Reads a text, Word, RTF, HTML or PDF file chosen by the user. The file is read and
    /// laid out off the main thread: a long PDF or Word file took seconds, during which
    /// the whole app stood still.
    func open(_ url: URL) {
        stop()
        generation += 1
        let mine = generation
        loading = true
        let notice = StillWorking(String(localized: "Still opening…"))
        let accessing = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async {
            let locked = PDFPages.isLocked(url)
            let loaded = locked ? nil : Self.text(of: url)
            let hasScans = !locked && Self.hasScannedPages(url)
            if accessing { url.stopAccessingSecurityScopedResource() }
            let usable = loaded.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            let layout = usable.map { TextLayout($0) }
            DispatchQueue.main.async {
                notice.done()
                guard mine == self.generation else { return }
                self.loading = false
                guard !locked else { return Announcer.say(PDFPages.lockedMessage) }
                guard let usable, let layout else {
                    return Announcer.say(String(localized: "No text found in \(url.lastPathComponent). For scanned pages, use Scan and Read."))
                }
                self.show(usable, layout)
                let loadedText = String(localized: "\(url.deletingPathExtension().lastPathComponent) loaded. \(layout.paragraphs.count) paragraphs.")
                // A stamp or a footer on each page of a scan is text too, and "loaded" was all that was said.
                Announcer.say(hasScans ? loadedText + " " + String(localized: "Some pages may be pictures of text, which is not in it. For those, use Scan and Read.") : loadedText)
            }
        }
    }

    /// Whether a PDF has pages whose text is likely in a picture.
    static func hasScannedPages(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "pdf", let pdf = PDFDocument(url: url) else { return false }
        return (0..<pdf.pageCount).contains { index in
            guard let page = pdf.page(at: index), PDFPages.isLikelyScan(page) else { return false }
            // An empty page at the end of a document is not worth a word, nor one with a drawing.
            return PDFPages.isCovered(by: PDFPages.pictures(on: page), page: page.bounds(for: .mediaBox).size)
        }
    }

    /// The text of a file, by its kind. Each kind is read as what its name says it is:
    /// left to guess, the system reads web pages with WebKit, which fetches the pictures
    /// and styles they link to from the internet (telling those sites the page was opened)
    /// and can stall the window while it waits for them.
    static func text(of url: URL) -> String? {
        MainThreadRule.check("reading a document")
        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)
        if ext == "pdf" { return PDFDocument(url: url)?.string }
        if ["html", "htm", "xhtml"].contains(ext) || type?.conforms(to: .html) == true {
            return (try? Data(contentsOf: url)).flatMap(HTMLText.text(from:))
        }
        let kind: NSAttributedString.DocumentType? = switch ext {
        case "rtf": .rtf
        case "docx": .officeOpenXML
        case "doc": .docFormat
        default: nil
        }
        if let kind {
            return try? NSAttributedString(url: url, options: [.documentType: kind], documentAttributes: nil).string
        }
        var encoding = String.Encoding.utf8
        if let plain = try? String(contentsOf: url, usedEncoding: &encoding) { return plain }
        return try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.plain], documentAttributes: nil).string
    }

    // MARK: Speaking

    func togglePlay() {
        if speaking && !paused {
            synthesizer.pauseSpeaking(at: .word)
            paused = true
        } else if paused {
            synthesizer.continueSpeaking()
            paused = false
        } else {
            play(from: position)
        }
    }

    func play(from offset: Int) {
        let ns = text as NSString
        guard offset < ns.length else { return }
        synthesizer.stopSpeaking(at: .immediate)
        utteranceStart = offset
        position = offset
        let utterance = Announcer.utterance(ns.substring(from: offset)) // Under the volume limit.
        // A document in another language is read by a voice for that language, not by
        // the system's voice with the wrong pronunciation.
        if let language,
           let voice = AVSpeechSynthesisVoice(language: language) {
            utterance.voice = voice
        }
        let rate = Float(Preferences.shared.readerRate)
        utterance.rate = AVSpeechUtteranceMinimumSpeechRate
            + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * rate
        speaking = true
        paused = false
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speaking = false
        paused = false
    }

    func step(sentences delta: Int) { jump(TextLayout.step(layout.sentences, from: position, by: delta)) }
    func step(paragraphs delta: Int) { jump(TextLayout.step(layout.paragraphs, from: position, by: delta)) }

    /// The sentence at a place, to say and to mark when Next or Previous lands on it.
    func sentence(at offset: Int) -> NSRange {
        layout.sentences.first { NSLocationInRange(offset, $0) } ?? NSRange(location: offset, length: 0)
    }

    private func jump(_ offset: Int?) {
        guard let offset else { return Announcer.say(String(localized: "No more")) }
        position = offset
        if speaking && !paused { return play(from: offset) }
        // Paused: Read goes on from the new place, not from where it was paused.
        if paused { stop() }
        // Said and marked: the place moved without a word or a sign, so there was no
        // telling that the button had worked, nor where Read would begin.
        let landed = sentence(at: offset)
        highlight = landed
        let words = (text as NSString).substring(with: landed).trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { Announcer.say(words) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                           utterance: AVSpeechUtterance) {
        let word = NSRange(location: utteranceStart + range.location, length: range.length)
        DispatchQueue.main.async {
            self.highlight = word
            self.position = word.location
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.speaking = false
            self.position = 0
        }
    }
}

struct DocReaderView: View {
    @ObservedObject var model = DocReaderModel.shared
    @ObservedObject var preferences = Preferences.shared
    @State private var choosingFile = false
    /// The paragraph shown last, its lines, and how far down in it the window began.
    @State private var following: (index: Int, starts: [Int], width: CGFloat, size: CGFloat, top: CGFloat)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var size: CGFloat { CGFloat(preferences.readerFontSize) }
    private var pitch: CGFloat { ReaderLines.pitch(size: size, percent: preferences.readerLinePercent) }
    private static let margin: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            controls.padding(10)
            GeometryReader { space in
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: ReaderLines.paragraphGap(size: size, percent: preferences.readerLinePercent)) {
                        if model.loading {
                            Text(String(localized: "Opening…"))
                                .font(.system(size: CGFloat(preferences.readerFontSize)))
                        } else if model.text.isEmpty {
                            Text(String(localized: "Paste text from the clipboard or open a file to start reading."))
                                .font(.system(size: CGFloat(preferences.readerFontSize)))
                        }
                        ForEach(Array(model.layout.paragraphs.enumerated()), id: \.offset) { index, range in
                            Text(paragraph(range))
                                .font(.system(size: CGFloat(preferences.readerFontSize)))
                                .lineSpacing(pitch - ReaderLines.natural(size))
                                // About eighty letters a line at most: the eye finds the next one.
                                .frame(maxWidth: size * 40, alignment: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(Self.margin)
                }
                .onChange(of: model.highlight) { _, highlight in
                    if let highlight { follow(highlight.location, in: space.size, scroll) }
                }
                // Another text has other lines, and begins at its beginning.
                .onChange(of: model.text) {
                    following = nil
                    scroll.scrollTo(0, anchor: .top)
                }
            }
            }
            .foregroundStyle(preferences.readingTheme.foreground)
            .background(preferences.readingTheme.background)
        }
        .frame(minWidth: 640, minHeight: 520)
        .fileImporter(isPresented: $choosingFile,
                      allowedContentTypes: [.plainText, .rtf, .pdf, .html, UTType(filenameExtension: "docx") ?? .data]) {
            if case .success(let url) = $0 { model.open(url) }
        }
        // Closing the window stops the reading, as in every other window with something
        // running. It used to go on to the end of the document over VoiceOver, with no
        // key or menu item to stop it short of opening Doc Reader again.
        .onDisappear { model.stop() }
    }

    /// Keeps the line being read in the window, and what follows it.
    private func follow(_ offset: Int, in view: CGSize, _ scroll: ScrollViewProxy) {
        guard let index = model.layout.paragraphs.lastIndex(where: { $0.location <= offset }) else { return }
        let paragraph = model.layout.paragraphs[index]
        let width = min(view.width - 2 * Self.margin, size * 40)
        var starts = following?.starts ?? [], top = following?.top
        if following?.index != index || following?.width != width || following?.size != size {
            starts = ReaderLines.starts(of: (model.text as NSString).substring(with: paragraph), size: size, width: width)
            top = nil
        }
        let line = starts.lastIndex { $0 <= offset - paragraph.location } ?? 0
        let height = CGFloat(starts.count) * pitch
        guard let new = ReaderLines.top(for: CGFloat(line) * pitch, line: pitch, height: height, view: view.height, from: top) else { return }
        following = (index, starts, width, size, new)
        // The point this far down in the paragraph goes to the point this far down in the window.
        let anchor = height > view.height ? UnitPoint(x: 0.5, y: new / (height - view.height)) : .center
        if reduceMotion { scroll.scrollTo(index, anchor: anchor) } else { withAnimation { scroll.scrollTo(index, anchor: anchor) } }
    }

    /// As many rows as the names need. (In one row the ten controls need about 1100 points
    /// in English; in a narrower window their names were cut to a few letters. Two fixed
    /// rows were enough in English only: in French and German each row was wider than the
    /// window at its smallest, and was cut off at both edges.) The reading controls stay
    /// together and so do the others, as long as each group has room in a row of its own.
    private var controls: some View {
        WrappingRow {
            WrappingRow { readingControls }
            WrappingRow { fileControls }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var readingControls: some View {
        Group {
            Button(model.speaking && !model.paused ? String(localized: "Pause") : String(localized: "Read")) { model.togglePlay() }
                .keyboardShortcut(.return, modifiers: .command)
            Button(String(localized: "Previous Sentence")) { model.step(sentences: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button(String(localized: "Next Sentence")) { model.step(sentences: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button(String(localized: "Previous Paragraph")) { model.step(paragraphs: -1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(String(localized: "Next Paragraph")) { model.step(paragraphs: 1) }
                .keyboardShortcut(.downArrow, modifiers: .command)
        }
        .fixedSize()
    }

    private var fileControls: some View {
        Group {
            Button(String(localized: "Paste Clipboard")) { model.loadClipboard() }
                .fixedSize()
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Button(String(localized: "Open File…")) { choosingFile = true }
                .keyboardShortcut("o", modifiers: .command)
                .fixedSize()
            Menu(String(localized: "Save")) {
                Button(String(localized: "Save as Text…")) { TextExport.save(model.text, as: .text, name: String(localized: "Document")) }
                Button(String(localized: "Save as Word…")) { TextExport.save(model.text, as: .word, name: String(localized: "Document")) }
            }
            // As wide as its name: at 80 points French read "Enreg…" and Spanish "Guar…".
            .fixedSize()
            .disabled(model.text.isEmpty)
            Menu(String(localized: "Display")) {
                Picker(String(localized: "Colors"), selection: $preferences.readingTheme) {
                    ForEach(ReadingTheme.allCases) { Text($0.title).tag($0) }
                }
                Stepper(String(localized: "Text size: \(preferences.readerFontSize)"), value: $preferences.readerFontSize, in: 14...96, step: 4)
                // A share of the text's size. As a number of points, what was right for small
                // letters was too tight for large ones.
                Picker(String(localized: "Line spacing"), selection: $preferences.readerLinePercent) {
                    ForEach(Preferences.linePercents, id: \.self) { percent in
                        Text((Double(percent) / 100).formatted()).tag(percent)
                    }
                }
            }
            .fixedSize()
            NamedSlider(name: String(localized: "Reading speed"), value: $preferences.readerRate, range: 0.1...0.9)
        }
    }

    /// One paragraph, with the word being spoken shown in reversed colors.
    private func paragraph(_ range: NSRange) -> AttributedString {
        let string = (model.text as NSString).substring(with: range)
        var attributed = AttributedString(string)
        if let language = model.language { attributed.languageIdentifier = language }
        guard let highlight = model.highlight, highlight.length > 0,
              NSLocationInRange(highlight.location, range) else { return attributed }
        let local = NSRange(location: highlight.location - range.location,
                            length: min(highlight.length, range.length - (highlight.location - range.location)))
        if let stringRange = Range(local, in: string),
           let start = AttributedString.Index(stringRange.lowerBound, within: attributed),
           let end = AttributedString.Index(stringRange.upperBound, within: attributed) {
            attributed[start..<end].foregroundColor = preferences.readingTheme.highlightForeground
            attributed[start..<end].backgroundColor = preferences.readingTheme.highlightBackground
        }
        return attributed
    }
}

/// Saves text as a plain text or Word file, wherever the user chooses.
enum TextExport {
    enum Format { case text, word }

    @MainActor
    static func save(_ text: String, as format: Format, name: String = String(localized: "Scanned text")) {
        guard !text.isEmpty else { return Announcer.say(String(localized: "There's no text to save")) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name + (format == .word ? ".docx" : ".txt")
        panel.allowedContentTypes = [format == .word ? (UTType(filenameExtension: "docx") ?? .data) : .plainText]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            switch format {
            case .text:
                try text.write(to: url, atomically: true, encoding: .utf8)
            case .word:
                let document = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])
                let data = try document.data(from: NSRange(location: 0, length: document.length),
                                             documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
                try data.write(to: url)
            }
            Announcer.say(String(localized: "Saved \(url.lastPathComponent)"))
        } catch {
            Announcer.say(String(localized: "Couldn't save the file"))
        }
    }
}


/// The readable text of a web page, worked out from its markup alone: nothing the page
/// links to is loaded, and no script runs.
enum HTMLText {
    private static let skipped: Set<String> = ["script", "style", "head", "noscript", "template", "svg", "iframe", "object"]
    private static let blocks: Set<String> = [
        "p", "div", "section", "article", "header", "footer", "main", "nav", "aside", "blockquote", "pre",
        "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "dl", "dt", "dd", "table", "tr", "figure", "figcaption", "form", "hr",
    ]

    static func text(from data: Data) -> String? {
        // Decoded here: given the bytes, the parser drops every accented letter of a page
        // that doesn't declare its encoding.
        guard !data.isEmpty, let markup = decode(data),
              let document = try? XMLDocument(xmlString: markup, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever, .nodePreserveWhitespace]),
              let root = document.rootElement() else { return nil }
        var lines: [String] = [""]
        var spaceBefore = false
        func newLine() {
            if lines.last?.isEmpty == false { lines.append("") }
            spaceBefore = false
        }
        func walk(_ node: XMLNode) {
            switch node.kind {
            case .text:
                // Line breaks and indentation in the markup are only spacing.
                let raw = node.stringValue ?? ""
                let words = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !words.isEmpty else {
                    spaceBefore = spaceBefore || !raw.isEmpty
                    return
                }
                let current = lines[lines.count - 1]
                let gap = !current.isEmpty && (spaceBefore || raw.first?.isWhitespace == true)
                lines[lines.count - 1] = current + (gap ? " " : "") + words
                spaceBefore = raw.last?.isWhitespace == true
            case .element:
                let name = (node.name ?? "").lowercased()
                guard !skipped.contains(name) else { return }
                let breaks = name == "br" || blocks.contains(name)
                if breaks { newLine() }
                for child in node.children ?? [] { walk(child) }
                // Table cells are read with a pause between them.
                if name == "td" || name == "th", let last = lines.last, !last.isEmpty, !last.hasSuffix(",") {
                    lines[lines.count - 1] = last + ","
                    spaceBefore = true
                }
                if breaks { newLine() }
            default:
                break
            }
        }
        walk(root)
        let text = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    /// The page as text: UTF-8 if it is, else the encoding it names near the top, else
    /// the usual one for older Western pages.
    static func decode(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        let head = String(decoding: data.prefix(2048), as: UTF8.self).lowercased()
        if let match = head.range(of: #"charset\s*=\s*["']?[a-z0-9_\-]+"#, options: .regularExpression) {
            let name = head[match].drop { $0 != "=" }.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if encoding != kCFStringEncodingInvalidId,
               let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))) {
                return text
            }
        }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }
}
