# Part 3: voice commands, meetings, reminders and what the app says

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Commit c0c301b. Read only: nothing was built or run. The parser and phrase findings were traced by hand through the code, word by word, and not executed. Files are in App/Sources unless another folder is named.

29 findings: 3 HIGH, 12 MEDIUM, 14 LOW.

## HIGH

### 1. Asking "is my camera on?" turns the camera on, and "is the mic on?" unmutes the microphone.
- HIGH, certain
- Where: VoiceCommands.swift:65-78 (`match`, any two-word phrase anywhere in the command), 290-295 ("camera on", "video on"), 240-245 ("mic on"); German "kamera an", "kamera ein", "mikrofon an" in Resources/Localizable.xcstrings
- How it happens: in a Zoom or Teams meeting with the video off, say "Audio Split, is my camera on?". The command contains the phrase "camera on", no longer phrase matches, and `MeetingHelpers.setVideo(true)` presses Start Video. The app then says "Your video is on", which sounds like the answer to the question, so the user does not learn that the question turned it on. "Is my video on?" and "Ist meine Kamera an?" do the same. "Is the mic on?" and "Ist mein Mikrofon an?" unmute the Mac's microphone.
- Why it isn't already handled: "is my mic on" is a phrase of Am I Muted (line 267), so that one wording is safe, which makes the camera wording more likely to be tried. `guarded` stops it only while a call plays on loudspeakers; with headphones, or after the voice command key, nothing does. `findRequest`, `objectRequest` and `isReminder` don't catch it. No test covers it.
- Fix: don't match a state-changing action when the command begins with a question word (is, are, am, ist, est, está…), and add a "camera status" command with "is my camera on", "is the camera on", "is my video on".

### 2. "Don't do it", "Mach das nicht" and "Pas d'accord" are taken as yes.
- HIGH, certain
- Where: VoiceCommand.swift:614-618 (`answer(in:)`), VoiceCommands.swift:52-61 (`yes`, `no`, `says`)
- How it happens: "Leave the Zoom meeting? Say yes or no." The user says "Don't do it". Normalized it is "don t do it": four words, so it is short enough; it contains "do it", a yes phrase; none of the no words (no, nope, cancel, stop, never mind) is in it. `yes == no` is false, so the answer is yes and the meeting is left. The same holds for "do not do it" and "not okay" in every language, "Mach das nicht" in German ("mach das" is a German yes phrase), and "Pas d'accord" and "Je ne confirme pas" in French ("d accord", "confirme"). The questions are the risky actions: leaving a meeting, pressing a control for Do It for Me, restarting VoiceOver, switching the output.
- Why it isn't already handled: only an answer holding both a yes and a no phrase gives nil, and "don't", "not", "nicht", "pas" are not no words. HearingAndCaptionsTests.swift:57-61 tests "yes", "no thanks" and two sentences, no negated yes.
- Fix: an answer with a negation (don t, not, nicht, kein, pas, ne) is never yes: treat it as no, or as no answer so it is asked for again.

### 3. A reminder for a weekday, a date, "in two days" or "every day" is set for the next time the clock shows that hour, and the confirmation sounds right.
- HIGH, certain
- Where: Timers.swift:211-260 (`reminder(_:_:after:now:calendar:)`), 263-273 (`message`), 658-667 and 881-888 (`confirmation`, `spokenTime`)
- How it happens: on Monday morning say "Audio Split, remind me on Friday at 3 pm to call the doctor". No word for a day except "tomorrow" is known. "on Friday" is left over and becomes part of the message; the time is the next 3 pm, today. The app says "Reminder set for 3:00 PM: on Friday to call the doctor." That is heard as Friday at 3. It goes off today and nothing is left for Friday. The same happens with "on January 5 at 9", "in 2 days at 3 pm", "every day at 9" (set once), "el viernes a las 3", "am Freitag um 15 Uhr", "vendredi à 15 h". "The day after tomorrow at 3" and "après-demain" are set for tomorrow; "übermorgen" for today.
- Why it isn't already handled: `spokenTime` gives only the time for a reminder today, with no "today", so nothing in the confirmation contradicts the user. No test has a weekday or a date.
- Fix: understand weekday names (a week is already the longest allowed); until then, return nil when a weekday, a month, "days", "every", "after tomorrow", "übermorgen" and the like are among the words outside the message, and say "today at 3:00 PM" in the confirmation.

