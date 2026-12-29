// TextTools.swift — two text checks VoiceOver users miss:
//   * Compare text: hear exactly what changed between two versions (for
//     example after Writing Tools proofreading, which VoiceOver can't review).
//     Copy the original and press the compare key, then copy the new version
//     and press it again.
//   * Text Checker: every formatting problem in the clipboard text with the
//     sentence it is in, to step through one by one (VoiceOver's own Text
//     Checker can't find formatting errors or say where a problem is).

import AppKit
import NaturalLanguage
import SwiftUI

// MARK: - Comparing

struct TextChange: Identifiable, Equatable {
    enum Kind: Equatable {
        case changed(from: String, to: String)
        case added(String)
        case removed(String)
    }

    let id = UUID()
    let kind: Kind
    /// 1-based sentence number in the new text (the old text for removals at the end).
    let sentence: Int

    var spoken: String {
        switch kind {
        case .changed(let from, let to): String(localized: "Sentence \(sentence): changed \"\(from)\" to \"\(to)\"")
        case .added(let words): String(localized: "Sentence \(sentence): added \"\(words)\"")
        case .removed(let words): String(localized: "Sentence \(sentence): removed \"\(words)\"")
        }
    }

    static func == (lhs: TextChange, rhs: TextChange) -> Bool { lhs.kind == rhs.kind && lhs.sentence == rhs.sentence }
}

enum TextCompare {
    /// Word-by-word differences between two versions, grouped into changes.
    static func changes(from old: String, to new: String) -> [TextChange] {
        let a = old.split(whereSeparator: \.isWhitespace).map(String.init)
        let b = new.split(whereSeparator: \.isWhitespace).map(String.init)
        let difference = b.difference(from: a)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        let sentences = sentenceNumbers(ofWordsIn: new)
        var changes: [TextChange] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count && j < b.count && !removed.contains(i) && !inserted.contains(j) {
                i += 1
                j += 1
                continue
            }
            var gone: [String] = [], added: [String] = []
            let sentence = j < sentences.count ? sentences[j] : (sentences.last ?? 1)
            while i < a.count && removed.contains(i) { gone.append(a[i]); i += 1 }
            while j < b.count && inserted.contains(j) { added.append(b[j]); j += 1 }
            let kind: TextChange.Kind? = switch (gone.isEmpty, added.isEmpty) {
            case (false, false): .changed(from: gone.joined(separator: " "), to: added.joined(separator: " "))
            case (true, false): .added(added.joined(separator: " "))
            case (false, true): .removed(gone.joined(separator: " "))
            case (true, true): nil
            }
            if let kind { changes.append(TextChange(kind: kind, sentence: sentence)) }
            if gone.isEmpty && added.isEmpty { break } // Safety: nothing consumed.
        }
        return changes
    }

    /// For each word of a text (as split at spaces), the number of the sentence it's in,
    /// from 1. Sentences are found the way the text checker finds them. Counting full
    /// stops instead, "Dr. Lee" and "e.g." each began a new sentence, so every change after
    /// one was reported a sentence or two too far on.
    static func sentenceNumbers(ofWordsIn text: String) -> [Int] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let starts = tokenizer.tokens(for: text.startIndex..<text.endIndex).map(\.lowerBound)
        var numbers: [Int] = []
        var sentence = 0
        // Only sentences with words in them are counted: a blank line is none.
        var counted = 0, lastCounted = -1
        var index = text.startIndex
        while index < text.endIndex {
            if text[index].isWhitespace {
                index = text.index(after: index)
                continue
            }
            while sentence + 1 < starts.count, index >= starts[sentence + 1] { sentence += 1 }
            if sentence != lastCounted {
                counted += 1
                lastCounted = sentence
            }
            numbers.append(counted)
            while index < text.endIndex, !text[index].isWhitespace { index = text.index(after: index) }
        }
        return numbers
    }

    static func summary(_ changes: [TextChange]) -> String {
        guard !changes.isEmpty else { return String(localized: "No changes. The two versions are the same.") }
        let count = changes.count == 1 ? String(localized: "1 change") : String(localized: "\(changes.count) changes")
        let spoken = changes.prefix(10).map(\.spoken).joined(separator: ". ")
        let more = changes.count > 10 ? ". " + String(localized: "And \(changes.count - 10) more in the window.") : "."
        return "\(count). \(spoken)" + more
    }
}

final class CompareModel: ObservableObject {
    static let shared = CompareModel()

    @Published private(set) var original: String?
    @Published private(set) var changes: [TextChange] = []
    @Published private(set) var status = String(localized: "Copy the original text, then choose Save Original.")

