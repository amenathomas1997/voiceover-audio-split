// Braille.swift — turns text into Unified English Braille, uncontracted (grade 1)
// or contracted (grade 2), and saves it as a .brf file for embossers and braille
// notetakers, laid out in pages. BRF uses North American Braille ASCII: one
// character per braille cell. Uncontracted braille is translated here; contracted
// braille uses liblouis (App/Vendor/liblouis, LGPL) and its UEB tables, which are
// bundled in Resources/BrailleTables.

import AppKit
import NaturalLanguage
import SwiftUI
import UniformTypeIdentifiers

/// Uncontracted (grade 1) or contracted (grade 2) braille.
enum BrailleGrade: String, CaseIterable, Identifiable {
    case uncontracted, contracted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .uncontracted: String(localized: "Uncontracted (grade 1)")
        case .contracted: String(localized: "Contracted (grade 2)")
        }
    }
}

enum Braille {
    /// Braille ASCII characters in order of their dot pattern (dot 1 = 1, dot 2 = 2 … dot 6 = 32).
    private static let asciiByDots = Array(" a1b'k2l@cif/msp\"e3h9o6r^djg>ntq,*5<-u8v.%[$+x!&;:4\\0z7(_?w]#y)=")

    private static let punctuation: [Character: String] = [
        ".": "4", ",": "1", ";": "2", ":": "3", "!": "6", "?": "8", "'": "'", "\u{2019}": "'", "\u{2018}": "'",
        "-": "-", "\u{2013}": ",-", "\u{2014}": ",-", "(": "\"<", ")": "\">", "[": ".<", "]": ".>", "/": "_/",
        "&": "@&", "@": "@a", "#": "_?", "$": "@s", "%": ".0", "*": "\"9", "+": "\"6", "=": "\"7",
        "\u{201C}": "8", "\u{201D}": "0", "\u{2026}": "444",
        "_": ".-", "<": "@<", ">": "@>", "~": "@9", "^": "@5", "\\": "_*", "|": "_\\", "{": "_<", "}": "_>", "`": "@*",
    ]

    /// Braille ASCII for cells named by their dots, as braille books name them: 45, 34.
    private static func cells(_ dots: Int...) -> String {
        String(dots.map { number -> Character in
            let pattern = String(number).compactMap(\.wholeNumberValue).reduce(0) { $0 | (1 << ($1 - 1)) }
            return asciiByDots[pattern]
        })
    }

    /// The sign written before a letter for each accent (Rules of Unified English Braille,
    /// 4.2), by combining mark. The bundled liblouis tables write the same.
    private static let accentSigns: [Unicode.Scalar: String] = [
        "\u{0301}": cells(45, 34), // acute
        "\u{0300}": cells(45, 16), // grave
        "\u{0302}": cells(45, 146), // circumflex
        "\u{0308}": cells(45, 25), // diaeresis, umlaut
        "\u{0303}": cells(45, 12456), // tilde
        "\u{0327}": cells(45, 12346), // cedilla
        "\u{030A}": cells(45, 1246), // ring
        "\u{030C}": cells(45, 346), // caron
        "\u{0304}": cells(4, 36), // macron
        "\u{0306}": cells(4, 346), // breve
    ]
    /// Letters that are not a plain letter with marks: their whole braille, small.
    private static let otherLetters: [Character: String] = ["ø": cells(4, 16, 135), "ß": cells(46, 2346)]

    /// A letter with accents as its signs and its plain small letter: "é" is the acute
    /// sign and "e". `whole` is false when one of its accents has no sign here; that
    /// accent is left off, and `unsupported` counts the letter. Nil for any other character.
    /// (Accents used to be folded away before translating and before counting: "año" was
    /// embossed as "ano", and the save said nothing was left out.)
    static func accented(_ character: Character) -> (braille: String, whole: Bool)? {
        if let other = otherLetters[Character(character.lowercased())] { return (other, true) }
        let scalars = Array(String(character).decomposedStringWithCanonicalMapping.unicodeScalars)
        guard scalars.count >= 2, let first = scalars.first, first.isASCII, first.properties.isAlphabetic else { return nil }
        let marks = scalars.dropFirst()
        let signs = marks.compactMap { accentSigns[$0] }
        return (signs.joined() + String(first).lowercased(), signs.count == marks.count)
    }

