// VoiceCommands.swift — what "Audio Split, …" can do. Say the wake word, then a
// command, such as "Audio Split, quiet everything" or "Audio Split, what time is it?".
// "Launch VoiceOver training" works without the wake word. Commands work in the Mac's
// language: each has English phrases and the same in Spanish, French or German.
// Risky ones (restarting VoiceOver, switching the output) ask for a yes or no first.

import AppKit

struct VoiceAction {
    /// How it's named in "What can I say?".
    let name: String
    /// Ways to say it, normalized: any one of them in the command picks this action.
    let phrases: [String]
    /// A question to confirm first, or nil to act straight away.
    var confirm: String?
    /// Whether it's named in "What can I say?" (the other half of a pair, such as "unmute
    /// me" beside "mute me", isn't named twice).
    var listed = true
    /// Reveals you or acts for you (unmuting, the camera, recording, leaving, pressing
    /// things, and reading aloud what is on your screen, in your calendar or among your
    /// reminders): not taken by voice alone while a call plays through the speakers.
    var guarded = false
    /// Only tells something. The others change something, and are not done when the words
    /// were a question ("is my camera on?") or a "don't" (see `VoiceCommands.match`).
    var answers = false
    /// Asks other apps about their controls: left out of a copy that may not (see Edition.swift).
    var needsOtherApps = false
    let perform: () -> Void
}

enum VoiceCommands {
    static let wakeWords = ["audio split", "audiosplit", "audio splits", "audio-split"]

    /// Lowercase, without accents or punctuation, single spaces.
    static func normalize(_ text: String) -> String {
        let folded = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        let letters = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(letters).split(separator: " ").joined(separator: " ")
    }

