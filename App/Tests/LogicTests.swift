// LogicTests.swift — checks the parts of the app that need no hardware,
// permissions or VoiceOver, so they can run in CI.

import XCTest
import CoreAudio
import AVFoundation
@testable import VoiceOverAudioSplit

final class TonesTests: XCTestCase {
    /// A player that isn't on a running engine reports it by throwing an Objective-C
    /// exception. It must come back as a reason, not end the test runner (or the app).
    func testAudioExceptionIsCaught() {
        // Raised directly: making a real player can take minutes on a Mac whose output
        // device has stopped answering, which is not what this checks.
        let problem = Tones.caught { NSException(name: .internalInconsistencyException, reason: "player started when in a disconnected state").raise() }
        XCTAssertEqual(problem, "player started when in a disconnected state")
        XCTAssertNil(Tones.caught {})
    }

    /// With no sound to play on (CI has no output device), a tone is silent, not fatal.
    func testToneWithoutOutputDoesNotCrash() {
        Tones.play(.status)
        Tones.playTyping(correct: true)
    }
}

final class HTMLTextTests: XCTestCase {
    /// A saved web page becomes its words: no markup, no scripts or styles, one line per
    /// block, and nothing it links to is fetched (the picture's address is never used).
    func testPageBecomesItsWords() {
        let page = """
            <html><head><title>T</title><style>p { color: red }</style><script>alert("x")</script></head>
            <body><h1>News &amp; notes</h1>
            <p>First   line<br>second line with <b>bold</b>, <i>slanted</i> <u>under</u> text.</p>
            <img src="https://example.invalid/pixel.png"><ul><li>One</li><li>Two</li></ul>
            <table><tr><td>Name</td><td>Amena</td></tr></table>
            </body></html>
            """
        XCTAssertEqual(HTMLText.text(from: Data(page.utf8)),
                       "News & notes\nFirst line\nsecond line with bold, slanted under text.\nOne\nTwo\nName, Amena,")
    }

    /// Accented letters, other scripts and emoji survive, declared encoding or not.
    func testLettersSurviveInEveryEncoding() {
        let words = "<html><body><p>ünïcödé 日本語 Caf&eacute; 🙂</p></body></html>"
        XCTAssertEqual(HTMLText.text(from: Data(words.utf8)), "ünïcödé 日本語 Café 🙂")
        XCTAssertEqual(HTMLText.text(from: words.data(using: .utf16)!), "ünïcödé 日本語 Café 🙂")
        let declared = "<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=iso-8859-1\"></head><body><p>Caf\u{e9} cr\u{e8}me</p></body></html>"
        XCTAssertEqual(HTMLText.text(from: declared.data(using: .isoLatin1)!), "Café crème")
        let old = "<html><body><p>na\u{ef}ve \u{201c}quoted\u{201d}</p></body></html>"
        XCTAssertEqual(HTMLText.text(from: old.data(using: .windowsCP1252)!), "naïve “quoted”")
    }

    func testEmptyAndBrokenPages() {
        XCTAssertNil(HTMLText.text(from: Data()))
        XCTAssertEqual(HTMLText.text(from: Data("<div>Unclosed <span>tags <p>everywhere".utf8)), "Unclosed tags\neverywhere")
        XCTAssertEqual(HTMLText.text(from: Data("plain words, no markup".utf8)), "plain words, no markup")
    }
}

final class AppleScriptTests: XCTestCase {
    /// Every script the app sends must at least be AppleScript. The Safari tab count was a
    /// one-line "if … then … else", which doesn't exist, so it never ran and nothing said so.
    func testScriptsCompile() {
        let voiceOver = [
            "output \"hello\"", "return content of last phrase", "return text under cursor of vo cursor",
            "perform command \"move voiceover cursor to mouse pointer\"", "tell vo cursor to perform action", "quit",
            "set b to bounds of vo cursor\nreturn (item 1 of b as text) & \",\" & (item 2 of b as text)",
        ].map { "tell application id \"com.apple.VoiceOver\" to \($0)" }
        for source in voiceOver + [Mission.safariTabCountScript, SitePresets.browsers["com.apple.Safari"]!] {
            var error: NSDictionary?
            XCTAssertNotNil(NSAppleScript(source: AppleScriptRunner.limited(source)))
            _ = NSAppleScript(source: AppleScriptRunner.limited(source))?.compileAndReturnError(&error)
            // Only grammar counts here: a Mac without the app, or one that won't let a test
            // read its dictionary, reports a different kind of error.
            let number = error?[NSAppleScript.errorNumber] as? Int ?? 0
            XCTAssertFalse((-2763 ... -2740).contains(number), "\(source): \(error?[NSAppleScript.errorMessage] ?? "")")
        }
    }

    /// An app that didn't answer is left alone for a while, then asked again.
    func testAppThatDidNotAnswerRests() {
        let app = "test.app.\(UUID().uuidString)"
        XCTAssertFalse(AppleScriptRunner.isResting(app))
        AppleScriptRunner.rest(app, until: Date().addingTimeInterval(20))
        XCTAssertTrue(AppleScriptRunner.isResting(app))
        XCTAssertFalse(AppleScriptRunner.isResting(app, now: Date().addingTimeInterval(21)))
        XCTAssertNil(AppleScriptRunner.run("return \"never runs\"", target: app))
        AppleScriptRunner.rest(app, until: nil)
        XCTAssertEqual(AppleScriptRunner.run("return \"runs\"", target: app), "runs")
        XCTAssertEqual(AppleScriptRunner.limited("beep"), "with timeout of 10 seconds\nbeep\nend timeout")
    }
}

final class TextAnalyzerTests: XCTestCase {
    func testCleanTextHasNoProblems() {
        let result = TextAnalyzer.analyze("This is clean text.\nIt has two lines.")
        XCTAssertTrue(result.hasPrefix("No formatting problems found"), result)
    }

    func testFindsEachKindOfProblem() {
        let result = TextAnalyzer.analyze("This  is is a test (with a problem .\nSecond line ")
        XCTAssertTrue(result.hasPrefix("5 problems"), result)
        XCTAssertTrue(result.contains("1 double space, first on line 1"), result)
        XCTAssertTrue(result.contains("space before punctuation"), result)
        XCTAssertTrue(result.contains("1 repeated word"), result)
        XCTAssertTrue(result.contains("line ending in a space, first on line 2"), result)
        XCTAssertTrue(result.contains("unmatched parentheses: 1 opening, 0 closing"), result)
    }

    /// Text from Windows, a final line ending, and one word or line said as one.
    func testLineEndingsAndCounts() {
        XCTAssertTrue(TextAnalyzer.analyze("one \r\ntwo\r\n").contains("1 line ending in a space, first on line 1"))
        XCTAssertTrue(TextAnalyzer.analyze("Hello\n").hasSuffix("1 word, 1 line."), TextAnalyzer.analyze("Hello\n"))
        XCTAssertTrue(TextAnalyzer.analyze("Hello there\nfriend").hasSuffix("3 words, 2 lines."))
    }

    /// French puts a space before ; : ! and ?: that isn't a problem in French text.
    func testFrenchPunctuationIsNotAProblem() {
        XCTAssertEqual(TextAnalyzer.sentenceProblems("Bonjour ! Comment allez-vous aujourd'hui ? Voici la liste des courses : des pommes ; des poires."), [])
        XCTAssertEqual(TextAnalyzer.sentenceProblems("Bonjour , comment allez-vous aujourd'hui ? Voici la liste des courses.").count, 1)
        XCTAssertEqual(TextAnalyzer.sentenceProblems("Hello there ! How are you today ? Here is the shopping list.").count, 1)
    }

    func testOddStraightQuotes() {
        XCTAssertTrue(TextAnalyzer.analyze("She said \"hello.").contains("odd number of straight quotes"))
    }
}

final class MixerTests: XCTestCase {
    override func tearDown() {
        Mixer.sources = []
        Mixer.speechDeviceChannel = nil
        Mixer.state = Mixer.State()
    }

    func testBalanceOnlyTurnsTheQuieterSideDown() {
        let even = Mixer.gains(balance: 0)
        XCTAssertEqual(even.speech, 1)
        XCTAssertEqual(even.others, 1)

        let speechLouder = Mixer.gains(balance: 6)
        XCTAssertEqual(speechLouder.speech, 1)
        XCTAssertEqual(speechLouder.others, powf(10, -6.0 / 20), accuracy: 0.0001)

        let othersLouder = Mixer.gains(balance: -12)
        XCTAssertEqual(othersLouder.others, 1)
        XCTAssertEqual(othersLouder.speech, powf(10, -12.0 / 20), accuracy: 0.0001)
    }

    func testSpeechLeftOtherSoundsRight() {
        Mixer.sources = [.speech, .others]
        Mixer.state = Mixer.State(split: .left)
        // Speech (mono) only in the left channel.
        XCTAssertEqual(Mixer.route(source: 0, channel: 0).fromLeft, 0.5)
        XCTAssertEqual(Mixer.route(source: 0, channel: 1).fromLeft, 0)
        // Other sounds, mixed to mono, only in the right channel.
        XCTAssertEqual(Mixer.route(source: 1, channel: 0).fromLeft, 0)
        XCTAssertEqual(Mixer.route(source: 1, channel: 1).fromLeft, 0.5)
        XCTAssertEqual(Mixer.route(source: 1, channel: 1).fromRight, 0.5)
    }

    func testSplitOffPlaysEverythingInBothEarsInStereo() {
        Mixer.sources = [.speech, .others]
        Mixer.state = Mixer.State(split: nil)
        XCTAssertEqual(Mixer.route(source: 0, channel: 0).fromLeft, 0.5)
        XCTAssertEqual(Mixer.route(source: 0, channel: 1).fromLeft, 0.5)
        XCTAssertEqual(Mixer.route(source: 1, channel: 0).fromLeft, 1)
        XCTAssertEqual(Mixer.route(source: 1, channel: 1).fromRight, 1)
    }

    func testQuietAndSilenceMuteTheRightSources() {
        Mixer.sources = [.speech, .others]
        Mixer.state = Mixer.State(split: .right, quietAll: true)
        XCTAssertEqual(Mixer.route(source: 0, channel: 1).fromLeft, 0.5, "VoiceOver stays audible in quiet mode")
        XCTAssertEqual(Mixer.route(source: 1, channel: 0).fromLeft, 0, "other sounds are silent in quiet mode")

        Mixer.state = Mixer.State(split: .right, speechMuted: true)
        XCTAssertEqual(Mixer.route(source: 0, channel: 1).fromLeft, 0, "VoiceOver is silent when silenced")
        XCTAssertEqual(Mixer.route(source: 1, channel: 0).fromLeft, 0.5, "other sounds keep playing")
    }

    func testAppRuleVolumeMuteAndEar() {
        Mixer.sources = [.speech, .others, .app("com.example.music")]
        var rule = AppRule(name: "Music", bundleID: "com.example.music", volume: -6, ear: .right)
        Mixer.state = Mixer.State(split: nil, appRules: [rule])
        XCTAssertEqual(Mixer.route(source: 2, channel: 0).fromLeft, 0)
        XCTAssertEqual(Mixer.route(source: 2, channel: 1).fromLeft, 0.5 * powf(10, -6.0 / 20), accuracy: 0.0001)

        rule.muted = true
        Mixer.state = Mixer.State(split: nil, appRules: [rule])
        XCTAssertEqual(Mixer.route(source: 2, channel: 1).fromLeft, 0)
    }

