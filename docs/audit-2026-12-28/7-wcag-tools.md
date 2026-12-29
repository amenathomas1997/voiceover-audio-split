# WCAG 2.2, level AAA: the tool windows and everything the app speaks

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Commit c0c301b, 28 December 2026. Read from the code only: nothing was built, run, shown, played or listened to.

How WCAG was applied. WCAG is written for web pages. W3C's WCAG2ICT says how to read levels A and AA for other software (from knowledge); it does not cover AAA. For AAA the same substitutions were used here: "window" for "web page", "the Mac and VoiceOver" for "user agent and assistive technology". W3C itself says AAA cannot be met for all content, so a "partly" below is not always something to repair.

Count: 0 HIGH, 5 MEDIUM, 16 LOW.

## Findings

### 1. In the Doc Reader, a paragraph taller than the window hides the word being read (1.4.8 Visual Presentation, AAA; 1.4.4 Resize Text, AA)
- Severity: MEDIUM. Likely: the code is plain, the effect was not seen on a screen.
- Where: DocReader.swift:307-312 (scrolling), 262-269 (highlight changes at each word)
- How it happens: open a text with an ordinary long paragraph and press Read. At every word the view scrolls to the paragraph's number with its middle in the middle of the window. If the paragraph is taller than the window, its beginning and end are never shown while they are read. At the default size 32 in the smallest window (640 by 520) that is a paragraph of roughly 300 characters (an estimate); at size 96 a sentence or two. Scrolling by hand is undone at the next word.
- Why it isn't already handled: nothing else scrolls, and the paragraph is the smallest thing with an ID. PDFs mostly escape, because each of their lines counts as a paragraph.
- Fix: give each sentence its own row and scroll to the sentence, and do not scroll again while that row stays the same.

### 2. In the Doc Reader, Next and Previous Sentence or Paragraph say nothing while nothing is being read (4.1.3 Status Messages, AA)
- Severity: MEDIUM. Certain.
- Where: DocReader.swift:253-260 (`jump`), 388 (`paragraph` marks only a highlight longer than zero)
- How it happens: open a text, don't press Read (or pause), press Next Sentence. The place moves and the window scrolls to the paragraph, but no word is said and nothing is marked, so a VoiceOver user cannot tell that the button worked or where Read will start.
- Why it isn't already handled: only "No more" at either end is announced.
- Fix: announce the sentence or the first words of the paragraph landed on, and highlight it.

### 3. Four features that speak again on a clock cut off their own words, and count the cut words as heard (2.2.3 No Timing and 2.2.4 Interruptions, AAA)
- Severity: MEDIUM. Certain in the code. That a second announcement cuts off the first is the project's own statement (KeysAtLaunch.swift:48, Controller.swift:238).
- Where:
  - Medicine label reader: Readers.swift:223-237. New lines are said 5 seconds after the last ones, whatever is still being said, and `waiting` is emptied. The comment says batches exist "so speech isn't cut off".
  - Watching a window: ScreenWatch.swift:110-122. New text is said at each 4-second look for the first three looks in a row, up to three lines of 200 characters each.
  - New chat messages: MeetingHelpers.swift:1061-1080. Looked for every 2 seconds, each find said at once.
  - Scan guidance: ScanReader.swift:153-157 and AccessiblePDF.swift:556-560. Repeated every 3 seconds; "No text yet. Hold the page in front of the camera, about a foot away." takes about 7 seconds by the app's own estimate, so its end may never be heard.
- How it happens: read a label with a dose and a warning. The warning comes into view 5 seconds later and cuts off the dose, which is not said again.
- Why it isn't already handled: `Announcer.speakingUntil` exists, but none of the four asks it. Softer landings: the label text is copied to the clipboard at the end, and Read Chat reads the last three messages.
- Fix: while `Announcer.speakingUntil` is still to come, keep the new lines waiting (and skip a repeated piece of guidance).