    /// Counts what was asked for, so that a long comparison doesn't end in the middle of
    /// the next one, or after Start Over.
    private var round = 0

    /// The compare key: the first press saves the original, the second compares.
    func step() {
        original == nil ? saveOriginal() : compare()
    }

    func saveOriginal() {
        clipboardText { [self] text in
            round += 1
            original = text
            changes = []
            report(String(localized: "Original saved. Copy the new version, then press the compare key again."))
        }
    }

    func compare() {
        guard original != nil else { return report(String(localized: "Save the original first.")) }
        clipboardText { [self] text in compare(with: text) }
    }

    private func compare(with text: String) {
        // (Started over while the clipboard was being read: nothing to compare with.)
        guard let original else { return }
        // Comparing two long, very different texts takes a long time; this keeps it to seconds.
        let words = original.split(whereSeparator: \.isWhitespace).count + text.split(whereSeparator: \.isWhitespace).count
        guard words <= 30_000 else {
            return report(String(localized: "These texts are too long to compare. Try a part of each, up to about 15,000 words."))
        }
        self.original = nil
        report(String(localized: "Comparing"))
        round += 1
        let mine = round
        DispatchQueue.global(qos: .userInitiated).async {
            let found = TextCompare.changes(from: original, to: text)
            DispatchQueue.main.async {
                guard mine == self.round else { return }
                self.changes = found
                self.report(TextCompare.summary(found))
            }
        }
    }

    func startOver() {
        round += 1
        original = nil
        changes = []
        report(String(localized: "Starting over. Copy the original text, then choose Save Original."))
    }

    /// The clipboard's text, read off the main thread; with none, that is said and `then` isn't called.
    private func clipboardText(_ then: @escaping (String) -> Void) {
        Clipboard.take { [self] taken in
            guard case .text(let text) = taken else {
                return report(taken == .secret ? Clipboard.secretNotice : String(localized: "Copy some text first."))
            }
            then(text)
        }
    }

    private func report(_ message: String) {
        status = message
        Announcer.say(message)
    }
}

struct CompareView: View {
    @ObservedObject var model = CompareModel.shared
    @State private var askingToStartOver = false