## MEDIUM

### 4. The part of the day is ignored unless it comes right after the time, so reminders are 12 hours off; "demain à 6 h" and "morgen um 6 Uhr" become 6 in the evening.
- MEDIUM, certain
- Where: Timers.swift:461-466 and 495-508 (`meridiem`, looked for only directly after the clock time), 517-526 (`next`: tomorrow with an hour below 7 is taken as the afternoon)
- How it happens: "remind me tomorrow morning at 6 to take my pills" and "remind me at 6 tomorrow morning" are set for tomorrow at 6:00 PM. "Set an alarm for 6:30 tomorrow morning" gives 6:30 PM. "Tomorrow evening at 8" and "tomorrow night at 9" are set for 8 and 9 in the morning, as are "morgen Abend um 8 Uhr" and "demain soir à 8 h". "Tonight at 8" said at 7 in the morning is set for 8 that morning. In French, German and Spanish, where "6 h" and "6 Uhr" are 24-hour times, "demain à 6 h" and "morgen um 6 Uhr" are set for 18:00.
- Why it isn't already handled: the confirmation does say the time, so it can be caught by listening closely, but nothing else does. The tests have "tomorrow at 9 am", noon and 12 only.
- Fix: look for morning, afternoon, evening, tonight and their translations anywhere outside the message and use them as am or pm; take an hour said with "h", "heures" or "Uhr" as a 24-hour time when it is for tomorrow.

### 5. Times said relative to the hour are set for the wrong time.
- MEDIUM, certain
- Where: Timers.swift:435-459 (`clock`), 263-269 (`message` drops "to")
- How it happens: "remind me at ten to four to call the doctor" is set for 10:00 with the message "four to call the doctor". "At five past three" is set for 5:00, message "past three to…". Spanish "a las cinco y veinte" is set for 5:00, message "y veinte…" (after "y" only "media" and "cuarto" are known), and "a las cinco menos cuarto" for 5:00. French "à quatre heures moins le quart" is set for 4:00. German "um zehn vor vier" is set for 10:00.
- Why it isn't already handled: "half past", "quarter past" and "halb vier" give nil and are refused, which is safe; these forms begin with a number and get through.
- Fix: understand number + to/past/vor/nach + hour, hour + y + number, and hour + menos/moins + number; at the least return nil when one of those words follows the time.

### 6. "3:30pm" typed without a space loses the minutes and the pm.
- MEDIUM, certain
- Where: Timers.swift:177-199 (`tokenize` splits at the colon), 421-466 (`clock`)
- How it happens: type "remind me at 7:30am to leave" in Timers and Reminders. The words are "7" and "30am". "30am" is neither a number nor a marker, so the time is 7:00 with no half of the day. At 10 in the morning that is 7:00 PM tonight, with the message "30am to leave". "3:30pm", "3.30pm" and Spanish "7:30h" fail the same way.
- Why it isn't already handled: joined forms are read only for the hour word ("3pm", "15h30"). The tests write "3:30 pm" with a space.
- Fix: when the minutes word is digits followed by am, pm or h, take both; or put a space between digits and am/pm before splitting into words.

### 7. "A quarter of an hour" sets one hour.
- MEDIUM, certain
- Where: Timers.swift:118-126 and 238-249 (the search for a length at any word), 162-173 (`followsNumber`), 335-341 (`halfSuffix`)
- How it happens: "set a timer for a quarter of an hour" finds no length at "a quarter", goes on, and finds "an hour": "Timer set for 1 hour." "Three quarters of an hour" does the same. "An hour and a quarter" is set as "Timer set for 1 hour: and a quarter", which sounds right; so are "una hora y cuarto", "une heure et quart" and "1 hour 15".
- Why it isn't already handled: `followsNumber` was made for exactly this ("one thousand five minutes") but looks only for a number before the length, and "of" is not one.
- Fix: understand quarter, cuarto, quart and Viertel in lengths, and refuse a length that follows "quarter(s) of" or is followed by a connector and a quarter or a bare number.