    /// Characters that have no braille here, such as letters from other alphabets.
    static func unsupported(in text: String, grade: BrailleGrade = .uncontracted) -> Int {
        if grade == .contracted, let count = Louis.unsupported(in: text) { return count }
        return text.filter { character in
            if let letter = accented(character) { return !letter.whole }
            return !(character.isASCII && (character.isLetter || character.isNumber)) && !character.isWhitespace
                && punctuation[character] == nil && character != "\""
        }.count
    }

    /// For the tests: the same text by the bundled table for uncontracted braille, to
    /// check the translation made here against.
    static func byTable(uncontracted text: String) -> String? { Louis.translate(text, contracted: false) }

    /// A sentence for text that is not English while contracted braille is chosen: the
    /// contractions are English ones, and were applied to any language without a word.
    /// Nil for English, for uncontracted braille, and for text too short to tell.
    static func languageNote(for text: String, grade: BrailleGrade) -> String? {
        guard grade == .contracted, text.filter(\.isLetter).count >= 40 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        guard let language = recognizer.dominantLanguage, language != .english, language != .undetermined,
              (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.8 else { return nil }
        return String(localized: "This text doesn't look like English. Contracted braille here follows English rules: for another language, choose uncontracted.")
    }

    /// Whether contracted braille is available (the bundled tables were found).
    static var canContract: Bool { Louis.isAvailable }

    /// One line of text in Braille ASCII, uncontracted or contracted UEB.
    /// Contracted braille falls back to uncontracted if liblouis can't translate it.
    static func translate(_ text: String, grade: BrailleGrade = .uncontracted) -> String {
        if grade == .contracted, let braille = Louis.translate(text) { return braille }
        var output = ""
        // Tabs and other spaces separate words too.
        let words = text.map { $0.isWhitespace ? " " : $0 }.split(separator: " ", omittingEmptySubsequences: false)
        for (index, word) in words.enumerated() {
            if index > 0 { output += " " }
            output += translate(word: String(word))
        }
        return output
    }

    private static func translate(word: String) -> String {
        var output = ""
        var inNumber = false
        let characters = Array(word)
        // Two or more capitals in a row take one sign for the run (,,); a lone capital takes
        // its own (,). Decided run by run, not for the word as a whole: with one sign at the
        // front of "A4B", the capital sign that ends the number was dropped and it read as
        // A42, and "SELF-CONTROL" lost its capitals after the hyphen.
        var runStarts = Set<Int>(), inRun = Set<Int>()
        var index = 0
        while index < characters.count {
            guard characters[index].isLetter, characters[index].isUppercase else { index += 1; continue }
            var end = index
            while end < characters.count, characters[end].isLetter, characters[end].isUppercase { end += 1 }
            // A run that runs into small letters ("DONALDson") is signed letter by letter.
            if end - index >= 2, end == characters.count || !characters[end].isLetter {
                runStarts.insert(index)
                inRun.formUnion(index..<end)
            }
            index = end
        }
        for (i, character) in characters.enumerated() {
            if let digit = character.wholeNumberValue, character.isASCII {
                if !inNumber { output += "#" }
                inNumber = true
                output += String("jabcdefghi"[String.Index(utf16Offset: digit, in: "jabcdefghi")])
                continue
            }
            let nextIsDigit = i + 1 < characters.count && characters[i + 1].isNumber
            if inNumber && (character == "." || character == ",") && nextIsDigit {
                output += character == "." ? "4" : "1"
                continue
            }
            if character.isLetter, character.isASCII {
                // After a number, letters a to j would read as digits: end the number first.
                // (A capital sign ends the number by itself.)
                if inNumber && character.isLowercase && "abcdefghij".contains(character) { output += ";" }
                inNumber = false
                if runStarts.contains(i) { output += ",," } else if character.isUppercase && !inRun.contains(i) { output += "," }
                output += character.lowercased()
                continue
            }
            if character.isLetter, let letter = accented(character) {
                // The capital sign comes first, then the accent's sign, then the letter.
                inNumber = false
                if runStarts.contains(i) { output += ",," } else if character.isUppercase && !inRun.contains(i) { output += "," }
                output += letter.braille
                continue
            }
            inNumber = false
            if character == "\"" {
                // Opening at the start of a word, closing anywhere else.
                output += i == 0 || "([".contains(characters[i - 1]) ? "8" : "0"
            } else if let mark = punctuation[character] {
                output += mark
            }
        }
        return output
    }

    /// Braille pages for a .brf file: lines of at most `width` cells, `height` lines a
    /// page with the page number at the top right, pages separated by form feeds.
    static func brf(_ text: String, grade: BrailleGrade = .uncontracted, width: Int = 40, height: Int = 25) -> String {
        var lines: [String] = []
        for paragraph in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let braille = translate(paragraph.trimmingCharacters(in: .whitespaces), grade: grade)
            if braille.isEmpty { lines.append(""); continue }
            var line = ""
            for word in braille.split(separator: " ") {
                var word = String(word)
                while word.count > width {
                    if !line.isEmpty { lines.append(line); line = "" }
                    lines.append(String(word.prefix(width - 1)) + "-")
                    word = String(word.dropFirst(width - 1))
                }
                if line.isEmpty { line = word }
                else if line.count + 1 + word.count <= width { line += " " + word }
                else { lines.append(line); line = word }
            }
            lines.append(line)
        }
        let perPage = max(height - 1, 1)
        var pages: [String] = []
        for (index, start) in stride(from: 0, to: max(lines.count, 1), by: perPage).enumerated() {
            let number = translate(String(index + 1))
            let header = String(repeating: " ", count: max(width - number.count, 0)) + number
            pages.append(([header] + lines[start..<min(start + perPage, lines.count)]).joined(separator: "\r\n"))
        }
        return pages.joined(separator: "\r\n\u{0C}")
    }