### 4. Two time limits run out while, or just after, the app is still explaining them (2.2.1 Timing Adjustable, A; 2.2.3 No Timing, AAA)
- Severity: MEDIUM. Certain in the code; the speaking times are the app's own estimate.
- Where: HearingProfile.swift:166-170; Controller.swift:495-499
- How it happens:
  - Listening test: the instructions are 37 words, about 16 seconds, but the first tone's announcement comes after 9 seconds. "Press Return as soon as you hear each one. Press Escape to stop" is what gets cut. Someone who misses it does not press Return, and tones count as not heard.
  - Speak Clipboard with a password on it: "Ask again within 10 seconds to hear it" takes about 8 seconds, and the 10 seconds start before it is said. About 2 seconds are left, and none with a slow voice.
- Why it isn't already handled: other places wait properly (the resource monitor's digits at ResourceMonitor.swift, `listenForDigit`, and Do It for Me's offer both count from the end of the speech).
- Fix: count both from the end of the speech, as those two do.

### 5. The yellow reading themes, one of them the default, use the Mac's yellow, which gets dark with Increase Contrast on (1.4.6 Contrast Enhanced, AAA; 1.4.3 Contrast Minimum, AA)
- Severity: MEDIUM. Needs a person or a measurement: the values below are from knowledge.
- Where: DocReader.swift:12-27 (`.yellow`); used by captions (LowVision.swift:111-116), words on screen (LowVision.swift:187-193) and call captions (CallCaptions.swift:322-329). The focus frame uses `.systemYellow` (LowVision.swift:291). Default theme: Preferences.swift:449-463.
- How it happens: light appearance, System Settings, Accessibility, Display, Increase Contrast on (a likely choice for the people this is for). macOS then swaps its yellow for a dark, brownish one meant for white backgrounds. On the theme's black that is about 4 to 4.6 to 1, where the normal yellow has 13.9.
- Why it isn't already handled: no file in App/Sources asks about Increase Contrast. The December audit listed "the windows with Increase Contrast on" as an eye check, without this cause.
- Fix: a fixed yellow, for example `Color(red: 1, green: 0.8, blue: 0)`.

### 6. The words shown on screen can be cut short, and vanish before a long text has been said (1.4.4 Resize Text, AA; 2.2.3 No Timing, AAA)
- Severity: LOW. Certain in the code; how much fits is an estimate.
- Where: LowVision.swift:138-140, 149, 186-188; Announcer.swift (`longestSpeaking` is 30 seconds)
- How it happens: VoiceOver is off or refuses, so the Mac's own voice speaks and the words are shown. A scanned page is spoken for minutes; its words go after 33 seconds at most and stop at six lines. At caption size 96 only about three lines fit in the 220-point strip.
- Why it isn't already handled: no scrolling and no way to keep the strip. "Repeat that" brings it back, and short messages fit at the default size.
- Fix: keep the strip while the synthesizer is speaking, and let it be as tall as the captions strip.

### 7. The window switcher can name a window from its old list, and says nothing when the new list arrives (4.1.3 Status Messages, AA)
- Severity: LOW. Certain in the code; needs typing before the list has loaded.
- Where: WindowSwitcher.swift:178-182, 226-234; model at 134-153 (old entries are kept while loading)
- How it happens: open the switcher a second time and type at once. "3 windows. The first is ..." is worked out from the list of the last visit. The new list then replaces it silently, and Return goes to its first window, which may be another. The very first time, "Looking for windows…" is said and the result never is. The Refresh button says nothing either.
- Why it isn't already handled: speech follows only changes of the typed text.
- Fix: when `entries` changes and the field is not empty, say the summary again; treat an old list as "looking"; say the count after Refresh.

### 8. "Which apps are playing" ends in English in every language (3.1.2 Language of Parts, AA)
- Severity: LOW. Certain.
- Where: Controller.swift:743 (`+ " are playing"`, not in the catalog)
- How it happens: Mac in German, French or Spanish, two apps playing, use the command: the names, then "are playing".
- Why it isn't already handled: the string is joined on, so the catalog check cannot see it. It is the only such place found.
- Fix: `String(localized: "\(list) are playing")` and three translations.