    func testSpeechOnItsOwnDevice() {
        Mixer.sources = [.speech, .others]
        Mixer.speechDeviceChannel = 2
        Mixer.state = Mixer.State(split: .left)
        // Speech goes to both channels of the second device only.
        XCTAssertEqual(Mixer.route(source: 0, channel: 0).fromLeft, 0)
        XCTAssertEqual(Mixer.route(source: 0, channel: 2).fromLeft, 0.5)
        XCTAssertEqual(Mixer.route(source: 0, channel: 3).fromLeft, 0.5)
        // Other sounds stay on the main device, in stereo.
        XCTAssertEqual(Mixer.route(source: 1, channel: 0).fromLeft, 1)
        XCTAssertEqual(Mixer.route(source: 1, channel: 1).fromRight, 1)
    }
}

final class CommandKeyTests: XCTestCase {
    override func tearDown() {
        KeyMap.update(custom: [:])
    }

    func testEveryCommandHasItsOwnDefaultKey() {
        let keys = Command.allCases.compactMap(\.defaultKey)
        XCTAssertEqual(Set(keys).count, keys.count, "two commands share a default key")
    }

    func testDefaultKeysAreAssignableAndAvoidReservedKeys() {
        for command in Command.allCases {
            guard let key = command.defaultKey else { continue }
            XCTAssertNotNil(Key.named(key), "\(command) has a key Settings can't show")
            XCTAssertNil(Key.presetDigits[key], "\(command) uses a preset digit")
            XCTAssertNotEqual(key, Key.slash, "\(command) uses the layer help key")
        }
    }

    func testCustomKeyReplacesDefault() {
        KeyMap.update(custom: [Command.systemStatus.rawValue: 40]) // K
        XCTAssertEqual(KeyMap.commandForKey[40], .systemStatus)
        XCTAssertNil(KeyMap.commandForKey[Command.systemStatus.defaultKey!])
        XCTAssertEqual(KeyMap.key(for: .systemStatus)?.name, "K")
        // K is also the default for restarting VoiceOver: the chosen key wins.
        XCTAssertNil(KeyMap.key(for: .rescueVoiceOver))
    }

    func testLayerHelpListsEveryCommand() {
        let spoken = KeyMap.spokenList
        // Every command with a key is listed; commands without a key can't be reached from the layer.
        for command in Command.allCases where KeyMap.key(for: command) != nil {
            XCTAssertTrue(spoken.contains(command.title), "layer help is missing \(command)")
        }
    }
}

final class SettingsModelTests: XCTestCase {
    func testPresetsSurviveSaving() throws {
        let data = try JSONEncoder().encode(Preset.defaults)
        let decoded = try JSONDecoder().decode([Preset].self, from: data)
        XCTAssertEqual(decoded, Preset.defaults)
        XCTAssertEqual(decoded.map(\.name), ["Meeting", "Music", "Focus"])
    }

    func testAppRuleIsDefaultOnlyWhenNothingChanged() {
        var rule = AppRule(name: "App", bundleID: "com.example.app")
        XCTAssertTrue(rule.isDefault)
        rule.volume = -3
        XCTAssertFalse(rule.isDefault)
        rule.volume = 0
        rule.ear = .left
        XCTAssertFalse(rule.isDefault)
    }

    func testAppleScriptQuotingEscapesQuotesAndBackslashes() {
        XCTAssertEqual(VoiceOverText.quoted(#"Say "hi" \ bye"#), #""Say \"hi\" \\ bye""#)
    }
}

final class ReadingTests: XCTestCase {
    func testDocReaderStepsBySentenceAndParagraph() {
        let text = "First sentence. Second sentence.\nNew paragraph here. And more."
        let layout = TextLayout(text)
        XCTAssertEqual(layout.paragraphs.count, 2)
        XCTAssertEqual(layout.sentences.count, 4)
        let second = TextLayout.step(layout.sentences, from: 0, by: 1)
        XCTAssertEqual(second.map { (text as NSString).substring(from: $0) }?.hasPrefix("Second"), true)
        let nextParagraph = TextLayout.step(layout.paragraphs, from: 0, by: 1)
        XCTAssertEqual(nextParagraph.map { (text as NSString).substring(from: $0) }?.hasPrefix("New paragraph"), true)
        XCTAssertNil(TextLayout.step(layout.paragraphs, from: 0, by: -1), "nothing before the first paragraph")
    }

    func testScanGuidance() {
        XCTAssertNotNil(TextRecognition.guidance(for: []))
        XCTAssertNil(TextRecognition.guidance(for: [CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)]), "well placed")
        let cutLeft = TextRecognition.guidance(for: [CGRect(x: 0, y: 0.2, width: 0.6, height: 0.6)])
        XCTAssertEqual(cutLeft?.contains("to your left"), true, "image left edge means move the page left")
        let small = TextRecognition.guidance(for: [CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)])
        XCTAssertEqual(small?.contains("closer"), true)
        // Cut off on both sides: too close. "Move left and move right" can't be done.
        let tooClose = TextRecognition.guidance(for: [CGRect(x: 0, y: 0.2, width: 1, height: 0.6)])
        XCTAssertEqual(tooClose?.contains("further away"), true)
        XCTAssertEqual(tooClose?.contains("left"), false)
    }

    func testRSSFeedReadsTitlesSummariesAndAudio() {
        let xml = """
        <rss><channel><title>Show</title>
        <item><title>Episode 1</title><description><![CDATA[<p>Hello &amp; welcome</p>]]></description>
        <enclosure url="https://example.com/1.mp3" type="audio/mpeg"/></item>
        <item><title>Headline</title><description>Plain summary</description></item>
        </channel></rss>
        """
        let items = RSSFeed.parse(Data(xml.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "Episode 1")
        XCTAssertEqual(items[0].summary, "Hello & welcome")
        XCTAssertEqual(items[0].audio, URL(string: "https://example.com/1.mp3"))
        XCTAssertNil(items[1].audio)
        XCTAssertEqual(items[1].summary, "Plain summary")
    }
}

final class PainPointTests: XCTestCase {
    func testCompareFindsChangesAddsAndRemovals() {
        let changes = TextCompare.changes(from: "I went their today. It was very good.",
                                          to: "I went there today. It was good. Thanks.")
        XCTAssertEqual(changes.map(\.kind), [
            .changed(from: "their", to: "there"),
            .removed("very"),
            .added("Thanks."),
        ])
        XCTAssertEqual(changes.map(\.sentence), [1, 2, 3])
        XCTAssertTrue(TextCompare.summary(changes).hasPrefix("3 changes."))
        XCTAssertTrue(TextCompare.changes(from: "Same text.", to: "Same text.").isEmpty)
    }

    func testTextCheckerNamesTheSentence() {
        let issues = TextAnalyzer.issues(in: "This is fine. This has has a repeat. And (one more.")
        let repeated = issues.first { $0.problem == "repeated word" }
        XCTAssertEqual(repeated?.sentenceNumber, 2)
        XCTAssertEqual(repeated?.sentence, "This has has a repeat.")
        XCTAssertTrue(issues.contains { $0.problem.contains("unmatched parentheses") && $0.sentence == nil })
    }

    func testWebsiteRulesMatchSubdomains() {
        let rules = ["youtube.com": "quiet"]
        XCTAssertEqual(SitePresets.match(host: "www.youtube.com", in: rules), "quiet")
        XCTAssertEqual(SitePresets.match(host: "m.YouTube.com", in: rules), "quiet")
        XCTAssertNil(SitePresets.match(host: "notyoutube.com", in: rules))
        XCTAssertEqual(SitePresets.normalize("https://www.YouTube.com/watch?v=1"), "youtube.com")
        XCTAssertEqual(SitePresets.normalize(" www.bbc.co.uk "), "bbc.co.uk")
    }

    func testVoiceOverCommandSearch() {
        XCTAssertTrue(VoiceOverCommands.search("rotor").contains { $0.keys == "VO U" })
        XCTAssertTrue(VoiceOverCommands.search("next heading").first?.keys.hasPrefix("VO Command H") ?? false)
        XCTAssertEqual(VoiceOverCommands.search("").count, VoiceOverCommands.all.count)
        XCTAssertTrue(VoiceOverCommands.search("zzzz").isEmpty)
    }
}

final class EverydayToolTests: XCTestCase {
    func testColorNames() {
        XCTAssertEqual(ColorNames.name(red: 0.05, green: 0.05, blue: 0.05), "black")
        XCTAssertEqual(ColorNames.name(red: 0.95, green: 0.95, blue: 0.95), "white")
        XCTAssertEqual(ColorNames.name(red: 0.5, green: 0.5, blue: 0.52), "gray")
        XCTAssertEqual(ColorNames.name(red: 0.9, green: 0.1, blue: 0.1), "red")
        XCTAssertEqual(ColorNames.name(red: 0.1, green: 0.15, blue: 0.4), "navy blue")
        XCTAssertEqual(ColorNames.name(red: 0.2, green: 0.4, blue: 0.9), "blue")
        XCTAssertEqual(ColorNames.name(red: 0.45, green: 0.28, blue: 0.1), "brown")
        XCTAssertEqual(ColorNames.name(red: 0.1, green: 0.6, blue: 0.2), "green")
        XCTAssertEqual(ColorNames.name(red: 0.95, green: 0.7, blue: 0.75), "light pink")
        XCTAssertEqual(ColorNames.name(red: 0.9, green: 0.2, blue: 0.6), "pink")
    }

    func testMicrophoneAdvice() {
        XCTAssertEqual(MicCheck.advice(for: .init(speechLevel: -20, noiseLevel: -65, clipped: false)),
                       "You sound clear, with little background noise.")
        XCTAssertTrue(MicCheck.advice(for: .init(speechLevel: -45, noiseLevel: -70, clipped: false)).contains("too quiet"))
        XCTAssertTrue(MicCheck.advice(for: .init(speechLevel: -15, noiseLevel: -70, clipped: true)).contains("too loud"))
        XCTAssertTrue(MicCheck.advice(for: .init(speechLevel: -25, noiseLevel: -35, clipped: false)).contains("background noise"))
        XCTAssertTrue(MicCheck.advice(for: .init(speechLevel: -70, noiseLevel: -75, clipped: false)).contains("couldn't hear"))
        let measured = MicCheck.measure(levels: [-60, -58, -59, -20, -18, -22, -19, -61, -21, -20], peak: 0.5)
        XCTAssertGreaterThan(measured.speechLevel, -23)
        XCTAssertLessThan(measured.noiseLevel, -55)
    }

    func testTalkingClockLandsOnTheBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 10, minute: 17))!
        func minuteHour(_ date: Date?) -> [Int] {
            let parts = calendar.dateComponents([.hour, .minute], from: date!)
            return [parts.hour!, parts.minute!]
        }
        XCTAssertEqual(minuteHour(SystemEvents.nextClockTime(after: start, every: 15, calendar: calendar)), [10, 30])
        XCTAssertEqual(minuteHour(SystemEvents.nextClockTime(after: start, every: 30, calendar: calendar)), [10, 30])
        XCTAssertEqual(minuteHour(SystemEvents.nextClockTime(after: start, every: 60, calendar: calendar)), [11, 0])
    }

    func testPartialDownloadsAreIgnored() {
        XCTAssertTrue(SystemEvents.isPartial("report.pdf.download"))
        XCTAssertTrue(SystemEvents.isPartial("movie.mp4.crdownload"))
        XCTAssertTrue(SystemEvents.isPartial("file.zip.part"))
        XCTAssertTrue(SystemEvents.isPartial(".DS_Store"))
        XCTAssertFalse(SystemEvents.isPartial("report.pdf"))
    }

    func testLightDetectorPitchRisesWithLight() {
        XCTAssertEqual(LightDetector.tone(forBrightness: 0), 220, accuracy: 0.01)
        XCTAssertEqual(LightDetector.tone(forBrightness: 1), 1760, accuracy: 0.01)
        XCTAssertLessThan(LightDetector.tone(forBrightness: 0.3), LightDetector.tone(forBrightness: 0.6))
    }
}

final class PowerToolTests: XCTestCase {
    override func tearDown() {
        KeyMap.update(custom: [:])
    }

    func testPaletteFindsCommandsPresetsAndKeys() {
        XCTAssertTrue(PaletteEntry.search("system status").contains { $0.action == .command(.systemStatus) })
        XCTAssertTrue(PaletteEntry.search("preset meeting").contains { $0.title == "Preset: Meeting" })
        XCTAssertFalse(PaletteEntry.search("").contains { $0.action == .command(.commandPalette) },
                       "the palette doesn't list itself")
        XCTAssertTrue(PaletteEntry.search("qqqqzzzz").isEmpty)
    }

    func testCommandsWithoutDefaultKeysAndNoKeyChoice() {
        XCTAssertNil(KeyMap.key(for: .diagnostics), "no default key")
        KeyMap.update(custom: [Command.speechLeft.rawValue: Key.none])
        XCTAssertNil(KeyMap.key(for: .speechLeft), "user chose no key")
        XCTAssertNil(KeyMap.commandForKey[123])
    }

    func testUserCommandKeysNeverTakeBuiltInKeys() {
        let free = UserCommand(name: "Mine", kind: .shortcut, target: "Mine", key: 123) // Left Arrow, used by speech left
        KeyMap.update(custom: [:], userCommands: [free])
        XCTAssertNil(KeyMap.userCommandForKey[123])
        KeyMap.update(custom: [Command.speechLeft.rawValue: Key.none], userCommands: [free])
        XCTAssertEqual(KeyMap.userCommandForKey[123], free.id, "usable once the built-in command gives the key up")
    }