    /// Braille ASCII for dot patterns from liblouis (Unicode braille cells); dots 7
    /// and 8 have no place in a .brf file and are dropped.
    fileprivate static func ascii(dots: UInt16) -> Character {
        asciiByDots[Int(dots & 0x3F)]
    }

    /// Braille ASCII as Unicode braille cells, to show on screen and on braille displays.
    static func unicode(_ ascii: String) -> String {
        String(ascii.map { character -> Character in
            if let dots = asciiByDots.firstIndex(of: Character(character.lowercased())) {
                return Character(UnicodeScalar(0x2800 + dots)!)
            }
            return character
        })
    }
}

/// Contracted UEB through liblouis. liblouis isn't thread safe, so every call goes
/// through one serial queue.
private enum Louis {
    private static let queue = DispatchQueue(label: "com.fullcircleat.VoiceOverAudioSplit.liblouis")

    /// The bundled tables, by absolute path, so they are found inside the sandbox
    /// without a search path. liblouis finds included tables next to the first one.
    /// A comma separates tables in liblouis's table lists, so a path with one can't be used.
    private static let tables: (contracted: String, uncontracted: String)? = {
        guard let folder = Bundle.main.url(forResource: "BrailleTables", withExtension: nil)?.path,
              !folder.contains(",") else { return nil }
        queue.sync { lou_setLogLevel(LOU_LOG_ERROR) }
        return (folder + "/en-ueb-g2.ctb", folder + "/en-ueb-g1.ctb")
    }()

    static var isAvailable: Bool { tables != nil }

    /// Whether each character can be put in braille, worked out once per character.
    private static var known: [Character: Bool] = [:]

    /// Dot patterns as Unicode braille, leaving out characters the tables don't know.
    private static let mode = Int32(ucBrl.rawValue | dotsIO.rawValue | noUndefined.rawValue)

    static func translate(_ text: String, contracted: Bool = true) -> String? {
        guard let table = contracted ? tables?.contracted : tables?.uncontracted else { return nil }
        // Tabs and other spaces separate words, like in uncontracted braille.
        let input = Array(String(text.map { $0.isWhitespace ? " " : $0 }).utf16)
        if input.isEmpty { return "" }
        return queue.sync { run(table, input) }
    }

    /// Characters in the text that the tables have no braille for.
    static func unsupported(in text: String) -> Int? {
        guard let table = tables?.uncontracted else { return nil }
        return queue.sync {
            text.filter { character in
                if character.isWhitespace { return false }
                if let isKnown = known[character] { return !isKnown }
                let isKnown = run(table, Array(String(character).utf16)).map { !$0.isEmpty } ?? false
                known[character] = isKnown
                return !isKnown
            }.count
        }
    }

