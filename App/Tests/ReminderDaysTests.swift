// ReminderDaysTests.swift — days, parts of the day, times told by the hour and lengths with
// quarters in them, in four languages: everything the audit of 28 December 2026 found set
// for the wrong time. A reminder is set for the moment that was said, or not at all.

import XCTest
@testable import VoiceOverAudioSplit

final class ReminderDaysTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// Monday 7 December 2026, 10:00 in the morning.
    private var now: Date { at(7, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func understand(_ text: String, at moment: Date? = nil) -> ReminderParser.Understood {
        ReminderParser.understand(text, now: moment ?? now, calendar: calendar)
    }

    private func check(_ text: String, _ due: Date, _ message: String? = nil, now moment: Date? = nil, file: StaticString = #filePath, line: UInt = #line) {
        guard case .set(let reminder) = understand(text, at: moment) else {
            return XCTFail("\(text): \(understand(text, at: moment))", file: file, line: line)
        }
        XCTAssertEqual(reminder.due, due, "\(text): \(reminder.due.formatted())", file: file, line: line)
        if let message { XCTAssertEqual(reminder.message, message, text, file: file, line: line) }
    }

    func testDaysOfTheWeek() {
        check("remind me on Friday at 3 pm to call the doctor", at(11, 15), "call the doctor")
        check("remind me to call the doctor on Friday at 3 pm", at(11, 15), "call the doctor")
        check("remind me at 3 pm on Friday to call the doctor", at(11, 15), "call the doctor")
        check("remind me Friday at 9 to call the doctor", at(11, 9), "call the doctor")
        check("remind me next Wednesday at noon to eat", at(9, 12), "eat")
        check("set a reminder for Friday at 3 to call the doctor", at(11, 15), "call the doctor")
        check("on Friday at 3 remind me to call the doctor", at(11, 15), "call the doctor")
        check("recuérdame el viernes a las 3 llamar al médico", at(11, 15), "llamar al médico")
        check("rappelle-moi vendredi à 15 h d'appeler le médecin", at(11, 15), "d'appeler le médecin")
        check("rappelle-moi vendredi prochain à 15 h de manger", at(11, 15), "manger")
        check("erinnere mich am Freitag um 15 Uhr an den Arzt", at(11, 15), "den Arzt")
        check("erinnere mich Freitagabend um 8 an den Film", at(11, 20), "den Film")
        // Today is Monday: later today, or a week from now.
        check("remind me on Monday at 3 pm to call", at(7, 15), "call")
        check("remind me on Monday at 9 am to call", at(14, 9), "call")
    }

    func testDatesAndDaysAhead() {
        check("remind me on January 5 at 9 to pay the rent", at(5, 9, month: 1, year: 2027), "pay the rent")
        check("remind me on the 5th of January at 9 am to pay the rent", at(5, 9, month: 1, year: 2027), "pay the rent")
        check("remind me on December 24th at 6 pm to phone", at(24, 18), "phone")
        check("remind me on January fifth at 9 to pay", at(5, 9, month: 1, year: 2027), "pay")
        check("recuérdame el 5 de enero a las 9 pagar", at(5, 9, month: 1, year: 2027), "pagar")
        check("rappelle-moi le 5 janvier à 9 h de payer", at(5, 9, month: 1, year: 2027), "payer")
        check("erinnere mich am 5. Januar um 9 Uhr an die Miete", at(5, 9, month: 1, year: 2027), "die Miete")
        check("remind me on the 20th at 3 to call", at(20, 15), "call")
        check("remind me in 2 days at 3 pm to call", at(9, 15), "call")
        check("remind me in 2 days to call", at(9, 10), "call")
        check("remind me in a week to call", at(14, 10), "call")
        check("rappelle-moi dans une semaine de payer", at(14, 10), "payer")
        check("erinnere mich in zwei Tagen um 9 Uhr an den Arzt", at(9, 9), "den Arzt")
        check("remind me the day after tomorrow at 3 to call", at(9, 15), "call")
        check("rappelle-moi après-demain à 15 h de payer", at(9, 15), "payer")
        check("erinnere mich übermorgen um 9 an den Arzt", at(9, 9), "den Arzt")
        check("recuérdame pasado mañana a las 9 pagar", at(9, 9), "pagar")
    }

    func testPartsOfTheDay() {
        check("remind me tomorrow morning at 6 to take my pills", at(8, 6), "take my pills")
        check("remind me at 6 tomorrow morning to take my pills", at(8, 6), "take my pills")
        check("set an alarm for 6:30 tomorrow morning", at(8, 6, 30))
        check("remind me tomorrow evening at 8 to call", at(8, 20), "call")
        check("remind me tomorrow night at 9 to call", at(8, 21), "call")
        check("remind me tonight at 8 to call", at(7, 20), "call")
        check("remind me this evening at 8 to call", at(7, 20), "call")
        check("remind me tonight at midnight to sleep", at(8, 0), "sleep")
        check("remind me at 12 at night to sleep", at(8, 0), "sleep")
        check("remind me at 6 in the morning to run", at(8, 6), "run")
        check("demain à 6 h rappelle-moi de courir", at(8, 6), "courir")
        check("rappelle-moi demain à 6 h de courir", at(8, 6), "courir")
        check("rappelle-moi demain soir à 8 h de sortir", at(8, 20), "sortir")
        check("rappelle-moi ce soir à 8 h de sortir", at(7, 20), "sortir")
        check("erinnere mich morgen um 6 Uhr an das Laufen", at(8, 6), "das Laufen")
        check("erinnere mich morgen Abend um 8 Uhr an den Film", at(8, 20), "den Film")
        check("erinnere mich morgen früh um 6 an das Laufen", at(8, 6), "das Laufen")
        check("erinnere mich heute Abend um 8 an den Film", at(7, 20), "den Film")
        check("recuérdame mañana por la mañana a las 6 correr", at(8, 6), "correr")
        check("recuérdame esta noche a las 8 salir", at(7, 20), "salir")
        check("recuérdame mañana a las 9 de la noche salir", at(8, 21), "salir")
        check("erinnere mich um 22 Uhr abends an den Müll", at(7, 22), "den Müll")
    }

    /// Every way of telling a time by the hour was set for the wrong one, not refused.
    func testTimesToldByTheHour() {
        check("remind me at ten to four to call the doctor", at(7, 15, 50), "call the doctor")
        check("remind me at five past three to call the doctor", at(7, 15, 5), "call the doctor")
        check("remind me at a quarter to four to call", at(7, 15, 45), "call")
        check("remind me at quarter past 3 to call", at(7, 15, 15), "call")
        check("remind me at half past three to call", at(7, 15, 30), "call")
        check("remind me at ten to one pm to eat", at(7, 12, 50), "eat")
        check("remind me tomorrow at ten to twelve to eat", at(8, 11, 50), "eat")
        check("recuérdame a las cinco y veinte llamar", at(7, 17, 20), "llamar")
        check("recuérdame a las cinco menos cuarto llamar", at(7, 16, 45), "llamar")
        check("recuérdame a las cinco menos diez de la tarde llamar", at(7, 16, 50), "llamar")
        check("rappelle-moi à quatre heures moins le quart d'appeler", at(7, 15, 45), "d'appeler")
        check("rappelle-moi à quatre heures vingt de sortir", at(7, 16, 20), "sortir")
        check("erinnere mich um zehn vor vier an den Arzt", at(7, 15, 50), "den Arzt")
        check("erinnere mich um Viertel nach drei an den Arzt", at(7, 15, 15), "den Arzt")
        check("erinnere mich um halb vier an den Arzt", at(7, 15, 30), "den Arzt")
        check("erinnere mich um fünf vor halb vier an den Arzt", at(7, 15, 25), "den Arzt")
        // A "to" that only begins the message.
        check("remind me at ten to call the doctor", at(7, 22), "call the doctor")
        check("erinnere mich um 3 nach Hause zu gehen", at(7, 15), "nach Hause zu gehen")
    }

    func testTimesWrittenWithAColon() {
        check("remind me at 7:30am to leave", at(8, 7, 30), "leave")
        check("remind me at 3:30pm to leave", at(7, 15, 30), "leave")
        check("remind me at 3.30pm to leave", at(7, 15, 30), "leave")
        check("recuérdame a las 7:30h salir", at(7, 19, 30), "salir")
        check("erinnere mich um 15:30 Uhr an den Arzt", at(7, 15, 30), "den Arzt")
        check("Erinnerung für 15:30 Uhr", at(7, 15, 30), "")
        check("rappelle-moi à 15:30 de sortir", at(7, 15, 30), "sortir")
        check("set a reminder for 3:30 to leave", at(7, 15, 30), "leave")
        check("erinnere mich um 15.30 h an den Arzt", at(7, 15, 30), "den Arzt")
        check("recuérdame dentro de 20 minutos salir", now.addingTimeInterval(1200), "salir")
    }

    func testAlarms() {
        check("Stell den Wecker auf 7 Uhr", at(7, 19))
        check("stell den Wecker auf morgen um 7", at(8, 7))
        check("mets l'alarme à 7 h demain matin", at(8, 7))
        check("set my alarm to 7 am", at(8, 7))
        check("set an alarm for Friday at 7", at(11, 7))
        guard case .set(let short) = understand("set an alarm for 20 minutes") else { return XCTFail() }
        XCTAssertEqual(short.duration, 1200, "it was set for 8 in the evening")
        XCTAssertEqual(understand("set an alarm"), .notOne)
        XCTAssertEqual(understand("set an alarm for tomorrow"), .needsTime)
    }

    func testLengthsWithQuartersAndAnHourFifteen() {
        for (text, seconds) in ["set a timer for a quarter of an hour": 900.0, "set a timer for three quarters of an hour": 2700,
                                "set a timer for an hour and a quarter": 4500, "temporizador de una hora y cuarto": 4500,
                                "temporizador de un cuarto de hora": 900, "minuteur d'une heure et quart": 4500, "Mets un minuteur d'une heure": 3600,
                                "minuteur d'un quart d'heure": 900, "Timer für eine Viertelstunde": 900, "set a timer for 1 hour 15": 4500,
                                "minuteur d'une heure quinze": 4500, "minuteur de 1h30": 5400, "timer for half an hour": 1800,
                                "set a timer for an hour and a half": 5400, "set a timer for 2 days": 172_800] {
            guard case .set(let reminder) = understand(text) else { XCTFail("\(text): \(understand(text))"); continue }
            XCTAssertEqual(reminder.duration, seconds, text)
            XCTAssertEqual(reminder.message, "", text)
        }
        XCTAssertEqual(understand("set a timer for a third of an hour"), .notOne, "not an hour")
        check("remind me in a quarter of an hour to leave", now.addingTimeInterval(900), "leave")
        check("rappelle-moi dans un quart d'heure de sortir", now.addingTimeInterval(900), "sortir")
    }

    /// "At 8 to pack for tomorrow" was set for tomorrow, with "pack for".
    func testADayInTheMessageStaysThere() {
        check("remind me at 8 to pack for tomorrow", at(7, 20), "pack for tomorrow")
        check("erinnere mich um 20 Uhr an den Termin morgen", at(7, 20), "den Termin morgen")
        check("remind me at 3 to ask about the party on Friday", at(7, 15), "ask about the party on Friday")
        check("remind me tomorrow to call mom at 3 pm", at(8, 15), "call mom")
        check("remind me at 8 to say good morning", at(7, 20), "say good morning")
        check("remind me at 3 to do my daily practice with Anna", at(7, 15), "do my daily practice with Anna")
    }

    /// What can't be set is said, and nothing is set in its place.
    func testWhatCantBeSetIsRefused() {
        for text in ["remind me every day at 9 to take my pills", "remind me at 9 every day to take my pills", "remind me to take my pills at 9 every day",
                     "remind me daily at 9 to walk", "remind me every Friday at 3 to call", "remind me every 2 hours to drink",
                     "recuérdame todos los días a las 9 tomar la pastilla", "recuérdame cada viernes a las 3 llamar",
                     "rappelle-moi tous les jours à 9 h de marcher", "rappelle-moi chaque lundi à 9 h de marcher",
                     "erinnere mich jeden Tag um 9 Uhr an die Tabletten", "erinnere mich täglich um 9 an die Tabletten",
                     "erinnere mich jeden Morgen um 8 an die Tabletten", "erinnere mich freitags um 9 an den Müll"] {
            XCTAssertEqual(understand(text), .repeats, text)
        }
        for text in ["remind me next month at 3 pm to pay", "remind me at 3 pm next week to pay", "remind me in a month at 3 pm to pay",
                     "remind me on the weekend at 9 to clean", "remind me on 1/5 at 9 to pay", "rappelle-moi la semaine prochaine à 9 h de payer",
                     "recuérdame el mes que viene a las 9 pagar", "erinnere mich nächste Woche um 9 an die Miete",
                     "remind me in a few days at 9 to call", "remind me on Friday next week at 9 to call", "remind me on February 30 at 9 to call"] {
            XCTAssertEqual(understand(text), .otherDay, text)
        }
        XCTAssertEqual(understand("remind me tomorrow to call the doctor"), .needsTime)
        XCTAssertEqual(understand("remind me on Friday to call the doctor"), .needsTime)
        XCTAssertEqual(understand("remind me to call the doctor"), .needsTime)
        XCTAssertEqual(understand("remind me today at 9 am to call"), .passed)
        XCTAssertEqual(understand("remind me in 500 days to call"), .tooFar)
        XCTAssertEqual(understand("set a timer for 900 hours"), .tooFar)
        XCTAssertEqual(understand("what are my reminders"), .notOne)
        XCTAssertEqual(understand("remind"), .needsTime)
        XCTAssertEqual(understand("my reminder"), .notOne)
        for refused in [ReminderParser.Understood.needsTime, .repeats, .passed, .tooFar, .otherDay] { XCTAssertNotNil(refused.explanation) }
        XCTAssertNil(ReminderParser.Understood.notOne.explanation)
    }

    /// Nothing anyone types may trip the parser over the end of the words.
    func testNoTailOfWordsEndsTheApp() {
        let words = ["remind", "me", "set", "an", "alarm", "timer", "for", "at", "on", "the", "in", "a", "quarter", "half", "of", "3", "30", "ten", "to", "past", "and",
                     "hour", "minutes", "every", "next", "friday", "january", "5th", "tomorrow", "morning", "pm", "a", "m", "las", "y", "menos", "moins", "le", "halb", "vor",
                     "dentro", "de", "tous", "les", "am", "um", "uhr", "h", "from", "now", "cancel", "reminder", "o", "clock", "d'une", "l'alarme", "twenty", "hundred"]
        var generator = SplitMix(state: 28_12_2026)
        for _ in 0..<20_000 {
            let text = (0..<Int.random(in: 1...8, using: &generator)).map { _ in words.randomElement(using: &generator)! }.joined(separator: " ")
            if case .set(let reminder) = understand(text) { XCTAssertGreaterThan(reminder.due, now, text) }
            _ = ReminderParser.cancelRequest(text)
        }
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}

final class CancellingRemindersTests: XCTestCase {
    private let suite = "ReminderDaysTests.cancelling"
    private var defaults: UserDefaults!
    private var clock = Date(timeIntervalSinceReferenceDate: 818_000_000)
    private var spoken: [String] = []

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        spoken = []
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func makeModel() -> Reminders {
        Reminders(defaults: defaults, now: { [unowned self] in clock }, calendar: .current,
                  announce: { [unowned self] in spoken.append($0) }, sound: { _ in }, deliver: { _, _ in })
    }

    /// The one that was named is cancelled, and never another in its place.
    func testTheOneNamedIsCancelled() {
        let model = makeModel()
        model.handle("remind me in 5 hours to call the doctor")
        clock += 1
        model.handle("remind me in 6 hours to buy milk")
        clock += 1
        model.handle("set a timer for 10 minutes")
        clock += 1
        model.handle("set a timer for 20 minutes")
        XCTAssertEqual(model.pending.count, 4)

        XCTAssertTrue(model.handle("cancel the reminder to call the doctor"))
        XCTAssertEqual(spoken.last, "Cancelled the reminder: call the doctor.", "it cancelled the timer set last")
        XCTAssertTrue(model.handle("cancel the reminder to call the plumber"))
        XCTAssertEqual(spoken.last, "I couldn't find that reminder, so nothing was cancelled.")
        XCTAssertEqual(model.pending.count, 3)
        XCTAssertTrue(model.handle("stop the 10 minute timer"))
        XCTAssertEqual(spoken.last, "Cancelled the timer for 10 minutes.")
        XCTAssertTrue(model.handle("cancel the timer"))
        XCTAssertEqual(spoken.last, "Cancelled the timer for 20 minutes.")
        XCTAssertTrue(model.handle("cancel the timer"))
        XCTAssertEqual(spoken.last, "There's no timer to cancel.", "not the reminder that is left")
        XCTAssertEqual(model.pending.map(\.message), ["buy milk"])
        XCTAssertTrue(model.handle("cancela el recordatorio"))
        XCTAssertTrue(model.pending.isEmpty)
    }

    func testWhatIsACancelling() {
        XCTAssertEqual(ReminderParser.cancelRequest("cancel the last reminder"), .init(timer: false, about: []))
        XCTAssertEqual(ReminderParser.cancelRequest("den Timer abbrechen"), .init(timer: true, about: []))
        XCTAssertEqual(ReminderParser.cancelRequest("annule le minuteur"), .init(timer: true, about: []))
        XCTAssertNil(ReminderParser.cancelRequest("remind me in 10 minutes to cancel my timer"))
        XCTAssertNil(ReminderParser.cancelRequest("set a timer for 10 minutes"))
        XCTAssertNil(ReminderParser.cancelRequest("cancel all my timers"))
    }

    /// The confirmation always names the day, and a missed one from another day says which.
    func testTheDayIsSaid() throws {
        var calendar = Calendar.current
        calendar.timeZone = .current
        clock = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let model = makeModel()
        model.handle("remind me at 3 pm to call")
        XCTAssertTrue(spoken.last?.hasPrefix("Reminder set for today at ") == true, spoken.last ?? "")
        model.handle("remind me on Friday at 3 pm to call")
        XCTAssertTrue(spoken.last?.contains("Friday") == true, spoken.last ?? "")
        let friday = try XCTUnwrap(model.pending.last)
        clock += 7 * 86400
        let missed = model.dueText(due: [], missed: [friday])
        XCTAssertTrue(missed.contains("Friday"), missed)
        model.handle("remind me every day at 9 to walk")
        XCTAssertTrue(spoken.last?.contains("can't repeat") == true, spoken.last ?? "")
    }
}