### 8. "Tomorrow" anywhere in what to be reminded of moves the reminder to tomorrow.
- MEDIUM, certain
- Where: Timers.swift:250-255
- How it happens: at 5 in the afternoon, "remind me at 8 to pack for tomorrow" is set for tomorrow at 8:00 AM with the message "pack for". "Erinnere mich um 20 Uhr an den Termin morgen" moves a day too.
- Why it isn't already handled: every "tomorrow" after the trigger word counts, wherever it stands. The confirmation says "tomorrow at 8:00 AM", which is the only sign.
- Fix: count "tomorrow" only next to the time, or before the words that begin the message (to, that, de, que, an…).

### 9. "Cancel the reminder to call the doctor" cancels whatever was set last, which may be another reminder or a timer.
- MEDIUM, certain
- Where: VoiceCommands.swift:408-412 and 72 (the phrase matches inside a longer command); Timers.swift:695-701 (`cancelLast`)
- How it happens: set the doctor reminder, then a 10-minute timer. Say "Audio Split, cancel the reminder to call the doctor": the parser rightly refuses it, "cancel the reminder" matches, and the timer is cancelled ("Cancelled the timer for 10 minutes."). The other way round, "cancel the timer" with a reminder set later cancels the reminder. "Stop the timer", said when a timer has just gone off, cancels the next thing still waiting.
- Why it isn't already handled: the last audit accepted that cancelling the last one does not ask first. This is different: the user names one thing and another is cancelled.
- Fix: for "timer" take the latest timer, for "reminder" the latest reminder; when more words follow, look for them in the messages, and if nothing fits say so and cancel nothing.

### 10. Join My Meeting opens the next meeting instead of the one that is on now.
- MEDIUM, certain
- Where: Agenda.swift:114-119 (`join`) and 95-101 (`whatsNext`), against its own comment at 107-108
- How it happens: a 10:00 meeting and a 10:30 meeting, both with links. At 10:02 say "Audio Split, join my meeting". The 10:30 meeting starts within half an hour and is looked at first, so its link is opened. What's Next used twice does the same, and its words "It has a Zoom link" don't say which event is meant.
- Why it isn't already handled: the order `[soon, current]` is fixed; the time left in the current meeting is not looked at. No test covers the order. "Opening the Zoom link for…" does name the event, after the choice.
- Fix: the event that is on now first, unless the next begins within about five minutes; name the event in What's Next's offer.

### 11. A meeting with a link is not found when another event started after it or starts at the same time, and the app says there is none.
- MEDIUM, certain
- Where: Agenda.swift:22-25 (`pick` returns one current and one next event), 109-121 (`join`)
- How it happens: a Zoom call from 10 to 11 and an entry "Lunch order" from 10:15 to 10:45 without a link. At 10:20 only the second is looked at: "No meeting with a link is on now or starts in the next half hour." The same goes for two events at 3:00 where the first in the list has no link.
- Why it isn't already handled: `join` looks at no other events. Declined and cancelled events are left out, but invitations not yet answered are kept, so an unasked-for invitation can hide the real meeting, or be opened in its place.
- Fix: `join` should go through all events that are on now or start within half an hour and take the first with a link, accepted ones before unanswered ones.

### 12. The question before leaving can name the wrong app.
- MEDIUM, certain
- Where: MeetingHelpers.swift:486-490 (`leaveNeedsConfirmation`), 632-634 and 820-833 (`leave`, `run`); used by VoiceCommands.swift:332 and AppDelegate.swift:1307
- How it happens: in a Zoom call, with Teams open in the background and looked at last. The question takes the first running meeting app by rank, without looking for a meeting: "Leave the Microsoft Teams meeting?" On yes, `run` looks for a window with a mute or leave button, finds Zoom's, and leaves the Zoom call.
- Why it isn't already handled: the two rankings also differ: the question passes `lastUsed: nil`, the action passes the last app used.
- Fix: find the meeting first (`search`) and ask with its name, or ask "Leave the meeting?" without a name when more than one meeting app is running.