    /// What was said after the last "Audio Split", or nil if it wasn't said.
    static func command(after text: String) -> String? {
        let words = normalize(text).replacingOccurrences(of: "audiosplit", with: "audio split")
        guard let range = words.range(of: "audio split", options: .backwards) else { return nil }
        // "VoiceOver Audio Split" is the app's name, as VoiceOver reads it in window titles.
        if words[..<range.lowerBound].hasSuffix("voiceover ") || words[..<range.lowerBound].hasSuffix("voice over ") { return nil }
        var rest = String(words[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if rest.hasPrefix("s ") { rest.removeFirst(2) } // "audio splits"
        return rest
    }

    /// A phrase list: English always, plus the Mac's language, separated by "|".
    static func phrases(_ english: String, _ localized: String) -> [String] {
        Set((english + "|" + localized).split(separator: "|").map { normalize(String($0)) }.filter { !$0.isEmpty }).sorted()
    }

    static let yes = phrases("yes|yeah|yep|confirm|do it|ok|okay",
                             String(localized: "yes|okay|confirm", comment: "Voice answers meaning yes, separated by |"))
    static let no = phrases("no|nope|cancel|stop|never mind",
                            String(localized: "no|cancel|never mind", comment: "Voice answers meaning no, separated by |"))

    /// Whether an answer contains one of these words or phrases, as whole words.
    static func says(_ answer: String, any options: [String]) -> Bool {
        let padded = " " + normalize(answer) + " "
        return options.contains { padded.contains(" " + $0 + " ") }
    }

    /// Words that turn a yes phrase around: "don't do it", "mach das nicht", "pas d'accord".
    static let not = ["don t", "dont", "do not", "not", "never", "tampoco", "nunca", "pas", "ne", "jamais", "nicht", "kein", "keine", "niemals"]

    /// How a question begins that is answered with yes, no or a fact.
    private static let questionStarts = [
        "is", "are", "am", "was", "were", "has", "have", "had", "did", "does", "do i", "do you", "do we", "what", "whats", "why", "how", "hows",
        "where", "wheres", "when", "which", "who", "whos", "whose",
        "esta", "estan", "estoy", "estaba", "es", "son", "tengo", "hay", "que", "por que", "como", "donde", "cuando", "cual", "quien",
        "est", "est ce", "ai", "ai je", "suis", "suis je", "etait", "sont", "quel", "quelle", "pourquoi", "comment", "ou", "quand", "qui", "que",
        "ist", "sind", "bin", "war", "hat", "habe", "hab", "was", "warum", "wie", "wo", "wann", "welche", "welcher", "wer", "lauft",
        "will my", "will the", "y a t il", "gibt es",
    ]

    static func isQuestion(_ command: String) -> Bool {
        let padded = normalize(command) + " "
        return questionStarts.contains { padded.hasPrefix($0 + " ") }
    }

    /// "Don't mute me", "schalte die Kamera nicht an", "no actives la cámara".
    static func isNegated(_ command: String) -> Bool {
        let words = normalize(command)
        return words.hasPrefix("no ") || says(words, any: not)
    }

    /// The action whose phrase appears in the command; the longest phrase wins, so
    /// "speech left" isn't taken for "speech".
    ///
    /// A question or a "don't" never changes anything. Until the audit of 28 December 2026
    /// "is my camera on?" held the phrase "camera on" and turned the camera on in the
    /// meeting; the "Your video is on" that followed sounded like the answer.
    static func match(_ command: String, in actions: [VoiceAction]) -> VoiceAction? {
        let whole = normalize(command)
        let asked = isQuestion(whole), negated = isNegated(whole)
        return match(whole, in: actions) { action, phrase in
            action.answers || !((asked && !isQuestion(phrase)) || (negated && !isNegated(phrase)))
        }
    }

    /// Whether the command would have changed something had it not been a question or a "don't".
    static func wasHeldBack(_ command: String, in actions: [VoiceAction]) -> Bool {
        match(command, in: actions) == nil && match(normalize(command), in: actions, where: { _, _ in true }) != nil
    }

    private static func match(_ whole: String, in actions: [VoiceAction], where fits: (VoiceAction, String) -> Bool) -> VoiceAction? {
        let padded = " " + whole + " "
        var best: (action: VoiceAction, length: Int)?
        for action in actions {
            // One-word phrases ("time", "help", "scan") only when they're the whole command,
            // so "Audio Split is the app I use all the time" does nothing.
            for phrase in action.phrases where (phrase.contains(" ") ? padded.contains(" " + phrase + " ") : whole == phrase)
                && phrase.count > (best?.length ?? 0) && fits(action, phrase) {
                best = (action, phrase.count)
            }
        }
        return best?.action
    }

    /// "find the search field" → "the search field", for Do It for Me.
    /// The name in "switch student to Maria" (and Spanish, French, German), or nil.
    static func studentName(in command: String) -> String? {
        let words = normalize(command)
        let starts = ["switch student to ", "switch to student ", "change student to ", "cambiar al estudiante ",
                      "cambiar a estudiante ", "passer a l eleve ", "changer d eleve pour ", "wechsle zu schuler ", "schuler wechseln zu "]
        guard let start = starts.first(where: { words.hasPrefix($0) }) else { return nil }
        let name = String(words.dropFirst(start.count)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Words that start a timer or reminder, in English, Spanish, French and German.
    static func isReminder(_ command: String) -> Bool { ReminderParser.mayBeOne(command) }

    /// What was said after the last "Audio Split", as it was heard: capitals, accents and
    /// punctuation kept. For words that are kept and said back (a reminder's text);
    /// commands are matched on `command(after:)`. Handed the flattened command, the
    /// reminder parser kept "appeler l ecole" for "appeler l'école", and took "1.5 hours"
    /// for "1" and "5 hours".
    static func heard(after text: String) -> String? {
        var last: Range<String.Index>?
        for wake in wakeWords {
            guard let range = text.range(of: wake, options: [.caseInsensitive, .diacriticInsensitive, .backwards]) else { continue }
            if last.map({ range.upperBound > $0.upperBound }) ?? true { last = range }
        }
        guard let last else { return nil }
        let rest = text[last.upperBound...].drop { $0.isWhitespace || $0.isPunctuation }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What to look for with the camera, from "look for my keys", "where are my glasses" and
    /// the same in Spanish, French and German; nil for anything else.
    static func objectRequest(in command: String) -> String? {
        let words = normalize(command)
        let starts = ["look for ", "where are my ", "where is my ", "where s my ", "busca mi ", "busca mis ", "donde esta mi ",
                      "donde estan mis ", "cherche mon ", "cherche ma ", "cherche mes ", "ou est mon ", "ou est ma ",
                      "ou sont mes ", "suche mein ", "suche meine ", "suche meinen ", "wo ist mein ", "wo ist meine ", "wo sind meine "]
        guard let start = starts.first(where: { words.hasPrefix($0) }) else { return nil }
        let rest = String(words.dropFirst(start.count)).trimmingCharacters(in: .whitespaces)
        // What comes after the start ("the word exit" keeps "word"). Passed whole, "busca mi
        // teléfono" and "where's my phone" were searched for as written words, start and all.
        return rest.isEmpty ? nil : rest
    }

    static func findRequest(in command: String) -> String? {
        let starts = phrases("find|go to|move to|take me to",
                             String(localized: "find|go to", comment: "Voice command words that start a Do It for Me request, separated by |"))
        let text = normalize(command)
        // "Find a window" is a command of its own, not a search in the front app.
        guard !all.contains(where: { $0.phrases.contains(text) }) else { return nil }
        for start in starts.sorted(by: { $0.count > $1.count }) where text.hasPrefix(start + " ") {
            return String(text.dropFirst(start.count + 1))
        }
        return nil
    }

    // MARK: The commands

    private static var app: AppDelegate? { NSApp.delegate as? AppDelegate }
    private static var controller: Controller { Controller.shared }

    /// "Next lesson", "daily practice". Not in the middle of a lesson: it was dropped where
    /// it stood, with its answers and its report, for one word the microphone made out.
    private static func startLesson(_ lesson: @autoclosure () -> Lesson) {
        guard LessonRunner.shared.isBetweenLessons else {
            return Announcer.say(String(localized: "A lesson is running. Finish or stop it first."))
        }
        app?.showLessons()
        LessonRunner.shared.start(lesson())
    }

    /// What this copy of the app can be told to do.
    static var all: [VoiceAction] { actions(readsOtherApps: Edition.readsOtherApps) }

    static func actions(readsOtherApps: Bool) -> [VoiceAction] {
        var actions: [VoiceAction] = [
            // Rescue
            VoiceAction(name: String(localized: "Turn on VoiceOver"),
                        phrases: phrases("turn on voiceover|start voiceover|voiceover on",
                                         String(localized: "turn on voiceover|start voiceover", comment: "Voice command phrases, separated by |"))) {
                if NSWorkspace.shared.isVoiceOverEnabled { Announcer.say(String(localized: "VoiceOver is already on.")) }
                else { MainActor.assumeIsolated { VoiceOverRescue.restart() } }
            },
            VoiceAction(name: String(localized: "Restart VoiceOver"),
                        phrases: phrases("restart voiceover|reset voiceover|fix voiceover",
                                         String(localized: "restart voiceover", comment: "Voice command phrases, separated by |")),
                        confirm: String(localized: "Restart VoiceOver?")) {
                MainActor.assumeIsolated { VoiceOverRescue.restart() }
            },
            VoiceAction(name: String(localized: "Where am I?"),
                        phrases: phrases("where am i|where is the cursor",
                                         String(localized: "where am i", comment: "Voice command phrases, separated by |")), guarded: true, answers: true) {
                WhereAmI.announce()
            },
            VoiceAction(name: String(localized: "Stop talking"),
                        phrases: phrases("stop talking|silence voiceover|be quiet|quiet voiceover",
                                         String(localized: "stop talking|silence voiceover", comment: "Voice command phrases, separated by |"))) {
                if !controller.speechSilenced { controller.toggleSilence() } else { Announcer.say(String(localized: "VoiceOver is already silent.")) }
            },
            VoiceAction(name: String(localized: "Speak again"),
                        phrases: phrases("speak again|voiceover back|start talking|unsilence",
                                         String(localized: "speak again|start talking", comment: "Voice command phrases, separated by |"))) {
                if controller.speechSilenced { controller.toggleSilence() } else { Announcer.say(String(localized: "VoiceOver is already speaking.")) }
            },
            VoiceAction(name: String(localized: "What can I say?"),
                        phrases: phrases("what can i say|help|voice commands|list commands",
                                         String(localized: "what can i say|help", comment: "Voice command phrases, separated by |")), answers: true) {
                Announcer.say(whatCanISay())
            },
            // Hands-free reading and the camera
            VoiceAction(name: String(localized: "Read this page"),
                        phrases: phrases("read this page|scan|scan and read|read this letter|read this document",
                                         String(localized: "read this page|scan", comment: "Voice command phrases, separated by |")), answers: true) {
                app?.showScan()
                ScanReader.shared.start()
            },
            VoiceAction(name: String(localized: "What color is this?"),
                        phrases: phrases("what color is this|what colour is this|identify color|what color",
                                         String(localized: "what color is this", comment: "Voice command phrases, separated by |")), answers: true) {
                controller.run(.colorIdentifier)
            },
            VoiceAction(name: String(localized: "Read this barcode"),
                        phrases: phrases("read this barcode|read this code|barcode|qr code|read this qr code",
                                         String(localized: "read this barcode|barcode", comment: "Voice command phrases, separated by |")), answers: true) {
                if !CodeReader.isRunning { controller.run(.codeReader) }
            },
            VoiceAction(name: String(localized: "Read this label"),
                        phrases: phrases("read this label|read this medicine|read this bottle|medicine label",
                                         String(localized: "read this label", comment: "Voice command phrases, separated by |")), answers: true) {
                if !LabelReader.isRunning { controller.run(.labelReader) }
            },
            VoiceAction(name: String(localized: "What money is this?"),
                        phrases: phrases("what money is this|identify money|what note is this|what bill is this",
                                         String(localized: "what money is this", comment: "Voice command phrases, separated by |")), answers: true) {
                controller.run(.moneyReader)
            },
            VoiceAction(name: String(localized: "Read the window"),
                        phrases: phrases("read the window|read the screen|read this window|read shared screen",
                                         String(localized: "read the window|read the screen", comment: "Voice command phrases, separated by |")),
                        guarded: true, answers: true) {
                controller.run(.readWindow)
            },
            // Sound
            VoiceAction(name: String(localized: "Speech left"),
                        phrases: phrases("speech left|voiceover left|speech in my left ear",
                                         String(localized: "speech left", comment: "Voice command phrases, separated by |"))) {
                controller.setSide(.left)
            },
            VoiceAction(name: String(localized: "Speech right"),
                        phrases: phrases("speech right|voiceover right|speech in my right ear",
                                         String(localized: "speech right", comment: "Voice command phrases, separated by |"))) {
                controller.setSide(.right)
            },
            VoiceAction(name: String(localized: "Split off"),
                        phrases: phrases("split off|turn off the split|stop the split|both ears",
                                         String(localized: "split off", comment: "Voice command phrases, separated by |"))) {
                controller.setSide(nil)
            },
            VoiceAction(name: String(localized: "Quiet everything"),
                        phrases: phrases("quiet everything|quiet all|mute everything|silence everything",
                                         String(localized: "quiet everything", comment: "Voice command phrases, separated by |"))) {
                controller.quietEverything()
            },
            VoiceAction(name: String(localized: "Sound back"),
                        phrases: phrases("sound back|unquiet|bring sound back|sound on",
                                         String(localized: "sound back", comment: "Voice command phrases, separated by |"))) {
                controller.bringSoundBack()
            },
            VoiceAction(name: String(localized: "Mute my microphone"),
                        phrases: phrases("mute my microphone|mute microphone|mute the mic|mute my mic|mic off",
                                         String(localized: "mute my microphone|mute microphone", comment: "Voice command phrases, separated by |"))) {
                guard AudioSystem.isMicMuted else { return controller.toggleMicrophone() }
                // With one that can't be muted still live, "already muted" is not the truth.
                let live = AudioSystem.stillLive
                Announcer.say(live.isEmpty ? String(localized: "Your microphone is already muted.") : AudioSystem.mutedWords(stillLive: live))
            },
            VoiceAction(name: String(localized: "Unmute"),
                        phrases: phrases("unmute|unmute my microphone|unmute microphone|mic on",
                                         String(localized: "unmute|unmute my microphone", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                if AudioSystem.isMicMuted { controller.toggleMicrophone() } else { Announcer.say(String(localized: "Your microphone is already on.")) }
            },
            VoiceAction(name: String(localized: "Next output device"),
                        phrases: phrases("next output device|next output|switch output|change output|next device",
                                         String(localized: "next output device|switch output", comment: "Voice command phrases, separated by |")),
                        confirm: String(localized: "Switch to the next output device?"), guarded: true) {
                controller.nextOutputDevice()
            },
            // Keeping or undoing a sound change
            VoiceAction(name: String(localized: "Keep the sound setting"),
                        phrases: phrases("keep it|keep the setting|keep the sound setting|keep this setting",
                                         String(localized: "keep it|keep the setting", comment: "Voice command phrases, separated by |"))) {
                SoundSafety.shared.isWaiting ? SoundSafety.shared.keep()
                    : Announcer.say(String(localized: "There's no sound change waiting to be kept."))
            },
            VoiceAction(name: String(localized: "Go back to the old sound setting"),
                        phrases: phrases("go back|undo that|undo the sound change|put it back",
                                         String(localized: "go back|undo that", comment: "Voice command phrases, separated by |"))) {
                SoundSafety.shared.isWaiting ? SoundSafety.shared.undo()
                    : Announcer.say(String(localized: "There's no sound change to undo."))
            },
            // Calls and meetings
            VoiceAction(name: String(localized: "Am I muted?"),
                        phrases: phrases("am i muted|am i unmuted|am i on mute|mute status|is my mic on|is the mic on|is my microphone on|is the microphone on"
                                            + "|is my mic muted|is the mic muted|is my microphone muted|is the microphone muted|microphone status",
                                         String(localized: "am i muted|mute status", comment: "Voice command phrases, separated by |")),
                        answers: true, needsOtherApps: true) {
                MeetingHelpers.sayMuteStatus()
            },
            VoiceAction(name: String(localized: "Is my camera on?"),
                        phrases: phrases("is my camera on|is the camera on|is my camera off|is the camera off|is my video on|is the video on|is my video off"
                                            + "|am i on camera|camera status|video status",
                                         String(localized: "is my camera on|camera status", comment: "Voice command phrases, separated by |")),
                        answers: true, needsOtherApps: true) {
                MeetingHelpers.sayVideoStatus()
            },
            // Each of these goes to the state asked for. As one command per pair that just
            // pressed the button, "mute me" while muted unmuted, and "camera off" while off
            // turned the camera on. "Toggle" still presses whatever the state.
            VoiceAction(name: String(localized: "Mute me in the meeting"),
                        // ("Mute my microphone" belongs to the Mac's own mute above. Listed
                        // here as well, it could never reach this command.)
                        phrases: phrases("mute me|mute the meeting",
                                         String(localized: "mute me", comment: "Voice command phrases, separated by |")), needsOtherApps: true) {
                MeetingHelpers.setMute(true)
            },
            VoiceAction(name: String(localized: "Mute me in the meeting"),
                        phrases: phrases("unmute me|unmute the meeting",
                                         String(localized: "unmute me", comment: "Voice command phrases, separated by |")),
                        listed: false, guarded: true, needsOtherApps: true) {
                MeetingHelpers.setMute(false)
            },
            VoiceAction(name: String(localized: "Mute me in the meeting"), phrases: phrases("toggle mute", ""), listed: false, guarded: true, needsOtherApps: true) {
                MeetingHelpers.toggleMute()
            },
            VoiceAction(name: String(localized: "Camera on or off"),
                        phrases: phrases("camera on|turn my camera on|video on",
                                         String(localized: "camera on", comment: "Voice command phrases, separated by |")),
                        guarded: true, needsOtherApps: true) {
                MeetingHelpers.setVideo(true)
            },
            VoiceAction(name: String(localized: "Camera on or off"),
                        phrases: phrases("camera off|turn my camera off|video off",
                                         String(localized: "camera off", comment: "Voice command phrases, separated by |")), listed: false, needsOtherApps: true) {
                MeetingHelpers.setVideo(false)
            },
            VoiceAction(name: String(localized: "Camera on or off"), phrases: phrases("toggle video|toggle camera", ""), listed: false, guarded: true, needsOtherApps: true) {
                MeetingHelpers.toggleVideo()
            },
            VoiceAction(name: String(localized: "Raise my hand"),
                        phrases: phrases("raise my hand|raise hand",
                                         String(localized: "raise my hand", comment: "Voice command phrases, separated by |")),
                        guarded: true, needsOtherApps: true) {
                MeetingHelpers.setHand(true)
            },
            VoiceAction(name: String(localized: "Raise my hand"),
                        phrases: phrases("lower my hand|lower hand",
                                         String(localized: "lower my hand", comment: "Voice command phrases, separated by |")), listed: false,
                        guarded: true, needsOtherApps: true) {
                MeetingHelpers.setHand(false)
            },
            VoiceAction(name: String(localized: "Raise my hand"), phrases: phrases("toggle hand|toggle my hand", ""), listed: false, guarded: true, needsOtherApps: true) {
                MeetingHelpers.toggleHand()
            },
            VoiceAction(name: String(localized: "Who's talking?"),
                        phrases: phrases("who s talking|whos talking|who is talking|who is speaking|who s speaking",
                                         String(localized: "who is talking|who is speaking", comment: "Voice command phrases, separated by |")), answers: true, needsOtherApps: true) {
                MeetingHelpers.sayWhoIsTalking()
            },
            VoiceAction(name: String(localized: "Read the chat"),
                        phrases: phrases("read the chat|read meeting chat|read the meeting chat|any new messages in the chat",
                                         String(localized: "read the chat", comment: "Voice command phrases, separated by |")), guarded: true, answers: true, needsOtherApps: true) {
                MeetingHelpers.readChat()
            },
            VoiceAction(name: String(localized: "Leave the meeting"),
                        phrases: phrases("leave the meeting|leave meeting|hang up|end the call",
                                         String(localized: "leave the meeting|hang up", comment: "Voice command phrases, separated by |")),
                        confirm: MeetingHelpers.leaveNeedsConfirmation, guarded: true, needsOtherApps: true) {
                MeetingHelpers.leave(confirmed: true)
            },
            VoiceAction(name: String(localized: "Call captions"),
                        phrases: phrases("call captions|caption the call|captions for the call",
                                         String(localized: "call captions|caption the call", comment: "Voice command phrases, separated by |"))) {
                MainActor.assumeIsolated { CallCaptions.shared.toggle() }
            },
            // On and off go to the state asked for: as phrases of the one command above,
            // "turn off call captions" said with captions off turned them on.
            VoiceAction(name: String(localized: "Call captions"),
                        phrases: phrases("turn on call captions|start call captions|call captions on",
                                         String(localized: "turn on call captions", comment: "Voice command phrases, separated by |")),
                        listed: false) {
                MainActor.assumeIsolated {
                    CallCaptions.shared.isRunning ? Announcer.say(String(localized: "Call captions are on")) : CallCaptions.shared.start()
                }
            },
            VoiceAction(name: String(localized: "Call captions"),
                        phrases: phrases("turn off call captions|stop call captions|call captions off",
                                         String(localized: "turn off call captions", comment: "Voice command phrases, separated by |")),
                        listed: false) {
                MainActor.assumeIsolated {
                    CallCaptions.shared.isRunning ? CallCaptions.shared.stop() : Announcer.say(String(localized: "Call captions are off."))
                }
            },
            VoiceAction(name: String(localized: "What did they say?"),
                        phrases: phrases("what did they say|last caption|read the caption|read the last caption",
                                         String(localized: "what did they say|last caption", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { CallCaptions.shared.readLast() }
            },
            VoiceAction(name: String(localized: "Hearing profile"),
                        phrases: phrases("hearing profile|my hearing profile|hearing test",
                                         String(localized: "hearing profile|hearing test", comment: "Voice command phrases, separated by |"))) {
                app?.showHearingProfile()
            },
            // Camera, recording and pictures
            VoiceAction(name: String(localized: "Can you see me?"),
                        phrases: phrases("can you see me|is my face centered|am i in the frame|check my camera|check the camera|am i centered",
                                         String(localized: "can you see me|is my face centered", comment: "Voice command phrases, separated by |")), answers: true) {
                controller.checkCamera()
            },
            // "Stop recording" stops and never starts one, and the other way round.
            VoiceAction(name: String(localized: "Record the screen"),
                        phrases: phrases("record the screen|start recording",
                                         String(localized: "record the screen", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                MainActor.assumeIsolated {
                    ScreenRecorder.shared.isRecording ? Announcer.say(String(localized: "Recording. Use the same command again to stop."))
                                                      : ScreenRecorder.shared.start()
                }
            },
            VoiceAction(name: String(localized: "Record the screen"),
                        phrases: phrases("stop recording|stop the recording",
                                         String(localized: "stop recording", comment: "Voice command phrases, separated by |")), listed: false) {
                MainActor.assumeIsolated {
                    ScreenRecorder.shared.isRecording ? ScreenRecorder.shared.stop()
                                                      : Announcer.say(String(localized: "The screen isn't being recorded."))
                }
            },
            VoiceAction(name: String(localized: "Record the screen"), phrases: phrases("screen recording", ""), listed: false, guarded: true) {
                MainActor.assumeIsolated { ScreenRecorder.shared.toggle() }
            },
            VoiceAction(name: String(localized: "Describe images automatically"),
                        phrases: phrases("describe images automatically|automatic image descriptions|auto describe",
                                         String(localized: "describe images automatically", comment: "Voice command phrases, separated by |")),
                        guarded: true, needsOtherApps: true) {
                controller.toggleAutoDescribe()
            },
            // Everyday tools
            VoiceAction(name: String(localized: "My timers and reminders"),
                        phrases: phrases("what timers are set|list reminders|my reminders|list timers|my timers",
                                         String(localized: "my reminders|my timers", comment: "Voice command phrases, separated by |")),
                        guarded: true, answers: true) {
                Reminders.shared.speakList()
            },
            VoiceAction(name: String(localized: "Cancel the timer"),
                        phrases: phrases("cancel the timer|cancel the last reminder|cancel the reminder|stop the timer",
                                         String(localized: "cancel the timer|cancel the reminder", comment: "Voice command phrases, separated by |"))) {
                Reminders.shared.cancelLast()
            },
            VoiceAction(name: String(localized: "Previous clipboard item"),
                        phrases: phrases("previous clipboard|last clipboard item|clipboard history",
                                         String(localized: "previous clipboard|clipboard history", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                ClipboardHistory.shared.speak(2)
            },
            VoiceAction(name: String(localized: "Switch window"),
                        phrases: phrases("switch window|switch windows|find a window|list windows",
                                         String(localized: "switch window|list windows", comment: "Voice command phrases, separated by |")), needsOtherApps: true) {
                app?.showWindowSwitcher()
            },
            VoiceAction(name: String(localized: "Stop looking"),
                        phrases: phrases("stop looking|stop finding|stop the object finder",
                                         String(localized: "stop looking", comment: "Voice command phrases, separated by |"))) {
                ObjectFinder.stop()
            },
            // Quick questions
            VoiceAction(name: String(localized: "What time is it?"),
                        phrases: phrases("what time is it|what s the time|whats the time|tell me the time|time",
                                         String(localized: "what time is it", comment: "Voice command phrases, separated by |")), answers: true) {
                Announcer.say(DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .short))
            },
            VoiceAction(name: String(localized: "How's my battery?"),
                        phrases: phrases("how s my battery|hows my battery|battery|battery level",
                                         String(localized: "battery", comment: "Voice command phrases, separated by |")), answers: true) {
                Announcer.say(SystemStatus.battery() ?? String(localized: "This Mac has no battery."))
            },
            VoiceAction(name: String(localized: "System status"),
                        phrases: phrases("system status|status",
                                         String(localized: "system status", comment: "Voice command phrases, separated by |")), answers: true) {
                controller.announceSystemStatus()
            },
            VoiceAction(name: String(localized: "Screen OCR"),
                        phrases: phrases("screen ocr|screen o c r|ocr|ocr the screen|ocr the window|recognize the screen|recognise the screen|recognize the window|navigate the screen|click text on the screen",
                                         String(localized: "screen ocr|recognize the screen", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                MainActor.assumeIsolated { ScreenOCR.shared.capture(thenNavigate: true) }
            },
            VoiceAction(name: String(localized: "Screen OCR of the whole screen"),
                        phrases: phrases("ocr the whole screen|screen ocr whole screen|recognize the whole screen|recognise the whole screen",
                                         String(localized: "ocr the whole screen", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                MainActor.assumeIsolated { ScreenOCR.shared.capture(wholeScreen: true, thenNavigate: true) }
            },
            // Watching and stopping are two commands: as one, "stop watching" said with
            // nothing watched began to watch.
            VoiceAction(name: String(localized: "Watch this window"),
                        phrases: phrases("watch this window|watch the window|watch the front window",
                                         String(localized: "watch this window", comment: "Voice command phrases, separated by |"))) {
                MainActor.assumeIsolated {
                    // Already watching: the window now in front is the one meant.
                    if ScreenWatch.shared.isWatching { ScreenWatch.shared.stop(saying: nil) }
                    ScreenWatch.shared.start()
                }
            },
            VoiceAction(name: String(localized: "Watch this window"),
                        phrases: phrases("stop watching|stop watching the window",
                                         String(localized: "stop watching", comment: "Voice command phrases, separated by |")),
                        listed: false) {
                MainActor.assumeIsolated {
                    ScreenWatch.shared.isWatching ? ScreenWatch.shared.stop(saying: String(localized: "Stopped watching the window."))
                                                  : Announcer.say(String(localized: "No window is being watched."))
                }
            },
            VoiceAction(name: String(localized: "What's next?"),
                        phrases: phrases("what's next|whats next|what is next|next meeting|my next meeting|what's on my calendar|next event",
                                         String(localized: "what's next|next meeting", comment: "Voice command phrases, separated by |")),
                        guarded: true, answers: true) {
                MainActor.assumeIsolated { Agenda.whatsNext() }
            },
            VoiceAction(name: String(localized: "Join my meeting"),
                        phrases: phrases("join my meeting|join the meeting|open the meeting link|open my meeting",
                                         String(localized: "join my meeting|join the meeting", comment: "Voice command phrases, separated by |")),
                        guarded: true) {
                MainActor.assumeIsolated { Agenda.join() }
            },
            VoiceAction(name: String(localized: "Progress bar tones"),
                        phrases: phrases("progress bar tones|progress tones|progress beeps", String(localized: "progress bar tones", comment: "Voice command phrases, separated by |")), needsOtherApps: true) {
                controller.toggleProgressTones()
            },
            VoiceAction(name: String(localized: "Indentation tones"),
                        phrases: phrases("indentation tones|indent tones", String(localized: "indentation tones", comment: "Voice command phrases, separated by |")), needsOtherApps: true) {
                controller.toggleIndentTones()
            },
            VoiceAction(name: String(localized: "How far is this indented?"),
                        phrases: phrases("how far is this indented|say the indentation|say indentation|indentation",
                                         String(localized: "say the indentation|indentation", comment: "Voice command phrases, separated by |")), answers: true, needsOtherApps: true) {
                IndentTones.sayCurrent()
            },
            VoiceAction(name: String(localized: "Resource monitor"),
                        phrases: phrases("resource monitor|resources|system resources|how busy is my mac|how busy is the mac",
                                         String(localized: "resource monitor|resources", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce() }
            },
            VoiceAction(name: String(localized: "Processor use"),
                        phrases: phrases("processor|cpu|cpu usage|processor usage|processor use|how busy is the processor|how busy is the cpu",
                                         String(localized: "processor|processor usage", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce(.processor) }
            },
            VoiceAction(name: String(localized: "Memory use"),
                        phrases: phrases("memory|memory usage|memory use|how much memory|how much memory is free|ram",
                                         String(localized: "memory|how much memory", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce(.memory) }
            },
            VoiceAction(name: String(localized: "Disk space"),
                        phrases: phrases("disk space|free space|how much space|how much space is left|storage|how much storage",
                                         String(localized: "disk space|free space", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce(.disks) }
            },
            VoiceAction(name: String(localized: "Uptime and system"),
                        phrases: phrases("uptime|how long has my mac been on|how long has the mac been on|which version of macos|what version of macos|system information",
                                         String(localized: "uptime|which version of macos", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce(.system) }
            },
            VoiceAction(name: String(localized: "Busiest apps"),
                        phrases: phrases("busiest apps|what s using the processor|whats using the processor|what s using the cpu|whats using the cpu|top processes|what is slowing my mac",
                                         String(localized: "busiest apps|what's using the processor", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { ResourceMonitor.announce(.processes) }
            },
            VoiceAction(name: String(localized: "What's playing?"),
                        phrases: phrases("what s playing|whats playing|what is playing",
                                         String(localized: "what's playing", comment: "Voice command phrases, separated by |")), answers: true) {
                controller.announcePlaying()
            },
            VoiceAction(name: String(localized: "What's using my microphone?"),
                        phrases: phrases("what s using my microphone|whats using my microphone|who is using the microphone|what s using the camera|camera and microphone",
                                         String(localized: "what's using my microphone", comment: "Voice command phrases, separated by |")), answers: true) {
                SensorWatch.queueSummary()
            },
            VoiceAction(name: String(localized: "What did VoiceOver say?"),
                        phrases: phrases("what did voiceover say|what did it say|say that again",
                                         String(localized: "what did voiceover say", comment: "Voice command phrases, separated by |")), guarded: true, answers: true) {
                DispatchQueue.global().async {
                    let last = VoiceOverText.run("return content of last phrase", logErrors: false) ?? ""
                    DispatchQueue.main.async { Announcer.say(last.isEmpty ? String(localized: "VoiceOver hasn't said anything yet.") : last) }
                }
            },
            // The app
            VoiceAction(name: String(localized: "Check for updates"),
                        phrases: phrases("check for updates|check for update|update the app|any updates|is there an update",
                                         String(localized: "check for updates|update the app", comment: "Voice command phrases, separated by |")), answers: true) {
                MainActor.assumeIsolated { Updater.shared.check(userInitiated: true) }
            },
            // Learning
            VoiceAction(name: String(localized: "Next lesson"),
                        phrases: phrases("next lesson|start a lesson|continue the lessons",
                                         String(localized: "next lesson", comment: "Voice command phrases, separated by |"))) {
                startLesson(LessonRunner.shared.nextLesson)
            },
            VoiceAction(name: String(localized: "Daily practice"),
                        phrases: phrases("daily practice|practice",
                                         String(localized: "daily practice", comment: "Voice command phrases, separated by |"))) {
                startLesson(Lesson.daily)
            },
            VoiceAction(name: String(localized: "Repeat that"),
                        phrases: phrases("repeat that|repeat|say it again|again",
                                         String(localized: "repeat that|repeat", comment: "Voice command phrases, separated by |")), guarded: true, answers: true) {
                if !LessonRunner.shared.isBetweenLessons { LessonRunner.shared.repeatCurrent() }
                else { Announcer.say(Announcer.lastText.isEmpty ? String(localized: "Nothing to repeat yet.") : Announcer.lastText) }
            },
        ]
        if !readsOtherApps {
            actions.removeAll(where: \.needsOtherApps)
            // "Am I muted?" asks the meeting. Without it, only the questions about the Mac's
            // own microphone can be answered.
            actions.append(VoiceAction(name: String(localized: "Microphone"),
                                       phrases: phrases("is my mic on|is the mic on|is my microphone on|is the microphone on|is my mic muted|is the mic muted"
                                                            + "|is my microphone muted|is the microphone muted|microphone status", ""),
                                       listed: false, answers: true) {
                Announcer.say(SystemStatus.microphone())
            })
        }
        // Presets by name: "Audio Split, meeting preset".
        let presetWord = phrases("preset", String(localized: "preset", comment: "The word preset, as said in a voice command"))
        for preset in Preferences.shared.presets {
            let name = normalize(preset.name)
            guard !name.isEmpty else { continue }
            actions.append(VoiceAction(name: String(localized: "\(preset.name) preset"),
                                       phrases: presetWord.flatMap { ["\(name) \($0)", "\($0) \(name)"] }) {
                controller.applyPreset(preset)
            })
        }
        return actions
    }

    static func whatCanISay() -> String {
        let names = all.filter(\.listed).map(\.name)
        guard Edition.readsOtherApps else {
            return String(localized: "Say Audio Split, then a command. For example: \(ListFormatter.localizedString(byJoining: names)). And Launch VoiceOver training works on its own.")
        }
        if AI.usesOnDevice {
            return String(localized: "Say Audio Split, then a command. For example: \(ListFormatter.localizedString(byJoining: names)). You can also say find, or go to, and the name of a control, and I'll take you there; that uses Do It for Me with the AI on this Mac, and nothing is sent anywhere. And Launch VoiceOver training works on its own.")
        }
        return String(localized: "Say Audio Split, then a command. For example: \(ListFormatter.localizedString(byJoining: names)). You can also say find, or go to, and the name of a control, and I'll take you there; that uses Do It for Me, which sends the names of the controls and the text shown in the window to Anthropic. And Launch VoiceOver training works on its own.")
    }
}

/// "Audio Split, where am I?": the app, the window and the item in the VoiceOver cursor.
enum WhereAmI {
    static func announce() {
        let app = Controller.shared.lastUsedApp
        DispatchQueue.global(qos: .userInitiated).async {
            var parts: [String] = []
            if let app, let name = app.localizedName {
                parts.append(String(localized: "You're in \(name)."))
                if Edition.readsOtherApps, let window = AX.element(AX.application(app.processIdentifier), kAXFocusedWindowAttribute) {
                    let title = AX.string(window, kAXTitleAttribute)
                    if !title.isEmpty { parts.append(String(localized: "The window is \(title).")) }
                }
            }
            if let item = VoiceOverText.itemUnderCursor()?.trimmingCharacters(in: .whitespacesAndNewlines), !item.isEmpty {
                parts.append(String(localized: "The VoiceOver cursor is on \(item)."))
            }
            let text = parts.isEmpty ? String(localized: "I couldn't tell where you are.") : parts.joined(separator: " ")
            DispatchQueue.main.async { Announcer.say(text) }
        }
    }
}