### 9. Choosing another target language marks the old translation as being in the new one (3.1.2 Language of Parts, AA)
- Severity: LOW. Certain.
- Where: Extras.swift:300, 316, 329-331
- How it happens: translate into Spanish, then choose French in the menu. The Spanish text stays and is marked French, so VoiceOver reads it with a French voice.
- Why it isn't already handled: only pressing Translate starts a translation.
- Fix: keep the language with the result and mark with that.

### 10. The Doc Reader knows a text is in another language but does not mark it for VoiceOver (3.1.2 Language of Parts, AA)
- Severity: LOW. Certain that the mark is missing.
- Where: DocReader.swift:232-235 (knows it), 385-399 (does not mark it)
- How it happens: open a French text on an English Mac. Read uses a French voice; reading the same paragraphs with VoiceOver uses the English one.
- Fix: set `attributed.languageIdentifier`, as the Translate window does.
- Why it isn't already handled: the December fix covered the Translate window only.

### 11. Two failures are only spoken, and the Audio Hub goes on showing "Now playing" (3.3.1 Error Identification, A; 4.1.3, AA)
- Severity: LOW. Certain.
- Where: AudioHub.swift:252-260, 527; DocumentCheck.swift:317-320
- How it happens: open a station that is down. "Can't be played right now" is said, while the window shows "Now playing:" with its name. An unreadable file in the Document Check is spoken of and nothing appears in the window.
- Fix: clear `nowPlaying` on failure, and show both messages in the window.
- Why it isn't already handled: `playing` is set to false, but the line depends on `nowPlaying`.

### 12. Every news feed's button is called just "Remove", and pressing it says nothing (2.4.6 Headings and Labels, AA; 4.1.3, AA)
- Severity: LOW. Certain.
- Where: AudioHub.swift:531-535
- How it happens: Audio Hub, News, News feeds: with four feeds there are four buttons called "Remove". The feed goes at once, with no word, no question and no way back.
- Why it isn't already handled: labels and place markers do this right ("Delete ...", then "Removed").
- Fix: name the feed in the button and say "Removed".

### 13. Whole lists are thrown away without asking and without undo (3.3.6 Error Prevention, All, AAA)
- Severity: LOW. Certain.
- Where: Assistant.swift:412-415 and 570 (New Conversation, which also says nothing), 438 (Describe Image empties the earlier conversation); HistoryView.swift:37-39; ClipboardHistory.swift:54-57, 136-139; TextTools.swift:160-164 (Compare, Start Over)
- How it happens: one press beside a harmless button empties up to 300 phrases, all copied texts, or a conversation. None is stored anywhere else.
- Why it isn't already handled: the December decision covered single deletions.
- Fix: ask first when the list is not empty, as the scanner's Start Over does. For Describe Image it is enough to keep the old turns above the new ones.

### 14. A notice at every start has no switch (2.2.4 Interruptions, AAA)
- Severity: LOW. Certain.
- Where: AppDelegate.swift:881-886, 1153-1168 (full menu bar); KeysAtLaunch.swift:24, 36, 65-72 (keys not allowed, at most once in 20 hours)
- How it happens: on a MacBook with a full menu bar, each login brings about 25 words, some 11 seconds, over VoiceOver, also to someone who has long known it. Someone who refused the keys on purpose hears that reminder at most daily, for good.
- Why it isn't already handled: `saidIconHidden` is remembered only until the app quits. The first notice is right and well explained; its repeating is the point here.
- Fix: a switch in Settings with the other announcements, or say the first one again only after the icon had been visible in between.