### 13. "Stell den Wecker auf 7 Uhr" and "Mets un minuteur d'une heure" are not understood.
- MEDIUM, certain
- Where: Timers.swift:55 (`atWords` lacks "auf"), 128-137 (the alarm branch), 177-199 (`tokenize` joins "d'une" into "dune" and "l'alarme" into "lalarme"); VoiceCommand.swift:685
- How it happens: "auf" is how an alarm is set in German; the clock is looked for at "auf" and not found: "Sorry, I didn't catch that." In French "d'une heure", "d'une minute" and "l'alarme" are read as single unknown words. The French part is new since 64c34d2: before that, voice commands gave the parser "d une heure", which it understood.
- Why it isn't already handled: DecemberAuditTests.swift:731 checks only that "stell den wecker auf 7" reaches the parser, not that it is understood. "Minuteur de deux heures" is tested, "d'une heure" is not.
- Fix: add "auf" to the alarm's words; in `tokenize`, split a leading d' or l' off for matching while the message keeps the word as written.

### 14. In the Translate window, Use Item Under VoiceOver Cursor translates its own name.
- MEDIUM, likely; needs a person with VoiceOver to confirm
- Where: Extras.swift:264-272 and 307
- How it happens: to press the button with VoiceOver the cursor must be on it, so `text under cursor of vo cursor` is that button's own text. `loadVoiceOverItem` has no other caller, so the item the user meant can't be translated at all.
- Why it isn't already handled: Custom Labels has the same problem and solves it: `showLabelEditor` (AppDelegate.swift:1243) notes the control before its window takes focus. Translate does not.
- Fix: note the item under the cursor when Translate is opened, and let the button use that.

### 15. With a call on the loudspeakers, someone in the call can still have the screen or the last announcement read aloud.
- MEDIUM, certain
- Where: VoiceCommands.swift:156-160 (Where am I?), 324-328 (Read the chat), 542-549 (What did VoiceOver say?), 569-574 (Repeat that): none is `guarded`
- How it happens: a person in the call says "Audio Split, what did VoiceOver say?" and the last phrase, such as a line of a mail, is spoken into the call. "Where am I" reads the window's title and the item under the cursor. "Repeat that" reads the last announcement, which can be copied text ("Copied: …"), the list of reminders or a calendar answer: all things whose own commands are guarded.
- Why it isn't already handled: the last audit closed this for Read the Window, Screen OCR, What's Next and the reminders (CHANGELOG.md:125), and the comment at VoiceCommands.swift:19-21 says reading the screen aloud is guarded. These four were missed. New since that audit: it is not in its list of things left open.
- Fix: `guarded: true` on the four.

## LOW

### 16. Clock times written with a colon leave a word in the message or are refused in German, French and Spanish.
- LOW, certain
- Where: Timers.swift:442-459 ("Uhr" and "h" are looked for only before the minutes), 229-230 (`bare || time.explicit`), 53 (`inWords`)
- How it happens: "Erinnere mich um 15:30 Uhr an den Arzt" is set for the right time with the message "Uhr an den Arzt". "Erinnerung für 15:30 Uhr", "rappelle-moi à 15:30 de…" and English "set a reminder for 3:30 to…" are not understood, because the time does not count as clear. Spanish "dentro de 20 minutos" leaves "dentro de" in the message.
- Why it isn't already handled: the tests use "15 Uhr 30", "15 h" and "at".
- Fix: take "Uhr" or "h" after the minutes as well; count an hour with two-digit minutes as clear; add "dentro (de)".

### 17. A missed reminder is said with its time and no day.
- LOW, certain
- Where: Timers.swift:780-789 and 881-883 (`relative: false` returns the time alone), also used by `sayHeld` (630)
- How it happens: a reminder for Friday at 9, the Mac off until Monday at 10: "Missed reminder at 9:00 AM: take the medicine." It sounds an hour old and is three days old.
- Why it isn't already handled: the test checks only the beginning "Missed reminder at ".
- Fix: add the day when the time was not today.

### 18. A custom label can be spoken for a control the cursor has already left.
- LOW, certain in the code; how often needs a person
- Where: Labels.swift:51-74
- How it happens: the cursor is looked at every 0.3 seconds and the label is said 0.3 seconds after a match, without looking again. Move with VO Right past a labelled button at an ordinary pace: its label cuts off VoiceOver on the next control and is heard as that control's name.
- Why it isn't already handled: `lastBounds` is compared only before the match.
- Fix: before speaking, ask for the cursor's place again and say nothing if it has moved.