    func testSettingsExportAndImportRoundTrip() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "balanceStep")
        defer { defaults.set(saved, forKey: "balanceStep") }
        defaults.set(4, forKey: "balanceStep")
        let data = try SettingsTransfer.exportData()
        defaults.set(2, forKey: "balanceStep")
        XCTAssertGreaterThan(try SettingsTransfer.importData(data).applied, 0)
        XCTAssertEqual(defaults.integer(forKey: "balanceStep"), 4)
        XCTAssertThrowsError(try SettingsTransfer.importData(Data("not settings".utf8)))
        XCTAssertFalse(SettingsTransfer.portableKeys.contains("allowImageUpload"), "consent stays on each Mac")
    }

    /// A settings file can't switch on what records, keeps or sends things, or switch off a
    /// protection; everything else in it is applied.
    func testImportedFileCannotSwitchOnRecordingOrSwitchOffProtections() throws {
        let suite = "test.import.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "confirmSoundChanges")
        defaults.set(false, forKey: "clipboardHistory")
        defaults.set(true, forKey: "volumeLimit")
        defaults.set(true, forKey: "announceClipboard")
        let file: [String: Any] = [
            "formatVersion": 1, "clipboardHistory": true, "confirmSoundChanges": false, "aiProvider": "claude", "volumeLimit": false,
            "playTones": false, "autoDescribeImages": false, "announceClipboard": true, "balanceStep": 3,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
        let result = try SettingsTransfer.importData(data, into: defaults)
        XCTAssertEqual(result.held, 4, "clipboard history on, sound confirmation off, the cloud AI, the volume limit off")
        XCTAssertEqual(result.applied, 4, "tones, image descriptions off, an announcement that was already on, the balance step")
        XCTAssertFalse(defaults.bool(forKey: "clipboardHistory"))
        XCTAssertTrue(defaults.bool(forKey: "confirmSoundChanges"))
        XCTAssertTrue(defaults.bool(forKey: "volumeLimit"))
        XCTAssertNotEqual(defaults.string(forKey: "aiProvider"), "claude")
        XCTAssertEqual(defaults.object(forKey: "playTones") as? Bool, false)
        XCTAssertEqual(defaults.integer(forKey: "balanceStep"), 3)
    }

    /// Numbers in presets and app rules stay within what Settings allows, wherever they came from.
    func testPresetAndRuleNumbersStayInRange() throws {
        let preset = try JSONDecoder().decode(Preset.self, from: Data(#"{"name":"x","duckingAmount":-60,"volumeLimitLevel":40,"earBalance":99}"#.utf8))
        XCTAssertEqual(preset.duckingAmount, 3)
        XCTAssertEqual(preset.volumeLimitLevel, -1)
        XCTAssertEqual(preset.earBalance, 12)
        let rule = try JSONDecoder().decode(AppRule.self, from: Data(#"{"name":"x","bundleID":"com.example","volume":90,"bass":-50,"treble":50,"position":500}"#.utf8))
        XCTAssertEqual(rule.volume, 6)
        XCTAssertEqual(rule.bass, -12)
        XCTAssertEqual(rule.treble, 12)
        XCTAssertEqual(rule.position, 100)
    }

    /// A listener that has been removed must stop being called. (Added with Apple's block
    /// form from Swift, removal silently did nothing, and listeners piled up for days.)
    func testAudioListenersAreReallyRemoved() throws {
        // A switch that belongs to this process alone; nothing else is affected.
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyUnloadingIsAllowed,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        func read() -> UInt32 {
            var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, &value)
            return value
        }
        /// Changes the switch and waits for `heard`, at most three seconds, and never
        /// less than half a second (a call that should not come is given that long).
        func flip(until heard: (() -> Bool)? = nil) {
            var value: UInt32 = read() == 0 ? 1 : 0
            AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
            let least = Date().addingTimeInterval(0.5), most = Date().addingTimeInterval(heard == nil ? 0.5 : 3)
            while Date() < least || (!(heard?() ?? true) && Date() < most) {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        let original = read()
        defer { var value = original; AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) }
        let before = AudioListeners.count
        var calls = 0
        let token = try XCTUnwrap(AudioListeners.add(system, address) { calls += 1 })
        XCTAssertEqual(AudioListeners.count, before + 1)
        flip(until: { calls > 0 })
        let whileListening = calls
        AudioListeners.remove(token)
        XCTAssertEqual(AudioListeners.count, before)
        flip()
        flip()
        XCTAssertEqual(calls, whileListening, "called after it was removed")
        // A Mac with no working audio service tells nobody anything: nothing more to check there.
        try XCTSkipIf(whileListening == 0, "the audio service sent no change here")
    }

    func testAudioMouseMapsPositionToPitchAndEar() {
        XCTAssertEqual(AudioMouse.tone(x: 0, y: 0).frequency, 200, accuracy: 0.01)
        XCTAssertEqual(AudioMouse.tone(x: 0, y: 1).frequency, 1600, accuracy: 0.01)
        XCTAssertEqual(AudioMouse.tone(x: 0, y: 0.5).pan, -1)
        XCTAssertEqual(AudioMouse.tone(x: 1, y: 0.5).pan, 1)
        XCTAssertEqual(AudioMouse.tone(x: 0.5, y: 0.5).pan, 0, accuracy: 0.0001)
    }

    func testTutorialStepsUseRealCommands() {
        XCTAssertFalse(Tutorial.lessons.isEmpty)
        for lesson in Tutorial.lessons {
            XCTAssertNotNil(KeyMap.key(for: lesson.command), "\(lesson.command) has a key to practice")
        }
    }
}

/// The Spanish, French and German translations are in the app, and every
/// translation keeps the same placeholders as the English phrase.
final class LocalizationTests: XCTestCase {
    private let languages = ["es", "fr", "de"]

    private func table(_ language: String) -> [String: String] {
        guard let path = Bundle.main.path(forResource: "Localizable", ofType: "strings",
                                          inDirectory: nil, forLocalization: language) else { return [:] }
        return NSDictionary(contentsOfFile: path) as? [String: String] ?? [:]
    }

    private func placeholders(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(@|lld|ld|d|f|\\.\\d+f)")
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { (text as NSString).substring(with: $0.range(at: 1)) }.sorted()
    }

    /// Every language carries all but a handful of the phrases. (This passed with 800 of
    /// some 2,800: two thirds of a language could have been missing.)
    func testTranslationsAreBundled() {
        let counts = languages.map { table($0).count }
        let most = counts.max() ?? 0
        XCTAssertGreaterThan(most, 2700, "the bundled tables are smaller than the catalog")
        for (language, count) in zip(languages, counts) {
            XCTAssertGreaterThanOrEqual(count, most - 5, "\(language) has \(count) phrases where another language has \(most)")
        }
    }

    func testPlaceholdersMatch() {
        for language in languages {
            // (A counted phrase keeps its wording for one and for several elsewhere, and
            // only points to it from here; the string catalog check covers those.)
            for (key, value) in table(language) where !value.contains("%#@") {
                XCTAssertEqual(placeholders(key), placeholders(value), "\(language): \(key)")
            }
        }
    }

    func testSpanishIsUsed() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let spanish = try XCTUnwrap(Bundle(path: path))
        XCTAssertNotEqual(spanish.localizedString(forKey: "Speech louder", value: nil, table: nil), "Speech louder")
    }
}

final class AppSoundTests: XCTestCase {
    func testPanKeepsLoudnessEven() {
        for position in stride(from: -100, through: 100, by: 25) {
            let routes = Mixer.pan(position)
            let left = routes[0]!.fromLeft * 2, right = routes[1]!.fromLeft * 2
            XCTAssertEqual(left * left + right * right, 1, accuracy: 0.001, "position \(position)")
        }
        XCTAssertEqual(Mixer.pan(-100)[1]!.fromLeft, 0, accuracy: 0.001)
        XCTAssertEqual(Mixer.pan(100)[0]!.fromLeft, 0, accuracy: 0.001)
    }

    func testOldPresetsStillLoad() throws {
        // A preset saved before fields were added keeps loading, with defaults for what's missing.
        let old = #"[{"id":"5E1A0001-0000-4000-8000-0000000000AA","name":"Podcast","split":"left","balance":6,"layout":"opposite","stereoOthers":false,"ducking":true}]"#
        let presets = JSONDecoder().decodeList(Preset.self, from: Data(old.utf8))
        XCTAssertEqual(presets?.count, 1)
        XCTAssertEqual(presets?.first?.name, "Podcast")
        XCTAssertEqual(presets?.first?.duckingAmount, 10)
        XCTAssertEqual(presets?.first?.oneEar, .off)
        // One unreadable entry is skipped, not the whole list.
        let mixed = #"[{"name":"Good","split":"off"},{"split":"left"}]"#
        XCTAssertEqual(JSONDecoder().decodeList(Preset.self, from: Data(mixed.utf8))?.map(\.name), ["Good"])
        XCTAssertNil(JSONDecoder().decodeList(Preset.self, from: Data("not json".utf8)))
    }

    func testOldAppRulesStillLoad() throws {
        let old = #"[{"name":"Music","bundleID":"com.apple.Music","volume":-6,"muted":false,"ear":"right"}]"#
        let rules = try JSONDecoder().decode([AppRule].self, from: Data(old.utf8))
        XCTAssertEqual(rules.first?.ear, .right)
        XCTAssertEqual(rules.first?.volume, -6)
        XCTAssertEqual(rules.first?.bass, 0)
    }

    func testToneMakesRuleNotDefault() {
        var rule = AppRule(name: "App", bundleID: "com.example.app")
        XCTAssertTrue(rule.isDefault)
        rule.treble = 3
        XCTAssertFalse(rule.isDefault)
    }

    func testShelfFilterBoostsLowSound() {
        let filter = Biquad()
        filter.setLowShelf(frequency: 250, gainDB: 12, sampleRate: 48000)
        var peak: Float = 0
        for i in 0..<48000 {
            let y = filter.process(sinf(2 * .pi * 50 * Float(i) / 48000))
            if i > 24000 { peak = max(peak, abs(y)) }
        }
        XCTAssertEqual(20 * log10f(peak), 12, accuracy: 1)
    }
}

final class BrailleAndDocumentTests: XCTestCase {
    func testUncontractedBraille() {
        XCTAssertEqual(Braille.translate("Hello, world."), ",hello1 world4")
        XCTAssertEqual(Braille.translate("NASA 2026"), ",,nasa #bjbf")
        XCTAssertEqual(Braille.translate("3.5 or 2a"), "#c4e or #b;a")
        // Capitals are signed run by run: a capital after a number keeps its sign (which is
        // what ends the number), and each part of a hyphenated word keeps its own.
        XCTAssertEqual(Braille.translate("A4B"), ",a#d,b")
        XCTAssertEqual(Braille.translate("SW1A 2AA"), ",,sw#a,a #b,,aa")
        XCTAssertEqual(Braille.translate("USB3C"), ",,usb#c,c")
        XCTAssertEqual(Braille.translate("SELF-CONTROL"), ",,self-,,control")
        XCTAssertEqual(Braille.translate("McDONALD"), ",mc,,donald")
        XCTAssertEqual(Braille.translate("\"Yes\" (no)"), "8,yes0 \"<no\">")
    }

    func testBrfPages() {
        let text = Array(repeating: "word", count: 400).joined(separator: " ")
        let pages = Braille.brf(text, width: 40, height: 25).components(separatedBy: "\u{0C}")
        XCTAssertGreaterThan(pages.count, 1)
        for page in pages {
            let lines = page.components(separatedBy: "\r\n").filter { !$0.isEmpty }
            XCTAssertLessThanOrEqual(lines.count, 25)
            XCTAssertTrue(lines.allSatisfy { $0.count <= 40 })
        }
        XCTAssertTrue(pages[1].hasPrefix(String(repeating: " ", count: 38) + "#b"))
    }

    func testUnicodeBraille() {
        XCTAssertEqual(Braille.unicode("abc"), "\u{2801}\u{2803}\u{2809}")
        XCTAssertEqual(Braille.unicode("#"), "\u{283C}")
    }

    func testWordChecks() {
        let document = """
        <w:document><w:body>
        <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>Intro</w:t></w:r></w:p>
        <w:p/><w:p/><w:p/>
        <w:p><w:r><w:drawing><wp:docPr id="1" name="Picture 1"/></w:drawing></w:r></w:p>
        <w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
        <w:p><w:hyperlink r:id="x"><w:r><w:t>click here</w:t></w:r></w:hyperlink></w:p>
        </w:body></w:document>
        """
        let findings = DocumentCheck.checkWord(["word/document.xml": Data(document.utf8)]).map(\.problem)
        XCTAssertTrue(findings.contains("The document has no title."))
        XCTAssertTrue(findings.contains("The first heading is level 2, not level 1."))
        XCTAssertTrue(findings.contains("1 picture has no description."))
        XCTAssertTrue(findings.contains("1 table has no header row."))
        XCTAssertTrue(findings.contains("Blank lines are used for spacing in 1 place."))
        XCTAssertTrue(findings.contains("1 link has unclear text."))
    }

    func testZipReader() throws {
        // A zip holding "a.txt" with "hi", stored without compression.
        let bytes: [UInt8] = [
            0x50, 0x4b, 0x03, 0x04, 0x0a, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xac, 0x2a, 0x93, 0xd8, 2, 0, 0, 0, 2, 0, 0, 0, 5, 0, 0, 0,
            0x61, 0x2e, 0x74, 0x78, 0x74, 0x68, 0x69,
            0x50, 0x4b, 0x01, 0x02, 0x14, 0, 0x0a, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xac, 0x2a, 0x93, 0xd8, 2, 0, 0, 0, 2, 0, 0, 0,
            5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x61, 0x2e, 0x74, 0x78, 0x74,
            0x50, 0x4b, 0x05, 0x06, 0, 0, 0, 0, 1, 0, 1, 0, 0x33, 0, 0, 0, 0x25, 0, 0, 0, 0, 0,
        ]
        let files = try XCTUnwrap(Zip.entries(Data(bytes)))
        XCTAssertEqual(files["a.txt"].map { String(decoding: $0, as: UTF8.self) }, "hi")
    }
}

final class AssistiveToolTests: XCTestCase {
    func testQRCodeDescriptions() {
        XCTAssertEqual(CodeReader.describe("https://www.example.com/menu?table=4"), "Link to example.com. Copied to the clipboard.")
        XCTAssertEqual(CodeReader.describe("WIFI:S:Cafe Guest;T:WPA;P:secret;;"), "Wi-Fi network Cafe Guest. The details are copied to the clipboard.")
        XCTAssertEqual(CodeReader.describe("tel:+15551234567"), "Phone number +15551234567. Copied to the clipboard.")
        XCTAssertEqual(CodeReader.describe("Table 12"), "Code says: Table 12. Copied to the clipboard.")
    }

    func testProductDescription() {
        XCTAssertEqual(CodeReader.productDescription(["product_name": "Rolled oats", "brands": "Quaker, PepsiCo", "quantity": "500 g"]),
                       "Rolled oats by Quaker, 500 g")
        XCTAssertNil(CodeReader.productDescription(["product_name": ""]))
        XCTAssertNil(CodeReader.productDescription(nil))
    }

    func testLabelReadsLargestTextFirst() {
        let lines: [(String, CGRect)] = [
            ("Take 1 tablet daily", CGRect(x: 0, y: 0.5, width: 0.5, height: 0.04)),
            ("IBUPROFEN 200 mg", CGRect(x: 0, y: 0.3, width: 0.8, height: 0.12)),
            ("Rx 4471", CGRect(x: 0, y: 0.8, width: 0.3, height: 0.03)),
        ]
        XCTAssertEqual(LabelReader.ordered(lines), ["IBUPROFEN 200 mg", "Rx 4471", "Take 1 tablet daily"])
    }

    func testDrillKeys() {
        let heading = Drill.all.first { $0.keyCode == 4 && $0.command }!
        XCTAssertTrue(heading.matches(keyCode: 4, flags: [.maskControl, .maskAlternate, .maskCommand]))
        XCTAssertFalse(heading.matches(keyCode: 4, flags: [.maskControl, .maskAlternate]))
        XCTAssertFalse(heading.matches(keyCode: 4, flags: [.maskAlternate, .maskCommand]))
        // No two drills use the same keys.
        let keys = Drill.all.map { "\($0.keyCode)-\($0.shift)-\($0.command)" }
        XCTAssertEqual(Set(keys).count, keys.count)
    }

    func testElementSignatureMatching() {
        let saved = ElementSignature(bundleID: "com.example", role: "AXButton", windowTitle: "Inbox", frame: CGRect(x: 100, y: 40, width: 24, height: 24))
        XCTAssertTrue(saved.matches(ElementSignature(bundleID: "com.example", role: "AXButton", windowTitle: "Inbox",
                                                     frame: CGRect(x: 103, y: 41, width: 24, height: 24))))
        XCTAssertFalse(saved.matches(ElementSignature(bundleID: "com.example", role: "AXButton", windowTitle: "Inbox",
                                                      frame: CGRect(x: 140, y: 40, width: 24, height: 24))))
        let named = ElementSignature(bundleID: "com.example", role: "AXButton", identifier: "send")
        XCTAssertTrue(named.matches(ElementSignature(bundleID: "com.example", role: "AXButton", identifier: "send", frame: CGRect(x: 500, y: 9, width: 1, height: 1))))
        XCTAssertFalse(named.matches(ElementSignature(bundleID: "com.other", role: "AXButton", identifier: "send")))
    }

    func testPlaceMarkerPages() {
        XCTAssertEqual(PlaceMarkers.page(for: "https://www.example.com/news/today?id=4#top"), "example.com/news/today")
        XCTAssertEqual(PlaceMarkers.page(for: "https://example.com/"), "example.com")
    }

    func testDoItChoiceParsing() {
        let choice = DoItModel.Choice("Here you go: {\"element\": 3, \"action\": \"press\", \"say\": \"Pressing Play.\"}")
        XCTAssertEqual(choice?.element, 3)
        XCTAssertEqual(choice?.action, "press")
        XCTAssertEqual(DoItModel.Choice("{\"element\": null, \"action\": \"delete\", \"say\": \"x\"}")?.action, "none")
        // A closing brace before the only opening one mustn't crash the parser.
        XCTAssertNil(DoItModel.Choice("} nothing here {"))
        XCTAssertNil(DoItModel.Choice("no json at all"))
        XCTAssertNil(DoItModel.Choice("no json here"))
    }

    func testPositionWords() {
        XCTAssertEqual(Controller.describe(position: 0), "middle")
        XCTAssertEqual(Controller.describe(position: -50), "left 50")
        XCTAssertEqual(Controller.describe(position: 100), "fully right")
    }
}

final class ProductNameTests: XCTestCase {
    func testBrandAndWeightMark() {
        XCTAssertEqual(CodeReader.productDescription(["product_name": "Nutella", "brands": "Nutella,Ferrero", "quantity": "400 g e"]), "Nutella, 400 g")
    }
}

final class TypingTrainerTests: XCTestCase {
    func testLessonsOnlyUseTaughtKeys() {
        for lesson in TypingLesson.all where lesson.kind == .keys {
            let allowed = lesson.allowed
            for item in lesson.items() {
                XCTAssertTrue(item.allSatisfy(allowed.contains), "\(lesson.id): \(item)")
            }
            XCTAssertEqual(lesson.items().count, 20, lesson.id)
        }
    }

    func testHints() {
        XCTAssertEqual(KeyHints.hint("f"), "Left index finger, home row. It has a bump.")
        XCTAssertEqual(KeyHints.hint(";"), "Right pinky, home row.")
        XCTAssertEqual(KeyHints.hint("Q"), "Left pinky, top row. Hold Shift with your right pinky.")
        XCTAssertEqual(KeyHints.hint("6"), "Right index finger, number row.")
        XCTAssertEqual(KeyHints.hint(" "), "Either thumb.")
        XCTAssertEqual(KeyHints.phonetic("m"), "mike")
    }

    func testPrompts() {
        let trainer = TypingTrainer()
        XCTAssertEqual(trainer.prompt(for: "sad"), "sad: s, a, d")
        XCTAssertEqual(trainer.prompt(for: "f"), "f, foxtrot. Left index finger, home row. It has a bump.")
        XCTAssertEqual(trainer.prompt(for: "f"), "f, foxtrot")
    }
}

final class TypingSoundTests: XCTestCase {
    func testTypingSoundsAreShortAndQuiet() {
        for kind in [TypingSound.click, .tone] {
            let samples = Tones.typingSamples(kind)
            XCTAssertLessThan(Double(samples.count) / 44100, 0.08, kind.rawValue)
            XCTAssertLessThan(samples.map(abs).max()!, 0.1, kind.rawValue)
            // Ends in silence, so a quick next key doesn't click.
            XCTAssertLessThan(abs(samples.last!), 0.002, kind.rawValue)
        }
        XCTAssertTrue(Tones.typingSamples(.none).isEmpty)
        let wrong = Tones.wrongSamples()
        XCTAssertLessThan(wrong.map(abs).max()!, 0.11)
        XCTAssertLessThan(abs(wrong.last!), 0.01)
    }
}

/// Fixes from the code audit, October 2026.
final class AuditFixTests: XCTestCase {
    override func tearDown() {
        Mixer.mainChannels = 2
        Mixer.sources = []
        Mixer.state = Mixer.State()
    }

    func testMonoDeviceKeepsBothEarsSounds() {
        Mixer.mainChannels = 1
        Mixer.sources = [.speech, .others]
        Mixer.state = Mixer.State(split: .right)
        // Speech would be on channel 1, which a mono device doesn't have: it plays on channel 0.
        XCTAssertGreaterThan(Mixer.route(source: 0, channel: 0).fromLeft, 0)
        XCTAssertGreaterThan(Mixer.route(source: 1, channel: 0).fromLeft, 0)
        XCTAssertEqual(Mixer.route(source: 0, channel: 1).fromLeft, 0)
    }

    func testCallsWithSpeechAreNotSilencedWithVoiceOver() {
        Mixer.sources = [.speech, .others, .callsWithSpeech]
        Mixer.state = Mixer.State(split: .left, speechMuted: true)
        XCTAssertEqual(Mixer.route(source: 0, channel: 0).fromLeft, 0, "VoiceOver silenced")
        XCTAssertGreaterThan(Mixer.route(source: 2, channel: 0).fromLeft, 0, "the call stays, in the speech ear")
        XCTAssertEqual(Mixer.route(source: 2, channel: 1).fromLeft, 0)
    }

    func testMedicineLabelKeepsNewLinesContainingShortOnes() {
        XCTAssertFalse(LabelReader.isRepeat("Take 5 mg twice daily", of: ["5 mg"]))
        XCTAssertTrue(LabelReader.isRepeat("IBUPROFEN 200mg", of: ["IBUPROFEN 200 mg"]))
        // A different number is a different line: the real dose after a partial reading of it.
        XCTAssertFalse(LabelReader.isRepeat("250 mg tablets", of: ["50 mg tablets"]))
        XCTAssertFalse(LabelReader.isRepeat("Take 12", of: ["Take 1"]))
        XCTAssertTrue(LabelReader.isRepeat("Take one tablet daily.", of: ["Take one tablet daily"]))
    }

    func testWordHeadingsInOtherLanguagesAndDecorativePictures() {
        let styles = """
        <w:styles><w:style w:type="paragraph" w:styleId="berschrift1"><w:name w:val="heading 1"/></w:style>
        <w:style w:type="paragraph" w:styleId="Titel"><w:name w:val="Title"/></w:style></w:styles>
        """
        XCTAssertEqual(DocumentCheck.headingLevels(styles), ["berschrift1": 1, "Titel": 0])
        let document = """
        <w:document><w:body><w:p><w:pPr><w:pStyle w:val="berschrift1"/></w:pPr><w:r><w:t>Einleitung</w:t></w:r></w:p>
        <w:p><w:r><w:drawing><wp:docPr id="1" name="Bild 1"><a:extLst><a:ext><adec:decorative xmlns:adec="http://schemas.microsoft.com/office/drawing/2017/decorative" val="1"/></a:ext></a:extLst></wp:docPr></w:drawing></w:r></w:p>
        <w:tbl><w:tr><w:tc><w:p/></w:tc><w:tc><w:p/></w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl>
        <w:p><w:r><w:br w:type="page"/></w:r></w:p><w:p/><w:p/>
        </w:body></w:document>
        """
        let findings = DocumentCheck.checkWord(["word/document.xml": Data(document.utf8), "word/styles.xml": Data(styles.utf8)]).map(\.problem)
        XCTAssertFalse(findings.contains { $0.contains("heading") }, "\(findings)")
        XCTAssertFalse(findings.contains { $0.contains("picture") }, "\(findings)")
        XCTAssertFalse(findings.contains { $0.contains("Blank lines") }, "\(findings)")
    }

    func testDamagedZipDoesNotCrash() {
        var bytes = [UInt8](repeating: 0, count: 40)
        bytes += [0x50, 0x4b, 0x05, 0x06, 0, 0, 0, 0, 1, 0, 1, 0, 0x33, 0, 0, 0, 0x20, 0, 0, 0, 0, 0]
        XCTAssertEqual(Zip.entries(Data(bytes))?.count, 0)
    }

    func testBrailleCapitalAfterNumberAndEllipsis() {
        XCTAssertEqual(Braille.translate("3D"), "#c,d")
        XCTAssertEqual(Braille.translate("3d"), "#c;d")
        XCTAssertEqual(Braille.translate("wait\u{2026}"), "wait444")
    }

    func testFeedSummariesLoseTags() {
        XCTAssertEqual(RSSFeed.plain("<p>Tom &amp; Jerry&#8217;s <b>show</b></p><br/>Part&nbsp;2"), "Tom & Jerry\u{2019}s show Part 2")
    }

    func testPlusSignsSurviveInSearches() {
        var components = URLComponents(string: "https://example.com/search")!
        components.queryItems = [.init(name: "term", value: "C++ tips")]
        XCTAssertEqual(components.encodedURL.absoluteString, "https://example.com/search?term=C%2B%2B%20tips")
    }

    func testPicturesForClaudeAreShrunk() throws {
        let image = NSImage(size: NSSize(width: 5120, height: 2880), flipped: false) { rect in
            NSColor.systemBlue.setFill(); rect.fill(); return true
        }
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let upload = ScreenPicture.forUpload(png)
        XCTAssertEqual(upload.type, "image/jpeg")
        let result = try XCTUnwrap(NSBitmapImageRep(data: upload.data))
        XCTAssertLessThanOrEqual(max(result.pixelsWide, result.pixelsHigh), 2576)
        XCTAssertLessThan(upload.data.count, 5_000_000)
        XCTAssertEqual(ScreenPicture.forUpload(Data("not a picture".utf8)).type, "image/png", "the type matches what's sent")
    }
}

final class LessonTests: XCTestCase {
    func testVOKeysWithControlOptionOrCapsLock() {
        let heading = KeyCombo(code: 4, command: true)
        XCTAssertTrue(heading.matches(keyCode: 4, flags: [.maskControl, .maskAlternate, .maskCommand]))
        XCTAssertTrue(heading.matches(keyCode: 4, flags: [.maskAlphaShift, .maskCommand], capsLockHeld: true), "Caps Lock as the VO key")
        XCTAssertFalse(heading.matches(keyCode: 4, flags: [.maskAlphaShift, .maskCommand], capsLockHeld: false),
                       "Caps Lock switched on for capitals isn't VO")
        XCTAssertFalse(heading.matches(keyCode: 4, flags: [.maskControl, .maskAlternate]))
        XCTAssertFalse(heading.matches(keyCode: 4, flags: [.maskCommand]))
        let word = KeyCombo(code: 123, vo: false, option: true)
        XCTAssertTrue(word.matches(keyCode: 123, flags: [.maskAlternate]))
        XCTAssertFalse(word.matches(keyCode: 123, flags: [.maskControl, .maskAlternate]), "VO Left Arrow isn't Option Left Arrow")
    }

    func testWrongKeysAreDescribed() {
        XCTAssertEqual(KeyCombo.describe(keyCode: 4, flags: [.maskControl, .maskAlternate, .maskCommand, .maskShift]), "VO Command Shift H")
        XCTAssertEqual(KeyCombo.describe(keyCode: 123, flags: [.maskAlternate]), "Option Left Arrow")
        XCTAssertEqual(KeyCombo.describe(keyCode: 118, flags: [.maskControl, .maskAlternate]), "VO F4")
    }

    func testEveryLessonIsComplete() {
        XCTAssertEqual(Lesson.course.count, 30)
        XCTAssertEqual(Set(Lesson.course.map(\.id)).count, 30)
        XCTAssertEqual(Lesson.levels.flatMap(\.lessons).count, 30)
        // Lesson titles are numbered in order.
        for (index, lesson) in Lesson.course.enumerated() {
            XCTAssertTrue(lesson.title.hasPrefix("\(index + 1). "), lesson.title)
        }
        XCTAssertEqual(Set(Lesson.allPractice.map(\.id)).count, Lesson.allPractice.count)
        for lesson in Lesson.all {
            guard case .explain = lesson.steps.first?.kind else { return XCTFail("\(lesson.id) starts with an explanation") }
            // A quick check can't have two tasks with the same keys.
            let combos = lesson.practice.compactMap { step -> KeyCombo? in
                if case .practice(_, _, let combo, _, _) = step.kind { return combo }
                return nil
            }
            XCTAssertEqual(Set(combos).count, combos.count, lesson.id)
        }
    }

    func testPracticePageIsWellFormed() {
        let html = PracticeWebPage.html
        XCTAssertEqual(html.components(separatedBy: "<h2").count - 1, 5)
        XCTAssertTrue(html.contains("<table>") && html.contains("<form") && html.contains("<a href"))
    }
}

final class DeeperLessonTests: XCTestCase {
    func testHintsSayWhatToHold() {
        XCTAssertEqual(LessonRunner.howToPress(KeyCombo(code: 4, command: true)),
                       "Hold Control, Option, and Command, keep holding, then press H. Control and Option are side by side at the bottom left of the keyboard.")
        XCTAssertEqual(LessonRunner.howToPress(KeyCombo(code: 48, vo: false)), "Press Tab on its own.")
        XCTAssertTrue(LessonRunner.howToPress(KeyCombo(code: 99)).hasSuffix("On a laptop, also hold Fn for the F keys."))
        XCTAssertEqual(LessonRunner.howToPress(KeyCombo(code: 37, vo: false, command: true, option: true)),
                       "Hold Option and Command, keep holding, then press L.")
    }

    func testPracticeAreaTasks() {
        let runner = LessonRunner()
        XCTAssertFalse(Mission.pressedPlay.isDone(runner))
        runner.pressedPlay = true
        XCTAssertTrue(Mission.pressedPlay.isDone(runner))
        runner.notes = " a"
        XCTAssertFalse(Mission.typedInField.isDone(runner))
        runner.notes = "hello"
        XCTAssertFalse(runner.hasTypedAFewWords(at: Date().addingTimeInterval(30)), "one word is not a few")
        runner.notes = "hello there"
        XCTAssertFalse(Mission.typedInField.isDone(runner), "still typing")
        XCTAssertFalse(runner.hasTypedAFewWords(at: Date().addingTimeInterval(3)), "someone new to it looks for the next key that long")
        XCTAssertTrue(runner.hasTypedAFewWords(at: Date().addingTimeInterval(5)))
        runner.subscribed = true
        XCTAssertTrue(Mission.checkedSubscribe.isDone(runner))
    }

    func testEveryLessonHasSomethingToDo() {
        for lesson in Lesson.all {
            let other = lesson.steps.filter {
                switch $0.kind { case .mission, .question: true; default: false }
            }
            XCTAssertFalse(lesson.practice.isEmpty && other.isEmpty, lesson.id)
        }
    }
}

final class KeyboardLayoutTests: XCTestCase {
    func testLettersMatchWhereverTheyAre() {
        // On a French keyboard, A is where Q is on a US keyboard (key code 12).
        let readAll = KeyCombo(code: 0)
        XCTAssertTrue(readAll.matches(keyCode: 12, flags: [.maskControl, .maskAlternate], letter: "a"))
        XCTAssertFalse(readAll.matches(keyCode: 0, flags: [.maskControl, .maskAlternate], letter: "q"))
        // Without a letter (US keyboard, older calls), the key is enough.
        XCTAssertTrue(readAll.matches(keyCode: 0, flags: [.maskControl, .maskAlternate]))
        // Arrows aren't letters, so they still go by key.
        XCTAssertTrue(KeyCombo(code: 124).matches(keyCode: 124, flags: [.maskControl, .maskAlternate], letter: nil))
        XCTAssertEqual(KeyCombo.describe(keyCode: 12, flags: [.maskControl, .maskAlternate], letter: "a"), "VO A")
        // VoiceOver practice too: German Z is where Y is on a US keyboard (key code 16).
        let repeatPhrase = Drill.all.first { $0.keyCode == 6 }!
        XCTAssertTrue(repeatPhrase.matches(keyCode: 16, flags: [.maskControl, .maskAlternate], letter: "z"))
    }
}

final class GoingFurtherTests: XCTestCase {
    func testSpacedPractice() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var schedule = LessonSchedule.update([:], id: "web.2", right: true, now: start)
        XCTAssertEqual(schedule["web.2"], [1, start.timeIntervalSince1970 + 86_400])
        XCTAssertTrue(LessonSchedule.due(now: start, in: schedule).isEmpty)
        XCTAssertEqual(LessonSchedule.due(now: start.addingTimeInterval(90_000), in: schedule), ["web.2"])
        schedule = LessonSchedule.update(schedule, id: "web.2", right: true, now: start)
        XCTAssertEqual(schedule["web.2"]?.first, 2, "a box up: back in 3 days")
        schedule = LessonSchedule.update(schedule, id: "web.2", right: false, now: start)
        XCTAssertEqual(schedule["web.2"], [1, start.timeIntervalSince1970], "a miss is due again straight away")
        for _ in 0..<10 { schedule = LessonSchedule.update(schedule, id: "web.2", right: true, now: start) }
        XCTAssertEqual(schedule["web.2"]?.first, 5, "the top box is the last")
    }

    func testQuestionsHaveARealAnswer() {
        for lesson in Lesson.all {
            for step in lesson.steps {
                guard case .question(let prompt, let options, let answer, let why) = step.kind else { continue }
                XCTAssertTrue((2...4).contains(options.count), prompt)
                XCTAssertTrue(options.indices.contains(answer), prompt)
                XCTAssertFalse(why.isEmpty, prompt)
            }
        }
        XCTAssertEqual(LessonRunner.spoken("Which?", ["Yes", "No"]), "Which? 1: Yes. 2: No. Press the number of your answer.")
    }

    func testControlKeys() {
        let nextTab = KeyCombo(code: 48, vo: false, control: true)
        XCTAssertTrue(nextTab.matches(keyCode: 48, flags: [.maskControl]))
        XCTAssertFalse(nextTab.matches(keyCode: 48, flags: []))
        XCTAssertFalse(nextTab.matches(keyCode: 48, flags: [.maskControl, .maskAlternate]), "that's VO Tab")
        XCTAssertEqual(LessonRunner.howToPress(KeyCombo(code: 18, vo: false, command: true, control: true)),
                       "Hold Control and Command, keep holding, then press 1.")
    }

    func testSavedDocumentNames() {
        XCTAssertTrue(Mission.title("Practice", isSavedAs: "Practice"))
        XCTAssertTrue(Mission.title("Practice.rtf", isSavedAs: "Practice"))
        XCTAssertTrue(Mission.title("Practice Budget — Edited", isSavedAs: "Practice Budget"))
        XCTAssertFalse(Mission.title("Untitled", isSavedAs: "Practice"))
        XCTAssertFalse(Mission.title("Practice Letter", isSavedAs: "Practice"), "Pages' name isn't TextEdit's")
    }

    func testIWorkLessonsCheckTheRealApps() {
        let ids = ["pages": "com.apple.iWork.Pages", "numbers": "com.apple.iWork.Numbers", "keynote": "com.apple.iWork.Keynote"]
        for (lesson, app) in ids {
            let steps = Lesson.all.first { $0.id == lesson }!.steps
            XCTAssertTrue(steps.contains { $0.kind == .mission(task: "", check: .frontApp(app), tip: "") || {
                if case .mission(_, .frontApp(let id), _) = $0.kind { return id == app } else { return false }
            }($0) }, lesson)
            XCTAssertTrue(steps.contains { if case .mission(_, .documentSaved(let id, _), _) = $0.kind { return id == app } else { return false } }, lesson)
        }
    }
}

final class LessonTeachingTests: XCTestCase {
    func testMistakesAreExplained() {
        let heading = KeyCombo(code: 4, command: true) // VO Command H
        XCTAssertEqual(LessonRunner.diagnose(expected: heading, keyCode: 4, flags: [.maskControl, .maskAlternate, .maskCommand, .maskShift], letter: "h"),
                       "Shift isn't needed.")
        XCTAssertEqual(LessonRunner.diagnose(expected: heading, keyCode: 4, flags: [.maskControl, .maskAlternate], letter: "h"),
                       "Command is needed too.")
        XCTAssertEqual(LessonRunner.diagnose(expected: heading, keyCode: 5, flags: [.maskControl, .maskAlternate, .maskCommand], letter: "g"),
                       "The key is H, not G.")
        XCTAssertEqual(LessonRunner.diagnose(expected: heading, keyCode: 4, flags: [.maskCommand], letter: "h"),
                       "You weren't holding the VO keys, Control and Option.")
        let word = KeyCombo(code: 123, vo: false, option: true) // Option Left Arrow
        XCTAssertEqual(LessonRunner.diagnose(expected: word, keyCode: 123, flags: [.maskControl, .maskAlternate], letter: nil),
                       "This one doesn't use the VO keys.")
        XCTAssertEqual(LessonRunner.diagnose(expected: word, keyCode: 123, flags: [.maskCommand], letter: nil),
                       "Option is needed too. Command isn't needed.")
    }

    func testEveryLessonHasGoalsRecapAndTrainerNotes() {
        for lesson in Lesson.all {
            XCTAssertFalse(LessonGuide.goals(lesson.id).isEmpty, lesson.id)
            XCTAssertFalse(LessonGuide.recap(lesson.id).isEmpty, lesson.id)
            XCTAssertFalse(LessonGuide.trainer(lesson.id).isEmpty, lesson.id)
        }
    }

    func testReportLines() {
        XCTAssertEqual(LessonResult(task: "Go to the Dock", keys: "VO D", tries: 1).summary, "Go to the Dock (VO D): right first time")
        XCTAssertEqual(LessonResult(task: "Go to the Dock", keys: "VO D", tries: 3).summary, "Go to the Dock (VO D): right after 3 tries")
        XCTAssertEqual(LessonResult(task: "Go to the Dock", keys: "VO D", tries: 0, skipped: true).summary, "Go to the Dock (VO D): skipped")
    }

    func testModesHaveTitles() {
        XCTAssertEqual(LessonMode.allCases.count, 2)
        XCTAssertTrue(LessonMode.allCases.allSatisfy { !$0.title.isEmpty })
    }
}

final class VoiceCommandTests: XCTestCase {
    /// What the microphone tap hands on: one channel, at the microphone's own rate (the
    /// unit that listens can't change the rate). Opening a microphone itself isn't tried
    /// here: it needs a microphone and the permission for it.
    func testTheMicrophoneIsHeardInOneChannelAtItsOwnRate() {
        func description(rate: Double, channels: UInt32) -> AudioStreamBasicDescription {
            var description = AudioStreamBasicDescription()
            description.mSampleRate = rate
            description.mChannelsPerFrame = channels
            return description
        }
        let builtIn = MicrophoneTap.heardFormat(for: description(rate: 48000, channels: 1))
        XCTAssertEqual(builtIn?.sampleRate, 48000)
        XCTAssertEqual(builtIn?.channelCount, 1)
        let wired = MicrophoneTap.heardFormat(for: description(rate: 44100, channels: 8))
        XCTAssertEqual(wired?.sampleRate, 44100)
        XCTAssertEqual(wired?.channelCount, 1, "the first channel of several")
        XCTAssertEqual(wired?.commonFormat, .pcmFormatFloat32)
        XCTAssertNil(MicrophoneTap.heardFormat(for: description(rate: 0, channels: 1)), "a device still waking gives no rate")
        XCTAssertNil(MicrophoneTap.heardFormat(for: description(rate: 48000, channels: 0)))
    }

    /// A microphone can be open, and delivering, and deliver nothing but silence: counting
    /// the pieces of sound that arrive does not show it. The loudness of what arrived does.
    func testHowLoudWhatAMicrophoneDeliveredWas() {
        func loudness(of samples: [Float]) -> Loudness {
            var loudness = Loudness()
            samples.withUnsafeBufferPointer { loudness.add($0) }
            return loudness
        }
        let nothing = Loudness()
        XCTAssertFalse(nothing.isSilence, "nothing has arrived yet, which is not the same as silence")
        XCTAssertNil(nothing.averageDecibels)
        XCTAssertEqual(nothing.described, "nothing arrived")

        let silence = loudness(of: [Float](repeating: 0, count: 512))
        XCTAssertTrue(silence.isSilence)
        XCTAssertNil(silence.loudestDecibels, "silence has no decibels")
        XCTAssertEqual(silence.described, "silence (every sample zero)")

        // As loud as a microphone can deliver: 0 dB, the top of the scale.
        let full = loudness(of: [1, -1, 1, -1])
        XCTAssertEqual(full.loudestDecibels ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(full.averageDecibels ?? 1, 0, accuracy: 0.001)

        // A tenth of that is 20 dB down. One loud moment is the loudest, not the average.
        var quiet = loudness(of: [Float](repeating: 0.1, count: 999) + [-0.5])
        XCTAssertFalse(quiet.isSilence)
        XCTAssertEqual(quiet.loudestDecibels ?? 0, -6.02, accuracy: 0.01)
        XCTAssertEqual(quiet.averageDecibels ?? 0, -19.9, accuracy: 0.1)
        XCTAssertEqual(quiet.described, "loudest -6 dB, average -20 dB")
        // Pieces add up to one measure.
        [Float](repeating: 0, count: 1000).withUnsafeBufferPointer { quiet.add($0) }
        XCTAssertEqual(quiet.samples, 2000)
        XCTAssertEqual(quiet.loudestDecibels ?? 0, -6.02, accuracy: 0.01)
        XCTAssertEqual(quiet.averageDecibels ?? 0, -22.9, accuracy: 0.1, "half of it silence: 3 dB down")
    }

    /// Voice commands measure the microphone every fifty seconds, all day. The log takes
    /// the first measure, every turn from sound to silence or back, and one in twelve besides.
    func testOnlySomeMeasuresOfLoudnessGoIntoTheLog() {
        func loudness(_ sample: Float) -> Loudness {
            var loudness = Loudness()
            [Float](repeating: sample, count: 64).withUnsafeBufferPointer { loudness.add($0) }
            return loudness
        }
        var log = LoudnessLog()
        XCTAssertTrue(log.takes(loudness(0.1)), "the first")
        let hour = (0..<71).map { _ in log.takes(loudness(0.1)) }
        XCTAssertEqual(hour.filter { $0 }.count, 5, "an hour of the same: one every ten minutes")
        XCTAssertTrue(hour[11], "the twelfth after the first")
        XCTAssertFalse(hour[0])
        // It turns silent: said at once, and not again until its turn comes or sound returns.
        XCTAssertTrue(log.takes(loudness(0)))
        XCTAssertFalse(log.takes(loudness(0)))
        XCTAssertTrue(log.takes(loudness(0.1)), "sound is back")
        XCTAssertFalse(log.takes(loudness(0.2)), "louder is not news")
    }

    func testLaunchPhrase() {
        XCTAssertTrue(VoiceCommand.isLaunchCommand("Launch VoiceOver training"))
        XCTAssertTrue(VoiceCommand.isLaunchCommand("launch voice over training"))
        XCTAssertTrue(VoiceCommand.isLaunchCommand("Open VoiceOver lessons please"))
        XCTAssertTrue(VoiceCommand.isLaunchCommand("Abrir entrenamiento de VoiceOver"))
        XCTAssertTrue(VoiceCommand.isLaunchCommand("Lancer la formation VoiceOver"))
        XCTAssertTrue(VoiceCommand.isLaunchCommand("VoiceOver-Training starten"))
        XCTAssertFalse(VoiceCommand.isLaunchCommand("Turn on VoiceOver"))
        XCTAssertFalse(VoiceCommand.isLaunchCommand("my training session tomorrow"))
    }

    func testWelcomeSuggestsTheFirstLessonNotDone() {
        let saved = Preferences.shared.lessonsDone
        defer { Preferences.shared.lessonsDone = saved }
        Preferences.shared.lessonsDone = []
        XCTAssertEqual(LessonRunner.shared.nextLesson.id, "start")
        Preferences.shared.lessonsDone = ["start", "moving"]
        XCTAssertEqual(LessonRunner.shared.nextLesson.id, "reading")
        Preferences.shared.lessonsDone = Lesson.course.map(\.id)
        XCTAssertEqual(LessonRunner.shared.nextLesson.id, "review")
    }
}

final class VoiceCommandsTests: XCTestCase {
    func testWakeWord() {
        XCTAssertEqual(VoiceCommands.command(after: "Audio Split, quiet everything."), "quiet everything")
        XCTAssertEqual(VoiceCommands.command(after: "hey AudioSplit what time is it?"), "what time is it")
        XCTAssertEqual(VoiceCommands.command(after: "Audio splits speech left"), "speech left")
        XCTAssertNil(VoiceCommands.command(after: "quiet everything"))
    }

    func testCommandsAreMatched() {
        let all = VoiceCommands.all
        func name(_ said: String) -> String? { VoiceCommands.match(said, in: all)?.name }
        XCTAssertEqual(name("speech left"), "Speech left")
        XCTAssertEqual(name("turn on voiceover please"), "Turn on VoiceOver")
        XCTAssertEqual(name("restart voiceover"), "Restart VoiceOver")
        XCTAssertEqual(name("what's using my microphone"), "What's using my microphone?")
        XCTAssertEqual(name("unmute my microphone"), "Unmute", "the longer phrase wins over mute")
        XCTAssertEqual(name("mute my microphone"), "Mute my microphone")
        XCTAssertEqual(name("what time is it"), "What time is it?")
        XCTAssertEqual(name("read this barcode"), "Read this barcode")
        XCTAssertEqual(name("what can i say"), "What can I say?")
        XCTAssertNil(name("make me a sandwich"))
        XCTAssertNotNil(VoiceCommands.match("restart voiceover", in: all)?.confirm, "restarting asks first")
        XCTAssertNotNil(VoiceCommands.match("next output device", in: all)?.confirm, "switching output asks first")
        XCTAssertNil(VoiceCommands.match("quiet everything", in: all)?.confirm)
    }

    func testPresetsByName() {
        let saved = Preferences.shared.presets
        defer { Preferences.shared.presets = saved }
        Preferences.shared.presets = Preset.defaults
        let first = Preset.defaults[0].name
        XCTAssertEqual(VoiceCommands.match("\(first) preset", in: VoiceCommands.all)?.name, "\(first) preset")
    }

    func testAnswersAndRequests() {
        XCTAssertTrue(VoiceCommands.says("Yes please", any: VoiceCommands.yes))
        XCTAssertTrue(VoiceCommands.says("no thanks", any: VoiceCommands.no))
        XCTAssertFalse(VoiceCommands.says("yesterday", any: VoiceCommands.yes), "whole words only")
        XCTAssertEqual(VoiceCommands.findRequest(in: "find the search field"), "the search field")
        XCTAssertEqual(VoiceCommands.findRequest(in: "go to the send button"), "the send button")
        XCTAssertNil(VoiceCommands.findRequest(in: "quiet everything"))
        // A command of its own that happens to start with "find" isn't a Do It for Me request.
        XCTAssertNil(VoiceCommands.findRequest(in: "find a window"))
    }

    func testWhatCanISayListsTheCommands() {
        let text = VoiceCommands.whatCanISay()
        XCTAssertTrue(text.hasPrefix("Say Audio Split, then a command."))
        XCTAssertTrue(text.contains("Turn on VoiceOver") && text.contains("Quiet everything") && text.contains("Daily practice"))
    }
}

final class DeepAuditFixTests: XCTestCase {
    func testLaunchNeedsAStartWordAndAShortPhrase() {
        XCTAssertFalse(VoiceCommand.isLaunchCommand("VoiceOver lessons window"), "VoiceOver reading the window's name")
        XCTAssertFalse(VoiceCommand.isLaunchCommand("I really liked the VoiceOver training we did last week with my trainer and I want to tell you all about it"))
    }

    func testAppNameIsNotTheWakeWord() {
        XCTAssertNil(VoiceCommands.command(after: "VoiceOver Audio Split Settings"))
        XCTAssertNil(VoiceCommands.command(after: "voice over audio split help"))
        XCTAssertEqual(VoiceCommands.command(after: "Audio Split help"), "help")
    }

    func testOneWordCommandsOnlyOnTheirOwn() {
        let all = VoiceCommands.all
        XCTAssertNotNil(VoiceCommands.match("help", in: all))
        XCTAssertNil(VoiceCommands.match("is the app I use all the time", in: all))
        XCTAssertNil(VoiceCommands.match("I need some help with this", in: all))
    }

    func testClockInTheHourThatRepeats() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        // 1 November 2026, 01:20 in the second 1 o'clock hour (after the clocks went back).
        let firstOne = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 20)))
        let secondOne = firstOne.addingTimeInterval(3600)
        for minutes in [15, 30, 60] {
            for date in [firstOne, secondOne] {
                let next = try XCTUnwrap(SystemEvents.nextClockTime(after: date, every: minutes, calendar: calendar))
                XCTAssertGreaterThan(next, date)
                XCTAssertLessThanOrEqual(next.timeIntervalSince(date), Double(minutes * 60))
            }
        }
    }

    func testBodyTextOutlineLevelIsNotAHeading() {
        let document = """
        <w:document><w:body>
        <w:p><w:pPr><w:pStyle w:val="TOCHeading"/></w:pPr><w:r><w:t>Contents</w:t></w:r></w:p>
        <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Intro</w:t></w:r></w:p>
        </w:body></w:document>
        """
        let styles = """
        <w:styles><w:style w:styleId="TOCHeading"><w:name w:val="TOC Heading"/><w:pPr><w:outlineLvl w:val="9"/></w:pPr></w:style>
        <w:style w:styleId="Heading1"><w:name w:val="heading 1"/></w:style></w:styles>
        """
        let findings = DocumentCheck.checkWord(["word/document.xml": Data(document.utf8), "word/styles.xml": Data(styles.utf8)]).map(\.problem)
        XCTAssertFalse(findings.contains { $0.contains("level 10") }, "\(findings)")
    }

    func testEmptyParagraphsBetweenTablesAreNotSpacing() {
        let table = "<w:tbl><w:tblPr><w:tblHeader/></w:tblPr><w:tr><w:tc><w:p/></w:tc></w:tr></w:tbl>"
        let document = "<w:document><w:body>" + String(repeating: table + "<w:p/>", count: 3) + "</w:body></w:document>"
        let findings = DocumentCheck.checkWord(["word/document.xml": Data(document.utf8)]).map(\.problem)
        XCTAssertFalse(findings.contains { $0.contains("Blank lines") }, "\(findings)")
    }

    func testTablesInsideTablesCountOnce() {
        let document = "<w:tbl><w:tblPr/><w:tr><w:tc><w:tbl><w:tr><w:tc><w:p/></w:tc></w:tr></w:tbl><w:p/></w:tc></w:tr></w:tbl><w:p/><w:tbl></w:tbl>"
        let ranges = DocumentCheck.outerTables(in: document)
        XCTAssertEqual(ranges.count, 2)
        XCTAssertTrue(document[ranges[0]].hasSuffix("</w:tc></w:tr></w:tbl>"))
    }

    func testMoreBrailleSigns() {
        XCTAssertEqual(Braille.translate("a_b"), "a.-b")
        XCTAssertEqual(Braille.translate("a\tb"), "a b")
        XCTAssertEqual(Braille.translate("x < y"), "x @< y")
        XCTAssertEqual(Braille.unsupported(in: "plain text, 3.5!"), 0)
        XCTAssertEqual(Braille.unsupported(in: "ß and Ω"), 1, "ß has a sign of its own in UEB; a Greek letter has none here")
    }

    func testDefaultPresetsKeepTheirIDs() {
        XCTAssertEqual(Preset.defaults.map(\.id), Preset.defaults.map(\.id))
        XCTAssertEqual(Set(Preset.defaults.map(\.id)).count, Preset.defaults.count)
        XCTAssertEqual(Preset.defaults.first?.id.uuidString, "5E1A0001-0000-4000-8000-000000000001")
    }

    func testZipReadsFromASlice() {
        // Data that doesn't start at index 0 (a slice) must still be read correctly.
        let padded = Data([0, 0, 0]) + Data("PK".utf8)
        XCTAssertNil(Zip.entries(padded.dropFirst(3)))
    }

    func testPunctuationKeysByCharacter() {
        let combo = KeyCombo(code: 47, shift: false, command: false)
        XCTAssertEqual(combo.letter, ".")
        // Judged by what was typed: a period typed with Shift on another key, as a French
        // keyboard sends it, is the period that was asked for.
        // (The combination above is with the VoiceOver keys; this one is the key alone.)
        let plain = KeyCombo(code: 47, vo: false)
        XCTAssertTrue(plain.matches(keyCode: 41, flags: .maskShift, letter: ".", capsLockHeld: false))
        XCTAssertTrue(plain.matches(keyCode: 47, flags: [], letter: ".", capsLockHeld: false))
        XCTAssertFalse(plain.matches(keyCode: 47, flags: .maskShift, letter: ">", capsLockHeld: false))
    }
}

