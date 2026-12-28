// PictureTalkTests.swift — the longer description and the questions about it never have the
// model on this Mac read writing it can't make out (28 December 2026). The model itself is
// never asked here; Debug's --check-ai does that.

import XCTest
@testable import VoiceOverAudioSplit

final class PictureTalkTests: XCTestCase {
    private func line(_ text: String, clear: Bool = true) -> PictureWords.Line { .init(text: text, height: clear ? 26 : 6, letterWidth: clear ? 12 : 2.5) }

    private func way(isDescription: Bool = false, _ lines: [PictureWords.Line]?, asked: PictureTalk.Asked? = nil) async -> PictureTalk.Way {
        await PictureTalk.way(isDescription: isDescription, lines: lines) {
            if asked == nil { XCTFail("nothing to ask the model for that") }
            return asked ?? .reading
        }
    }

    func testWritingThatCanBeReadGoesToTheModelWithItsWords() async {
        let dialog = [line("Keep this document?"), line("Delete"), line("Save")]
        let first = await way(isDescription: true, dialog), later = await way(dialog)
        XCTAssertEqual(first, .freely(words: "Keep this document? Delete, Save"))
        XCTAssertEqual(later, first, "questions too, with no other question before them")
    }

    func testOtherwiseADescriptionOnlySaysWhatIsSeen() async {
        for lines in [[], [line("Riverslde", clear: false)], [line("Save"), line("a long line of tiny print", clear: false)], nil] as [[PictureWords.Line]?] {
            let way = await way(isDescription: true, lines)
            XCTAssertEqual(way, .look)
        }
    }

    func testAQuestionAboutSmallWritingIsNotPutToTheModel() async {
        let tiny = [line("Riverslde Libary", clear: false)]
        let color = await way(tiny, asked: .seeing), more = await way(tiny, asked: .more)
        XCTAssertEqual(color, .withoutWriting, "what color is it")
        XCTAssertEqual(more, .look, "tell me more: as careful as the first description, never freely")
        var answers: Set<String> = []
        for lines in [tiny, [], tiny + [line("Save")], nil] as [[PictureWords.Line]?] {
            guard case .say(let words) = await way(lines, asked: .reading) else { return XCTFail("\(String(describing: lines))") }
            XCTAssertFalse(words.contains("Riverslde"), words)
            answers.insert(words)
        }
        XCTAssertEqual(answers.count, 4, "too small, none found, partly read, not ready yet")
        XCTAssertTrue(answers.contains { $0.contains("Save") })
    }

    func testAWindowWithOneTinyWordCountsAsReadable() {
        let window = (1...10).map { line("A line of ordinary text, number \($0)") }
        XCTAssertTrue(PictureWords.isReadable(window + [line("tiny", clear: false)]))
        XCTAssertFalse(PictureWords.isReadable([line("Title")] + (1...5).map { line("small print number \($0)", clear: false) }))
        XCTAssertFalse(PictureWords.isReadable([]))
    }

    func testAWindowFullOfTextIsCutToWhatTheModelTakes() async {
        guard case .freely(let words) = await way((1...400).map { line("A line of ordinary text, number \($0)") }) else { return XCTFail() }
        XCTAssertLessThanOrEqual(words.count, PictureTalk.mostGiven + 10)
        XCTAssertGreaterThan(words.count, PictureTalk.mostGiven / 2)
    }

    /// Someone who pressed a key waits for the text reader; a photo passed by doesn't.
    func testAKeyWaitsForTheTextReaderToGetReady() async throws {
        let picture = try XCTUnwrap(PictureWords.sample()), found = line("Ready")
        let reader = PictureWords.Reader { _ in Thread.sleep(forTimeInterval: 0.2); return [found] }
        let passing = await reader.read(picture)
        XCTAssertNil(passing)
        let asked = await reader.read(picture, within: 4, gettingReadyWithin: 4)
        XCTAssertEqual(asked, [found])
    }
}