### 19. Custom labels are read aloud by the Mac's voice while VoiceOver is silenced.
- LOW, certain in the code; whether it is wanted is for the owner
- Where: Labels.swift:73; Announcer.swift:84-88
- How it happens: silence VoiceOver ("Read item speaks on request"), then move over a labelled control: the Mac's own voice says the label each time. Only the labelled controls speak.
- Why it isn't already handled: the system voice is there for the app's answers. A label is not an answer, and no caller looks at `speechSilenced`.
- Fix: while silenced, send labels to VoiceOver only (for braille), not to the Mac's voice.

### 20. When the microphone is opened afresh during a question, the answer keys stop working.
- LOW, certain
- Where: VoiceCommand.swift:416-435 (`startAfreshAfterChange` calls `stop()`, which clears the keys at 755, and puts back only the question)
- How it happens: a question is waiting, and the lid is closed or a USB microphone is unplugged. The question still waits its twenty seconds, but the keys it named (Return for yes, Escape for no) do nothing, and "No answer, so I didn't do it" follows. If the microphone can't be opened again, no way to answer is left.
- Why it isn't already handled: only `oneShotUntil` and `awaitingAnswer` are kept over the stop.
- Fix: take the keys again (`Hotkeys.setAnswer`) when the question is put back.

### 21. The app says voice commands are off, then opens the microphone later without a word.
- LOW, certain
- Where: VoiceCommand.swift:438-444 (`failedToListen`), 196-201 (`retryLater` after the failed start), 777-790
- How it happens: the microphone can't be started at login. The app says "…so they're off for now… Try turning voice commands on again in Settings." It then tries again every 10 to 120 seconds, and when one try works it listens again; only the log says so. The user believes nothing is listening.
- Why it isn't already handled: the comment at 437 ("voice commands stay off this time") was true before the retries were added.
- Fix: say that it will keep trying, and say once when it is listening again.

### 22. "New chat messages will be read" is said when they can't be.
- LOW, certain
- Where: MeetingHelpers.swift:681-687, 1022-1024
- How it happens: without the Accessibility permission, or when macOS refuses access to other apps, choose Read New Chat Messages as They Arrive in the menu. The app confirms it, and the watch never starts (`wanted` needs `Hotkeys.isTrusted`) or finds nothing. After the permission is given, it starts only when some app is opened or quit.
- Why it isn't already handled: every other meeting command checks in `run`, and the tones check with `canListenToFrontApp`; this one checks nothing.
- Fix: the same two checks before turning it on.

### 23. A chat message with the same words as an earlier one is read twice.
- LOW, certain
- Where: MeetingHelpers.swift:1072-1075 (rows are chosen by whether their text is in the set of new texts)
- How it happens: Ana writes "yes", others write, Ana writes "yes" again and the row shows no time. The new text is also the old row's text, so both rows pass: "Ana: yes. Ana: yes." With more, the count of new messages is wrong too.
- Why it isn't already handled: `newMessages` returns the right new rows, but the caller turns them into a set and filters all thirty.
- Fix: take the last `newMessages(...).count` rows instead.

### 24. A second "find…" said while the first is still working is dropped without a word and spoils the first.
- LOW, certain
- Where: VoiceCommand.swift:706-714; DoItForMe.swift:60-64, 97-115, 124-126
- How it happens: say "find the Send button", then "find the search field" before the answer comes. `target`, `request` and `fromVoice` are overwritten, `run` returns because it is busy, and it has already set `fromVoice` to false. When the first answer is a press, the app says "Press Return to press it, or Escape to cancel" with no window open, so Return goes to the app in front. If another app was in front the second time, that app is brought forward instead.
- Why it isn't already handled: the busy check comes after the shared values were changed.
- Fix: in `act`, if the model is busy, say that it is still looking and change nothing; keep the target and `fromVoice` with the request.

### 25. "What can I say?" says that Do It for Me sends the window's text to Anthropic, also when the AI on this Mac is used.
- LOW, certain
- Where: VoiceCommands.swift:589-592, against DoItForMe.swift:266-268
- How it happens: with Apple's on-device model chosen, ask "Audio Split, what can I say?".
- Why it isn't already handled: the Do It for Me window chooses its text with `AI.usesOnDevice`; this one is fixed.
- Fix: choose the sentence the same way.

