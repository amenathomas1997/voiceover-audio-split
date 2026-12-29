# 5. Lessons, practice, typing trainer, tests and documents

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Line numbers are those of commit c0c301b. `Lessons.swift` and the other sources are in App/Sources, tests in App/Tests. Nothing was built or run: everything here comes from reading the code. The four lesson sources are unchanged since 73ec172, so these are older faults, not new ones.

No finding is HIGH. MEDIUM: 9. LOW: 13. One more point is a question, not a finding (at the end).

## MEDIUM

### 1. The Go On button does nothing for a learner whose VO key is Caps Lock, and says something untrue.
- MEDIUM, likely (needs a person who uses Caps Lock as the VO key; it depends on the key still being down when VoiceOver presses the button)
- Where: Lessons.swift:1454-1459 (`goOn`), 1612 and 1666 (`plain`), 82 and 85-87 (`capsLockHeld`, `isPlain`)
- How it happens: VoiceOver set to Caps Lock as the VO key, in an explanation, VoiceOver cursor on Go On, press Caps Lock Space. The button calls `steer(36, CGEventFlags(), letter: nil)` as if Return had been typed. `isPlain` looks at the real keyboard, finds Caps Lock physically down, and answers no. The explanation is not left, and the app says "Nothing to go on to yet: this step waits for its keys or its answer." An explanation waits for neither.
- Why it isn't already handled: `capsLockHeld` reads `CGEventSource.keyState`, not the flags passed in, so the empty flags don't help. With Control and Option the button works, because those are only looked for in the flags. AUDIT-2026-12-09.md doesn't mention it. Return itself still works.
- Fix: give `steer` a way to be told "this is a button" (for example a parameter that makes `plain` true), rather than reading the keyboard.

### 2. "Press Escape again to stop the lesson" can't be done by someone who listens to the sentence first.
- MEDIUM, certain from the code (how much of the sentence fits depends on the speech rate)
- Where: Lessons.swift:1618-1632
- How it happens: on your own, press Escape. After 0.4 s the app says "Press Escape again to stop the lesson." The second Escape counts only within 1.5 s of the first, so about 1.1 s after the sentence starts, less VoiceOver's own delay. A learner who hears it out and then presses is too late: the press counts as a first Escape again and the same sentence is said again, each time.
- Why it isn't already handled: nothing moves `lastEscape` forward when the sentence is said. Two quick presses do stop the lesson, and so does the Stop Lesson button, but the button can't be reached with the keyboard in a practice step (finding 4). Practice and the Typing Trainer stop with one Escape. No test covers it.
- Fix: count the time from the end of the sentence (`LessonRunner.wait(toSay:)` already exists), or allow about 5 s.

### 3. A task done inside the lessons window tells the learner to come back to the window they are in, then moves on by itself, and the Return it asked for skips the next explanation.
- MEDIUM, certain
- Where: Lessons.swift:1376-1388 (`missionDone`); tasks at 458 (Play), 525-526 (typing), 580 (Subscribe); next steps 460, 528, 582; 317 (typing is "done" at two characters)
- How it happens: on your own, press Play in lesson 2, type in lesson 8, or check Subscribe in lesson 12. The app says "Done! Well done. Come back to the lessons window with Command Tab, then press Return." Because the app is in front, line 1387 moves on after 2.5 s whatever is being said, so the next step cuts the sentence off. A learner who does as told and presses Return then lands on that next step, an explanation, and skips it unheard. In lesson 8 it is worse: "type a few words" is done at the second letter, so this is said and the lesson moves on while they are still typing.
- Why it isn't already handled: the comment at 1384-1386 describes this very fault, but the cure covers only the case where another app is in front.
- Fix: say only "Done! Well done." when `NSApp.isActive`, and wait for the sentence with `wait(toSay:)`. For the typing task, wait for Return, or for a pause after a few words.

