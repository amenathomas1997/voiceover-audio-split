// ReminderParser.swift — understands spoken or typed requests for timers and reminders, in
// English, Spanish, French and German: "set a timer for 10 minutes", "remind me on Friday
// at 3 pm to call the doctor", "remind me tomorrow morning at 6". Pure, so it is tested.
//
// What it can't do it says, and sets nothing. Until the audit of 28 December 2026 it knew
// no day but tomorrow: "on Friday at 3" was set for the next 3 o'clock, with "on Friday"
// left in the message, so the confirmation sounded right and the reminder went off today.

import Foundation

enum ReminderParser {
    /// The longest timer accepted: a week.
    static let longest: TimeInterval = 7 * 24 * 3600
    /// The furthest ahead a reminder may be: a year.
    static let furthest: TimeInterval = 366 * 24 * 3600

    /// What came of a request.
    enum Understood: Equatable {
        case set(Reminder)
        /// Asked for, with no time of day in it.
        case needsTime
        /// "Every day at 9": they go off once.
        case repeats
        /// "Today at 9", said at 10.
        case passed
        case tooFar
        /// A day it doesn't know, such as "next month".
        case otherDay
        /// "Ten minutes before my meeting at 3": it was set for 3, or for ten minutes from now.
        case beforeSomething
        /// "Change my 7 am alarm to 8": it set another at 7.
        case changing
        /// Not a request for one.
        case notOne

        /// What is said when nothing was set; nil when one was, or none was asked for.
        var explanation: String? {
            switch self {
            case .set, .notOne: nil
            case .needsTime: String(localized: "No reminder was set, because I didn't hear a time. For example: remind me tomorrow at 9 AM to call the doctor.")
            case .repeats: String(localized: "No reminder was set, because reminders can't repeat. Name one day, for example: remind me tomorrow at 9 AM.")
            case .passed: String(localized: "No reminder was set, because that time has already passed today. Say a later time, or tomorrow.")
            case .tooFar: String(localized: "That's too far ahead, so nothing was set. A timer can be up to a week long, and a reminder up to a year ahead.")
            case .otherDay: String(localized: "No reminder was set, because I'm not sure which day you mean. Say a day of the week, or a date such as January 5.")
            case .beforeSomething: String(localized: "No reminder was set, because I can't work out a time before something else. Say the time itself, for example: remind me at 2:50 PM to leave.")
            case .changing: String(localized: "Nothing was changed, because one that is set can't be changed or paused. Cancel it, and set a new one.")
            }
        }
    }

    // MARK: Words

    private static let timerWords: Set<String> = ["timer", "timers", "countdown", "temporizador", "temporizadores",
                                                  "minuteur", "minuterie", "chrono"]
    private static let alarmWords: Set<String> = ["alarm", "alarma", "alarme", "wecker"]
    private static let reminderNouns: Set<String> = ["reminder", "recordatorio", "rappel", "erinnerung"]

    /// Whether a command has one of the words a timer or reminder starts with: the words
    /// this parser itself goes by. (The voice commands kept a list of their own, without
    /// "alarm", "countdown", "recordarme" or "erinner mich": said, those never got here.)
    static func mayBeOne(_ text: String) -> Bool {
        let words = tokenize(text).keys
        return words.contains { timerWords.contains($0) || alarmWords.contains($0) } || findTrigger(words) != nil
    }

    private static let triggers: [[String]] = [
        ["remind", "me"], ["reminder"], ["remind"],
        ["recuerdame"], ["recordatorio"], ["recordarme"],
        ["rappelle", "moi"], ["rappel"], ["rappeler"],
        ["erinnere", "mich"], ["erinner", "mich"], ["erinnerung"],
    ]
    /// Words before a length of time: "in 20 minutes".
    private static let inWords: Set<String> = ["in", "en", "dans", "within", "dentro"]
    /// Words before a clock time: "at 3 pm", "a las 3", "à 15 h", "um 15 Uhr".
    private static let atWords: Set<String> = ["at", "for", "a", "um", "para", "pour", "fur", "gegen", "vers", "sobre"]
    /// The same for an alarm, which is set "to 7", "auf 7 Uhr", "sur 7 heures".
    private static let alarmAtWords: Set<String> = atWords.union(["to", "auf", "sur", "de", "von", "of"])
    /// "At about 3", "at exactly 3".
    private static let aboutWords: Set<String> = ["about", "around", "exactly", "environ", "etwa", "punkt", "genau"]
    private static let articles: Set<String> = ["las", "la", "l"]
    private static let connectors: Set<String> = ["and", "y", "et", "und"]
    /// Words that join the time to the message: "remind me in 5 minutes *to* ...".
    private static let fillers: Set<String> = ["to", "that", "about", "of", "que", "de", "d", "dass", "zu", "an",
                                               "for", "para", "pour", "fur", "called", "named", "me", "please", "bitte"]
    private static let trailing: Set<String> = ["please", "bitte", "plait", "favor"]
    private static let halfWords: Set<String> = ["half", "media", "medio", "demi", "demie", "halbe", "halb", "halben"]
    private static let quarterWords: Set<String> = ["quarter", "quarters", "cuarto", "cuartos", "quart", "quarts", "viertel"]
    /// The hour marks that are also written after a clock time: "15 h", "15 Uhr", "15 heures".
    private static let hourMarks: Set<String> = ["h", "heure", "heures", "uhr", "hs", "hora", "horas"]

    private static let units: [String: TimeInterval] = {
        var units: [String: TimeInterval] = [:]
        for word in ["second", "seconds", "sec", "secs", "segundo", "segundos", "seconde", "secondes", "sekunde", "sekunden"] {
            units[word] = 1
        }
        for word in ["minute", "minutes", "min", "mins", "minuto", "minutos", "minuten"] { units[word] = 60 }
        for word in ["hour", "hours", "hr", "hrs", "h", "hora", "horas", "heure", "heures", "stunde", "stunden"] { units[word] = 3600 }
        for word in ["viertelstunde", "viertelstunden"] { units[word] = 900 }
        units["dreiviertelstunde"] = 2700
        return units
    }()

    /// Lengths in days, for reminders: "in 2 days", "dans une semaine".
    private static let dayUnits: [String: Int] = {
        var units: [String: Int] = [:]
        for word in ["day", "days", "dia", "dias", "jour", "jours", "tag", "tage", "tagen"] { units[word] = 1 }
        for word in ["week", "weeks", "semana", "semanas", "semaine", "semaines", "woche", "wochen"] { units[word] = 7 }
        return units
    }()