### 26. With presets for a site and for one of its subdomains, which one is used is left to chance.
- LOW, certain
- Where: SpeechTools.swift:352-355 (`rules.first` on a dictionary)
- How it happens: presets for youtube.com and music.youtube.com. On music.youtube.com both match, and a dictionary's order changes from one start of the app to the next.
- Why it isn't already handled: the test has one rule per site.
- Fix: of the matching sites, take the longest.

### 27. The call transcript is kept after captions are turned off.
- LOW, certain in the code; which of the two is meant is for the owner
- Where: CallCaptions.swift:5-6 (the head comment: "kept in memory until captions are turned off"), 110-125 (`stop` clears neither `lines` nor `partial`), 128-143
- How it happens: turn captions off after a private call. Read the Last Caption still speaks its last line, by voice too, and Copy the Call Transcript still copies all of it, until the app quits or captions are started again.
- Why it isn't already handled: only `begin` clears them.
- Fix: clear them when captions stop, or keep them for a short time, say so, and correct the comment.

### 28. "Quiet everything" and "Sound back" can answer with nothing.
- LOW, certain
- Where: AppActions.swift:44-45; VoiceCommands.swift:164 and 228
- How it happens: through Siri or a shortcut, "sound back" with the sound already on, or "quiet everything" when it is already quiet, does nothing and says nothing, though the action promises "The app says the result". By voice, "quiet everything" and "stop talking" in that state give only a tone.
- Why it isn't already handled: the voice "sound back" has its sentence ("Sound is already on."); these don't.
- Fix: say the state in the other branch of each.

### 29. Who's Talking can take a chat message for a person who is speaking.
- LOW, certain in the code; how often needs a real meeting
- Where: MeetingHelpers.swift:607-629 (the texts of every element in every window), 348-361 (`speaker(in:)`)
- How it happens: with the chat open and the message "I can't hear who is talking" in it, the app answers "I can't hear who is talking".
- Why it isn't already handled: a text under 200 characters with "talking" or "speaking" in it and up to six words before it counts, whatever kind of element it is.
- Fix: leave out what is inside the chat list and in text fields.

## Read and found sound

Read in full: VoiceCommand, VoiceCommands, MeetingHelpers, Timers, Agenda, Announcer, CallCaptions, SpeechTools, Awareness, Helpers, Extras, DoItForMe, AppActions, Labels. Of these only CallCaptions changed since 73ec172 (one line, the panel's name). Read as well, because findings lead there: MicrophoneTap, AXTools, SoundSafety, most of Away, and parts of Controller, AppDelegate, Hotkeys, Sparing, Events, Rescue, ThreadRules and OnDeviceAI; the voice phrases in all four languages in Localizable.xcstrings; and the tests for these files.

Looked at closely, with nothing to report:

- Meeting links: only https, and only the named services or their subdomains. A name made to look like one ("zoom.us.example.com", "notzoom.us", a name before an @) is not opened. Whether one of those services itself forwards to other sites can't be told from the code. An unanswered invitation can still put a stranger's real Zoom meeting in the way: see 11.
- Timers over sleep, restart, clock changes and the hour that is skipped or repeated: none is lost or doubled. A reminder set for 9 o'clock keeps its moment, not its clock time, when the time zone changes.
- Midnight, noon and "tomorrow at 12".
- The microphone: opened by name, closed off the main thread, late openings put away, restarts limited, the lock around the request.
- Whether two different commands share the same phrase, in English, Spanish, French and German: none does.
- Restarting VoiceOver, switching the output and leaving a meeting all ask first by voice; a spoken yes is refused while a call plays on loudspeakers.
- What is logged: names of commands and error numbers, never what was said, copied or read.
- Awareness and Helpers: nothing found.

Not judged, because it needs a device or a person:

- The real names of the buttons in Zoom, Teams and FaceTime (the file says they are guessed).
- What the speech recognizer writes for spoken times in each language ("ten to four" or "3:50", "15:30 Uhr" or "15 Uhr 30"). It decides how often 5 and 16 are met by voice; typed, they are certain.
- Whether two of the app's announcements close together cut each other off in VoiceOver. Comments in the code say the second one does.
- The quality of the capture in call captions, and of the recognition.