### 4. While a step asks for keys, the lesson's buttons can't be reached with VO keys or Tab, and trying counts as wrong answers.
- MEDIUM, certain
- Where: Lessons.swift:1697-1726 (the `.practice` case), 1646 (letter keys), 1940-1941 (the setting's hint), 2002 ("The letter and number keys are off: use the buttons."); docs/TESTING.md:139
- How it happens: at "Try it: ...", press VO Right Arrow to get to Give a Hint or Skip This Step. Every press with VO, Shift, Option, Control or Tab is an attempt: it is swallowed, "Not yet. You pressed VO Right Arrow" is said, and the key goes on the missed list. With "Steer lessons with single letters and numbers" off, H and S don't work either, so there is no keyboard way to a hint or past the step. What is left: Return (repeats), Escape twice (see finding 2), a pointer or trackpad, or Quick Nav arrows.
- Why it isn't already handled: the setting's hint says "the buttons do the same", and the window says "use the buttons". TESTING.md:139 asks the tester to find each button with VoiceOver "in a lesson" and press it, which can't be done in a practice step this way.
- Fix: with the letter keys off, let VO with an arrow, VO Space and Tab through when they aren't the keys asked for. Or give hint and skip a key that is always free.

### 5. With the letter and number keys switched off, the lesson still tells the learner to press them.
- MEDIUM, certain
- Where: Lessons.swift:1286 "Press the number of your answer.", 1330 "press R: I'll look again. S skips it.", 1446 "try another number", 1510 "press H for a hint, or R", 1776 "press S to skip it", 1792 "or R to hear this again", 1882 "Press H if you'd like a hint."
- How it happens: switch "Steer lessons with single letters and numbers" off and start lesson 16. The question ends "Press the number of your answer." and the number does nothing, without a word.
- Why it isn't already handled: only the introduction (1140-1142) and the line in the window (2000-2002) look at the setting.
- Fix: choose the wording by `lessonLetterKeys` in these seven places, naming the button instead.

### 6. VO H, VO K and VO V aren't known as VoiceOver menus, so the keys meant for them steer the lesson.
- MEDIUM, certain for which keys are listed (what is heard needs a person)
- Where: Lessons.swift:1606 (only U, M, I and F), 1613-1617, 1646-1656; the text at 540
- How it happens: lesson 9 explains that VO H, then H again, opens the Commands menu, where you can type to search. A learner tries it during that explanation. VO H goes through and the menu opens. The next H is taken by the lesson, which gives its hint; typing r, b or s in the menu repeats, goes back or skips; Return goes to the next step instead of choosing. In keyboard help (VO K) the letters R, B, H and S and Return steer the lesson instead of being described. In the verbosity rotor (VO V), Return goes on and Escape is counted as the first of two.
- Why it isn't already handled: `voMenuOpen` exists for exactly this and is right for the four keys it knows.
- Fix: add "h" and "v" to the list. For VO K, a state that ends with Escape or the next VO K.

### 7. During the spoken welcome, Return and Escape meant for VoiceOver's rotor or item chooser are taken by the lessons.
- MEDIUM, certain from the code
- Where: Lessons.swift:1174-1199 (`handleWelcome`, no check of `voMenuOpen`), compared with 1613-1617
- How it happens: open VoiceOver Lessons and, while it asks how you are learning, press VO U or VO I to look round the window. Return on the item chosen picks the learning mode, or in the next stage starts the next lesson. Escape ends the welcome, and the rotor stays open.
- Why it isn't already handled: `voMenuOpen` is only set and read in `handle` and `steer`, which run during a lesson.
- Fix: the same check at the top of `handleWelcome`, and set the flag there too.

### 8. Three lessons, and custom lessons without practice steps, end with "0 of 0 right first time".
- MEDIUM, certain
- Where: Lessons.swift:1549 and 1564 (`report.count`), 1565, 1578, 1589, 1945; lessons 16, 21 and 22 have no `.press` step
- How it happens: answer all four questions in lesson 16 correctly. "Lesson finished. 0 of 0 right first time." That is also written to the student's session record, which a trainer can export. With a trainer, it goes on "The session report is in the window", but that section is hidden when the report is empty.
- Why it isn't already handled: the comment at 1547 says every question asked counts, but `report` holds only practice steps. `checked == 0` is dealt with for the closing words (1583-1587), not for the score.
- Fix: leave the score, and the sentence about the report, out when `report` is empty; or note questions in the report.

### 9. "Command Left Bracket" and "Command Grave Accent" can't be answered as told on German and Spanish keyboards, and may fail on French ones.
- MEDIUM, likely (from my knowledge of the layouts; needs those keyboards)
- Where: Lessons.swift:486 (lesson 4, code 50), 566 (lesson 11, code 33), 30-31 (`punctuation`), 45-54 (`matches`); recap texts of lessons 4, 11 and 22
- How it happens: on a German keyboard "[" is Option 5 and on a Spanish one Option with the key right of P. Command Option with that key is refused, because Option isn't wanted. In German only Command Ü is taken, a key the lesson never names. For switching windows, German and Spanish keyboards have "<" on the key with code 50; Command < is judged wrong, because the character typed isn't a grave accent. The learner must skip the step and is told they missed it.
- Why it isn't already handled: `shiftIsRight` cured only the period. CHANGELOG.md:162 says "Lessons work on French, German and Spanish keyboards". The December audit leaves trying the lessons on such keyboards to a person, but doesn't name this. How dead keys arrive (^ on French, ` on Spanish) can't be told from the code.
- Fix: for these two steps, also take the key by its place (codes 33 and 50) whatever it types, and name the key as `Key.onLayout` does elsewhere in the app.

## LOW

### 10. Go On at a question is silent.
- LOW, certain
- Where: Lessons.swift:1668 (`return plain && keyCode == 36`), 1456
- How it happens: at a question, press the Go On button (or Return). `steer` answers "taken" though nothing was done, so `goOn` never says its sentence, which was written for this case ("waits for ... its answer"). The learner hears nothing.
- Why it isn't already handled: looked for any other sound or sentence on that path; there is none.
- Fix: say the sentence for Return at a question too.

### 11. "Practice What I Missed" marks lesson 30, Review, as done.
- LOW, certain
- Where: Lessons.swift:1975 (`start(Lesson.review, onlyMissed: true)`), 1097-1099, 1571-1575
- How it happens: miss one key in lesson 1, press Practice What I Missed, answer that key. "30. Review" is now "done", the count of lessons done goes up, and "That's the whole course" can be said without the review having been taken. It is also introduced as the review.
- Why it isn't already handled: `finish` tests only the lesson's ID and nothing remembers `onlyMissed`.
- Fix: keep `onlyMissed` in the runner, and don't add to `done` when it is set.

### 12. Skipping an explanation, a question or a real task promises "It will come back in Practice What I Missed", which isn't so.
- LOW, certain
- Where: Lessons.swift:1476-1487
- How it happens: on your own, press S at any step that isn't a practice step. Only practice steps are remembered (1478-1479); the sentence is said for all.
- Why it isn't already handled: `Lesson.allPractice` holds practice steps only, so nothing else can come back.
- Fix: say "Skipped." for the other kinds.

### 13. A corrected custom lesson can be imported as a second copy, and a removed lesson's "done" can pass to another.
- LOW, certain
- Where: LessonsExtra.swift:340-348 (`place`), 374-377 (`remove`); Lessons.swift:913-922 (`prune` leaves `done` alone); docs/CUSTOM-LESSONS.md:12
- How it happens: import "... website, part 1" and "... website, part 2", whose titles agree in the first 40 letters. Remove part 1. Import a corrected part 2: the first name is free, so `place` returns it before it looks at the name that holds part 2. There are now two copies of part 2, the old one not replaced, and the new one doesn't keep its progress. It has part 1's ID instead, so it shows "done" if part 1 was.
- Why it isn't already handled: the document says "Importing a lesson with the same title again replaces it, and students keep their progress", and so does the function's comment. DecemberAuditTests.swift:531-551 tests `place` only with no gap.
- Fix: look through all names for the same title first, then take the first free one. In `remove`, take the lesson's ID out of `done` for every student.

### 14. A custom lesson's task with an app ID in other capitals is accepted and never completes.
- LOW, certain
- Where: Lessons.swift:312-313 (`==` on the bundle identifier); LessonsExtra.swift:220-226 (accepted at import)
- How it happens: a trainer writes "com.apple.Mail". The import says it is fine. macOS gives the running app as "com.apple.mail", so the student opens Mail and never hears Done.
- Why it isn't already handled: the import checks only the form. macOS itself takes bundle IDs without regard to capitals, so the trainer has no reason to suspect it.
- Fix: compare without regard to capitals.

### 15. Lesson 15 says the review follows, but lesson 16 does.
- LOW, certain
- Where: Lessons.swift:613 "The review that follows mixes everything"
- How it happens: finish lesson 15; the next one is "16. Understanding what VoiceOver says", and the review is lesson 30. The same is said in Spanish, French and German.
- Why it isn't already handled: the sentence is from when the course had 16 lessons.
- Fix: "The review at the end of the course".

### 16. The number keys answer a question with any modifier held, and from the number pad.
- LOW, certain
- Where: Lessons.swift:1665-1670
- How it happens: at a question, press VO 1, or a NumPad Commander key such as keypad 2 with VO, or Control 1 to change Space. It is swallowed and judged as an answer. All the other steering keys ask for `plain`.
- Why it isn't already handled: the French need for Shift is met in the welcome by `welcomeTakes`; here the modifiers aren't looked at at all.
- Fix: use `welcomeTakes` here too.

### 17. README.md says contracted braille isn't available, and that these tools need an Anthropic key; neither is so.
- LOW, certain
- Where: README.md:38 against README.md:100 and BrailleGrade2Tests.swift; README.md:36, 41, 82, 84 and 137 against README.md:102. The microphone's speech question says the same (`NSSpeechRecognitionUsageDescription` in InfoPlist.xcstrings)
- How it happens: a reader looking for grade 2 braille, or for a free way to use Do It for Me, Identify Money or image descriptions, is told no. Line 102 says the Mac's own AI does them with no key and nothing sent.
- Why it isn't already handled: the later lines were added; the earlier ones weren't changed.
- Fix: correct the lines. (The error is on the careful side: it says more is sent than is.)

### 18. README.md says there are 30 lessons in five levels, but lists 24 in four.
- LOW, certain
- Where: README.md:42-46
- How it happens: "24. a mixed review" is listed; in the app 24 is Messages, and Calendar, managing files, Zoom and Teams, braille displays and VoiceOver Utility (24 to 29) aren't listed. The review is 30.
- Why it isn't already handled: compared with `Lesson.levels` in the code.
- Fix: add the level "Everyday apps 2" and renumber the review.

### 19. The tests fail on a Mac that isn't set to English.
- LOW, certain from the code (not run)
- Where: for example LeftoverFixTests.swift:211-226, MeetingHelpersTests.swift:311-315; many more in EverydayToolsTests, AwarenessTests and LogicTests; README.md:303; App/project.yml and the shared scheme set no test language or region
- How it happens: a contributor with a Spanish, French or German Mac runs the command in the README. Tests compare the app's words with English text, and the app speaks the Mac's language.
- Why it isn't already handled: neither the scheme, project.yml nor `QuietTestRun` sets a language. CI runs in English, so it doesn't show.
- Fix: `language: en` and `region: US` for the test action in project.yml.

### 20. A test run that was stopped puts old settings back over newer ones at the next run.
- LOW, certain; the development copy only
- Where: QuietTestRun.swift:72-78
- How it happens: stop a run part way (or it crashes). "settings-before-tests.plist" stays. Use the development copy for a week and change its settings. The next test run first writes the week-old settings back, and keeps those as the ones to restore.
- Why it isn't already handled: searched for other uses of the file: only `QuietTestRun` reads it, so a normal start of the app doesn't put it back in time. The installed app has another ID and isn't touched.
- Fix: put a kept file back only if the settings still look like a test's, or at the next normal start of the development copy.

### 21. Some tests pass without checking anything.
- LOW, certain
- Where: QuietTestRun.swift:138-141 (returns, green, if the output doesn't answer in 10 s or there is none); AuditTests.swift:389 (`guard hub.nowPlaying == nil else { return }`); HeadsetMicrophoneTests.swift:135-152 (almost nothing without a headset). Skipped with a word, but never run in CI: DecemberAuditTests.swift:1374-1375 and SettingsTests.swift:68 (need VoiceOver on)
- How it happens: "a sound is played silently" is the test that guards against noise during a run, and it is green on CI without having looked.
- Why it isn't already handled: the reasons are in comments, but the result still reads as passed.
- Fix: `throw XCTSkip("...")` instead of `return`.

### 22. A voice command replaces a running lesson without asking.
- LOW, certain; whether it is wanted is for the owner to decide
- Where: VoiceCommands.swift:557-566 ("Next lesson", "Daily practice"), against the refusal of "Switch student" during a lesson at VoiceCommand.swift:694
- How it happens: with voice commands on and a lesson running, "Audio Split, next lesson" starts the next lesson at once. The place in the running one is lost, and it isn't marked done.
- Why it isn't already handled: `start` stops whatever is running, without a check.
- Fix: refuse, or ask yes or no, while a lesson is running.

## The five most valuable missing tests

1. For every practice step and drill, in all four languages: the keys that are said are the keys that are checked. I checked this with a script over all 111 practice steps and 20 drills and found no fault, but the only test (LessonsExtraTests.swift:20-55) covers the six newest lessons, in English.
2. A lesson run from beginning to end with scripted keys and buttons: Go On at each kind of step, a task done in the window, Escape twice at the pace the app asks for, the closing words with no practice steps, Practice What I Missed. No test drives `steer`, `handleWelcome`, `goOn`, `missionDone` or `finish`. It would have found 2, 3, 8, 10 and 11.
3. VoiceOver's menus open during the welcome and in a lesson: VO U, I, M, F, H, K and V, then Return, Escape and a letter.
4. `place(for:)` when an earlier name has become free, and a student's progress after a lesson is removed.
5. Lessons, Practice and the Typing Trainer give the keys back (`Hotkeys.keyObserver` is nil) after stop, after finishing, and after the window closes. I read this and it is right today; nothing guards it.

## A question, not a finding (a guess from memory)

Lesson 15 (Lessons.swift:607-609 and 213) teaches VO Command with the arrows for VoiceOver's speech settings. I remember newer versions of macOS using VO **Shift** Command with the arrows for those, and VO Command with the arrows for the rotor. If that is right, the lesson teaches a wrong command. I had no way to check: no network, and the app's own command list has no entry for it. The same goes for VO Shift Command N, "Hear where the item is in its window" (Practice.swift:37). Someone should press them, or look them up in Apple's guide.

## Read and found sound

Read in full: Lessons, LessonsExtra, Practice and TypingTrainer (.swift); every file in App/Tests; docs/TESTING.md, docs/CUSTOM-LESSONS.md, README.md, docs/AUDIT-2026-12-09.md; App/project.yml, the shared scheme, ci.yml; InfoPlist.xcstrings and AppShortcuts.xcstrings.

Checked and sound:
- Closing a window stops lessons, practice and typing, and gives the keys back. Keys are only taken while the app's own window has the keyboard. Practice steps that aren't marked as real are swallowed, so VoiceOver isn't left in a changed state by them.
- Import of a hostile or broken lesson file: at most 1 MB and 200 steps, titles limited, unknown fields refused, Return and Escape and the steering letters refused as practice keys. Nothing in a file is run or opened.
- Students: unreadable data is kept aside rather than overwritten; a settings import leaves progress out when there is more than one student; switching student by voice is refused during a lesson; the CSV export is safe against formulas; nonsense dates in the schedule don't crash.
- The typing trainer's fingers for each key.
- Tests: none touches the keychain, the camera, the microphone or the screen, and the installed app's settings are never touched.
- Translations: by script over all 2,854 phrases, no Spanish, French or German one is missing, no placeholder has a wrong order, type or number, and the keys named in every practice step are the right ones in all three. By script and by reading, no wrong form of address. I read a little under half of the short lesson phrases, one in seven of the long ones, all 15 phrases new or changed since 9 December, and a random sample of about 100 others: no wrong meaning found.

Not covered, or not to be judged from the code:
- The other half of the short lesson phrases, six in seven of the long ones, and most phrases outside the lessons were checked by script only, not read for meaning. None was read by a native speaker.
- Whether every VoiceOver command taught is right on macOS 14 to 27. I compared them with the app's own list and with memory, not with a Mac.
- The shortcuts of Zoom, Teams, Pages, Numbers and Keynote: from memory only.
- README and TESTING statements about features outside the lessons were compared with each other and with the code I had read, not each traced to its code.
- Timing-dependent tests with tight limits (QuickerPicturesTests.swift:37, AuditTests.swift:334) might fail on a slow machine; I have no evidence that they have.