### 15. The Doc Reader's paragraph spacing cannot reach what AAA asks at large sizes (1.4.8 Visual Presentation, AAA)
- Severity: LOW. Certain for the arithmetic; the font's line height (about 1.18 times its size) is from knowledge.
- Where: DocReader.swift:288, 299, 377; Preferences.swift:449-463
- How it happens: 1.4.8 wants line spacing of 1.5 within paragraphs and paragraph spacing 1.5 times that. The spacing is a fixed number of points (0 to 40). By default (32 and 10) lines come out at 1.49. At size 96 with 10 they are at 1.28, though 40 reaches 1.5. The gap between paragraphs is always twice the added spacing, which is enough only up to about size 34.
- Fix: make spacing a share of the text size, with 1.5 to choose, and the paragraph gap follow it.
- Why it isn't already handled: line spacing is set only in the Display menu, where a person still has to check that the steppers work (known since December).

### 16. The Doc Reader's scrolling movement cannot be turned off (2.3.3 Animation from Interactions, AAA)
- Severity: LOW. Likely; not seen on a screen.
- Where: DocReader.swift:311 (`withAnimation`)
- How it happens: turn on Reduce Motion, open a long text, press Read: the text still glides at each paragraph.
- Why it isn't already handled: no file asks about Reduce Motion. December listed this as an eye check. The only other animation, the focus frame's flash, is a fade in place with its own switch, so it does not count here.
- Fix: scroll without `withAnimation` when `accessibilityReduceMotion` is on.

### 17. The Timers window goes on showing "in 10 minutes" (no single criterion; a statement that becomes false)
- Severity: LOW. Certain.
- Where: Timers.swift:682-693, 919-921
- How it happens: leave the window open; ten minutes later the line still says "in 10 minutes" beside the right clock time.
- Why it isn't already handled: nothing redraws the list as time passes. The spoken list is worked out fresh.
- Fix: redraw once a minute (`TimelineView(.everyMinute)`), or leave out "in ..." in the window.

### 18. Clearing the clipboard history says two things at once (4.1.3 Status Messages, AA)
- Severity: LOW. Certain.
- Where: ClipboardHistory.swift:54-57 and 136-139
- How it happens: press Clear: "Clipboard history cleared." is cut off by "Cleared".
- Why it isn't already handled: both the model and the button announce.
- Fix: drop the button's own announcement.

### 19. The strips can cover one another at large sizes (1.4.4 Resize Text, AA; 2.4.12 Focus Not Obscured, Enhanced, AAA)
- Severity: LOW. Likely, from the sizes in the code.
- Where: LowVision.swift:73-80, 148; CallCaptions.swift:301-304
- How it happens: captions and call captions both on, size 96, a phrase of two or more lines. The call strip begins 280 points up, but the captions strip can be half the screen tall. The words on screen also move to 280, where the call captions' own words are. Words on screen always sit at the bottom, also when captions are set to the top.
- Why it isn't already handled: 280 was right for the old fixed strip; captions have grown since.
- Fix: place each strip above the real height of the one below, and let all follow "captions at the top".

### 20. The braille window's note that the text does not look English appears without a word (4.1.3 Status Messages, AA)
- Severity: LOW. Certain.
- Where: Braille.swift:314, 344, 360
- How it happens: open it with a German text on the clipboard. The note appears under the grade; a VoiceOver user in the text field hears of it only after the file is saved.
- Why it isn't already handled: only `save()` speaks it.
- Fix: announce it once when it first appears.

### 21. The call transcript is kept after captions are turned off, though the privacy page says it isn't (not WCAG)
- Severity: LOW. Certain.
- Where: CallCaptions.swift:110-125 (`stop` keeps `lines`), 96 (emptied only at the next start), 5-7; PRIVACY.md:24
- How it happens: turn captions off, then choose Copy the Call Transcript: it still copies what the others said, until the app quits or captions start again.
- Why it isn't already handled: `stop()` clears everything else. It may be useful, since captions also turn themselves off after a call.
- Fix: correct the words in PRIVACY.md and the file's head, or empty `lines` in `stop()`.

## Contrast of the colors the app sets

Method: WCAG relative luminance, (lighter + 0.05) / (darker + 0.05), calculated in a small script. Black and white are exact. The yellows are from knowledge, not measured: normal 255,204,0; dark appearance 255,214,10; Increase Contrast in light appearance about 178,80,0 or 161,106,0.