    var body: some View {
        Form {
            Section {
                Text(model.status)
                WrappingRow {
                    Button(String(localized: "Save Original")) { model.saveOriginal() }
                    Button(String(localized: "Compare With Clipboard")) { model.compare() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.original == nil)
                    Button(String(localized: "Start Over…")) {
                        if model.original == nil && model.changes.isEmpty { model.startOver() } else { askingToStartOver = true }
                    }
                    .alert(String(localized: "Start over?"), isPresented: $askingToStartOver) {
                        Button(String(localized: "Start Over"), role: .destructive) { model.startOver() }
                        Button(String(localized: "Cancel"), role: .cancel) {}
                    } message: {
                        Text(String(localized: "The saved original and the list of changes are removed."))
                    }
                }
            }
            if !model.changes.isEmpty {
                Section(String(localized: "Changes")) {
                    ForEach(model.changes) { Text($0.spoken).textSelection(.enabled) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 460)
    }
}

// MARK: - Text Checker

struct TextIssue: Identifiable {
    let id = UUID()
    let problem: String
    /// The sentence it is in, when the problem belongs to one sentence.
    let sentence: String?
    let sentenceNumber: Int?

    var spoken: String {
        guard let sentence, let sentenceNumber else { return problem }
        return String(localized: "Sentence \(sentenceNumber): \(problem). \(sentence)")
    }
}

extension TextAnalyzer {
    /// Each problem with the sentence it is in, in reading order, then whole-text problems.
    static func issues(in text: String) -> [TextIssue] {
        var issues: [TextIssue] = []
        let checks: [(String, String)] = [
            ("[^ \\n] {2,}[^ \\n]", String(localized: "double space")),
            (" [,.;:!?](\\s|$)", String(localized: "space before punctuation")),
            ("(?i)\\b(\\w+)\\s+\\1\\b", String(localized: "repeated word")),
        ]
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        // (A blank line comes back as a sentence of its own; it isn't counted as one.)
        let sentences = tokenizer.tokens(for: text.startIndex..<text.endIndex).filter { text[$0].contains { !$0.isWhitespace } }
        for (index, range) in sentences.enumerated() {
            let sentence = String(text[range])
            for (pattern, problem) in checks where sentence.range(of: pattern, options: .regularExpression) != nil {
                issues.append(TextIssue(problem: problem, sentence: sentence.trimmingCharacters(in: .whitespacesAndNewlines),
                                        sentenceNumber: index + 1))
            }
        }
        // Problems that belong to the whole text rather than one sentence.
        issues += wholeTextProblems(text).map { TextIssue(problem: $0, sentence: nil, sentenceNumber: nil) }
        return issues
    }
}

final class TextCheckerModel: ObservableObject {
    static let shared = TextCheckerModel()

    @Published private(set) var issues: [TextIssue] = []
    @Published private(set) var current = 0
    @Published private(set) var summary = ""
    /// A long text is being gone through; the window says so.
    @Published private(set) var checking = false
    /// Counts checks, so one overtaken by a newer one is dropped.
    private var generation = 0

    /// Up to this length a text is checked at once, as before; a longer one off the main thread.
    static let quickLength = 60_000
    /// The window lists this many problems at most; the keys step through all of them.
    /// A text with thousands of problems made thousands of rows, laid out on the main thread.
    static let listed = 200

    func checkClipboard() {
        Clipboard.take { [self] taken in
            guard case .text(let text) = taken else {
                summary = taken == .secret ? Clipboard.secretNotice : String(localized: "Copy some text first, then check it.")
                return Announcer.say(summary)
            }
            check(text) { [self] in Announcer.say(spoken) }
        }
    }

    /// What is said when a check is done: the summary, or the count and the first problem.
    var spoken: String {
        issues.isEmpty ? summary
            : (issues.count == 1 ? String(localized: "1 problem. First: \(issues[0].spoken)")
                                 : String(localized: "\(issues.count) problems. First: \(issues[0].spoken)"))
    }

    /// Checks a text; `done` hears, on the main thread, when the findings are in place. A
    /// long one is gone through off the main
    /// thread: it takes most of a second for each million characters, and on the main
    /// thread the menu and every shortcut stood still for that long.
    /// How many checks ended after a newer one had begun, and were dropped. A test waits
    /// on this, not on a fixed time.
    private(set) var droppedChecks = 0

    func check(_ text: String, then done: (() -> Void)? = nil) {
        generation += 1
        guard text.utf8.count > Self.quickLength else {
            show(Self.findings(in: text))
            done?()
            return
        }
        let mine = generation
        checking = true
        let notice = StillWorking(String(localized: "Still checking…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Self.findings(in: text)
            DispatchQueue.main.async {
                notice.done()
                guard mine == self.generation else {
                    self.droppedChecks += 1
                    return
                }
                self.show(found)
                done?()
            }
        }
    }

    /// Everything the checker has to say about a text. Asks nothing of the app, so any thread will do.
    static func findings(in text: String) -> (issues: [TextIssue], summary: String) {
        (TextAnalyzer.issues(in: text), TextAnalyzer.analyze(text))
    }

    private func show(_ found: (issues: [TextIssue], summary: String)) {
        checking = false
        issues = found.issues
        current = 0
        summary = found.summary
    }

    func step(_ delta: Int) {
        guard !issues.isEmpty else { return Announcer.say(String(localized: "No problems to step through")) }
        let next = current + delta
        guard issues.indices.contains(next) else { return Announcer.say(delta > 0 ? String(localized: "Last problem") : String(localized: "First problem")) }
        current = next
        Announcer.say(String(localized: "Problem \(current + 1) of \(issues.count). \(issues[current].spoken)"))
    }
}

struct TextCheckerView: View {
    @ObservedObject var model = TextCheckerModel.shared

    var body: some View {
        Form {
            Section {
                Text(model.checking ? String(localized: "Checking")
                     : (model.summary.isEmpty ? String(localized: "Copy some text, then choose Check Clipboard.") : model.summary))
                HStack {
                    Button("Check Clipboard") { model.checkClipboard() }.keyboardShortcut(.defaultAction)
                    Button("Previous Problem") { model.step(-1) }.keyboardShortcut(.upArrow, modifiers: .command)
                    Button("Next Problem") { model.step(1) }.keyboardShortcut(.downArrow, modifiers: .command)
                }
            }
            if !model.issues.isEmpty {
                Section(String(localized: "Problems")) {
                    ForEach(Array(model.issues.prefix(TextCheckerModel.listed).enumerated()), id: \.element.id) { index, issue in
                        // The problem the Previous and Next buttons are on is marked for
                        // the eye and for VoiceOver: it was only spoken.
                        Text("\(index + 1). \(issue.spoken)").textSelection(.enabled)
                            .fontWeight(index == model.current ? .bold : .regular)
                            .accessibilityAddTraits(index == model.current ? .isSelected : [])
                    }
                    if model.issues.count > TextCheckerModel.listed {
                        Text(String(localized: "And \(model.issues.count - TextCheckerModel.listed) more. Next Problem steps through all of them."))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 600, height: 520)
    }
}