    private static let numbers: [String: Double] = {
        var numbers = baseNumbers
        for (index, name) in ["dieciseis", "diecisiete", "dieciocho", "diecinueve"].enumerated() { numbers[name] = Double(16 + index) }
        for (index, name) in ["uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve"].enumerated() {
            numbers["veinti" + name] = Double(21 + index)
        }
        numbers["veintiun"] = 21
        numbers["veintiuna"] = 21
        for (index, name) in ["sechzehn", "siebzehn", "achtzehn", "neunzehn"].enumerated() { numbers[name] = Double(16 + index) }
        // "Einundzwanzig", "fünfunddreißig".
        for (ones, name) in ["ein", "zwei", "drei", "vier", "funf", "sechs", "sieben", "acht", "neun"].enumerated() {
            for (tens, value) in ["zwanzig": 20, "dreissig": 30, "dreißig": 30, "vierzig": 40, "funfzig": 50] {
                numbers[name + "und" + tens] = Double(value + ones + 1)
            }
        }
        return numbers
    }()
    private static let baseNumbers: [String: Double] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
        "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90, "hundred": 100, "a": 1, "an": 1,
        "uno": 1, "una": 1, "un": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7,
        "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12, "trece": 13, "catorce": 14, "quince": 15,
        "veinte": 20, "veinticinco": 25, "treinta": 30, "cuarenta": 40, "cincuenta": 50, "sesenta": 60, "setenta": 70, "ochenta": 80,
        "noventa": 90, "cien": 100, "ciento": 100,
        "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
        "onze": 11, "douze": 12, "treize": 13, "quatorze": 14, "quinze": 15, "seize": 16, "vingt": 20, "vingts": 20,
        "trente": 30, "quarante": 40, "cinquante": 50, "soixante": 60, "cent": 100,
        "ein": 1, "eins": 1, "eine": 1, "einen": 1, "einer": 1, "einem": 1, "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6,
        "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwolf": 12, "dreizehn": 13, "vierzehn": 14,
        "funfzehn": 15, "zwanzig": 20, "funfundzwanzig": 25, "dreissig": 30, "dreißig": 30, "vierzig": 40, "funfzig": 50, "sechzig": 60,
        "siebzig": 70, "achtzig": 80, "neunzig": 90, "hundert": 100, "einhundert": 100,
        "eineinhalb": 1.5, "anderthalb": 1.5,
    ]
    /// "A" and "one" as the article: "a 10 minute timer" is ten minutes, not a number before another.
    private static let articleNumbers: Set<String> = ["a", "an", "un", "una", "une", "uno", "ein", "eine", "einen", "einer", "einem"]
    private static let cancelVerbs: Set<String> = [
        "cancel", "stop", "delete", "remove", "clear",
        "cancela", "cancelar", "borra", "borrar", "elimina", "eliminar", "quita", "quitar", "deten", "detener",
        "annule", "annuler", "supprime", "supprimer", "arrete", "arreter",
        "disable", "dismiss", "skip", "kill", "apaga", "apagar", "desactiva", "desactivar", "anula", "anular",
        "eteins", "eteindre", "desactive", "desactiver", "enleve", "enlever",
        "losch", "stopp", "storniere", "stornieren", "deaktiviere", "deaktivieren", "ausschalten", "abschalten", "abstellen", "ausstellen", "ausmachen",
        "losche", "loschen", "stoppe", "stoppen", "abbrechen", "brich", "beende", "beenden", "entferne", "entfernen",
    ]
    /// Words that ask about, list or cancel what's already set: said before "timer" or
    /// "reminder", the command isn't a new one.
    private static let notNewWords: Set<String> = cancelVerbs.union([
        "list", "what", "which", "how", "any", "lista", "listar", "cuales", "que", "cuanto", "cuantos",
        "liste", "lister", "quels", "quelles", "combien", "welche", "wie",
    ])

    // MARK: Requests

    /// A timer or reminder from what was said, or nil if none is to be set.
    static func parse(_ text: String, now: Date, calendar: Calendar) -> Reminder? {
        if case .set(let reminder) = understand(text, now: now, calendar: calendar) { return reminder }
        return nil
    }

    static func understand(_ text: String, now: Date, calendar: Calendar) -> Understood {
        let (words, shown) = tokenize(wholeUnits(spaced(text)))
        return understand(words, shown, now: now, calendar: calendar)
    }

    private static func understand(_ words: [String], _ shown: [String], now: Date, calendar: Calendar) -> Understood {
        guard !words.isEmpty else { return .notOne }
        // "Cancel the 10 minute timer", "how long is left on my timer", "list my reminders":
        // about ones already set. Taken as new, each of these started another timer.
        let trigger = findTrigger(words)
        let subject = words.firstIndex { timerWords.contains($0) || alarmWords.contains($0) } ?? words.count
        let noun = min(subject, trigger?.lowerBound ?? words.count)
        // ("Est-ce que tu peux mettre une alarme" is one.)
        let lead = words[..<noun], canThey = lead.contains(where: canYou.contains)
        let isVerb = trigger.map { $0.lowerBound == noun && !reminderNouns.contains(words[noun]) } ?? false
        // ("Cancel that and set a timer", "I must cancel my appointment, remind me at 5" are new.)
        let lastSetting = lead.lastIndex(where: settingVerbs.contains) ?? -1
        if lead.indices.contains(where: { index in
            notNewWords.contains(lead[index]) && !(lead[index] == "que" && canThey) && !(cancelVerbs.contains(lead[index]) && (isVerb || index < lastSetting))
        }) { return .notOne }
        if !isVerb, turningOff(words, before: noun) != nil { return .notOne }
        // "Is my alarm set for 7?" and "don't set an alarm for 7" both set one.
        guard case .asked(let start) = hear(words, before: noun, isVerb: isVerb) else { return .notOne }
        if !isVerb, let verb = lead.firstIndex(where: changingVerbs.contains), verb > lastSetting, verb == 0 || afterNo.contains(lead[verb - 1]) || ["you", "to", "du", "i"].contains(lead[verb - 1]) {
            return ["keep", "leave", "lass", "deja", "laisse", "garde"].contains(lead[verb]) ? .notOne : .changing
        }
        // "Not at 5, remind me at 6", "I leave at 5, set an alarm for 4:30": the time after the
        // command counts. "Tomorrow at 5 remind me to call" has it before, and in "at 3 remind
        // me that the train leaves at 5" the second belongs to the message.
        let from = start > 0 ? start : isVerb ? noun : max(0, lastSetting)
        if from > 0 {
            let before = Array(words[..<from]), after = Array(words[from...])
            let saysNot = start > 0 && before.contains { forbidding.contains($0) && $0 != "no" }
            let hasTime = before.indices.contains { phrase(before, $0)?.0.hasTime == true || duration(before, $0) != nil }
            if saysNot || (hasTime && trigger.map { phrase(words, $0.upperBound)?.0.hasTime == true } ?? true) {
                let own = understand(after, Array(shown[from...]), now: now, calendar: calendar)
                if saysNot { return own }
                if case .set(let new) = own {
                    // "I leave tomorrow at 5, set an alarm for 4:30": for tomorrow, or for today?
                    let namesDay = { (part: [String]) in part.indices.contains { index in phrase(part, index, forAlarm: true)?.0.day.map { $0 != .ahead(0) } ?? false } }
                    return !new.isTimer && namesDay(before) && !namesDay(after) ? .otherDay : own
                }
            }
        }
        if cancelRequest(words) != nil { return .notOne }

        if let trigger { return reminder(words, shown, trigger, now: now, calendar: calendar) }
        if let index = words.firstIndex(where: timerWords.contains) {
            // The length can come before ("a 10 minute timer") or after ("timer for 10 minutes").
            for start in words.indices where !followsNumber(words, start) && !isSecondTimer(words, start) {
                guard let (length, end) = duration(words, start) ?? days(words, start).map({ (TimeInterval($0.0) * 86400, $0.1) }),
                      length > 0 else { continue }
                guard length <= longest else { return .tooFar }
                let range = start..<end
                if repeats(words, from: 0, beside: [range]) { return .repeats }
                let rest = end > index ? Array(end..<words.count) : Array((index + 1)..<words.count)
                return .set(Reminder(due: now.addingTimeInterval(length), message: message(rest, words, shown),
                                     duration: length, created: now))
            }
            return .notOne
        }
        if words.contains(where: alarmWords.contains) { return alarm(words, now: now, calendar: calendar) }
        return .notOne
    }

    private static let changingVerbs: Set<String> = [
        "change", "move", "pause", "postpone", "reschedule", "extend", "adjust", "keep", "leave", "cambia", "cambiar", "mueve", "mover", "pausa", "pausar", "aplaza", "deja",
        "changer", "deplace", "deplacer", "decale", "decaler", "repousse", "laisse", "garde", "andere", "andern", "verschiebe", "verschieben", "pausiere", "pausieren", "lass",
    ]

    /// "Turn off the 7 am alarm", "schalte den Wecker aus", with the one word for it: each set
    /// another alarm for 7. Nil when nothing is turned off before the timer or reminder.
    private static func turningOff(_ words: [String], before noun: Int) -> [String]? {
        guard noun < words.count else { return nil }
        var changed = words
        if let index = words[..<noun].indices.first(where: { starts(words, $0, ["get", "rid", "of"]) }), !words[index..<noun].contains(where: settingVerbs.contains) {
            changed.replaceSubrange(index..<(index + 3), with: ["cancel"])
            return changed
        }
        if let index = words[..<noun].lastIndex(where: ["turn", "switch", "shut"].contains), !words[index..<noun].contains(where: settingVerbs.contains),
           let off = words[index...].firstIndex(of: "off"), off == index + 1 || off > noun {
            changed.remove(at: off)
            changed[index] = "cancel"
            return changed
        }
        let end = words.last == "bitte" ? words.count - 2 : words.count - 1
        if end > noun, ["aus", "ab"].contains(words[end]), let index = words[..<noun].lastIndex(where: ["schalte", "schalt", "mach", "mache", "stell", "stelle"].contains) {
            changed.remove(at: end)
            changed[index] = "losche"
            return changed
        }
        return nil
    }

    /// "A second timer", "un segundo temporizador", "une seconde minuterie": another one, not
    /// one that lasts a second.
    private static func isSecondTimer(_ words: [String], _ index: Int) -> Bool {
        index + 2 < words.count && articleNumbers.contains(words[index]) && ["second", "segundo", "seconde"].contains(words[index + 1])
            && timerWords.contains(words[index + 2])
    }

    // MARK: Whether one is asked for

    /// What was made of the words before the timer or reminder.
    private enum Heard: Equatable {
        /// A question about one, or a "don't": neither may set or cancel anything.
        case refused
        /// Asked for, by the words from here on. More than 0 when what comes before is about
        /// something else: "I'm not feeling well, remind me at 5".
        case asked(from: Int)
    }

    private static let forbidding: Set<String> = [
        "dont", "not", "never", "didnt", "havent", "hasnt", "hadnt", "wont", "shouldnt", "doesnt", "isnt", "neednt", "wouldnt",
        "no", "nunca", "tampoco", "ningun", "ninguna", "ne", "pas", "jamais", "aucun", "aucune",
        "nicht", "kein", "keine", "keinen", "keinem", "niemals",
    ]
    /// Those that never stand right before the verb of what they forbid, so that a command
    /// after one is another sentence: "no, set a timer", "ich schlafe nicht, stell einen Wecker".
    private static let endsBeforeACommand: Set<String> = ["no", "pas", "jamais", "nicht", "kein", "keine", "keinen", "keinem", "niemals", "nunca", "tampoco"]
    /// "Don't forget to remind me", "n'oublie pas de me rappeler": asked for all the same.
    private static let forgetting: Set<String> = ["forget", "olvides", "olvide", "oublie", "oubliez", "noublie", "noubliez", "vergiss", "vergessen"]
    private static let settingVerbs: Set<String> = [
        "set", "start", "make", "add", "create", "put", "give", "begin", "schedule", "setting", "starting", "making", "adding", "creating",
        "pon", "ponme", "poner", "ponerme", "crea", "crear", "inicia", "iniciar", "programa", "programar", "activa", "activar", "anade", "anadir",
        "mets", "mettre", "mettez", "lance", "lancer", "programme", "programmer", "cree", "creer", "demarre", "demarrer", "regle", "regler", "ajoute", "ajouter",
        "stell", "stelle", "stellen", "starte", "starten", "erstelle", "erstellen", "setze", "setzen", "mach", "mache", "machen",
    ]
    private static let canYou: Set<String> = ["peux", "pouvez", "pourrais", "pourriez", "puedes", "podrias", "kannst", "konntest"]
    /// Ways to ask that belong to the command after them.
    private static let politeStarts: [[String]] = [
        ["i", "would", "like", "you", "to"], ["i", "want", "you", "to"], ["i", "need", "you", "to"], ["id", "like", "you", "to"], ["i", "would", "like", "to"],
        ["i", "want", "to"], ["i", "need", "to"], ["id", "like", "to"], ["can", "you", "please"], ["could", "you", "please"], ["can", "you"], ["could", "you"],
        ["would", "you"], ["will", "you"], ["you", "can"], ["you", "could"], ["lets"],
    ]
    /// Right before a verb, these tie it to what was said before: "I don't want you *to* set
    /// one", "don't let *me* cancel it", "I'm not sure *I* set one".
    private static let tying: Set<String> = [
        "to", "you", "should", "let", "me", "i", "we", "they", "he", "she", "must", "can", "could", "would", "will", "shall", "or", "and", "that", "if", "whether",
        "ever", "even", "just", "already", "last", "say", "said", "mean", "meant", "ask", "asked", "told", "a", "an", "the", "my", "circumstances", "did", "do", "does", "unless", "until", "before",
        "also", "again", "longer", "dare", "anyone", "anybody", "someone", "somebody", "everyone",
        "que", "te", "yo", "tu", "o", "y", "si", "nos", "ya", "de", "d", "je", "il", "vous", "ne", "on", "ou", "et", "nous", "deja",
        "du", "dass", "ich", "man", "soll", "sollst", "wir", "oder", "und", "wenn", "ob", "mich", "mir", "schon", "sie",
    ]
    private static let unsure: Set<String> = ["sure", "certain", "think", "believe", "remember"]
    /// "No, *please* stop the timer".
    private static let afterNo: Set<String> = ["please", "just", "wait", "no", "sorry", "actually", "then", "ok", "okay", "so", "well", "oh", "por", "favor", "bitte",
                                               "s", "sil", "il", "te", "vous", "plait"]
    /// How a question begins that is also how "remind me" may: "when I'm home at 5, remind
    /// me", "am Freitag erinnere mich".
    private static let notAlwaysAsking: Set<String> = ["when", "cuando", "quand", "es", "son", "ou", "que"]

    private static func isInfinitive(_ word: String) -> Bool {
        word == "mettre" || word == "ponerme" || (word != "clear" && ["en", "ar", "er", "ir"].contains(String(word.suffix(2)))) || word.hasSuffix("ing")
    }

    /// Where a command of its own begins after `index`, if one does. The words before the
    /// timer are taken for part of the "don't" unless one is found: to set nothing is put
    /// right by saying it again, and what was set or cancelled against the user's word isn't.
    private static func command(in lead: [String], after index: Int, thenTrigger: Bool) -> Int? {
        var found: Int?
        for position in (index + 1)..<(lead.count + 1) {
            let isOne = position == lead.count ? thenTrigger
                : canYou.contains(lead[position]) || ((settingVerbs.contains(lead[position]) || cancelVerbs.contains(lead[position])) && !isInfinitive(lead[position]))
            guard isOne else { continue }
            var start = position
            if let polite = politeStarts.first(where: { position - $0.count > index && starts(lead, position - $0.count, $0) }) {
                start -= polite.count
            } else if position < lead.count, canYou.contains(lead[position]), position - 1 > index, ["tu", "vous", "du", "sie"].contains(lead[position - 1]) {
                start -= 1
            }
            // ("No puedes borrar la alarma" is a "don't", though.)
            let isYouCant = start < lead.count && canYou.contains(lead[start]) && ["no", "nunca", "tampoco"].contains(lead[start - 1])
            if !isYouCant, endsBeforeACommand.contains(lead[index]), lead[(index + 1)..<start].allSatisfy(afterNo.contains) {
                found = start
                continue
            }
            let before = lead[start - 1]
            // "Don't worry, set a timer", but not "don't accidentally set one".
            if before.count > 4, before.hasSuffix("ly") { continue }
            if start - 2 == index, lead[index] == "dont" || starts(lead, index - 1, ["do", "not"]), !["worry", "know", "panic", "care", "mind"].contains(before) { continue }
            if isYouCant || start - 1 == index || tying.contains(before) || (start < position && unsure.contains(before)) { continue }
            if forbidding.contains(before), !endsBeforeACommand.contains(before) { continue }
            found = start
        }
        if let found { return found }
        // "No, a timer for 10 minutes", "wait no, timer for 10 minutes".
        guard lead[index] == "no" else { return nil } // (English in `isOnlyNo`.)
        if index + 1 == lead.count { return index > 0 && ["espera", "bueno", "perdon", "oye", "ay"].contains(lead[index - 1]) ? lead.count : nil }
        return articleNumbers.contains(lead[index + 1]) && !starts(lead, index + 1, ["a", "las"]) && !starts(lead, index + 1, ["a", "la"]) ? index + 1 : nil
    }

    /// "Oh no, I need a timer", "wait no, timer for 10 minutes", "no, I want an alarm at 7": a
    /// "no" to something else.
    private static func isOnlyNo(_ lead: [String], _ index: Int) -> Bool {
        guard lead[index] == "no" else { return false }
        let next = index + 1 < lead.count ? lead[index + 1] : ""
        if ["i", "id", "ill"].contains(next) { return true }
        return index > 0 && ["oh", "wait", "ah", "um", "uh", "hey", "sorry", "actually", "well"].contains(lead[index - 1])
            && !["need", "more", "longer", "reason", "other"].contains(next)
    }

    /// `cancelling`: whether it is about cancelling one, and not about a new one.
    private static func hear(_ words: [String], before noun: Int, isVerb: Bool, cancelling: Bool = false) -> Heard {
        let lead = Array(words[..<min(noun, words.count)])
        let isCommand = isVerb && !["recordarme", "rappeler"].contains(words[noun])
        let forbids = lead.indices.filter { forbidding.contains(lead[$0]) && !isOnlyNo(lead, $0) }
        if !forbids.isEmpty {
            if lead.contains(where: forgetting.contains) { return .asked(from: 0) }
            var start = 0
            for index in forbids {
                guard let next = command(in: lead, after: index, thenTrigger: isCommand) else { return .refused }
                start = max(start, next)
            }
            return .asked(from: start)
        }
        // "Erinnere mich nicht um 9", "stell den Wecker nicht auf 7". ("Remind me not to eat" is one.)
        if words[min(noun, words.count)...].prefix(3).contains("nicht") { return .refused }
        // "Can you tell me if I have an alarm at 7?"
        let telling: Set<String> = ["tell", "know", "see", "check", "dire", "savoir", "decir", "decirme", "saber", "sagen", "wissen"]
        if let index = lead.indices.first(where: { telling.contains(lead[$0]) && lead[($0 + 1)...].prefix(2).contains(where: ["if", "whether", "si", "ob"].contains) }),
           command(in: lead, after: index, thenTrigger: isCommand) == nil { return .refused }
        guard let first = lead.first, first != "am" || lead.dropFirst().first == "i", VoiceCommands.isQuestion(words.joined(separator: " ")) else { return .asked(from: 0) }
        // "When I say stop, cancel the timer" and "when the pizza is in, set a timer" are for later.
        let isForLater = notAlwaysAsking.contains(first) && (cancelling || (noun < words.count && timerWords.contains(words[noun])))
        if isForLater, !(["es", "que"].contains(first)) { return .refused }
        return isAskedFor(words, lead, isVerb: isVerb, isCommand: isCommand).map { .asked(from: $0) } ?? .refused
    }

    /// What begins like a question and asks for one, and from where on: "when I get home at 5,
    /// set a reminder", "have an alarm go off at 7", "is it okay to remind me at 5", "do you
    /// mind setting a timer".
    private static func isAskedFor(_ words: [String], _ lead: [String], isVerb: Bool, isCommand: Bool) -> Int? {
        guard let first = lead.first else { return nil }
        if first == "have", lead.count > 1, ["a", "an"].contains(lead[1]) { return 0 }
        let who: Set<String> = ["i", "you", "we", "they", "he", "she", "it", "already", "last", "just", "yo", "tu", "je", "vous", "on", "ich", "du", "sie", "ya", "deja", "schon"]
        let setsOne = isVerb || lead.indices.dropFirst().contains { settingVerbs.contains(lead[$0]) && !who.contains(lead[$0 - 1]) }
        let isKind = starts(lead, 0, ["do", "you", "mind"]) || starts(lead, 0, ["es", "posible"]) || starts(lead, 0, ["est", "il", "possible"])
            || (starts(lead, 0, ["is", "it"]) && lead.count > 2 && ["ok", "okay", "alright", "fine", "possible"].contains(lead[2]))
        // "Est-ce que tu peux mettre une alarme".
        if setsOne, isKind || (lead.contains(where: canYou.contains) && !["quand", "cuando", "wann"].contains(first)) { return 0 }
        // "Ist es möglich, einen Wecker auf 7 zu stellen".
        if starts(lead, 0, ["ist", "es"]), lead.count > 2, ["ok", "okay", "moglich", "in"].contains(lead[2]), words.last.map(settingVerbs.contains) == true { return 0 }
        guard notAlwaysAsking.contains(first) else { return nil }
        // "When did I last set an alarm for 7?"
        let asking: Set<String> = ["did", "do", "does", "will", "was", "is", "are", "were", "should", "can", "could", "would", "has", "have", "had", "am",
                                   "est", "as", "ai", "a", "avez", "sont", "es", "son", "fue"]
        guard first != "when" && first != "quand" && first != "cuando" || lead.count < 2 || !asking.contains(lead[1]) else { return nil }
        if let start = command(in: lead, after: 0, thenTrigger: isCommand), start > 2 || start == lead.count { return start }
        return nil
    }

    /// "Set an alarm for 6:30 tomorrow morning", "stell den Wecker auf 7 Uhr".
    private static func alarm(_ words: [String], now: Date, calendar: Calendar) -> Understood {
        var when = When(), used: [Range<Int>] = []
        var start = 0
        while start < words.count {
            guard let (found, end) = phrase(words, start, forAlarm: true) else { start += 1; continue }
            guard let both = when.with(found) else { return .otherDay }
            when = both
            used.append(start..<end)
            start = end
        }
        if repeats(words, from: 0, beside: used) { return .repeats }
        if used.contains(where: { isOtherDay(words, beside: $0) }) { return .otherDay }
        if let length = when.length, when.day == nil {
            guard length <= longest else { return .tooFar }
            return length > 0 ? .set(Reminder(due: now.addingTimeInterval(length), message: "", duration: length, created: now, alarm: true)) : .notOne
        }
        guard when.hasTime else { return when.day == nil ? .notOne : .needsTime }
        return due(when, now: now, calendar: calendar) { Reminder(due: $0, message: "", duration: nil, created: now, alarm: true) }
    }

    private static func reminder(_ words: [String], _ shown: [String], _ trigger: Range<Int>, now: Date, calendar: Calendar) -> Understood {
        var when = When(), used: [Range<Int>] = []
        // "Tomorrow at 3 remind me to ...", "set an 8 am reminder to ...".
        let before = Array(words[..<trigger.lowerBound])
        for start in before.indices {
            guard let (found, end) = phrase(before, start, bareClock: true) else { continue }
            when = found
            used.append(start..<end)
            break
        }
        // "In the morning remind me to ... at 7."
        if used.isEmpty, let start = before.indices.first(where: { part(before, $0, afterDay: false)?.1 == before.count }) {
            when.part = part(before, start, afterDay: false)?.0
            used.append(start..<before.count)
        }
        // Right after it: "remind me tomorrow at 9 to ...".
        var next = trigger.upperBound
        if let (found, end) = phrase(words, next) ?? partOnly(words, next) ?? minutesToTheHour(words, next) {
            guard let both = when.with(found) else { return .otherDay }
            when = both
            used.append(next..<end)
            next = end
            // "In two weeks, Friday at 3": two weeks from today is a Monday.
            if found.countsFromNow, next < words.count, day(words, next, forAlarm: false) != nil { return .otherDay }
        }
        // Later on, only with a time in it: "... to call mom tomorrow at 3 pm". A day alone
        // there belongs to the message ("at 8 to pack for tomorrow" was set for tomorrow).
        if !when.hasTime {
            for start in next..<max(next, words.count) {
                guard let (found, end) = phrase(words, start), found.hasTime else { continue }
                guard let both = when.with(found) else { return .otherDay }
                when = both
                used.append(start..<end)
                break
            }
        }
        let timeAt = used.first { $0.lowerBound >= next && when.hasTime }?.lowerBound ?? (when.hasTime ? next : words.count)
        if (trigger.upperBound..<max(trigger.upperBound, timeAt)).contains(where: { isBeforeSomething(words, $0, used) }) { return .beforeSomething }
        // "Remind me to stretch 10 minutes from now."
        if !when.hasTime, when.day == nil {
            for start in next..<max(next, words.count) where !followsNumber(words, start) {
                var end: Int
                if let (length, after) = duration(words, start) {
                    when.length = length
                    end = after
                } else if let (count, after) = days(words, start), isFromNow(words, after) != nil {
                    when.day = .ahead(count)
                    when.countsFromNow = true
                    end = after
                } else { continue }
                end = isFromNow(words, end) ?? end
                used.append(start..<end)
                break
            }
        }

        if repeats(words, from: trigger.upperBound, beside: used) || (0..<trigger.lowerBound).contains(where: { repeatEnd(before, $0) != nil }) {
            return .repeats
        }
        let startsWithIt = used.contains { $0.contains(trigger.upperBound) }
        if (!startsWithIt && isOtherDay(words, at: trigger.upperBound, beforeTime: true)) || used.contains(where: { isOtherDay(words, beside: $0) }) { return .otherDay }
        // "On Christmas Eve at 9 remind me to call."
        if before.indices.contains(where: { index in !used.contains { $0.contains(index) } && isOtherDay(before, at: index, beforeTime: true) }) { return .otherDay }
        // "Remind me on ..." names a day; one that wasn't understood isn't part of the message.
        // ("On my way home at 5", "on Zoom at 3" are.)
        if !startsWithIt, trigger.upperBound < words.count, words[trigger.upperBound] == "on", mayBeADay(words, trigger.upperBound + 1) { return .otherDay }
        // "Mittags", "am Mittag": at noon, when no other time is named.
        if !when.hasTime, when.part == .midday { when.clock = ClockTime(hour: 12, minute: 0, half: .pm, explicit: true, end: 0) }
        guard when.hasTime else {
            // "Remind me to call the doctor" asks for one; "my reminder" need not.
            return when.day != nil || !reminderNouns.contains(words[trigger.lowerBound]) ? .needsTime : .notOne
        }
        let rest = (trigger.upperBound..<words.count).filter { index in !used.contains { $0.contains(index) } }
        return due(when, now: now, calendar: calendar) {
            Reminder(due: $0, message: message(rest, words, shown), duration: nil, created: now)
        }
    }

    /// Whether what follows "on" may be some day. Everything but the few things known to be
    /// none: on the wrong day, a reminder is worse than none.
    private static func mayBeADay(_ words: [String], _ index: Int) -> Bool {
        let noDays: Set<String> = ["way", "break", "lunch", "commute", "walk", "drive", "train", "bus", "plane", "flight", "phone", "iphone", "ipad", "mac", "computer", "laptop",
                                   "watch", "zoom", "teams", "slack", "facetime", "whatsapp", "messenger", "facebook", "speaker", "tv", "radio"]
        let beside = words[min(index, words.count)...].prefix(4).prefix { !["to", "at"].contains($0) }
        return !beside.contains(where: noDays.contains) || beside.contains { weekdays[$0] != nil || months[$0] != nil || dayUnits[$0] != nil }
    }

    /// "Remind me in the morning to take my pills at 7": the morning was lost, and it was set
    /// for 7 in the evening.
    private static func partOnly(_ words: [String], _ index: Int) -> (When, Int)? {
        guard index < words.count, let (half, end) = part(words, index, afterDay: false) else { return nil }
        return (When(part: half), end)
    }

    /// "Remind me ten minutes before four", without an "at".
    private static func minutesToTheHour(_ words: [String], _ index: Int) -> (When, Int)? {
        guard index < words.count, let time = beforeOrAfterTheHour(words, index) else { return nil }
        return (When(clock: time), time.end)
    }

    /// "Ten minutes before my meeting", "10 Minuten vor dem Termin". Not "in ten minutes, before ...".
    private static func isBeforeSomething(_ words: [String], _ index: Int, _ used: [Range<Int>]) -> Bool {
        guard !used.contains(where: { $0.contains(index) }), !followsNumber(words, index), index == 0 || !inWords.contains(words[index - 1]),
              let end = duration(words, index)?.1 ?? days(words, index)?.1, end < words.count else { return false }
        return ["before", "prior", "antes", "avant", "vor"].contains(words[end])
    }

    /// The words left over, without the little words that joined them to the time.
    private static func message(_ indexes: [Int], _ words: [String], _ shown: [String]) -> String {
        var indexes = indexes[...]
        var dropped = 0
        while let first = indexes.first, fillers.contains(words[first]), dropped < 2 {
            indexes = indexes.dropFirst()
            dropped += 1
        }
        while let last = indexes.last, trailing.contains(words[last]) { indexes = indexes.dropLast() }
        if let last = indexes.last, words[last] == "por" { indexes = indexes.dropLast() }
        return indexes.reduce(into: "") { text, index in
            // "d'une" was taken apart to be understood; it is kept as it was written.
            if let last = text.last, !apostrophes.contains(last) { text += " " }
            text += shown[index]
        }
    }

    // MARK: Cancelling

    /// "Cancel the reminder to call the doctor", "stop the 10 minute timer".
    struct Cancelling: Equatable {
        enum Kind { case timer, reminder, alarm }
        var kind: Kind
        /// What else was said of it: words of its message, its length or its time.
        var about: [String]
        /// The same with its little words: "in the morning" is not one without them.
        var said: [String] = []

        /// Those of the kind that was named, out of the ones waiting. An alarm is kept as a
        /// reminder without words, and "cancel the alarm" cancelled the reminder set last.
        /// An alarm is meant by "reminder" when there is no other, or none like the one named.
        func those(of pending: [Reminder]) -> [Reminder] {
            switch kind {
            case .timer: return pending.filter(\.isTimer)
            case .reminder:
                let own = pending.filter { !$0.isTimer && $0.alarm != true }
                return own.isEmpty ? pending.filter { !$0.isTimer } : own
            case .alarm:
                let own = pending.filter { $0.alarm == true }
                // One set before alarms were marked as such.
                return own.isEmpty ? pending.filter { !$0.isTimer && $0.message.isEmpty } : own
            }
        }
    }

    /// Words that say nothing of which one is meant.
    private static let smallWords: Set<String> = [
        "the", "my", "last", "latest", "this", "that", "a", "an", "to", "for", "about", "of", "at", "please", "called", "named",
        "now", "right", "away", "immediately", "again", "current", "running", "you", "me", "it", "thanks", "thank", "i", "set",
        "el", "la", "las", "mi", "ultimo", "ultima", "de", "del", "para", "que", "por", "favor", "ahora", "ya", "mismo", "gracias", "actual",
        "le", "l", "mon", "dernier", "derniere", "d", "pour", "s", "sil", "il", "te", "vous", "plait", "maintenant", "tout", "suite", "merci", "cours",
        "den", "die", "das", "meine", "meinen", "letzte", "letzten", "ab", "fur", "zu", "um", "bitte", "jetzt", "sofort", "mal", "danke", "doch",
        "laufenden", "aktuellen", "kannst", "konntest", "konnen", "du", "sie", "mir", "wieder",
    ]

    static func cancelRequest(_ text: String) -> Cancelling? { cancelRequest(tokenize(wholeUnits(spaced(text))).keys) }

    private static func cancelRequest(_ words: [String]) -> Cancelling? {
        // "Remind me to cancel the timer" is a new one.
        if let trigger = findTrigger(words), !reminderNouns.contains(words[trigger.lowerBound]) { return nil }
        let first = words.firstIndex { timerWords.contains($0) || alarmWords.contains($0) || reminderNouns.contains($0) } ?? words.count
        let words = turningOff(words, before: first) ?? words
        guard let noun = words.firstIndex(where: { timerWords.contains($0) || alarmWords.contains($0) || reminderNouns.contains($0) }),
              !["timers", "temporizadores"].contains(words[noun]) else { return nil }
        let verb = words[..<noun].lastIndex(where: cancelVerbs.contains)
        // "Stop the music and set a timer for 5 minutes."
        if let verb, words[verb..<noun].contains(where: { settingVerbs.contains($0) && !isInfinitive($0) }) { return nil }
        guard verb != nil || words.last.map(cancelVerbs.contains) == true else { return nil }
        // "Don't cancel the timer", "did you cancel the timer?", "den Timer nicht stoppen".
        guard hear(words, before: verb == nil ? words.count : noun, isVerb: false, cancelling: true) != .refused else { return nil }
        // "Erinnerung morgen um 9 Uhr Fotos löschen" is a new one, for its last word is its
        // message. "Die Erinnerung um 9 löschen" is one that there is.
        let named: Set<String> = ["die", "den", "meine", "meinen", "letzte", "letzten", "the", "my", "el", "la", "mi", "le", "mon"]
        if verb == nil, !words[..<noun].contains(where: named.contains), let time = words.indices.first(where: { phrase(words, $0)?.0.hasTime == true }), let (_, end) = phrase(words, time),
           words[end..<(words.count - 1)].contains(where: { !smallWords.contains($0) }) { return nil }
        let kind: Cancelling.Kind = timerWords.contains(words[noun]) ? .timer : alarmWords.contains(words[noun]) ? .alarm : .reminder
        // What comes before the verb is how it was asked: "can you", "kannst du".
        let said = words.indices.dropFirst(verb ?? 0).filter { !cancelVerbs.contains(words[$0]) }.map { index in
            // The place is kept: "the 7 alarm" is not "the 7th".
            if index == noun { return namedHere }
            // "Tomorrow's alarm", "Friday's reminder".
            let word = words[index], one = String(word.dropLast())
            return word.hasSuffix("s") && (weekdays[one] != nil || ["tomorrow", "today", "tonight"].contains(one)) ? one : word
        }
        return Cancelling(kind: kind, about: said.filter { !smallWords.contains($0) && $0 != namedHere }, said: said)
    }
    private static let namedHere = "|"

    /// Whether a timer or reminder, of the kind that was named, is the one meant.
    static func isMeant(_ reminder: Reminder, by request: Cancelling, now: Date, calendar: Calendar) -> Bool {
        let about = request.about
        guard !about.isEmpty else { return true }
        for start in about.indices {
            if let (length, _) = duration(about, start), let own = reminder.duration { return abs(own - length) < 1 }
        }
        let own = Set(tokenize(reminder.message).keys)
        if about.allSatisfy(own.contains) { return true }
        guard !reminder.isTimer else { return false }
        // "The reminder for Friday", "the 7 am alarm", "the alarm for 7 tomorrow morning",
        // "the reminder to call Anna tomorrow at 9".
        let said = request.said
        var index = 0
        var day: Day?, half: ClockTime.Half?, time: ClockTime?
        while index < said.count {
            let word = said[index]
            if day == nil, let found = self.day(said, index, forAlarm: false) {
                day = found.0
                half = half ?? found.1
                index = found.2
                if half == nil, index < said.count, let (part, end) = part(said, index, afterDay: true) {
                    half = part
                    index = end
                }
            } else if half == nil, let (part, end) = part(said, index, afterDay: false) {
                half = part
                index = end
            } else if time == nil, !smallWords.contains(word), !own.contains(word) || (index > 0 && atWords.contains(said[index - 1])), let found = clock(said, index) {
                time = found
                index = found.end
            } else if word == namedHere || smallWords.contains(word) || own.contains(word) || ["on", "am", "dem", "in"].contains(word) {
                index += 1
            } else { return false }
        }
        guard day != nil || time != nil || half != nil else { return false }
        let due = calendar.dateComponents([.hour, .minute], from: reminder.due)
        if let time {
            guard hours(for: time, part: half, day: nil).contains(where: { $0.hour == due.hour }), due.minute == time.minute else { return false }
        } else if let half, let hour = due.hour {
            let fits = switch half {
            case .am: hour < 12
            case .pm: hour >= 12
            case .night: hour >= 17 || hour < 5
            case .midday: (11..<15).contains(hour)
            }
            guard fits else { return false }
        }
        return day.map { isOn($0, reminder.due, now: now, calendar: calendar) } ?? true
    }

    private static func isOn(_ day: Day, _ date: Date, now: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        switch day {
        case .ahead(let count): return calendar.date(byAdding: .day, value: count, to: now).map { calendar.isDate($0, inSameDayAs: date) } ?? false
        case .weekday(let weekday, _): return parts.weekday == weekday
        case .dayOfMonth(let number, _): return parts.day == number
        case .date(let month, let number, let year, _): return parts.month == month && parts.day == number && (year == nil || year == parts.year)
        }
    }

    // MARK: Text into words

    /// "7:30am" as "7:30 am", "15:30h" as "15:30 h": joined, the minutes and the half of the
    /// day were both lost, and 7:30 in the morning became 7 in the evening.
    static func spaced(_ text: String) -> String {
        text.replacingOccurrences(of: #"(\d{1,2}[:.]\d{2})(?=(?:am|pm|a\.m|p\.m|h|uhr)\b)"#, with: "$1 ",
                                  options: [.regularExpression, .caseInsensitive])
    }

    /// "1.5 hours" as "90 minutes", "2,5 Stunden" as "150 minutes". Punctuation separates
    /// words, so left as written "1.5 hours" was "1" and "5 hours", and set five hours.
    /// Only before a unit of time: "3.30 pm" stays a clock time, and so does "15.30 h".
    static func wholeUnits(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)([.,])(\d+)(\s*)(\p{L}+)"#) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: result), let before = Range(match.range(at: 1), in: result),
                  let mark = Range(match.range(at: 2), in: result),
                  let after = Range(match.range(at: 3), in: result), let word = Range(match.range(at: 5), in: result) else { continue }
            let key = result[word].lowercased().folding(options: .diacriticInsensitive, locale: nil)
            guard let unit = units[key], let value = Double("\(result[before]).\(result[after])") else { continue }
            if key == "h", result[mark] == ".", result[after].count == 2 { continue }
            let seconds = (value * unit).rounded()
            let words = seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(seconds / 60)) minutes" : "\(Int(seconds)) seconds"
            result.replaceSubrange(whole, with: words)
        }
        return result
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]

    /// Words to match (lowercase, without accents or apostrophes) and the same words
    /// as written, for the message. Punctuation separates words: "3:30" is "3 30". A French
    /// d' or l' before a number, a length or an alarm is a word of its own ("d'une heure").
    static func tokenize(_ text: String) -> (keys: [String], shown: [String]) {
        var shown: [String] = []
        var current = ""
        for character in text {
            if character.isLetter || character.isNumber || (apostrophes.contains(character) && !current.isEmpty) {
                current.append(character)
            } else if !current.isEmpty {
                shown.append(current)
                current = ""
            }
        }
        if !current.isEmpty { shown.append(current) }
        func key(_ word: String) -> String {
            String(word.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { !apostrophes.contains($0) })
        }
        shown = shown.flatMap { word -> [String] in
            var word = word
            while let last = word.last, apostrophes.contains(last) { word.removeLast() }
            guard word.count > 2, let first = word.first, "dDlL".contains(first), apostrophes.contains(word[word.index(after: word.startIndex)]) else {
                return [word]
            }
            let rest = String(word.dropFirst(2)), name = key(rest)
            return numbers[name] != nil || units[name] != nil || alarmWords.contains(name) ? [String(word.prefix(2)), rest] : [word]
        }.filter { !$0.isEmpty }
        return (shown.map(key), shown)
    }

    private static func findTrigger(_ words: [String]) -> Range<Int>? {
        for start in words.indices {
            for trigger in triggers where starts(words, start, trigger) { return start..<(start + trigger.count) }
        }
        return nil
    }

    private static func starts(_ words: [String], _ index: Int, _ phrase: [String]) -> Bool {
        index >= 0 && index + phrase.count <= words.count && words[index..<(index + phrase.count)].elementsEqual(phrase)
    }

    // MARK: When

    enum Day: Equatable {
        /// Days from today: 0 is today, 1 tomorrow.
        case ahead(Int)
        /// As the calendar counts them: 1 is Sunday.
        /// "Next Monday", said on a Monday, is a week away.
        case weekday(Int, next: Bool = false)
        /// With the day of the week, if that was said too: "Tuesday, January 5".
        case date(month: Int, day: Int, year: Int?, weekday: Int? = nil)
        case dayOfMonth(Int, weekday: Int? = nil)
    }

    /// What was said of the time, put together from its parts in whatever order they came.
    struct When: Equatable {
        var length: TimeInterval?
        var day: Day?
        var part: ClockTime.Half?
        var clock: ClockTime?
        /// "In 2 days": at this time of day, unless another is named.
        var countsFromNow = false

        var hasTime: Bool { length != nil || clock != nil || countsFromNow }

        /// Both together, or nil when they contradict each other.
        func with(_ other: When) -> When? {
            var both = self
            if let day = other.day {
                if let own = both.day, own != day { return nil }
                both.day = day
            }
            if let length = other.length { both.length = both.length ?? length }
            both.part = both.part ?? other.part
            both.clock = both.clock ?? other.clock
            both.countsFromNow = both.countsFromNow || other.countsFromNow
            // "Tomorrow, in 20 minutes", "in 20 minutes at 3".
            if both.length != nil, both.clock != nil || (both.day != nil && !both.countsFromNow) { return nil }
            return both
        }
    }

    /// Everything said about the time from `index` on, without a break: "tomorrow morning at
    /// 6", "at 6 tomorrow morning", "on Friday at 3 pm", "in 2 days at noon".
    private static func phrase(_ words: [String], _ index: Int, bareClock: Bool = false, forAlarm: Bool = false) -> (When, Int)? {
        var when = When()
        var position = index
        while position < words.count {
            if when == When(), inWords.contains(words[position]) {
                let start = position + (starts(words, position, ["dentro", "de"]) ? 2 : 1)
                if let (count, end) = days(words, start) {
                    when.day = .ahead(count)
                    when.countsFromNow = true
                    position = end
                    // "In 2 days and 3 hours."
                    if end < words.count, connectors.contains(words[end]), let (more, after) = duration(words, end + 1) {
                        when.length = more
                        position = after
                    }
                    continue
                }
                if let (length, end) = duration(words, start) {
                    when.length = length
                    return (when, end)
                }
            }
            if when.clock == nil, when.length == nil, let found = clockPhrase(words, position, bare: bareClock || forAlarm || when.day != nil || when.part != nil, forAlarm: forAlarm) {
                if let length = found.length {
                    guard when == When() else { break }
                    when.length = length
                    return (when, found.end)
                }
                position = found.end
                // "Heute Mittag um 1", "a mediodía a la una": the part of the day, and then the time.
                if when.part == nil, noonWords.contains(words[found.end - 1]), clockPhrase(words, found.end, bare: false, forAlarm: forAlarm)?.time != nil {
                    when.part = .midday
                } else {
                    when.clock = found.time
                }
                continue
            }
            if when.day == nil, when.length == nil, let (day, part, end) = day(words, position, forAlarm: forAlarm) {
                // "At 8 am tonight" says two things.
                when.day = day
                when.part = when.part ?? part
                position = end
                continue
            }
            if when.part == nil, when.length == nil, let (part, end) = part(words, position, afterDay: when.day != nil) {
                when.part = part
                position = end
                continue
            }
            break
        }
        return when.day == nil && !when.hasTime ? nil : (when, position)
    }

    /// "At 3 pm", "a las 3", "for 3:30". Without the "at", only a clear time, and only where
    /// the rest of the phrase has shown that a time is being told.
    private static func clockPhrase(_ words: [String], _ index: Int, bare: Bool, forAlarm: Bool) -> (time: ClockTime?, length: TimeInterval?, end: Int)? {
        guard index < words.count else { return nil }
        let word = words[index]
        if (forAlarm ? alarmAtWords : atWords).contains(word) || starts(words, index, ["al", "mediodia"]) {
            var start = index + 1
            if start < words.count, aboutWords.contains(words[start]) { start += 1 }
            let afterAbout = start
            if start < words.count, articles.contains(words[start]) { start += 1 }
            // "An alarm for 20 minutes" is a length; "une alarme pour 7 heures" is a time.
            if forAlarm, let (length, end) = duration(words, start), !words[start..<end].contains(where: hourMarks.contains) { return (nil, length, end) }
            // "a" and "for" are often just that, so they need "a las 3" or a clear time
            // such as "for 3 pm" or "à 15 h". "At 3" is enough.
            let enough = forAlarm || ["at", "um", "gegen"].contains(word) || start > afterAbout
            if let time = clock(words, start), enough || time.explicit { return (time, nil, time.end) }
        }
        if bare, let time = clock(words, index), time.explicit { return (time, nil, time.end) }
        return nil
    }

    private static let weekdays: [String: Int] = {
        var days: [String: Int] = [:]
        for names in [["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"],
                      ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"],
                      ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"],
                      ["sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag"]] {
            for (index, name) in names.enumerated() { days[name] = index + 1 }
        }
        days["sonnabend"] = 7
        return days
    }()

    /// "Fridays" and "freitags" are every Friday.
    private static let everyWeekday: Set<String> = Set(["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
                                                         "sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag"].map { $0 + "s" })

    private static let months: [String: Int] = {
        var months: [String: Int] = [:]
        for names in [["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"],
                      ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"],
                      ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"],
                      ["januar", "februar", "marz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]] {
            for (index, name) in names.enumerated() { months[name] = index + 1 }
        }
        months["setiembre"] = 9
        months["janner"] = 1
        return months
    }()

    /// "Fifth", "fünften", "premier": the day in a date, said as a word.
    private static let ordinals: [String: Int] = {
        var ordinals: [String: Int] = ["premier": 1, "primero": 1]
        for (index, name) in ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth",
                              "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth", "twentieth"].enumerated() {
            ordinals[name] = index + 1
        }
        ordinals["thirtieth"] = 30
        for (index, name) in ["ersten", "zweiten", "dritten", "vierten", "funften", "sechsten", "siebten", "achten", "neunten", "zehnten", "elften", "zwolften",
                              "dreizehnten", "vierzehnten", "funfzehnten", "sechzehnten", "siebzehnten", "achtzehnten", "neunzehnten", "zwanzigsten"].enumerated() {
            ordinals[name] = index + 1
        }
        for (index, name) in ["ein", "zwei", "drei", "vier", "funf", "sechs", "sieben", "acht", "neun"].enumerated() {
            ordinals[name + "undzwanzigsten"] = 21 + index
        }
        ordinals["dreissigsten"] = 30
        ordinals["dreißigsten"] = 30
        ordinals["einunddreissigsten"] = 31
        ordinals["einunddreißigsten"] = 31
        return ordinals
    }()

    /// Little words before a day: "on Friday", "for tomorrow", "el próximo viernes".
    private static let dayPrefixes: Set<String> = ["on", "for", "the", "this", "next", "coming", "el", "del", "des", "du", "este", "proximo", "para", "le", "ce", "pour",
                                                   "am", "den", "dem", "diesen", "nachsten", "kommenden", "fur"]

    /// Days with a name of their own, the longest first, and the part of the day in some.
    private static let namedDays: [(words: [String], day: Int, part: ClockTime.Half?)] = [
        (["day", "after", "tomorrow"], 2, nil), (["after", "tomorrow"], 2, nil), (["pasado", "manana"], 2, nil),
        (["apres", "demain"], 2, nil), (["ubermorgen"], 2, nil),
        (["this", "morning"], 0, .am), (["this", "afternoon"], 0, .pm), (["this", "evening"], 0, .pm), (["tonight"], 0, .night),
        (["esta", "manana"], 0, .am), (["esta", "tarde"], 0, .pm), (["esta", "noche"], 0, .night),
        (["ce", "matin"], 0, .am), (["cet", "apres", "midi"], 0, .pm), (["ce", "soir"], 0, .pm), (["cette", "nuit"], 0, .night),
        (["tomorrow"], 1, nil), (["manana"], 1, nil), (["demain"], 1, nil), (["morgen"], 1, nil),
        (["today"], 0, nil), (["hoy"], 0, nil), (["aujourdhui"], 0, nil), (["heute"], 0, nil),
    ]

    private static func day(_ words: [String], _ index: Int, forAlarm: Bool) -> (Day, ClockTime.Half?, Int)? {
        var start = index
        for _ in 0...3 {
            guard start < words.count else { return nil }
            if let found = dayItself(words, start, after: start > index ? words[start - 1] : nil) {
                // "Viernes que viene", "vendredi prochain".
                var end = found.2
                var isNext = words[index..<start].contains { ["next", "coming", "proximo", "nachsten", "kommenden"].contains($0) }
                if starts(words, end, ["que", "viene"]) {
                    end += 2
                    isNext = true
                } else if end < words.count, ["prochain", "proximo"].contains(words[end]) {
                    end += 1
                    isNext = true
                }
                switch found.0 {
                case .weekday(let weekday, _):
                    // "Tuesday, January 5", "mardi 5 janvier", "Dienstag, den 5. Januar": the date counts.
                    var date = end
                    while date < words.count, date < end + 2, ["the", "den", "dem", "le", "el"].contains(words[date]) { date += 1 }
                    if date < words.count, let (exact, _, after) = dayItself(words, date, after: date > end ? words[date - 1] : nil) {
                        if case .date(let month, let day, let year, _) = exact {
                            return (.date(month: month, day: day, year: year, weekday: weekday), found.1, after)
                        }
                        if case .dayOfMonth(let day, _) = exact { return (.dayOfMonth(day, weekday: weekday), found.1, after) }
                    }
                    return (.weekday(weekday, next: isNext), found.1, end)
                case .date(let month, let day, let year, nil):
                    // "January 5, Tuesday."
                    if end < words.count, let weekday = weekdays[words[end]] {
                        return (.date(month: month, day: day, year: year, weekday: weekday), found.1, end + 1)
                    }
                default: break
                }
                return (found.0, found.1, end)
            }
            guard dayPrefixes.contains(words[start]) || (forAlarm && ["to", "auf"].contains(words[start])) else { return nil }
            start += 1
        }
        return nil
    }

    private static func dayItself(_ words: [String], _ index: Int, after prefix: String?) -> (Day, ClockTime.Half?, Int)? {
        let word = words[index]
        // "Por la mañana" and "am Morgen" are the morning, and "guten Morgen" is a greeting.
        let isGreetingOrMorning = index > 0 && (["manana", "morgen"].contains(word)
            && ["la", "am", "guten", "jeden", "diesen", "buena", "cada"].contains(words[index - 1]))
        if !isGreetingOrMorning, let named = namedDays.first(where: { starts(words, index, $0.words) }) {
            return (.ahead(named.day), named.part, index + named.words.count)
        }
        if let weekday = weekdays[word] { return (.weekday(weekday), nil, index + 1) }
        // "Freitagabend".
        if let weekday = weekdays.first(where: { $0.key.hasSuffix("tag") || $0.key == "mittwoch" ? word.hasPrefix($0.key) : false }),
           let part = barePart[String(word.dropFirst(weekday.key.count))] {
            return (.weekday(weekday.value), part, index + 1)
        }
        // "January 5", "January 5th 2027".
        // "March the 5th" was the next 5th there was.
        if let month = months[word], let (day, end) = dayNumber(words, starts(words, index + 1, ["the"]) ? index + 2 : index + 1) {
            let year = self.year(words, end)
            return (.date(month: month, day: day, year: year), nil, year == nil ? end : end + 1)
        }
        guard let (day, after) = dayNumber(words, index) else { return nil }
        // "5 de enero", "the 5th of January", "5. Januar".
        let name = after < words.count && ["of", "de"].contains(words[after]) ? after + 1 : after
        if name < words.count, let month = months[words[name]] {
            var end = name + 1
            if end + 1 < words.count, words[end] == "de" || words[end] == "del", self.year(words, end + 1) != nil { end += 1 }
            let year = self.year(words, end)
            return (.date(month: month, day: day, year: year), nil, year == nil ? end : end + 1)
        }
        // "On the 5th at 3", "el 5 a las 3".
        guard let prefix, ["the", "on", "el", "del", "le", "du", "am", "den"].contains(prefix) else { return nil }
        let isOrdinal = Int(word) == nil && (word.first?.isNumber == true || ordinals[word] != nil)
        return (isOrdinal || prefix != "on") && endsADay(words, after, prefix: prefix) ? (.dayOfMonth(day), nil, after) : nil
    }

    /// Whether what follows "on the 5th" shows that it was a day: a time, or the message.
    /// ("On the 5th floor" isn't one.) With only a time allowed there, "on the 5th to pay the
    /// rent at 9" was set for the next 9 o'clock.
    private static func endsADay(_ words: [String], _ index: Int, prefix: String) -> Bool {
        guard index < words.count else { return true }
        // "The 7 a.m. alarm": this "a" is not the one of "el 7 a las 9".
        if starts(words, index, ["a", "m"]) { return false }
        let word = words[index]
        if atWords.contains(word) || fillers.contains(word) || part(words, index, afterDay: false) != nil || barePart[word] != nil { return true }
        switch prefix {
        // "El 5 pagar el alquiler".
        case "el", "del": return word.count > 3 && ["ar", "er", "ir"].contains(String(word.suffix(2)))
        case "am", "den": return ["die", "der", "das", "den", "dem", "meine", "meinen", "mein"].contains(word)
        default: return false
        }
    }

    private static func year(_ words: [String], _ index: Int) -> Int? {
        guard index < words.count, words[index].count == 4, let year = Int(words[index]), (2000..<2200).contains(year) else { return nil }
        return year
    }

    /// The day of the month: "5", "5th", "1er", "fifth", "twenty first", "cinco".
    private static func dayNumber(_ words: [String], _ index: Int) -> (Int, Int)? {
        guard index < words.count else { return nil }
        let word = words[index]
        let digits = word.prefix(while: \.isNumber), suffix = word.dropFirst(digits.count)
        var found: (Int, Int)?
        if let value = Int(digits), suffix.isEmpty || ["st", "nd", "rd", "th", "er", "e", "ten", "ter", "sten"].contains(String(suffix)) {
            found = (value, index + 1)
        } else if let value = ordinals[word] {
            found = (value, index + 1)
        } else if ["twenty", "thirty"].contains(word), index + 1 < words.count, let ones = ordinals[words[index + 1]], ones < 10 {
            found = ((word == "twenty" ? 20 : 30) + ones, index + 2)
        } else if !articleNumbers.contains(word) {
            found = clockNumber(words, index)
        } else if word == "uno", index + 2 < words.count, words[index + 1] == "de", months[words[index + 2]] != nil {
            found = (1, index + 1) // "El uno de enero."
        }
        return found.flatMap { (1...31).contains($0.0) ? $0 : nil }
    }

    /// Parts of the day that need another word to be one.
    private static let parts: [(words: [String], half: ClockTime.Half)] = [
        (["in", "the", "morning"], .am), (["de", "la", "manana"], .am), (["por", "la", "manana"], .am), (["de", "la", "madrugada"], .am),
        (["du", "matin"], .am), (["le", "matin"], .am), (["au", "matin"], .am), (["am", "morgen"], .am), (["am", "vormittag"], .am),
        (["in", "the", "afternoon"], .pm), (["in", "the", "evening"], .pm), (["de", "la", "tarde"], .pm), (["por", "la", "tarde"], .pm),
        (["de", "l", "apres", "midi"], .pm), (["de", "lapres", "midi"], .pm), (["lapres", "midi"], .pm),
        (["du", "soir"], .pm), (["le", "soir"], .pm), (["am", "nachmittag"], .pm), (["am", "abend"], .pm),
        (["at", "night"], .night), (["de", "la", "noche"], .night), (["por", "la", "noche"], .night), (["de", "la", "nuit"], .night), (["in", "der", "nacht"], .night),
        (["am"], .am), (["a", "m"], .am), (["pm"], .pm), (["p", "m"], .pm), (["am", "mittag"], .midday),
        (["morgens"], .am), (["vormittags"], .am), (["fruh"], .am), (["mittags"], .midday), (["nachmittags"], .pm), (["abends"], .pm), (["nachts"], .night),
        (["tonight"], .night),
    ]
    /// Parts of the day after a day: "tomorrow morning", "demain soir", "Freitag Abend".
    private static let barePart: [String: ClockTime.Half] = [
        "morning": .am, "afternoon": .pm, "evening": .pm, "night": .night, "matin": .am, "soir": .pm,
        "morgen": .am, "fruh": .am, "vormittag": .am, "nachmittag": .pm, "abend": .pm, "nacht": .night,
    ]

    private static func part(_ words: [String], _ index: Int, afterDay: Bool) -> (ClockTime.Half, Int)? {
        // "Am" is also German for "on the": a half of the day only right after the hour (see `clock`).
        if let found = parts.first(where: { ![["am"], ["pm"], ["a", "m"], ["p", "m"]].contains($0.words) && starts(words, index, $0.words) }) {
            return (found.half, index + found.words.count)
        }
        guard afterDay else { return nil }
        if starts(words, index, ["apres", "midi"]) { return (.pm, index + 2) }
        return barePart[words[index]].map { ($0, index + 1) }
    }

    private static func meridiem(_ words: [String], _ index: Int) -> (ClockTime.Half, Int)? {
        parts.first { starts(words, index, $0.words) }.flatMap { found in
            // "Um 3 am Freitag", "um 7 am Bahnhof": the German "on".
            if found.words == ["am"], words[..<index].contains(where: ["um", "gegen", "uhr", "erinnere", "erinner", "erinnerung", "wecker"].contains) { return nil }
            if found.words == ["am"], index + 1 < words.count, weekdays[words[index + 1]] != nil || dayNumber(words, index + 1) != nil { return nil }
            return (found.half, index + found.words.count)
        }
    }

    // MARK: What it can't do

    private static let everyWords: Set<String> = ["every", "each", "cada", "chaque", "jeden", "jede", "jedes", "jedem", "jeder", "alle"]
    private static let repeatingWords: Set<String> = Set(["daily", "nightly", "weekly", "hourly", "monthly", "weekdays", "everyday", "diariamente",
                                                          "quotidiennement", "taglich", "wochentlich", "stundlich", "monatlich", "werktags",
                                                          "wochentags", "wochentagen", "werktagen", "diario", "lundis", "mardis", "mercredis", "jeudis",
                                                          "vendredis", "samedis", "dimanches"]).union(everyWeekday)
    /// The same in more than one word.
    private static let repeatingPhrases = [["a", "diario"], ["entre", "semana"], ["en", "semaine"], ["unter", "der", "woche"],
                                           ["los", "fines", "de", "semana"], ["les", "week", "ends"], ["les", "weekends"]]
    private static let partsAndLongUnits: Set<String> = Set(["morning", "afternoon", "evening", "night", "manana", "tarde", "noche", "matin", "soir", "nuit",
                                                             "morgen", "vormittag", "nachmittag", "abend", "nacht", "weekday", "other", "otro",
                                                             "month", "months", "mes", "meses", "mois", "monat", "monate", "monaten",
                                                             "year", "years", "ano", "anos", "annee", "annees", "an", "ans", "jahr", "jahre", "jahren",
                                                             "weekend", "weekends", "wochenende", "finde", "monatsende", "jahresende"])

    /// Where "every day", "cada viernes", "tous les matins" or "daily" ends, if one begins here.
    private static func repeatEnd(_ words: [String], _ index: Int) -> Int? {
        if repeatingWords.contains(words[index]) { return index + 1 }
        if let phrase = repeatingPhrases.first(where: { starts(words, index, $0) }) { return index + phrase.count }
        var next = index + 1
        // "On Fridays", "les lundis", "an jedem Freitag". Without the little word, "at 9 on
        // Fridays" was the next 9 o'clock.
        if ["on", "les", "an"].contains(words[index]), next < words.count,
           repeatingWords.contains(words[next]) || everyWords.contains(words[next]) { return repeatEnd(words, next) }
        // "Los lunes", "las tardes", "les matins": every one of them.
        if ["los", "las", "les"].contains(words[index]), next < words.count {
            let word = words[next]
            if weekdays[word] != nil || (word.hasSuffix("s") && (weekdays[String(word.dropLast())] != nil || barePart[String(word.dropLast())] != nil))
                || ["mananas", "tardes", "noches"].contains(word) { return next + 1 }
        }
        if everyWords.contains(words[index]) {
        } else if ["todos", "todas", "tous", "toutes"].contains(words[index]), next < words.count, ["los", "las", "les"].contains(words[next]) {
            next += 1
        } else { return nil }
        if let (_, end) = number(words, next), end < words.count { next = end } // "Every 2 hours."
        guard next < words.count else { return nil }
        let word = words[next], one = String(word.hasSuffix("s") ? word.dropLast() : word[...])
        return partsAndLongUnits.contains(word) || partsAndLongUnits.contains(one) || dayUnits[word] != nil || units[word] != nil
            || weekdays[word] != nil || weekdays[one] != nil ? next + 1 : nil
    }

    /// Whether what was asked for is to repeat: said beside the time, right at the start or at
    /// the very end. "To do my daily practice" in the middle is the message.
    private static func repeats(_ words: [String], from first: Int, beside used: [Range<Int>]) -> Bool {
        words.indices.dropFirst(first).contains { index in
            guard let end = repeatEnd(words, index) else { return false }
            return index == first || end == words.count || used.contains { end >= $0.lowerBound && index <= $0.upperBound }
        }
    }

    /// Where a day this can't work out ends: "next month", "in a few days", "on the weekend",
    /// "at the end of the month", "in January".
    private static func otherDayEnd(_ words: [String], _ index: Int) -> Int? {
        guard index >= 0, index < words.count else { return nil }
        let before: Set<String> = ["in", "en", "dans", "within", "dentro", "on", "at", "next", "this", "the", "el", "este", "esta", "proximo", "proxima",
                                   "la", "le", "l", "ce", "cette", "am", "im", "nachsten", "nachste", "nachstes", "nachster", "diese", "dieses", "diesen", "kommende", "kommenden"]
        let ends: Set<String> = ["end", "ende", "fin", "final", "finales"]
        // "A fin de mes", "à la fin du mois", "Ende des Monats".
        let first = words[index] == "a" && words[(index + 1)...].prefix(2).contains(where: ends.contains)
        guard before.contains(words[index]) || ends.contains(words[index]) || first else { return nil }
        var isEnd = ends.contains(words[index])
        var position = index + 1
        while position < words.count, position <= index + 5 {
            let word = words[position]
            if months[word] != nil, position == index + 1, ["in", "en", "im", "next", "on", "this", "nachsten", "proximo", "este"].contains(words[index]) { return position + 1 }
            if dayUnits[word] != nil || (partsAndLongUnits.contains(word) && barePart[word] == nil && !["other", "otro", "manana", "tarde", "noche", "nuit", "an"].contains(word))
                || (isEnd && ["monats", "jahres"].contains(word)) {
                // "At the end of the day" is today.
                if isEnd, dayUnits[word] == 1 { return nil }
                var end = position + 1
                if starts(words, end, ["que", "viene"]) { end += 2 } else if end < words.count, ["prochain", "prochaine", "end"].contains(words[end]) { end += 1 }
                return end
            }
            if ends.contains(word) { isEnd = true }
            guard before.contains(word) || ends.contains(word) || number(words, position) != nil
                || ["few", "couple", "of", "unos", "pocos", "de", "du", "del", "des", "new", "quelques", "paar", "week"].contains(word) else { return nil }
            position += 1
        }
        return nil
    }

    /// Feasts: days with a name this has no dates for.
    private static let feasts: Set<String> = ["christmas", "xmas", "easter", "thanksgiving", "halloween", "hanukkah", "ramadan", "eid", "diwali", "passover",
                                              "navidad", "nochebuena", "nochevieja", "pascua", "noel", "paques", "reveillon", "toussaint",
                                              "weihnachten", "heiligabend", "silvester", "neujahr", "ostern", "pfingsten"]
    private static let feastPhrases = [["new", "years"], ["new", "year"], ["ano", "nuevo"], ["nouvel", "an"], ["jour", "de", "lan"], ["jour", "de", "l", "an"]]
    private static let birthdays: Set<String> = ["birthday", "anniversary", "cumpleanos", "aniversario", "anniversaire", "geburtstag", "hochzeitstag"]

    /// Where a day ends that is named in a way this can't work out: "on New Year's Eve", "on
    /// the last Friday of the month", "am ersten Montag im Januar", "on my birthday". Left in
    /// the message, the reminder was set for the next such hour.
    /// `beforeTime` right after "remind me", where the day itself is expected.
    private static func unknownDayEnd(_ words: [String], _ index: Int, beforeTime: Bool = false) -> Int? {
        guard index >= 0, index < words.count else { return nil }
        let temporal: Set<String> = beforeTime ? ["on", "at", "en", "am", "zu", "au", "an", "for", "para", "pour", "fur"] : ["on", "at", "en", "am", "zu", "au"]
        // "For Christmas dinner at 3", "for my birthday on Friday": what it is about.
        let events: Set<String> = ["dinner", "lunch", "breakfast", "brunch", "party", "shopping", "presents", "present", "gifts", "gift", "cards", "card", "cake", "tree",
                                   "service", "mass", "concert", "movie", "call", "on"]
        let isAbout = { (end: Int) in words[index] == "for" && end < words.count && events.contains(words[end]) }
        let little: Set<String> = ["the", "my", "this", "next", "el", "la", "mi", "le", "l", "mon", "den", "der", "dem", "meinem", "meinen", "dia", "de", "del", "jour"]
        let counting: Set<String> = ["last", "ultimo", "dernier", "letzten", "primer", "tercer", "cuarto", "deuxieme", "troisieme", "quatrieme"]
        var position = index
        var said = false, counted = false
        while position < words.count, position <= index + 5 {
            let word = words[position]
            let feast = feastPhrases.first { starts(words, position, $0) }?.count ?? (feasts.contains(word) ? 1 : nil)
            if let feast {
                var end = position + feast
                while end < words.count, ["eve", "day", "dia"].contains(words[end]) { end += 1 }
                // "Christmas at 9", without a little word: only where the day is expected, and a time follows.
                if isAbout(end) { return nil }
                return said || (beforeTime && end < words.count && atWords.contains(words[end])) ? end : nil
            }
            if birthdays.contains(word) { return said && (word != "geburtstag" || words[index] != "an") && !isAbout(position + 1) ? position + 1 : nil }
            if weekdays[word] != nil, counted || (said && !beforeTime && position == index + 1) {
                var end = position + 1
                while end < words.count, months[words[end]] != nil || ["of", "in", "de", "del", "du", "im", "the", "des", "next", "month", "mes", "mois", "monats"].contains(words[end]) { end += 1 }
                return end
            }
            if temporal.contains(word) || (word == "a" && position + 1 < words.count && ["noel", "paques"].contains(words[position + 1])) {
                said = true
            } else if counting.contains(word) || ordinals[word] != nil {
                counted = true
            } else if position > index, ["el", "le", "am"].contains(words[position - 1]), let (_, end) = dayNumber(words, position),
                      end >= words.count || (units[words[end]] == nil && !hourMarks.contains(words[end])) {
                return end // "Le 5" of something it doesn't know.
            } else if !little.contains(word) {
                return nil
            }
            position += 1
        }
        return nil
    }

    private static func isOtherDay(_ words: [String], at index: Int, beforeTime: Bool = false) -> Bool {
        if let end = otherDayEnd(words, index) {
            // "In 2 days" and the like are understood.
            return !(inWords.contains(words[index]) && days(words, index + 1)?.1 == end)
        }
        if unknownDayEnd(words, index, beforeTime: beforeTime) != nil { return true }
        // "On 1/5 at 9": the 1st of May or the 5th of January.
        return index + 2 < words.count && ["on", "am", "el", "le"].contains(words[index]) && Int(words[index + 1]) != nil && Int(words[index + 2]) != nil
    }

    private static func isOtherDay(_ words: [String], beside range: Range<Int>) -> Bool {
        let after = range.upperBound, before = range.lowerBound
        if isOtherDay(words, at: after) { return true }
        if after < words.count, weekdays[words[after - 1]] != nil {
            // "Friday week", "Friday of next week", "vendredi en huit".
            if words[after] == "week" || (["of", "de", "du", "der"].contains(words[after]) && otherDayEnd(words, after + 1) != nil) { return true }
            if words[after] == "en", after + 1 < words.count, ["huit", "quinze", "8", "15"].contains(words[after + 1]) { return true }
        }
        // "A week from Friday", "the day after Friday".
        if before > 0, ["from", "after", "before", "desde", "despues", "antes", "apres", "avant", "nach", "vor"].contains(words[before - 1])
            || (before > 1 && ["de", "del"].contains(words[before - 1]) && ["despues", "antes", "partir"].contains(words[before - 2])),
           day(words, before, forAlarm: false) != nil { return true }
        return (max(0, before - 6)..<before).contains { index in
            (otherDayEnd(words, index) == before && isOtherDay(words, at: index)) || unknownDayEnd(words, index) == before
        }
            // "Two Fridays from now at 3."
            || (isFromNow(words, before - 2) == before)
    }

    private static func isFromNow(_ words: [String], _ index: Int) -> Int? {
        if starts(words, index, ["from", "now"]) { return index + 2 }
        return index >= 0 && index < words.count && words[index] == "later" ? index + 1 : nil
    }

    // MARK: The moment itself

    /// The hours a clock time can mean, and whether each lies after the midnight that ends the day.
    private static func hours(for time: ClockTime, part: ClockTime.Half?, day: Day?) -> [(hour: Int, nextDay: Bool)] {
        let half = time.half ?? part
        guard time.hour >= 1, time.hour <= 12 else { return [(time.hour, time.hour == 0 && (half == .night || half == .pm))] }
        let morning = time.hour % 12, evening = time.hour % 12 + 12
        switch half {
        case .am: return [(morning, false)]
        case .pm: return [(evening, false)]
        case .midday: return [(time.hour == 10 || time.hour == 11 ? morning : evening, false)]
        case .night: return time.hour == 12 || time.hour <= 4 ? [(morning, true)] : [(evening, false)]
        case nil:
            // Without am or pm, "3" is whichever of 3:00 and 15:00 comes first.
            guard let day, day != .ahead(0) else { return [(morning, false), (evening, false)] }
            // "Demain à 6 h", "morgen um 6 Uhr": as the 24-hour clock shows it.
            if time.is24Hour { return [(time.hour, false)] }
            // On another day, "at 3" means the afternoon; "at 9" the morning.
            // ("Tomorrow at 12" is noon, not the midnight that starts the day.)
            return [(time.hour < 7 || time.hour == 12 ? evening : morning, false)]
        }
    }

    private static func due(_ when: When, now: Date, calendar: Calendar, make: (Date) -> Reminder) -> Understood {
        guard let date = date(of: when, now: now, calendar: calendar) else {
            return when.day == .ahead(0) ? .passed : .otherDay
        }
        return date.timeIntervalSince(now) <= furthest ? .set(make(date)) : .tooFar
    }

    /// The next moment that fits, or nil if there is none.
    static func date(of when: When, now: Date, calendar: Calendar) -> Date? {
        var ahead = 0
        if when.countsFromNow, case .ahead(let count)? = when.day { ahead = count }
        guard let time = when.clock else {
            guard when.hasTime, let day = calendar.date(byAdding: .day, value: ahead, to: now) else { return nil }
            let date = day.addingTimeInterval(when.length ?? 0)
            return date > now ? date : nil
        }
        let hours = hours(for: time, part: when.part, day: when.day)
        func moments(on day: Date) -> [Date] {
            hours.compactMap { hour in
                let day = hour.nextDay ? calendar.date(byAdding: .day, value: 1, to: day) ?? day : day
                return calendar.date(bySettingHour: hour.hour, minute: time.minute, second: 0, of: day)
            }.filter { $0 > now }
        }
        func first(ofDays days: [Date]) -> Date? {
            for day in days { if let moment = moments(on: day).min() { return moment } }
            return nil
        }
        func days(_ range: ClosedRange<Int>) -> [Date] { range.compactMap { calendar.date(byAdding: .day, value: $0, to: now) } }
        switch when.day {
        case nil:
            // The one after the coming midnight may be the sooner one, so all of both days.
            let two = days(0...1)
            return two.flatMap { day in
                hours.compactMap { calendar.date(bySettingHour: $0.hour, minute: time.minute, second: 0, of: day) }
            }.filter { $0 > now }.min()
        case .ahead(let count): return first(ofDays: days(count...count))
        case .weekday(let weekday, let next): return first(ofDays: days((next ? 1 : 0)...7).filter { calendar.component(.weekday, from: $0) == weekday })
        case .dayOfMonth(let day, let weekday):
            return first(ofDays: days(0...62).filter {
                calendar.component(.day, from: $0) == day && (weekday == nil || calendar.component(.weekday, from: $0) == weekday)
            })
        case .date(let month, let day, let year, let weekday):
            let this = calendar.component(.year, from: now)
            let dates = (year.map { [$0] } ?? [this, this + 1]).compactMap { year -> Date? in
                let parts = DateComponents(year: year, month: month, day: day, hour: 12)
                guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day,
                      weekday == nil || calendar.component(.weekday, from: date) == weekday else { return nil }
                return date
            }
            return first(ofDays: dates)
        }
    }

    // MARK: Lengths of time

    /// Whether the word before `index` is a number (or a number and "and"): a length found
    /// there is the tail of a bigger one that wasn't understood ("one thousand five minutes"
    /// is not five minutes, and "a third of an hour" is not an hour), so it isn't used.
    private static func followsNumber(_ words: [String], _ index: Int) -> Bool {
        func isNumber(_ word: String) -> Bool {
            (word.allSatisfy(\.isNumber) || numbers[word] != nil || ["thousand", "mil", "mille", "tausend", "million"].contains(word))
                && !articleNumbers.contains(word)
        }
        guard index > 0 else { return false }
        if isNumber(words[index - 1]) { return true }
        if index > 1, ["of", "de", "d"].contains(words[index - 1]),
           quarterWords.contains(words[index - 2]) || halfWords.contains(words[index - 2]) || ordinals[words[index - 2]] != nil
            || ["third", "thirds", "tercio", "tercios", "tiers", "drittel"].contains(words[index - 2]) { return true }
        return index > 1 && connectors.contains(words[index - 1]) && isNumber(words[index - 2])
    }

    /// A number such as "10", "ten", "twenty five", "una", or "one and a half".
    private static func number(_ words: [String], _ index: Int) -> (Double, Int)? {
        guard index >= 0, index < words.count else { return nil }
        let word = words[index]
        var value: Double
        var next = index + 1
        if let digits = Double(word), word.allSatisfy(\.isNumber) {
            value = digits
        } else if let named = numbers[word] {
            value = named
            // "quatre-vingts" is eighty, said as "four twenties".
            if word == "quatre", next < words.count, words[next] == "vingt" || words[next] == "vingts" {
                value = 80
                next += 1
            }
            if word == "dix", let more = afterTen(words, next) {
                value = Double(more)
                next += 1
            }
            // "one hundred", "a hundred", "dos cientos" aside: a small number of hundreds.
            if value >= 1, value <= 9, value == value.rounded(), next < words.count, numbers[words[next]] == 100 {
                value *= 100
                next += 1
            }
            if value >= 100, value.truncatingRemainder(dividingBy: 100) == 0 {
                // "one hundred twenty", "one hundred and five", "ciento veinte".
                var rest = next
                if rest < words.count, connectors.contains(words[rest]) { rest += 1 }
                if rest < words.count, numbers[words[rest]] != 100, !articleNumbers.contains(words[rest]),
                   let (more, end) = number(words, rest), more >= 1, more < 100, more == more.rounded() {
                    value += more
                    next = end
                }
            } else if value >= 20, value.truncatingRemainder(dividingBy: 10) == 0 {
                // "twenty five"; "treinta y cinco" and "vingt et un" with their "and";
                // "soixante-dix" and "quatre-vingt-dix", which add a teen.
                var rest = next
                let joined = rest + 1 < words.count && connectors.contains(words[rest]) && !halfWords.contains(words[rest + 1])
                    && !articleNumbers.subtracting(["un", "une", "uno", "una"]).contains(words[rest + 1])
                if joined { rest += 1 }
                let teens = value == 60 || value == 80
                if rest < words.count, let ones = numbers[words[rest]], ones >= 1, ones <= (teens ? 19 : 9),
                   ones == ones.rounded(), words[rest] != "a", words[rest] != "an" {
                    value += ones
                    next = rest + 1
                }
            }
        } else if halfWords.contains(word) {
            // "half an hour", "media hora"
            value = 0.5
            if next + 1 < words.count, words[next] == "of" { next += 1 }
            if next < words.count, words[next] == "a" || words[next] == "an" { next += 1 }
            return (value, next)
        } else {
            return nil
        }
        // "une demi-heure", "eine halbe Stunde", "a half hour"
        if value == 1, next < words.count, halfWords.contains(words[next]) { return (0.5, next + 1) }
        if let more = fraction(words, next) { value += more.0; next = more.1 }
        return (value, next)
    }

    /// "Dix-sept", "dix-huit" and "dix-neuf" are two words each.
    private static func afterTen(_ words: [String], _ index: Int) -> Int? {
        index < words.count ? ["sept": 17, "huit": 18, "neuf": 19][words[index]] : nil
    }

    /// "and a half", "y media", "et quart", "und drei Viertel", and where it ends.
    private static func fraction(_ words: [String], _ index: Int) -> (Double, Int)? {
        guard index < words.count, connectors.contains(words[index]) else { return nil }
        var next = index + 1
        if next + 1 < words.count, ["three", "tres", "trois", "drei", "3"].contains(words[next]), quarterWords.contains(words[next + 1]) { return (0.75, next + 2) }
        if next < words.count, ["a", "an", "un", "una", "ein", "eine", "einer"].contains(words[next]) { next += 1 }
        guard next < words.count else { return nil }
        if halfWords.contains(words[next]) { return (0.5, next + 1) }
        return quarterWords.contains(words[next]) ? (0.25, next + 1) : nil
    }

    /// "A quarter of an hour", "tres cuartos de hora", "un quart d'heure", "drei viertel Stunden".
    private static func quarters(_ words: [String], _ index: Int) -> (TimeInterval, Int)? {
        var next = index
        var count = 1.0
        if next + 1 < words.count, quarterWords.contains(words[next + 1]), let (value, end) = clockNumber(words, next) ?? (articleNumbers.contains(words[next]) ? (1, next + 1) : nil),
           end == next + 1, (1...3).contains(value) {
            count = Double(value)
            next = end
        }
        guard next < words.count, quarterWords.contains(words[next]) else { return nil }
        next += 1
        if next < words.count, ["of", "de", "d"].contains(words[next]) { next += 1 }
        if next < words.count, articleNumbers.contains(words[next]) { next += 1 }
        guard next < words.count, let unit = units[words[next]] else { return nil }
        return (count * 0.25 * unit, next + 1)
    }

    /// Whole days or weeks: "2 days", "a week", "huit jours".
    private static func days(_ words: [String], _ index: Int) -> (Int, Int)? {
        guard let (value, end) = number(words, index), value >= 1, value <= 1000, value == value.rounded(),
              end < words.count, let unit = dayUnits[words[end]] else { return nil }
        return (Int(value) * unit, end + 1)
    }

    /// A length of time starting at `index`, in seconds, and the index after it:
    /// "10 minutes", "an hour and a half", "1 hour and 30 minutes", "1 hour 15", "10min".
    static func duration(_ words: [String], _ index: Int) -> (TimeInterval, Int)? {
        var total: TimeInterval = 0
        var position = index
        var found = false
        while position < words.count {
            var unit: TimeInterval
            var amount: Double
            var next: Int
            if let (length, end) = quarters(words, position) {
                amount = length; unit = 1; next = end
            } else if let value = compact(words[position]) {
                amount = value.amount; unit = value.unit; next = position + 1
            } else if let (value, end) = number(words, position), end < words.count, let named = units[words[end]] {
                amount = value; unit = named; next = end + 1
            } else {
                break
            }
            if unit > 1, let more = fraction(words, next) { amount += more.0; next = more.1 }
            total += amount * unit
            found = true
            position = next
            // "1 hour and 30 minutes", "1 hora y 30 minutos"
            if position < words.count, connectors.contains(words[position]),
               duration(words, position + 1) != nil {
                position += 1
                continue
            }
            // "1 hour 15", "une heure quinze", "an hour and 15": the next smaller unit, when
            // nothing else can be meant by the number.
            if unit >= 60 {
                let start = position < words.count && connectors.contains(words[position]) ? position + 1 : position
                if let (more, end) = clockNumber(words, start), (1..<60).contains(more), !articleNumbers.contains(words[start]),
                   end == words.count || fillers.contains(words[end]) || isFromNow(words, end) != nil
                    // "En una hora y quince llamar": the "y" says that it belongs to the hour.
                    || (unit == 3600 && start > position && more % 5 == 0 && isFree(words, end) && compact(words[end]) == nil) {
                    return (total + Double(more) * unit / 60, end)
                }
            }
            if position >= words.count || (compact(words[position]) == nil && number(words, position) == nil) { break }
        }
        return found ? (total, position) : nil
    }

    /// "10min", "2h", "30s", "1h30".
    private static func compact(_ word: String) -> (amount: Double, unit: TimeInterval)? {
        let digits = word.prefix { $0.isNumber }
        let suffix = word.dropFirst(digits.count)
        guard !digits.isEmpty, !suffix.isEmpty, let value = Double(digits) else { return nil }
        if suffix.hasPrefix("h"), let minutes = Double(suffix.dropFirst()), minutes < 60 { return (value + minutes / 60, 3600) }
        let unit: TimeInterval? = switch suffix {
        case "s", "sec", "secs": 1
        case "m", "min", "mins": 60
        case "h", "hr", "hrs": 3600
        default: nil
        }
        return unit.map { (value, $0) }
    }

    // MARK: Clock times

    struct ClockTime: Equatable {
        /// Night runs past midnight: "at 11 at night" and "at 1 at night". Midday is from ten
        /// on: "um 11 mittags", "um 1 mittags".
        enum Half { case am, pm, night, midday }
        var hour: Int
        var minute: Int
        var half: Half?
        /// Said with a marker such as "pm", "h" or "uhr", or a word such as "noon".
        var explicit: Bool
        /// Said the way a 24-hour clock is read: "6 h", "6 Uhr".
        var is24Hour = false
        var end: Int
    }

    /// A clock time starting at `index`: "3 pm", "3 30 p m", "15 h 30", "15h30", "15 uhr",
    /// "noon", "3 de la tarde", "three thirty", "ten to four", "halb vier".
    static func clock(_ words: [String], _ index: Int) -> ClockTime? {
        guard index < words.count else { return nil }
        let word = words[index]
        switch word {
        case "noon", "midday", "mediodia", "midi", "mittag":
            // In the day: left open, "at noon" said after noon was set for midnight tonight.
            return minutesOfNoon(ClockTime(hour: 12, minute: 0, half: .pm, explicit: true, end: index + 1), words)
        case "midnight", "medianoche", "minuit", "mitternacht":
            return minutesOfNoon(ClockTime(hour: 0, minute: 0, half: nil, explicit: true, end: index + 1), words)
        default: break
        }
        if let time = beforeOrAfterTheHour(words, index) { return time }

        var time = ClockTime(hour: 0, minute: 0, half: nil, explicit: false, end: index + 1)
        // Joined forms: "3pm", "15h30", "15h".
        let digits = word.prefix { $0.isNumber }
        let suffix = String(word.dropFirst(digits.count))
        if !digits.isEmpty, !suffix.isEmpty {
            guard let value = Int(digits) else { return nil }
            time.hour = value
            if suffix == "am" || suffix == "pm" {
                time.half = suffix == "am" ? .am : .pm
            } else if suffix.hasPrefix("h"), let rest = Int(suffix.dropFirst()) ?? (suffix == "h" ? 0 : nil) {
                time.minute = rest
                time.is24Hour = true
            } else {
                return nil
            }
            time.explicit = true
        } else if let value = clockNumber(words, index) {
            time.hour = value.0
            time.end = value.1
        } else {
            return nil
        }
        // "20 minutes" is not twenty o'clock.
        if time.end < words.count, units[words[time.end]] != nil, !hourMarks.contains(words[time.end]) { return nil }
        mark(&time, words)

        // Minutes: "30", "thirty", "y media", "et quart", "y veinte", "menos cuarto", "moins le quart".
        if time.end + 1 < words.count, ["y", "et"].contains(words[time.end]) {
            let next = time.end + 1
            if halfWords.contains(words[next]) { time.minute = 30; time.end += 2; time.explicit = true }
            else if quarterWords.contains(words[next]) { time.minute = 15; time.end += 2; time.explicit = true }
            else if words[time.end] == "y", let (value, end) = clockNumber(words, next), (1..<60).contains(value), isFree(words, end) {
                time.minute = value
                time.end = end
                time.explicit = true
            }
        } else if time.end + 1 < words.count, ["menos", "moins"].contains(words[time.end]) {
            let next = time.end + (words[time.end + 1] == "le" ? 2 : 1)
            let quarter = next < words.count && quarterWords.contains(words[next])
            guard let (value, end) = quarter ? (15, next + 1) : clockNumber(words, next), (1..<60).contains(value) else { return nil }
            time.end = end
            time.minute = -value
            time.explicit = true
        } else if let value = clockNumber(words, time.end), value.0 < 60, value.1 >= words.count || units[words[value.1]] == nil || hourMarks.contains(words[value.1]) {
            // "3 30", "three thirty"; but not "at 3 10 minutes".
            time.minute = value.0
            // Written with a colon, it can be nothing but a time.
            if words[time.end].count == 2, words[time.end].allSatisfy(\.isNumber) { time.explicit = true }
            time.end = value.1
            mark(&time, words)
        }
        return finished(time, words)
    }

    private static let noonWords: Set<String> = ["noon", "midday", "mediodia", "midi", "mittag"]

    /// "Midi et demi", "midi moins le quart", "medianoche y diez", "midi vingt": the minutes
    /// were left in the message, and it was set for noon.
    private static func minutesOfNoon(_ noon: ClockTime, _ words: [String]) -> ClockTime? {
        var time = noon
        let next = noon.end
        guard next + 1 < words.count else {
            if next < words.count, ["midi", "minuit"].contains(words[next - 1]), let (value, end) = clockNumber(words, next), (1..<60).contains(value) {
                time.minute = value
                time.end = end
            }
            return time
        }
        if ["y", "et"].contains(words[next]) {
            if halfWords.contains(words[next + 1]) { time.minute = 30; time.end = next + 2 }
            else if quarterWords.contains(words[next + 1]) { time.minute = 15; time.end = next + 2 }
            else if words[next] == "y", let (value, end) = clockNumber(words, next + 1), (1..<60).contains(value), isFree(words, end) { time.minute = value; time.end = end }
        } else if ["menos", "moins"].contains(words[next]) {
            let start = words[next + 1] == "le" ? next + 2 : next + 1
            let quarter = start < words.count && quarterWords.contains(words[start])
            guard let (value, end) = quarter ? (15, start + 1) : clockNumber(words, start), (1..<60).contains(value) else { return time }
            time.minute = -value
            time.end = end
            return finished(time, words)
        } else if ["midi", "minuit"].contains(words[next - 1]), let (value, end) = clockNumber(words, next), (1..<60).contains(value),
                  end == words.count || fillers.contains(words[end]) {
            time.minute = value
            time.end = end
        }
        return time
    }

    /// "O'clock", "h", "heures", "Uhr", where the time stands now.
    private static func mark(_ time: inout ClockTime, _ words: [String]) {
        if starts(words, time.end, ["o", "clock"]) { time.end += 2; time.explicit = true }
        else if time.end < words.count, words[time.end] == "oclock" { time.end += 1; time.explicit = true }
        else if time.end < words.count, hourMarks.contains(words[time.end]) { time.end += 1; time.explicit = true; time.is24Hour = true }
    }

    /// With the half of the day, if it is said, and in order: the hour from 0 to 23.
    private static func finished(_ time: ClockTime, _ words: [String]) -> ClockTime? {
        var time = time
        // am, pm, "in the morning", "de la tarde", "du soir", "abends"
        if time.half == nil, let (found, end) = meridiem(words, time.end) {
            time.half = found
            time.end = end
            time.explicit = true
        }
        guard time.hour >= 0, time.hour <= 24, time.minute < 60 else { return nil }
        // "22 Uhr abends" says it twice.
        if time.hour > 12 || time.hour == 0 {
            if let half = time.half, half == .am { return nil }
            time.half = nil
        }
        if time.minute < 0 {
            // "Las cinco menos cuarto" is 4:45, and "la una menos cuarto" 12:45.
            time.minute += 60
            if time.hour == 1 { time.hour = 12 } else {
                time.hour = (time.hour + 23) % 24
                // "Ten to twelve at noon" is still in the morning.
                if time.hour == 11, time.half == .pm { time.half = .am }
                if time.hour == 11, time.half == .night { time.half = .pm }
            }
        }
        if time.hour == 24 { time.hour = 0 }
        return time
    }

    /// "Ten to four", "quarter past three", "five minutes past three", "zehn vor vier",
    /// "Viertel nach drei", "halb vier", "fünf vor halb vier". The number is the minutes here:
    /// "at ten to four" was set for ten o'clock, with "four" in the message.
    private static func beforeOrAfterTheHour(_ words: [String], _ index: Int) -> ClockTime? {
        var time = ClockTime(hour: 0, minute: 0, half: nil, explicit: true, end: index)
        var minutes: Int?
        var next = index
        if next + 1 < words.count, words[next] == "a", quarterWords.contains(words[next + 1]) { next += 1 }
        if quarterWords.contains(words[next]) { minutes = 15; next += 1 }
        else if words[next] == "half" { minutes = 30; next += 1 }
        else if let (value, end) = clockNumber(words, next), (1..<60).contains(value) { minutes = value; next = end }
        if minutes != nil, next < words.count, units[words[next]] == 60 { next += 1 }
        var sign = 0
        if minutes != nil {
            guard next < words.count else { return nil }
            switch words[next] {
            case "to", "till", "til", "before", "vor": sign = -1
            case "past", "after", "nach": sign = 1
            default: return nil
            }
            next += 1
        }
        // "Ten to noon", "five past midnight".
        if let minutes, next < words.count, noonWords.contains(words[next]) || ["midnight", "mitternacht"].contains(words[next]) {
            time.hour = noonWords.contains(words[next]) ? 12 : 24
            time.half = time.hour == 12 ? .pm : nil
            time.minute = sign * minutes
            time.end = next + 1
            return finished(time, words)
        }
        let halb = next < words.count && words[next] == "halb"
        if halb { next += 1 }
        guard minutes != nil || halb, let (hour, end) = clockNumber(words, next), (1...24).contains(hour), isFree(words, end) else { return nil }
        // "Halb vier" is half past three.
        let total = (halb ? -30 : 0) + sign * (minutes ?? 0)
        time.hour = hour
        time.end = end
        mark(&time, words)
        if total >= 0 { time.minute = total } else { time.minute = total }
        return finished(time, words)
    }

    /// Whether a number that ends here stands alone, and isn't the start of "4 people" said
    /// with a unit: "at 8 to 10 minutes" is not ten to eight.
    private static func isFree(_ words: [String], _ index: Int) -> Bool {
        index >= words.count || units[words[index]] == nil || hourMarks.contains(words[index])
    }

    /// A whole number for a clock: digits, or words such as "three" or "twenty five".
    private static func clockNumber(_ words: [String], _ index: Int) -> (Int, Int)? {
        guard index >= 0, index < words.count else { return nil }
        let word = words[index]
        if word.allSatisfy(\.isNumber), let value = Int(word) { return (value, index + 1) }
        // "a" and "an" are numbers only in lengths of time ("a minute").
        guard word != "a", word != "an", let named = numbers[word], named == named.rounded() else { return nil }
        var value = Int(named)
        var next = index + 1
        if word == "dix", let more = afterTen(words, next) { return (more, next + 1) }
        // "Treinta y uno", "trente et un", and "vingt et une heures".
        if value >= 20, value % 10 == 0, next + 1 < words.count, let ones = numbers[words[next + 1]],
           words[next] == "y" ? value >= 30 && (1...9).contains(ones) : words[next] == "et" && ["un", "une"].contains(words[next + 1]) {
            return (value + Int(ones), next + 2)
        }
        if value >= 20, value % 10 == 0, next < words.count, let ones = numbers[words[next]], ones >= 1, ones <= 9,
           words[next] != "a", words[next] != "an" {
            value += Int(ones)
            next += 1
        }
        return (value, next)
    }
}