| What | Normal | Dark | Increase Contrast, light |
|---|---|---|---|
| Black on white, white on black | 21.0 | 21.0 | 21.0 |
| Yellow on black, black on yellow | 13.9 | 14.9 | 4.0 to 4.6 |
| Captions (background 92 percent), worst desktop behind: black and white themes | 17.6 | 17.6 | 17.6 |
| Captions, yellow themes | 11.7 | 12.5 | 3.5 to 4.0 |
| Words on screen (95 percent), yellow themes | 12.5 | 13.4 | 3.7 to 4.2 |

The word being read has the theme's colors reversed, so the same numbers.

Focus frame against its own dark outline over a white desktop (3 is needed, 1.4.11): yellow 8.4, red 3.6, magenta 4.0, cyan 10.1, green 5.7, orange 5.7. Over black all are 5.9 or more, and the outline has 12.6 against white. So it can be seen everywhere. The system's red, green, orange and yellow are from knowledge.

Measured on 9 December, light and dark: help text 14.5 and 12.3, labels 16.6 and 12.9, button names 11.0 and 9.2, menu values 12.9 and 11.1. All above 7. All other colors follow the Mac. From knowledge: white on the blue default button is about 4.0, and grey example text and switched-off controls are lower; switched-off controls are exempt.

## Every AAA criterion

1. **1.2.6 Sign Language (Prerecorded):** does not apply. The app has no video of its own.
2. **1.2.7 Extended Audio Description (Prerecorded):** does not apply, for the same reason.
3. **1.2.8 Media Alternative (Prerecorded):** does not apply. Podcasts and books in the Audio Hub are other people's.
4. **1.2.9 Audio-only (Live):** does not apply to the app's own content. Live radio has no text; it is other people's.
5. **1.3.6 Identify Purpose:** does not apply as written (it speaks of markup). Standard controls give VoiceOver their role.
6. **1.4.6 Contrast (Enhanced):** partly. Everything measured passes 7 to 1, and all themes do normally; finding 5 is the exception. The default button's white on blue is the Mac's own.
7. **1.4.7 Low or No Background Audio:** does not apply. It is about recorded speech; the app has none.
8. **1.4.8 Visual Presentation:** partly. Colors: four pairs, passes. Not justified: passes. Text wraps and only scrolls down: passes. Width: no 80-character limit, but the window can be narrowed; at its narrowest, sizes 18 and up stay under 80 (estimate). Spacing: finding 15. Following along: finding 1.
9. **1.4.9 Images of Text (No Exception):** passes. No pictures of text; captions are real text.
10. **2.1.3 Keyboard (No Exception):** passes by the code. Every tool has a key, menu item or button. The audio mouse is about the pointer by nature.
11. **2.2.3 No Timing:** partly. Findings 3, 4 and 6. Cameras also stop after 30 to 120 seconds, the watched window after 15 minutes and an offered press after 5; each says so and can be started again. These protect privacy and battery and should stay.
12. **2.2.4 Interruptions:** partly. Downloads, devices, network, battery, camera, microphone, headset, lock, clipboard, clock, chat, updates, tones and picture descriptions each have a switch. Without one: finding 14, "microphone still muted" at start, and "started itself again" after a hang. An hourly reminder comes only while recording. There is no single "not now" for all of them.
13. **2.2.5 Re-authenticating:** does not apply. There is no sign-in.
14. **2.2.6 Timeouts:** passes. No inactivity found that loses data without saying so. A sound change goes back after 60 seconds, says so and warns at 15; scanned pages stay when the camera stops.
15. **2.3.2 Three Flashes:** needs a person. Nothing flashes by itself. The focus frame fades in at each move, looked for up to 6.7 times a second, but at a new place each time, and it has a switch.
16. **2.3.3 Animation from Interactions:** fails in one place, finding 16.
17. **2.4.8 Location:** mostly does not apply (no set of pages). Windows have titles, and the text checker says "Problem x of y". The Doc Reader does not say how far along you are.
18. **2.4.9 Link Purpose (Link Only):** passes. The tool windows in this part have no links of their own.
19. **2.4.10 Section Headings:** passes. Longer windows are in named sections; the rest are short.
20. **2.4.12 Focus Not Obscured (Enhanced):** partly. The strips float over everything; captions can go to the top, the others not (finding 19). No strip can know where you work in another app, so a full pass is not realistic.
21. **2.4.13 Focus Appearance:** needs a person. The app draws no focus ring of its own; the Mac's is used. The default look of the system is exempt.
22. **2.5.5 Target Size (Enhanced):** standard Mac controls are about 20 to 24 points high, below 44 (from knowledge). The criterion exempts sizes set by the system and not changed. Not a failure: larger ones would go against the Mac's conventions, and everything also works from the keyboard.
23. **2.5.6 Concurrent Input Mechanisms:** passes. Keyboard, pointer, voice and VoiceOver work side by side.
24. **3.1.3 Unusual Words:** partly. Terms such as BRF, contracted braille, RSS and dB are explained in passing or not at all; there is no glossary. Research It gives definitions.
25. **3.1.4 Abbreviations:** partly. As above; dB, RSS, OCR and API have no expansion everywhere they appear.
26. **3.1.5 Reading Level:** needs a person. The wording is plain and the sentences short; no reading level was measured.
27. **3.1.6 Pronunciation:** needs a person. No word was found whose meaning depends on it. The voices decide how names are said.
28. **3.2.5 Change on Request:** passes. The one window that opens unasked is the update offer: it has a switch, Later holds for a week, and Return does not start it. The sound question follows the user's own change and leaves the keyboard alone in other apps.
29. **3.3.5 Help:** passes mostly. Nearly all fields have help text or an example.
30. **3.3.6 Error Prevention (All):** partly. Sound changes can be undone, pressing for you and leaving a meeting are confirmed; finding 13 and the feeds in finding 12 are not. A question to the AI is sent when Ask is pressed; asking again before each would only get in the way.
31. **3.3.9 Accessible Authentication (Enhanced):** passes. No sign-in, no puzzle; the API key can be pasted.