final class UpdateCheckTests: XCTestCase {
    /// The version is read from the package's own description, as productbuild writes it.
    func testInstallerVersionIsReadFromThePackage() {
        let distribution = """
            <installer-gui-script minSpecVersion="2">
                <choice id="default" title="Test">
                    <pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg"/>
                </choice>
                <pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg" version="1.2.202611031940" installKBytes="2" updateKBytes="0">#app-component.pkg</pkg-ref>
                <pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg">
                    <bundle-version/>
                </pkg-ref>
            </installer-gui-script>
            """
        XCTAssertEqual(UpdateCheck.packageVersion(inDistribution: distribution), "1.2.202611031940")
        XCTAssertNil(UpdateCheck.packageVersion(inDistribution: "<pkg-ref id=\"com.example.other\" version=\"9.9\"/>"))
        XCTAssertNil(UpdateCheck.packageVersion(inDistribution: ""))
    }

    /// An old, genuinely signed installer under a new release must not install over a newer app.
    func testOlderInstallerIsNotNewer() {
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.3.202612010900", thanVersion: "1.2", build: "202611031940"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.2.202611050900", thanVersion: "1.2", build: "202611031940"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.2.202611031940", thanVersion: "1.2", build: "202611031940"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.1.202610241900", thanVersion: "1.2", build: "202611031940"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.2", thanVersion: "1.2", build: "202611031940"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "2.0", thanVersion: "1.2", build: "202611031940"))
        // A three-part version, as 1.4.1 was: the installer says "1.4.1.<build>".
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.1.202611301626", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.202611301051", thanVersion: "1.4.1", build: "202611301626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.5.202612010900", thanVersion: "1.4.1", build: "202611301626"))
        // 1.4.2 after 1.4.1, and after 1.4 for the copies that skipped a version.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.2.202611302200", thanVersion: "1.4.1", build: "202611301626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.2.202611302200", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.1.202611301626", thanVersion: "1.4.2", build: "202611302200"))
        // 1.4.3 after 1.4.2, and after 1.4 and 1.4.1 for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.3.202612010825", thanVersion: "1.4.2", build: "202611302159"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.3.202612010825", thanVersion: "1.4.1", build: "202611301626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.3.202612010825", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.2.202611302159", thanVersion: "1.4.3", build: "202612010825"))
        // 1.4.4 after 1.4.3, and after the earlier ones for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.4.202612011312", thanVersion: "1.4.3", build: "202612010825"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.4.202612011312", thanVersion: "1.4.2", build: "202611302159"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.4.202612011312", thanVersion: "1.4.1", build: "202611301626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.4.202612011312", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.3.202612010825", thanVersion: "1.4.4", build: "202612011312"))
        // 1.4.5 after 1.4.4, and after the earlier ones for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4.4", build: "202612011312"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4.3", build: "202612010825"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4.2", build: "202611302159"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4.1", build: "202611301626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.4.202612011312", thanVersion: "1.4.5", build: "202612011742"))
        // 1.4.6 after 1.4.5 (its GitHub build and its later TestFlight build), and after the
        // earlier ones for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.6.202612061308", thanVersion: "1.4.5", build: "202612011742"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.6.202612061308", thanVersion: "1.4.5", build: "202612041528"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.6.202612061308", thanVersion: "1.4.4", build: "202612011312"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.6.202612061308", thanVersion: "1.4", build: "202611301051"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.5.202612011742", thanVersion: "1.4.6", build: "202612061308"))
        // 1.4.7 after 1.4.6 (its GitHub build and its later TestFlight build), and after an
        // earlier one for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.7.202612071625", thanVersion: "1.4.6", build: "202612061308"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.7.202612071625", thanVersion: "1.4.6", build: "202612061338"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.7.202612071625", thanVersion: "1.4.5", build: "202612011742"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.6.202612061308", thanVersion: "1.4.7", build: "202612071625"))
        // 1.4.8 after 1.4.7 (its GitHub build and its later TestFlight build), and after an
        // earlier one for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.8.202612091602", thanVersion: "1.4.7", build: "202612071625"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.8.202612091602", thanVersion: "1.4.7", build: "202612071632"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.8.202612091602", thanVersion: "1.4.6", build: "202612061308"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.7.202612071625", thanVersion: "1.4.8", build: "202612091602"))
        // 1.4.9 after 1.4.8 (its GitHub build and its later TestFlight build), and after an
        // earlier one for the copies that skipped versions.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.9.202612281435", thanVersion: "1.4.8", build: "202612091602"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.9.202612281435", thanVersion: "1.4.8", build: "202612091626"))
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.9.202612281435", thanVersion: "1.4.7", build: "202612071625"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.8.202612091602", thanVersion: "1.4.9", build: "202612281435"))
        // Ten comes after nine, though "1.4.10" sorts before "1.4.9" as text.
        XCTAssertTrue(UpdateCheck.isNewer(packageVersion: "1.4.10.202612281511", thanVersion: "1.4.9", build: "202612281435"))
        XCTAssertFalse(UpdateCheck.isNewer(packageVersion: "1.4.9.202612281435", thanVersion: "1.4.10", build: "202612281511"))
        XCTAssertEqual(UpdateCheck.packageVersion(inDistribution: #"<pkg-ref id="com.fullcircleat.VoiceOverAudioSplit.pkg" version="1.4.1.202611301626">app-component.pkg</pkg-ref>"#),
                       "1.4.1.202611301626")
    }

    private func release(_ tag: String, notes: String = "", assets: [[String: Any]]? = nil) throws -> Data {
        let installer: [String: Any] = [
            "name": "VoiceOver-Audio-Split.pkg", "size": 3_140_711,
            "digest": "sha256:6AD579581646D62EE79BF15A3202DDAF635B60466810A2957B5BCF22FD693896",
            "browser_download_url": "https://github.com/amenathomas1997/voiceover-audio-split/releases/download/\(tag)/VoiceOver-Audio-Split.pkg",
        ]
        return try JSONSerialization.data(withJSONObject: ["tag_name": tag, "body": notes, "assets": assets ?? [installer]])
    }

    func testReadsGitHubsLatestRelease() throws {
        let found = try XCTUnwrap(UpdateCheck.parse(release("v1.2", notes: "Fixes.\n\nBuild 202611011200")))
        XCTAssertEqual(found.version, "1.2")
        XCTAssertEqual(found.build, "202611011200")
        XCTAssertEqual(found.size, 3_140_711)
        XCTAssertEqual(found.sha256, "6ad579581646d62ee79bf15a3202ddaf635b60466810a2957b5bcf22fd693896")
        XCTAssertEqual(found.installer.lastPathComponent, "VoiceOver-Audio-Split.pkg")
    }

    func testNoInstallerMeansNoUpdate() throws {
        XCTAssertNil(UpdateCheck.parse(try release("v1.2", assets: [["name": "Source.zip", "browser_download_url": "https://example.com/a.zip"]])))
        XCTAssertNil(UpdateCheck.parse(try release("v1.2", assets: [["name": "VoiceOver-Audio-Split.pkg", "browser_download_url": "http://example.com/a.pkg"]])),
                     "only over https")
        XCTAssertNil(UpdateCheck.parse(Data("not json".utf8)))
        // Only this project's own downloads on GitHub, whatever the answer names.
        XCTAssertNil(UpdateCheck.parse(try release("v1.2", assets: [["name": "VoiceOver-Audio-Split.pkg", "browser_download_url": "https://example.com/amenathomas1997/voiceover-audio-split/releases/download/v1.2/VoiceOver-Audio-Split.pkg"]])))
        XCTAssertNil(UpdateCheck.parse(try release("v1.2", assets: [["name": "VoiceOver-Audio-Split.pkg", "browser_download_url": "https://github.com/someone-else/voiceover-audio-split/releases/download/v1.2/VoiceOver-Audio-Split.pkg"]])))
    }

    func testNewerVersions() throws {
        func newer(_ tag: String, _ notes: String = "", than version: String, build: String = "202610241900") throws -> Bool {
            UpdateCheck.isNewer(try XCTUnwrap(UpdateCheck.parse(release(tag, notes: notes))), thanVersion: version, build: build)
        }
        XCTAssertTrue(try newer("v1.1", than: "1.0"))
        XCTAssertTrue(try newer("v1.0.1", than: "1.0"))
        XCTAssertTrue(try newer("v2.0", than: "1.10"))
        XCTAssertTrue(try newer("v1.10", than: "1.9"), "compared as numbers, not text")
        XCTAssertFalse(try newer("v1.0", than: "1.0"))
        XCTAssertFalse(try newer("v0.9", than: "1.0"))
        XCTAssertTrue(try newer("v1.0", "Build 202611011200", than: "1.0"), "same version, newer build")
        XCTAssertFalse(try newer("v1.0", "Build 202610241900", than: "1.0"))
        XCTAssertFalse(try newer("v1.0", "Build 202601010000", than: "1.0"))
    }

    func testNotesAsPlainText() {
        let text = UpdateCheck.plain("## Install\n\n1. Download **the installer**.\nSee the [README](https://example.com).\n\n\n\nBuild `1`")
        XCTAssertEqual(text, "Install\n\n1. Download the installer.\nSee the README.\n\nBuild 1")
    }

    func testChecksum() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("checksum-test.txt")
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try UpdateCheck.sha256(of: file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

final class UpdateSignatureTests: XCTestCase {
    private let notarized = """
    Package "VoiceOver Audio Split.pkg":
       Status: signed by a developer certificate issued by Apple for distribution
       Notarization: trusted by the Apple notary service
       Signed with a trusted timestamp on: 2026-10-24 19:27:33 +0000
       Certificate Chain:
        1. Developer ID Installer: Full Circle AT LLC (9G2D7CDZ5D)
           Expires: 2027-02-01 22:12:15 +0000
        2. Developer ID Certification Authority
           Expires: 2027-02-01 22:12:15 +0000
        3. Apple Root CA
           Expires: 2035-02-09 21:40:36 +0000
    """

    func testOurNotarizedInstallerIsTrusted() {
        XCTAssertTrue(UpdateCheck.isTrusted(signatureReport: notarized))
    }

    func testOtherSignersAndUnnotarizedPackagesAreNot() {
        XCTAssertFalse(UpdateCheck.isTrusted(signatureReport: notarized.replacingOccurrences(of: "(9G2D7CDZ5D)", with: "(ABCDE12345)")),
                       "another team's certificate")
        XCTAssertFalse(UpdateCheck.isTrusted(signatureReport: notarized.replacingOccurrences(of: "   Notarization: trusted by the Apple notary service\n", with: "")),
                       "not notarized")
        XCTAssertFalse(UpdateCheck.isTrusted(signatureReport: notarized.replacingOccurrences(of: "Developer ID Installer", with: "Apple Development")))
        XCTAssertFalse(UpdateCheck.isTrusted(signatureReport: "Package \"x.pkg\":\n   Status: package is invalid (checksum did not verify)"))
        XCTAssertFalse(UpdateCheck.isTrusted(signatureReport: ""))
    }
}
