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

    // MARK: What the second look at the audit's repairs found

    /// Asked about or forbidden, it was set all the same: "Is my alarm set for 7?" set one.
    func testAQuestionOrADontSetsNothing() {
        for text in ["Is my alarm set for 7?", "Don't set an alarm for 7", "do I have a reminder at 3?", "is my 10 minute timer still running?",
                     "when does my 10 minute timer end?", "don't remind me at 9 to call", "will my alarm go off at 7",
                     "no pongas una alarma a las 7", "¿tengo un recordatorio a las 3?", "ne mets pas d'alarme à 7 h", "y a-t-il un rappel à 15 h",
                     "Stell keinen Wecker auf 7 Uhr", "stell den Wecker nicht auf 7 Uhr", "erinnere mich nicht um 9 an den Arzt", "läuft mein 10 Minuten Timer noch"] {
            XCTAssertEqual(understand(text), .notOne, text)
        }
        // These ask for one.
        check("don't forget to remind me at 9 pm to call", at(7, 21), "call")
        check("no olvides recordarme a las 9 de la noche llamar", at(7, 21), "llamar")
        check("n'oublie pas de me rappeler à 15 h de payer", at(7, 15), "payer")
        check("am Freitag um 15 Uhr erinnere mich an den Arzt", at(11, 15), "den Arzt")
        check("remind me at 9 pm not to eat", at(7, 21), "not to eat")
        check("can you set a timer for 10 minutes", now.addingTimeInterval(600))
    }

    /// A "no" that puts something right, a "not" about something else, and what only begins
    /// like a question.
    func testWhatIsAskedForAllTheSame() {
        for text in ["No, set a timer for 10 minutes", "no, a timer for 10 minutes", "never mind, set a timer for 10 minutes", "do you mind setting a timer for 10 minutes",
                     "I'm not feeling well, set a timer for 10 minutes", "No, pon un temporizador de 10 minutos", "kein Problem, stell einen Timer auf 10 Minuten",
                     "pas de problème, mets un minuteur de 10 minutes", "est-ce que tu peux mettre un minuteur de 10 minutes", "wait no, please set a timer for 10 minutes",
                     "wait no, timer for 10 minutes", "oh no, I need a timer for 10 minutes", "I'm not ready, can you set a timer for 10 minutes", "don't worry, set a timer for 10 minutes",
                     "Not 5 minutes, set a timer for 10 minutes", "je ne dors pas, tu peux mettre un minuteur de 10 minutes"] {
            check(text, now.addingTimeInterval(600), "")
        }
        check("no, remind me at 5 to call", at(7, 17), "call")
        check("I'm not feeling well, remind me at 5 to rest", at(7, 17), "rest")
        check("When I get home at 5, set a reminder to feed the dog", at(7, 17), "feed the dog")
        check("Have an alarm go off at 7", at(7, 19), "")
        check("is it okay to remind me at 5 to call", at(7, 17), "call")
        check("je ne me sens pas bien, rappelle-moi à 17 h de dormir", at(7, 17), "dormir")
        check("remind me not to eat at 5", at(7, 17), "not to eat")
        // The time that was turned down, or that says when something else is, isn't meant.
        check("No, not at 5, remind me at 6 to call", at(7, 18), "call")
        check("When I get home at 5, set an alarm for 6", at(7, 18), "")
        check("When I get home at 5, remind me at 6 to cook", at(7, 18), "cook")
        check("no, tomorrow remind me at 5 to call", at(8, 17), "call")
        check("no, tomorrow at 5 remind me to call", at(8, 17), "call")
        check("No quiero levantarme a las 7, pon una alarma a las 9", at(7, 21), "")
        for text in ["I don't need the 10 minute timer anymore", "never mind the alarm at 7", "don't change my alarm to 8", "I don't want another alarm at 7",
                     "Ich brauche keinen 10 Minuten Timer", "Stell auf keinen Fall einen Wecker auf 7", "No es necesario poner una alarma a las 7", "no puedes poner una alarma a las 7",
                     "Pas la peine de mettre une alarme à 7 h", "don't accidentally set an alarm for 7", "never again remind me at 5", "no longer remind me at 5 to call",
                     "I haven't set an alarm for 7", "isn't my alarm set for 7", "When did I last set an alarm for 7", "is it possible I already have a reminder at 5",
                     "Est-ce que tu peux me dire si j'ai une alarme à 7 h", "can you tell me if I have an alarm at 7", "when the pizza is in the oven set a timer for 10 minutes",
                     "I don't want you to set an alarm for 7", "no need for an alarm at 7", "no alarm at 7", "I'm not sure if I set an alarm for 7", "have you set an alarm for 7",
                     "when did you set the alarm for 7", "no quiero una alarma a las 7", "por favor no pongas una alarma a las 7", "je ne veux pas d'alarme à 7 h",
                     "ne me rappelle pas à 5 h", "ich brauche keinen Wecker um 7"] {
            XCTAssertEqual(understand(text), .notOne, text)
        }
    }

    /// "On my way home" isn't a day, and Christmas dinner may be today.
    func testWhatOnlyBeginsLikeADay() {
        check("remind me on my way home at 5 to buy milk", at(7, 17), "on my way home to buy milk")
        check("remind me on my lunch break at 12 to call", at(7, 12), "on my lunch break to call")
        check("remind me on Zoom at 3 to mute", at(7, 15), "on Zoom to mute")
        check("remind me for Christmas dinner at 3", at(7, 15), "Christmas dinner")
        check("remind me for my birthday party at 3", at(7, 15), "my birthday party")
        for text in ["remind me on Mother's Day at 9 to call", "remind me on my day off at 9 to sleep", "remind me on the holiday at 9 to call", "remind me for Christmas at 9 to call",
                     "Remind me on Fri at 3", "remind me on Dec 24 at 9 am to call", "remind me on payday at 9", "Remind me for Christmas morning at 9",
                     "Recuérdame para Navidad comprar regalos a las 9",
                     "remind me for my birthday at 9", "recuérdame para Navidad a las 9 llamar", "rappelle-moi pour Noël à 9 h d'appeler"] {
            XCTAssertEqual(understand(text), .otherDay, text)
        }
    }

    /// What only sounds like turning one off, and what can't be done.
    func testChangingAndKeepingSetNothing() {
        for text in ["turn off the 7 am alarm", "turn my 7 am alarm off", "get rid of the alarm at 7", "schalte den Wecker um 7 aus", "Wecker um 7 ausschalten"] {
            XCTAssertEqual(understand(text), .notOne, text)
        }
        for text in ["don't turn off the alarm at 7", "did you turn off the alarm at 7", "schalte den Wecker nicht aus", "leave the alarm at 7 alone", "keep the alarm at 7"] {
            XCTAssertNil(ReminderParser.cancelRequest(text), text)
            XCTAssertEqual(understand(text), .notOne, text)
        }
        for text in ["change my 7 am alarm to 8 am", "can you change the alarm to 8", "move the reminder to 5", "pause the 10 minute timer", "cambia la alarma a las 8", "change l'alarme à 8 h"] {
            XCTAssertEqual(understand(text), .changing, text)
        }
        XCTAssertNotNil(ReminderParser.Understood.changing.explanation)
        check("turn off the lights and set an alarm for 7", at(7, 19), "")
        check("stop the music and set a timer for 5 minutes", at(7, 10, 5), "")
        check("remind me at 7 to turn off the alarm", at(7, 19), "turn off the alarm")
        check("I must cancel my appointment, remind me at 5 to call", at(7, 17), "call")
        check("stell eine andere Erinnerung um 5", at(7, 17), "")
    }

    /// Of two times, the one said after the command, unless it is part of the message.
    func testTheRightOneOfTwoTimes() {
        check("I have to leave at 5, set an alarm for 4:30", at(7, 16, 30), "")
        check("I have to leave at 5, remind me at 4 to pack", at(7, 16), "pack")
        check("Tomorrow at 3 remind me that the train leaves at 5", at(8, 15), "the train leaves at 5")
        check("When I get home at 5, remind me that dinner is at 6", at(7, 17), "dinner is at 6")
        check("I have 10 minutes left, set a timer for 5 minutes", at(7, 10, 5), "")
        XCTAssertEqual(understand("I leave tomorrow at 5, set an alarm for 4:30"), .otherDay)
    }

    func testDaysWithADateOrNext() {
        for text in ["remind me on Tuesday, January 5 at 9 to pay", "recuérdame el martes 5 de enero a las 9 pagar", "rappelle-moi mardi 5 janvier à 9 h de payer",
                     "erinnere mich am Dienstag, den 5. Januar um 9 Uhr an die Miete", "remind me on January 5, Tuesday at 9 to pay", "set an alarm for Tuesday January 5 at 9"] {
            check(text, at(5, 9, month: 1, year: 2027))
        }
        XCTAssertEqual(understand("remind me on Wednesday January 5 at 9 to pay"), .otherDay, "January 5 is a Tuesday")
        XCTAssertEqual(understand("set an alarm for Tuesday January 6 at 7"), .otherDay)
        check("remind me on Friday the 11th at 9 to pay", at(11, 9), "pay")
        check("remind me on March the 5th at 9 to pay", at(5, 9, month: 3, year: 2027), "pay")
        // At 8 on a Monday, "next Monday at 9" is not in an hour.
        for text in ["remind me next Monday at 9 to call", "erinnere mich nächsten Montag um 9 an den Arzt", "recuérdame el lunes que viene a las 9 llamar",
                     "rappelle-moi lundi prochain à 9 h de payer"] { check(text, at(14, 9), now: at(7, 8)) }
        check("remind me on Monday at 9 to call", at(7, 9), "call", now: at(7, 8))
        check("remind me next Wednesday at 9 to call", at(9, 9), "call", now: at(7, 8))
        for text in ["remind me in two weeks on Friday at 3 pm to call", "In two weeks on Friday at 3 pm remind me to call",
                     "erinnere mich in zwei Wochen am Freitag um 15 Uhr an den Arzt", "rappelle-moi dans deux semaines vendredi à 15 h de payer"] {
            XCTAssertEqual(understand(text), .otherDay, text)
        }
    }

    /// Set for the next such hour, with the day left in the message.
    func testTheDayOfTheMonthBesideTheMessage() {
        let fifth = at(5, 9, month: 1, year: 2027)
        check("remind me on the 5th to pay rent at 9", fifth, "pay rent")
        check("remind me at 9 on the 5th to pay rent", fifth, "pay rent")
        check("recuérdame el 5 pagar el alquiler a las 9", fifth, "pagar el alquiler")
        check("recuérdame a las 9 el 5 pagar el alquiler", fifth, "pagar el alquiler")
        check("rappelle-moi le 5 de payer le loyer à 9 h", fifth, "payer le loyer")
        check("erinnere mich am 5. die Miete zu zahlen um 9", fifth, "die Miete zu zahlen")
        check("erinnere mich um 9 am 5. an die Miete", fifth, "die Miete")
        check("recuérdame el uno de enero a las 9 pagar", at(1, 9, month: 1, year: 2027), "pagar")
        check("recuérdame el treinta y uno de diciembre a las 9 pagar", at(31, 9), "pagar")
        check("rappelle-moi le trente et un décembre à 9 h de payer", at(31, 9), "payer")
        check("remind me at 9 on the 5th floor to look", at(7, 21), "on the 5th floor to look")
    }

    func testDaysItCantWorkOutAreRefused() {
        for text in ["remind me on New Year's Eve at 9 pm to call", "remind me at 9 pm on New Year's Eve to call", "On Christmas Eve at 9 remind me to call",
                     "remind me on my birthday at 9 to call", "recuérdame en Navidad a las 9 llamar", "rappelle-moi à Noël à 9 h d'appeler",
                     "erinnere mich an Silvester um 23 Uhr an den Sekt", "remind me at 9 at the end of the month to pay", "recuérdame a fin de mes a las 9 pagar",
                     "rappelle-moi à la fin du mois à 9 h de payer", "erinnere mich am Monatsende um 9 an die Miete", "remind me a week from Friday at 3 to call",
                     "remind me the day after Friday at 3 to call", "rappelle-moi vendredi en huit à 15 h de payer", "remind me Friday of next week at 3 to call",
                     "remind me on the first Monday of January at 9 to pay", "remind me at 9 on the last Friday of the month to pay",
                     "recuérdame el primer lunes de enero a las 9 pagar", "erinnere mich am ersten Montag im Januar um 9 an die Miete", "remind me in January at 9 to pay"] {
            XCTAssertEqual(understand(text), .otherDay, text)
        }
        for text in ["remind me at 9 on Fridays to call", "remind me at 9 on weekdays to call", "recuérdame a las 9 los sábados llamar", "recuérdame los lunes a las 9 llamar",
                     "rappelle-moi à 9 h les lundis de payer", "erinnere mich um 9 an jedem Freitag an den Müll", "recuérdame a diario a las 9 llamar",
                     "rappelle-moi en semaine à 9 h de payer"] {
            XCTAssertEqual(understand(text), .repeats, text)
        }
        for text in ["remind me 10 minutes before my meeting at 3 to prepare", "remind me 10 minutes before my meeting", "erinnere mich 10 Minuten vor dem Termin um 3",
                     "recuérdame 10 minutos antes de la reunión a las 3", "rappelle-moi 10 minutes avant la réunion à 15 h"] {
            XCTAssertEqual(understand(text), .beforeSomething, text)
        }
        XCTAssertNotNil(ReminderParser.Understood.beforeSomething.explanation)
        check("remind me ten minutes before four to call", at(7, 15, 50), "call")
        check("remind me at 3 to leave 10 minutes before the bus", at(7, 15), "leave 10 minutes before the bus")
    }

    /// Feasts, birthdays and days that are only spoken of stay in the message.
    func testWhatIsOnlySpokenOfStaysInTheMessage() {
        check("remind me at 3 the Christmas tree needs water", at(7, 15), "the Christmas tree needs water")
        check("remind me to buy the Christmas tree at 3", at(7, 15), "buy the Christmas tree")
        check("recuérdame a las 3 el cumpleaños de Ana", at(7, 15), "el cumpleaños de Ana")
        check("recuérdame a las 3 el medicamento", at(7, 15), "el medicamento")
        check("erinnere mich um 15 Uhr an den Geburtstag von Anna", at(7, 15), "den Geburtstag von Anna")
        check("remind me at 8 on the train to call Bob", at(7, 20), "on the train to call Bob")
        check("remind me at 5 at the end of the day to log off", at(7, 17), "at the end of the day to log off")
    }

    func testNoonTheMorningAndNumbersInWords() {
        check("Erinnere mich heute Mittag um 1 an den Arzt", at(7, 13), "den Arzt")
        check("erinnere mich morgen Mittag an den Arzt", at(8, 12), "den Arzt")
        check("recuérdame hoy a mediodía a la una comer", at(7, 13), "comer")
        check("set a noon reminder", at(7, 12), "")
        check("recuérdame al mediodía comer", at(7, 12), "comer")
        check("recuérdame al mediodía del viernes llamar", at(11, 12), "llamar")
        check("recuérdame a las 9 del viernes llamar", at(11, 9), "llamar")
        check("Recuérdame llamar al 22 45 67 mañana a las 9", at(8, 9), "llamar al 22 45 67")
        check("Erinnere mich am Mittag des 24. Dezember an die Tabletten", at(24, 12), "die Tabletten")
        check("recuérdame mañana al mediodía llamar", at(8, 12), "llamar")
        check("erinnere mich mittags an die Tabletten", at(7, 12), "die Tabletten")
        check("erinnere mich morgen am Mittag an den Arzt", at(8, 12), "den Arzt")
        check("remind me at ten to noon to eat", at(7, 11, 50), "eat")
        check("remind me at five to midnight to sleep", at(7, 23, 55), "sleep")
        check("rappelle-moi à midi et demi de manger", at(7, 12, 30), "manger")
        check("rappelle-moi à midi moins le quart de manger", at(7, 11, 45), "manger")
        check("rappelle-moi à minuit moins dix de dormir", at(7, 23, 50), "dormir")
        check("Remind me in the morning to take my pills at 7", at(8, 7), "take my pills")
        check("recuérdame por la mañana tomar la pastilla a las 7", at(8, 7), "tomar la pastilla")
        XCTAssertEqual(understand("remind me in the morning to take my pills"), .needsTime)
        check("Erinnere mich um 7 am Bahnhof zu sein", at(7, 19), "am Bahnhof zu sein")
        check("remind me at 7 am to run", at(8, 7), "run")
        check("recuérdame en una hora y quince llamar", at(7, 11, 15), "llamar")
        check("rappelle-moi à vingt et une heures de dormir", at(7, 21), "dormir")
        check("erinnere mich um achtzehn Uhr dreißig an den Film", at(7, 18, 30), "den Film")
        for (text, seconds) in ["Set a second timer for 10 minutes": 600.0, "pon un segundo temporizador de 10 minutos": 600, "mets une seconde minuterie de 10 minutes": 600,
                                "temporizador de dieciocho minutos": 1080, "minuteur de dix-huit minutes": 1080, "Timer für fünfundvierzig Minuten": 2700] {
            check(text, now.addingTimeInterval(seconds), "")
        }
    }

    /// Nothing anyone types may trip the parser over the end of the words.
    func testNoTailOfWordsEndsTheApp() {
        let words = ["remind", "me", "set", "an", "alarm", "timer", "for", "at", "on", "the", "in", "a", "quarter", "half", "of", "3", "30", "ten", "to", "past", "and",
                     "hour", "minutes", "every", "next", "friday", "january", "5th", "tomorrow", "morning", "pm", "a", "m", "las", "y", "menos", "moins", "le", "halb", "vor",
                     "dentro", "de", "tous", "les", "am", "um", "uhr", "h", "from", "now", "cancel", "reminder", "o", "clock", "d'une", "l'alarme", "twenty", "hundred",
                     "second", "midi", "noon", "vingt", "et", "un", "dix", "sept", "uno", "enero", "el", "les", "los", "fin", "end", "new", "years", "christmas",
                     "birthday", "last", "before", "minus", "treinta", "mittag", "mittags", "al", "not", "is", "my", "löschen", "week", "en", "huit"]
        var generator = SplitMix(state: 28_12_2026)
        for _ in 0..<30_000 {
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
        XCTAssertEqual(ReminderParser.cancelRequest("cancel the last reminder")?.kind, .reminder)
        XCTAssertEqual(ReminderParser.cancelRequest("cancel the last reminder")?.about, [])
        for text in ["den Timer abbrechen", "annule le minuteur", "no, stop the timer", "I'm not ready, stop the timer", "Can you cancel the timer", "cancel the timer now", "annule le minuteur s'il te plaît", "peux-tu annuler le minuteur maintenant",
                     "kannst du den Timer stoppen", "puedes cancelar el temporizador por favor"] {
            XCTAssertEqual(ReminderParser.cancelRequest(text)?.kind, .timer, text)
            XCTAssertEqual(ReminderParser.cancelRequest(text)?.about, [], text)
        }
        for text in ["don't cancel the timer", "did you cancel the timer", "den Timer nicht stoppen", "stoppe den Timer nicht", "no canceles el temporizador",
                     "n'annule pas le minuteur", "ne pas annuler le minuteur", "I don't want you to stop the timer",
                     "I don't think you should cancel the timer", "don't let me cancel the timer", "don't let anyone cancel the timer", "I never said cancel the timer",
                     "No vayas a cancelar el temporizador", "No puedes borrar el temporizador", "Pas la peine de supprimer le minuteur", "when I say stop, cancel the timer",
                     "Erinnerung morgen um 9 Uhr Fotos löschen"] {
            XCTAssertNil(ReminderParser.cancelRequest(text), text)
        }
        XCTAssertNotNil(ReminderParser.cancelRequest("Erinnerung um 9 Uhr löschen"))
        XCTAssertNil(ReminderParser.cancelRequest("remind me in 10 minutes to cancel my timer"))
        XCTAssertNil(ReminderParser.cancelRequest("set a timer for 10 minutes"))
        XCTAssertNil(ReminderParser.cancelRequest("cancel all my timers"))
    }

    /// "Cancel the alarm" cancelled the reminder that was set last.
    func testAnAlarmIsAKindOfItsOwn() {
        let model = makeModel()
        model.handle("remind me in 5 hours to call the doctor")
        model.handle("cancel the alarm")
        XCTAssertEqual(spoken.last, "There's no alarm to cancel.")
        clock += 1
        model.handle("set an alarm for 7 am")
        clock += 1
        model.handle("remind me in 6 hours to buy milk")
        model.handle("cancel the 8 am alarm")
        XCTAssertEqual(spoken.last, "I couldn't find that alarm, so nothing was cancelled.")
        XCTAssertEqual(model.pending.count, 3)
        model.handle("cancel my 7 am alarm")
        XCTAssertEqual(Set(model.pending.map(\.message)), ["call the doctor", "buy milk"])
        // The kind is still known after a restart of the app.
        model.handle("set an alarm for 7 am")
        let again = makeModel()
        again.handle("cancel the alarm")
        XCTAssertEqual(Set(again.pending.map(\.message)), ["call the doctor", "buy milk"])
    }

    /// An alarm was confirmed as "Reminder set for ...", and "cancel the reminder" then
    /// cancelled another.
    func testAnAlarmIsCalledOne() throws {
        clock = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let model = makeModel()
        model.handle("remind me at 5 pm to call the doctor")
        clock += 1
        model.handle("set an alarm for 7 am")
        XCTAssertTrue(spoken.last?.hasPrefix("Alarm set for ") == true, spoken.last ?? "")
        XCTAssertTrue(model.spokenList.contains("Alarm for "), model.spokenList)
        XCTAssertFalse(model.spokenList.contains("Reminder for "), model.spokenList)
        let alarm = try XCTUnwrap(model.pending.last)
        XCTAssertTrue(model.dueText(due: [alarm], missed: []).hasPrefix("Alarm: "))
        XCTAssertTrue(model.dueText(due: [], missed: [alarm]).hasPrefix("Missed alarm"))
        clock += 3 * 86400
        XCTAssertTrue(model.dueText(due: [], missed: [alarm]).hasPrefix("Missed alarm, "))
        clock -= 3 * 86400
        model.handle("cancel the 7 am reminder")
        XCTAssertTrue(spoken.last?.hasPrefix("Cancelled the alarm for ") == true, spoken.last ?? "")
        XCTAssertEqual(model.pending.map(\.message), ["call the doctor"])
        // The time may be told with the part of the day.
        for (text, cancel) in [("set an alarm for 7 tomorrow morning", "cancel the alarm for 7 tomorrow morning"), ("set an alarm for 7 am", "cancel the alarm for 7 in the morning"),
                               ("pon una alarma a las 7 de la mañana", "cancela la alarma de las 7 de la mañana"), ("mets une alarme demain à 7 h", "annule l'alarme de demain matin"),
                               ("stell einen Wecker auf morgen früh um 7", "lösche den Wecker für morgen früh"), ("set an alarm for 8 tonight", "cancel tonight's alarm")] {
            clock += 1
            model.handle(text)
            XCTAssertEqual(model.pending.count, 2, text)
            if !text.contains("tonight") {
                model.handle("cancel the alarm for 7 in the evening")
                model.handle("cancel the alarm for this evening")
                XCTAssertEqual(model.pending.count, 2, "\(text): \(spoken.last ?? "")")
            }
            model.handle(cancel)
            XCTAssertEqual(model.pending.map(\.message), ["call the doctor"], "\(cancel): \(spoken.last ?? "")")
        }
        model.handle("remind me tomorrow at 9 am to call the doctor")
        model.handle("cancel the reminder to call the doctor tomorrow morning")
        XCTAssertEqual(model.pending.count, 1, spoken.last ?? "")
        XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(model.pending.first).due, inSameDayAs: clock), "today's is the one left")
    }

    /// "Turn off the 7 am alarm" set another at 7, and "change it to 8" did as well.
    func testTurningOffIsCancelling() throws {
        for text in ["turn off the 7 am alarm", "turn my 7 am alarm off", "switch off the alarm for 7", "disable the alarm at 7", "get rid of the alarm at 7", "apaga la alarma de las 7",
                     "desactiva la alarma de las 7", "éteins l'alarme de 7 h", "désactive l'alarme de 7 h", "lösch den Wecker um 7", "schalte den Wecker um 7 aus",
                     "stell den Wecker um 7 ab", "mach bitte den Wecker um 7 aus", "Wecker um 7 ausschalten"] {
            XCTAssertEqual(ReminderParser.cancelRequest(text)?.kind, .alarm, text)
            clock = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 22)))
            let model = makeModel()
            model.handle("set an alarm for 7 am")
            XCTAssertEqual(model.pending.count, 1)
            model.handle(text)
            XCTAssertTrue(model.pending.isEmpty, "\(text): \(spoken.last ?? "")")
        }
    }

    /// The way a spoken sentence goes: found after "Audio Split", let through as a reminder,
    /// and understood as speech recognition writes it. What isn't one must match no command.
    func testTheSameBySpeech() throws {
        clock = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 21, minute: 45)))
        let model = makeModel()
        func say(_ text: String) throws -> Bool {
            let command = try XCTUnwrap(VoiceCommands.command(after: text), text), heard = try XCTUnwrap(VoiceCommands.heard(after: text), text)
            if VoiceCommands.isReminder(command), model.handle(heard) { return true }
            XCTAssertNil(VoiceCommands.match(command, in: VoiceCommands.all)?.name, text)
            return false
        }
        for off in ["Audio Split turn off the 7 AM alarm", "Audio split, turn off the 7 a.m. alarm.", "audio split turn off the 7:00 AM alarm", "AudioSplit turn my 7 AM alarm off",
                    "Audio split, cancel the alarm for 7 a.m."] {
            for on in ["Audio Split set an alarm for 7 AM", "Audio split, set an alarm for 7 a.m.", "audio split set an alarm for 7:00 AM"] {
                XCTAssertTrue(try say(on), on)
                XCTAssertEqual(model.pending.count, 1, on)
                XCTAssertTrue(try say(off), off)
                XCTAssertTrue(model.pending.isEmpty, "\(on), \(off): \(spoken.last ?? "")")
                XCTAssertTrue(spoken.last?.hasPrefix("Cancelled the alarm for tomorrow at 7:00") == true, spoken.last ?? "")
            }
        }
        for text in ["Audio Split don't set a timer for 10 minutes", "Audio split, don’t set a timer for 10 minutes.", "audio split do not set a timer for 10 minutes",
                     "Audio Split is my alarm set for 7 AM?", "Audio Split don't turn off the 7 AM alarm"] {
            XCTAssertFalse(try say(text), text)
            XCTAssertTrue(model.pending.isEmpty, text)
        }
        for text in ["Audio Split remind me on Friday at 3 to call the doctor", "Audio split, remind me on Friday at 3:00 to call the doctor.", "audio split remind me on Friday at 3 PM to call the doctor"] {
            XCTAssertTrue(try say(text), text)
            let due = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: try XCTUnwrap(model.pending.first, text).due)
            XCTAssertEqual(due, DateComponents(year: 2027, month: 1, day: 1, hour: 15, minute: 0), text)
            XCTAssertTrue(try XCTUnwrap(spoken.last).contains("Friday"), spoken.last ?? "")
            XCTAssertTrue(try say("Audio Split cancel the reminder to call the doctor"))
            XCTAssertTrue(model.pending.isEmpty, text)
        }
    }

    /// "The 7 alarm" was taken for the 7th of the month, and another alarm of today went.
    func testTheSevenAlarmIsNotTheSeventh() throws {
        clock = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let model = makeModel()
        for text in ["set an alarm for 7 tomorrow morning", "set an alarm for 9 tonight", "remind me at 5:30 pm to call the doctor", "remind me on December 9 at 8 pm to pay",
                     "remind me on the 15th at 8 am to walk", "remind me at 9 pm to read"] {
            model.handle(text)
            clock += 1
        }
        func left(after text: String) -> Int { model.handle(text); return model.pending.count }
        XCTAssertEqual(left(after: "cancel the 7 alarm"), 5)
        XCTAssertEqual(model.pending.filter { $0.alarm == true }.count, 1)
        XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(model.pending.first { $0.alarm == true }).due, inSameDayAs: clock), "the one at 9 tonight stays")
        XCTAssertEqual(left(after: "cancel the 7 alarm"), 5, spoken.last ?? "")
        XCTAssertEqual(left(after: "cancel the 9 p.m. reminder"), 4)
        XCTAssertFalse(model.pending.contains { $0.message == "read" })
        XCTAssertEqual(left(after: "cancel the reminder for the 15th"), 3)
        XCTAssertFalse(model.pending.contains { $0.message == "walk" })
        XCTAssertEqual(left(after: "cancel tonight's reminder"), 2)
        XCTAssertFalse(model.pending.contains { $0.message == "call the doctor" }, "half past five is in the evening")
    }

    /// By the day and the time together: "tomorrow's reminder", "the one for Friday at 9".
    func testOneIsFoundByItsDay() throws {
        clock = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 10)))
        let model = makeModel()
        for text in ["remind me tomorrow at 9 am to walk", "remind me on Friday at 9 am to swim", "remind me on Friday at 3 pm to read"] {
            model.handle(text)
            clock += 1
        }
        model.handle("cancel the reminder for Friday at 9 am")
        XCTAssertEqual(model.pending.map(\.message), ["walk", "read"])
        model.handle("cancel tomorrow's reminder")
        XCTAssertEqual(model.pending.map(\.message), ["read"])
        model.handle("cancel the reminder for Wednesday")
        XCTAssertEqual(model.pending.count, 1)
    }

    /// "Stop the timer", said to one that has just gone off, cancelled another still running.
    func testStoppingTheOneThatWentOffLeavesTheOthers() {
        let model = makeModel()
        model.handle("set a timer for 1 minute")
        model.handle("set a timer for 20 minutes")
        clock += 61
        model.checkDue()
        XCTAssertEqual(model.pending.count, 1)
        model.handle("stop the timer")
        XCTAssertEqual(model.pending.count, 1, spoken.last ?? "")
        XCTAssertTrue(spoken.last?.contains("already done") == true, spoken.last ?? "")
        model.handle("stop the 20 minute timer")
        XCTAssertTrue(model.pending.isEmpty)
        // One set since is the one meant.
        model.handle("set a timer for 1 minute")
        clock += 61
        model.checkDue()
        clock += 5
        model.handle("set a timer for 10 minutes")
        clock += 5
        model.handle("cancel the timer")
        XCTAssertTrue(model.pending.isEmpty, spoken.last ?? "")
        model.handle("set a timer for 20 minutes")
        clock += 120
        model.handle("stop the timer")
        XCTAssertTrue(model.pending.isEmpty, "a while later it can only be the other")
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