## The AA fixes of 9 December

These were found standing in the code: panels meant only for the eye are hidden from VoiceOver and the call captions have a name; captions keep the size chosen; search results are said; the bug report's fields have names; the text checker marks its current problem; the translation is marked with its language (but see finding 9); the sound question reads the seconds really left; the light detector and the language model lines are both shown and said. This was a check of the fixes and of these files, not a second full audit of every A and AA criterion.

## Read and found sound

Read in full: DocReader, LowVision, CallCaptions, Announcer, Preferences, Awareness, Tones, Helpers (with the bug report), Extras, AutoDescribe, PictureActions, PictureTalk, PictureWords, Pictures, Assistant, AudioHub, Timers, HearingProfile, ScreenOCR, ObjectFinder, CameraTools, FaceCheck, ScanReader, Readers, DocumentCheck, AccessiblePDF, Braille, TextTools, Research, HistoryView, ClipboardHistory, ScreenRecorder, ScreenWatch, WindowSwitcher, Labels, DoItForMe, Diagnostics, MeetingHelpers, ResourceMonitor, Rescue, SystemStatus, SpeechTools, Away, SoundSafety, KeysAtLaunch, HeadsetMicrophone.

No finding in: Awareness, Tones, AutoDescribe, the Picture files, ScreenOCR, ObjectFinder, CameraTools, FaceCheck, Research, ScreenRecorder, Labels, DoItForMe, Diagnostics, ResourceMonitor, Rescue, SystemStatus, SpeechTools, SoundSafety, HeadsetMicrophone.

Read in part: Updater (all but about its first 95 lines, which were seen only as changes since 9 December), Controller, AppDelegate, SettingsView, Events, Agenda, Watchdog, OnDeviceAI and AXTools (only the lines that speak or that a finding needed).

Not judged: anything that needs eyes, ears, a camera, a call or a braille display; the translations; the tests, which were not run.