    /// Runs liblouis on the queue, making the output room bigger until everything fits.
    private static func run(_ table: String, _ input: [UInt16]) -> String? {
        dispatchPrecondition(condition: .onQueue(queue))
        var room = input.count * 2 + 64
        while room <= min(input.count * 64 + 1024, Int(Int32.max) / 4) {
            var inLength = Int32(input.count)
            var outLength = Int32(room)
            var output = [UInt16](repeating: 0, count: room)
            let ok = lou_translateString(table, input, &inLength, &output, &outLength, nil, nil, mode)
            guard ok == 1 else { return nil }
            if inLength >= Int32(input.count) && outLength < Int32(room) {
                return String(output.prefix(Int(outLength)).map { cell -> Character in
                    cell & 0xFF00 == 0x2800 ? Braille.ascii(dots: cell) : " "
                })
            }
            room *= 4
        }
        return nil
    }
}

struct BrailleView: View {
    @State private var text = ""
    @State private var width = 40
    @State private var height = 25
    @State private var preview = ""
    @State private var saving = false
    /// Shown under the grade when the text is not English and contracted is chosen.
    @State private var languageNote: String?
    @State private var saidNote = false
    @AppStorage("brailleGrade") private var grade: BrailleGrade = .contracted

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 160)
                    .accessibilityLabel(String(localized: "Text to put in braille"))
                Picker(String(localized: "Braille grade"), selection: $grade) {
                    ForEach(BrailleGrade.allCases) { Text($0.title).tag($0) }
                }
                if let languageNote { Text(languageNote) }
                Stepper(String(localized: "Cells per line: \(width)"), value: $width, in: 20...42)
                Stepper(String(localized: "Lines per page: \(height)"), value: $height, in: 10...30)
                Button(String(localized: "Save as Braille File…")) { save() }
                    .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text(String(localized: "Unified English Braille, as a .brf file for embossers and notetakers. The text starts as what's on the clipboard."))
                    .helpText()
            }
            Section(String(localized: "Preview")) {
                Text(preview)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 520)
        // The text starts as what's on the clipboard, unless that was marked as not to be
        // shown (a password manager's copy). Read off the main thread, like every tool's.
        .onAppear {
            Clipboard.take { taken in
                if case .text(let copied) = taken, text.isEmpty { text = copied }
            }
        }
        // Translating (and loading the tables the first time) happens off the main thread,
        // which also carries the keyboard shortcuts: typing stays smooth.
        .task(id: "\(grade.rawValue)|\(text.prefix(400))") {
            let sample = String(text.prefix(400)), grade = grade
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            preview = await Task.detached { Braille.unicode(Braille.translate(sample, grade: grade)) }.value
            let whole = text
            languageNote = await Task.detached { Braille.languageNote(for: whole, grade: grade) }.value
            // Said once, and not over VoiceOver's first words about the window: someone in
            // the text field heard of it only when the file had been saved.
            guard let languageNote, !saidNote else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            saidNote = true
            Announcer.say(languageNote)
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = String(localized: "Braille.brf")
        panel.allowedContentTypes = [UTType(filenameExtension: "brf") ?? .plainText]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let (text, grade, width, height) = (text, grade, width, height)
        saving = true
        Task.detached {
            let result = Result { try Braille.brf(text, grade: grade, width: width, height: height).write(to: url, atomically: true, encoding: .ascii) }
            let missing = Braille.unsupported(in: text, grade: grade)
            let uncontracted = grade == .contracted && !Braille.canContract
            let language = uncontracted ? nil : Braille.languageNote(for: text, grade: grade)
            await MainActor.run {
                saving = false
                switch result {
                case .success:
                    var said = String(localized: "Saved \(url.lastPathComponent)")
                    if uncontracted { said += " " + String(localized: "Contracted braille isn't available on this Mac, so the file is uncontracted.") }
                    if missing > 0 { said += " " + String(localized: "\(missing) characters have no braille here and were left out.") }
                    if let language { said += " " + language }
                    Announcer.say(said)
                case .failure:
                    Announcer.say(String(localized: "Couldn't save the braille file"))
                }
            }
        }
    }
}
