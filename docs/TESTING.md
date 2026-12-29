# Testing checklist for each release

Automated tests and CI cover the logic that needs no hardware: routing, the Text Analyzer, keys, presets, text comparison, color names and more. Everything that depends on real sound, permissions and VoiceOver needs people. Before each TestFlight build goes to external testers, ask a few VoiceOver users, ideally AppleVis members, to go through this list with headphones and send results through TestFlight feedback or a GitHub issue.

Say for each step: **works**, **doesn't work** (what you heard instead), or **not tried**.

## Setup

- [ ] Installer package (if you were sent one instead of TestFlight): after it finishes, the app is in Applications and in Launchpad, and it opens by itself.

- [ ] First launch: the setup guide opens and VoiceOver reads every step.
- [ ] Accessibility, system audio recording, and Automation for VoiceOver can each be allowed from the guide.
- [ ] Settings > About shows the version you were sent.
- [ ] No system dialogs: with VoiceOver on, turn on the captions (Right Option U) and the focus frame (Right Option Y), move around for a minute, then quit the app and open it again. VoiceOver never says "system dialog". Then turn off "Allow VoiceOver to be controlled with AppleScript" in VoiceOver Utility and use two commands that speak: the Mac's own voice says them, the words show on the screen, and VoiceOver still says nothing of a system dialog.
- [ ] The keys refused: in System Settings, Privacy & Security, Accessibility, turn VoiceOver Audio Split off. Quit the app and open it three times. macOS may put up its question at the first of these, and at no later one. The next day, some seconds after it starts, the app says that its keyboard shortcuts are off and where to turn them on, and says nothing of it if started again. Turn it on: the shortcuts work within a few seconds, without starting the app again.
- [ ] Settings > Permissions shows each permission as allowed or not, and each button opens the right page of System Settings. Turning one on there updates the list within a few seconds.

## Split and sound

- [ ] Right Option + Left Arrow: VoiceOver moves to your left ear and music to the right. Press again: back to normal.
- [ ] Right Option + Up Arrow and Down Arrow change the balance, with a tone and an announcement.
- [ ] Right Option + Q quiets everything but VoiceOver, and pressing it again brings sound back.
- [ ] Right Option + D switches output, and it stays switched (try with AirPods in).
- [ ] Right Option + X mutes and unmutes the microphone. Check it in a call app.
- [ ] During a Zoom, Teams or FaceTime call, call audio follows the Calls setting.
- [ ] With a wireless headset, its own microphone chosen in Zoom, and the split on: a few seconds into a meeting the app says that the headset's microphone is in use and what to do. Turn the split off and on: it says it again, once. What's On mentions it. Then choose the Mac's microphone in Zoom: the split is heard, and nothing more is said of it.

## Keys and help

- [ ] Shortcuts work on a web page in Safari with Quick Nav on. VoiceOver must not catch them.
- [ ] Right Option + Return opens the command palette. Type "battery" and press Return.
- [ ] Right Option + Grave Accent turns input help on. Shortcuts then only describe themselves.
- [ ] The tutorial (in the menu) notices each step.
- [ ] In another app, open the menu with its key and choose What's Next on My Calendar, then Open My Meeting's Link, then List Timers and Reminders (all under Everyday Tools): each answer is heard in full, after VoiceOver has begun saying where the keyboard went back to. Before 1.4.8 the answer began and was cut off at once. Do the same from the Command Palette.
- [ ] Right Option + M opens the menu, even when the menu bar is full. Each submenu opens with Right Arrow and closes with Left Arrow, and shortcuts are read with their items.

## Reading and seeing

- [ ] Right Option + Z reads a shared screen in a meeting, or a window VoiceOver can't read.
- [ ] Right Option + N, Scan and Read: hold up a letter. The spoken guidance helps, and the text is read.
- [ ] Right Option + O, Doc Reader: words are highlighted as they're read. Save as Word works.
- [ ] The captions (U) and the focus frame (Y) appear and follow VoiceOver.

## Assistive tools

- [ ] Start a FaceTime or Zoom call: "Camera on" and the app using the microphone are announced, and again when it ends.
- [ ] Settings > Apps: give Music "A position you choose" and move it; then change its bass and treble.
- [ ] Label an unlabeled button: the label is spoken when VoiceOver lands on it again, also after restarting the app.
- [ ] Add a place marker on a web page, move away, then choose Next Place Marker: VoiceOver goes back there.
- [ ] Do It for Me: "find the search field" moves VoiceOver there. "Press" asks before pressing.
- [ ] By voice, "Audio Split, press Play" asks "Press it? Say yes or no"; silence for 8 seconds cancels.
- [ ] With voice commands on and speakers (not headphones), opening Settings doesn't trigger a command when VoiceOver reads "VoiceOver Audio Split Settings".
- [ ] In a lesson, open the rotor (VO U), type letters and press Escape: the rotor closes and the lesson keeps going. Escape twice stops the lesson.
- [ ] With Caps Lock switched on for capitals, lesson keys (Return, R, B, H, S) still work.
- [ ] Copy and paste (Command C, V) work in the Assistant and Settings text fields.
- [ ] Check for Updates (menu) says "You have the latest version" on the newest build. With an older installed build, it offers the update, downloads it, and Installer opens; after installing, the app opens again.
- [ ] A copy from GitHub, older than the newest: when it offers the update by itself, choose Later. It isn't offered again the next day, and Check for Updates still offers it.
- [ ] Check a Word document with a picture and no headings, and a scanned PDF: the problems are listed with fixes.
- [ ] Save some text as braille and open the .brf file on a notetaker or braille display.
- [ ] Read a QR code (for example a Wi-Fi code) and a food barcode. Read a medicine bottle while turning it.
- [ ] Identify a banknote (needs an API key).
- [ ] VoiceOver practice in learn and quiz mode: right and wrong keys are recognized, and Escape stops.
- [ ] Voice commands: with voice commands on, try "Audio Split, what time is it?", "Audio Split, quiet everything", "Audio Split, sound back", "Audio Split, where am I?", "Audio Split, what can I say?" and "Audio Split, restart VoiceOver" (it asks yes or no). Ordinary talking without "Audio Split" does nothing. With voice commands off, give Listen for a Voice Command a key and try it.
- [ ] Voice commands and the log: with voice commands on, wait a minute, then look in the app's log for "Voice command: in the last 50 seconds the microphone gave loudest … dB, average … dB". Talking at the Mac gives a loudest figure well above the average (for example loudest -12, average -45). "silence (every sample zero)" means the microphone is muted or broken off. Save Diagnostics: the report has a line "Voice commands' microphone, last fifty seconds".
- [ ] Voice command: turn on voice commands in Settings, allow speech recognition and the microphone, then say "Launch VoiceOver training" from another app: the lessons open. With AirPods in, their sound stays full quality.
- [ ] Voice commands with AirPods: connect AirPods (they become the Mac's microphone in System Settings, Sound, Input), turn voice commands on, and read with VoiceOver for five minutes: the speech never drops out or turns to telephone quality, and "Audio Split, what time is it?" is still answered (speak towards the Mac, not the AirPods). In 1.4.5 and earlier the speech cut out every two minutes.
- [ ] VoiceOver Lessons, spoken welcome: opening the lessons asks on your own (1) or with a trainer (2); Return then starts the next lesson.
- [ ] VoiceOver Lessons, both modes: do lesson 2 on your own (wrong keys are explained exactly, hints build up, and the recap is spoken at the end), then with a trainer (prompts are short, trainer notes are in the window, and a report appears at the end). Announcements aren't cut off by VoiceOver, and show on a braille display if you have one.
- [ ] VoiceOver Lessons, Going further: do lesson 16 (answer with the number keys), lesson 19 in Numbers (the save task is noticed), and lesson 23 in Safari (the new-tab and close-tab tasks are noticed; bookmark tasks end with Return). Try Daily Practice the next day, and the One-Minute Challenge.
- [ ] VoiceOver Lessons: do lessons 2, 6 and 10. In lesson 10, the "show your Downloads folder" task is noticed in Finder. After missing a key twice, the hint says which keys to hold. Missed keys appear under Practice What I Missed.
- [ ] VoiceOver Lessons, earlier check: do lesson 2 and lesson 6. Explanations are clear, wrong keys are named, right keys really work in the practice area and on the practice web page, and the lesson is marked done afterwards. If you use Caps Lock as the VO key, try it with that.
- [ ] Typing trainer: do the first lesson with Quick Nav on. Each key is named with its finger, wrong keys are corrected, and the result gives words per minute. Try the speed test.

## Languages (Spanish, French and German speakers)

- [ ] With your Mac in Spanish, French or German, the menu, Settings and announcements are in your language.
- [ ] Announcements sound natural when VoiceOver speaks them. Note any phrase that sounds wrong, and what it should say.
- [ ] The permission requests (microphone, camera, system audio) are in your language.

## Everyday

- [ ] A finished download is announced, and Right Option + Period opens it.
- [ ] Connecting AirPods is announced.
- [ ] The talking clock, when set, speaks on time.
- [ ] Microphone check (Right Option + Semicolon): the advice matches how you actually sound.
- [ ] Restart VoiceOver (Right Option + K): VoiceOver comes back.
- [ ] Keep audio awake: VoiceOver's first words aren't cut off with AirPods.

## Optional AI (needs an Anthropic API key)

- [ ] Right Option + I describes an image, and follow-up questions work.
- [ ] With the AI on this Mac: press Right Option + I on a small photo in Photos' grid with writing in it (a sign, a page), and ask what it says. You hear only words that are really there, or that the writing is too small to read, never made-up ones. Say "Tell me more": you hear what can be seen, and no made-up words. Ask what color something is: that is answered. Then press it on a button and on a dialog: their words are read out right.
- [ ] Right Option + Left Bracket describes a video without leaving it.

## New in this version

- [ ] AI on this Mac (macOS 27 with Apple Intelligence): with no API key, Describe Image Under VoiceOver Cursor and Ask the Assistant answer, with no upload consent asked. Settings, Use AI, switches between this Mac and Claude.
- [ ] Describe images automatically (Settings, or the Assistant menu): in Photos, move through the photos of an album's grid with VoiceOver; a second or so after landing on each one, you hear a short description, and after the first one a few words on what you can do with the photo, such as "Actions: press, menu": only what that photo has (press it with VO Space, its menu with VO Shift M, the actions in VoiceOver's Actions menu, which is VO Command Space). No keys are read out, and the photos after it say only their description, unless one offers something else (a video). Check with someone who sees, or with photos you know, that each description is of the photo you are on and names nothing that isn't there. A photo of a sign with large letters has them read out after "It says"; with small print you hear that the writing is too small to read, never made-up words. Move quickly past several photos: nothing is said about those, and the one you stop on isn't slower for it. Turn off "After an automatic description, say what you can do with the picture" in Settings, and only the description is said. Icons aren't described, and neither is the grid as a whole: with the cursor on the group around the photos, nothing is said after VoiceOver. Coming back to a photo repeats its description, a moment after the app has looked at it again. Then open a photo large and rest on it: it is described too. In the large view, step through a few photos: each gets its own description, never an earlier one's. (Two photos that Photos gives the same name and shape, one straight after the other in the large view, are a known limit: the second is described after moving off it and back.) The app's log has a line "Auto describe: a picture of … points under a cursor of …" for each, and "ready … seconds after the cursor landed" when its description came.
- [ ] Record the Screen (give it a key in Command keys): start, do something with VoiceOver speaking, stop. The movie in Movies, VoiceOver Audio Split Recordings has the picture, the Mac's sound with VoiceOver, and your voice if the microphone is included.
- [ ] "Audio Split, can you see me?" checks the camera framing and says whether your face is centered.

- [ ] Keep this sound setting: switch the output device (Right Option + D) and do nothing. The window asks, says it goes back in 60 seconds, warns at 15 seconds, then switches back by itself. Try again and press Return: it's kept. Change one-ear mode in Settings and press Escape: it goes back.

- [ ] Call captions (menu > Calls and Meetings): in a Zoom, Teams or FaceTime call, what others say appears in the large-print strip within a second or two. Your own sound isn't changed. "Read the Last Caption" speaks the newest line; "Copy the Call Transcript" copies them all.
- [ ] Meeting helpers, in a real Zoom and a real Teams meeting: Am I Muted gives the right answer; Mute or Unmute, Camera On or Off and Raise or Lower Hand work and say the new state; Who's Talking and Read the Chat say something sensible or that they can't tell; Leave the Meeting asks first. Please report the exact button names if any of these don't work: they're matched by name.
- [ ] Hearing profile: the listening test plays tones in the correct ear, and Return records each one; with the profile on, the boosted frequencies sound clearer and nothing distorts.
- [ ] Contracted braille: Save as Braille with "Contracted (grade 2)" makes a .brf file that reads correctly on an embosser or notetaker.
- [ ] "Audio Split, set a timer for 1 minute": after a minute you hear the tones and the reminder, also after the Mac slept. "Remind me at (time) to (something)" works. "Remind me on Friday at 3 pm to call" is confirmed with Friday's date, "remind me every day at 9" is refused with the reason, and "cancel the reminder to call" cancels that one.
- [ ] "Audio Split, is my alarm set for 7?" sets nothing. With a reminder and an alarm set, "cancel the alarm" cancels the alarm and leaves the reminder. "Set an alarm for 7 tomorrow morning" answers "Alarm set for ...", and "cancel the alarm for 7 tomorrow morning" finds it.
- [ ] "Audio Split, no, set a timer for 10 minutes" sets one, and so does "I'm not hungry yet, set a timer for 10 minutes". "Don't set a timer" sets none.
- [ ] With an alarm set for 7 AM, "Audio Split, turn off the 7 AM alarm" cancels it, and "change the alarm to 8" says that it can't be changed.
- [ ] Set two timers, for 1 minute and for 20. When the first goes off, say "Audio Split, stop the timer": you hear that it is already done, and the other goes on.
- [ ] In a meeting with your camera off, say "Audio Split, is my camera on?": you hear "Your video is off", and it stays off. To "Leave the meeting?" say "don't do it": you hear "Cancelled".
- [ ] Mute the microphone with the app, then plug in a USB microphone that has no mute of its own: you hear which one can still be heard, and System Status says so too.
- [ ] Listening test (Hearing Profile): the instructions are said to the end, and the first tone comes only after Return.
- [ ] With the split on the left, start the tutorial: it says the split is off for the tutorial, the first key puts speech on the left, and at the end your split is back. Close its window in the middle: it says no more. The same with the split on the right: it is on the right again afterwards.
- [ ] Translate: with the cursor on a text in another app, open Translate and press "Use the Item VoiceOver Was On": that text is translated
- [ ] Clipboard history (turn it on in Settings, Everyday tools): copy three things, open Clipboard History, and copy the oldest back.
- [ ] Switch to a Window: the list names every open window; typing filters it; Return brings that window to the front.
- [ ] Object finder: "Audio Split, look for a cup" (or a person) gives left, ahead or right as you move the camera. "Look for the word exit" finds printed text.
- [ ] Scan Pages to an Accessible PDF, and Make a Picture or PDF Accessible: the saved PDF opens in Preview with selectable text, and Check a Document's Accessibility finds no problems.
- [ ] VoiceOver Lessons: the six new lessons (Messages, Calendar, Finder, Zoom and Teams, braille displays, VoiceOver Utility) teach keys that work on your Mac. Import a Lesson accepts the sample lesson file; add a second student, finish a lesson, and export the report.

### After the audit of 28 December 2026

These need a person, a camera or another keyboard: the unit tests cannot tell.

- [ ] Identify Money with the AI on this Mac: hold up a real banknote. You hear its value, or "Not sure" first. Hold up a second one while the first is being looked at: you never hear the first one's answer for the second.
- [ ] Scan and Read, Read a File, with a scanned PDF that carries a stamp or "Scanned with": the page itself is read, not only the stamp. With a page in two columns: one column after the other.
- [ ] Open a PDF with a password in Doc Reader and in Scan and Read: both say it is locked.
- [ ] Describe Image on a handwritten note: it doesn't make up what the note says.
- [ ] Automatic image descriptions with the speech history on: arrow through Photos' grid for a minute. Each photo gets its own description, and none is said after you have moved on.
- [ ] Lesson 15, "Choose the next speech setting": VO Command Shift Right Arrow really names the next speech setting. The next step's Up Arrow is only checked, not carried out.
- [ ] In any lesson press Escape, listen to "Press Escape again to stop the lesson" to the end, then press Escape: the lesson stops.
- [ ] In the lessons window press VO U during the welcome, choose something with Return: the way of learning isn't chosen by that.
- [ ] Turn off "Steer lessons with single letters and numbers" and do a lesson: at a practice step, VO Right Arrow reaches the buttons, and VO Space presses them.
- [ ] With Caps Lock as the VO key: the Go On button goes on.
- [ ] With a German, French or Spanish keyboard: lesson 11, Go back a page, and lesson 4, Switch to another window of this app, can both be answered.
- [ ] Press the layer key and wait: after 20 seconds you hear "Layer cancelled". Then choose "Until a key is pressed" in Settings, Keys, and try it after a minute.
- [ ] Press the layer key, then Command S in TextEdit: a tone, and the text is saved. VoiceOver isn't silenced.
- [ ] Unpack a zip file in Downloads that was announced before: nothing is said about a finished download.
- [ ] Microphone Check: the tone comes, then you speak, and the result follows. The microphone's orange dot goes away afterwards.
- [ ] Automatic image descriptions, on a presentation with several slides of the same design: each slide gets its own description.
- [ ] Doc Reader with a long text: Next Sentence without reading says the sentence. Press Read, move around with VoiceOver, and the reading isn't disturbed.
- [ ] Settings, Keys: with the rotor's headings you get from one group of commands to the next. In Find a VoiceOver Command too.
- [ ] Tutorial: at the step with the command palette, type in the palette. Nothing is said over it until it closes.
- [ ] Speech History, Clear: you are asked first, and Escape leaves everything as it was.
- [ ] For someone who sees: captions and call captions on at size 96, at the bottom and at the top. They don't cover each other.
- [ ] For someone who sees: Doc Reader at size 96 with a long paragraph. The word being read is always in the window.
- [ ] For someone who sees: Increase Contrast on in System Settings, Accessibility, Display. The yellow of the captions stays bright.

### After the audit of 9 December 2026

These need a person, a headset and a real meeting: the unit tests cannot hear.

- [ ] Volume limit while VoiceOver restarts: play music with the volume limit on at a low level, then press Command F5 twice. The music must stay at the limited level the whole time, never jump to full. VoiceOver's first words after it comes back are heard, also with Quiet Everything on.
- [ ] With VoiceOver off: the volume limit, one-ear mode and an app's own volume still work.
- [ ] A split that couldn't start: if you ever hear "The sound split couldn't start" (it can happen at login), press Speech Left a little later. Either the split starts and is announced, or you hear again that it couldn't start. It must never say "Speech left, other sounds right" while nothing is split.
- [ ] Leave Meeting, in Zoom as the host with someone else present, and in Teams: "Left the meeting" is said only when you have left. When the app asks you something first, you hear that you may still be in the meeting.
- [ ] Mute Me when the meeting app doesn't take it (in Zoom, ask the host to stop people unmuting, then say "unmute me"): you hear that Zoom still shows you as muted and nothing changed, not "Done".
- [ ] Meeting commands from another Space: put Zoom full screen in a meeting, switch to another full-screen app, and use Am I Muted and Mute Me. They answer for the meeting, not "No meeting is open". Switch to a Window, opened from a full-screen app, lists the other apps' windows.
- [ ] Mute Microphone on a USB microphone or headset with no mute of its own: you hear that this microphone can't be muted from here, and the built-in microphone isn't left muted.
- [ ] Mute Microphone, quit the app, open it again: a few seconds after it starts you hear that the microphone is still muted from last time.
- [ ] Describe Image Under VoiceOver Cursor with the AI in the cloud, with speech history on: the description is of the item under the cursor, never of the whole screen. With VoiceOver's AppleScript setting off, you hear that the cursor couldn't be found and nothing was sent.
- [ ] Secure keyboard entry: in Terminal, turn on Secure Keyboard Entry (Terminal menu) and stay in Terminal for half a minute. The app says once that shortcuts are paused and names Terminal. Turn it off: the shortcuts work again.
- [ ] A held key: in a virtual machine or remote desktop, hold Left Arrow, then press and release Right Option while still holding it. After you let go of Left Arrow, the other machine has no key stuck down.
- [ ] Speak Clipboard, Translate, Doc Reader's Paste Clipboard, Check Clipboard and Compare, after copying a very large range of a spreadsheet: the app's menu and keys answer while the copy is fetched.
- [ ] Doc Reader: start reading a long document and close the window with Command W. The reading stops.
- [ ] Check a Document's Accessibility on a Word file saved from Word for the web or SharePoint: it finds what is there (a picture without a description), and does not say "no accessibility problems found" for a file it couldn't read.
- [ ] Remove every preset in Settings, quit and open the app: the list is still empty. Restore default presets brings them back.
- [ ] Hearing profile with every band at its highest: speech is clearly louder and nothing distorts. (The six bands used to add up to far more than the limit.)

Lessons, practice and typing (third batch):

- [ ] Keys not allowed: in System Settings, Privacy & Security, Accessibility, turn VoiceOver Audio Split off. Open VoiceOver Lessons. It must say that keys aren't allowed yet and what to do, and the window must show the same with an Open Accessibility Settings button. Turn the permission back on; within a few seconds the notice goes away. The same in Practice and the Typing Trainer.
- [ ] Lesson buttons: turn off "Steer lessons with single letters and numbers" (with it on, a practice step catches the VO keys). In a lesson, find Go On, Say It Again, Go Back, Give a Hint, Skip This Step and Stop Lesson with VoiceOver and press each. At a question, the answers are buttons named "Answer 1: ...".
- [ ] Lesson keys off: in the lessons window turn off "Steer lessons with single letters and numbers". In a lesson, R, B, H, S and the numbers must do nothing; Return and the buttons still work, and the welcome names the window's buttons instead of 1 and 2.
- [ ] Pop-up menus: in the lessons window open the Student pop-up, move with the arrows and press Return. The student changes and no lesson starts. Open it again and press Escape: the menu closes and the welcome is still there.
- [ ] The first lesson's introduction is heard to its end before the first step begins.
- [ ] Typing Trainer: press a wrong key. The window shows "Typed so far" and the sentence about the mistake.
- [ ] Two lessons of your own whose titles begin with the same forty letters are both in Your lessons after importing both.
- [ ] Import a Lesson with a large file that isn't a lesson (over 1 MB): it is refused at once with the reason, and the app keeps answering.
- [ ] With two students: import a settings file. It says the lesson progress was left out, and the current student's lessons done are unchanged.
- [ ] After updating from 1.4.7 with missed keys saved: Daily Practice still brings back the same keys as before the update.
- [ ] On a French keyboard (System Settings, Keyboard, Input Sources, add French): Settings, Keys names the keys as that keyboard has them; "Cancel a dialog, Command Period" in the lessons is accepted with Shift; after the layer key, Shift with the colon key lists the keys.
- [ ] Settings, Sound, with speech set to a device that is not connected: the "Play speech on" pop-up reads "The device you chose, not connected now".

Voice commands, being away, and the app's own sounds (fourth batch):

- [ ] Answer by key: say "Audio Split, restart VoiceOver". It asks "Restart VoiceOver?" and names the two keys. Press your shortcut key with Escape: it says it was cancelled. Ask again and press the shortcut key with Return: VoiceOver restarts. Ask again and say nothing: it waits about twenty seconds before giving up.
- [ ] With a call playing through the loudspeakers (no headphones): the same question says a spoken yes can't be taken and waits for the keys. Return with the shortcut key answers it.
- [ ] Say "Audio Split, turn off call captions" with captions off: it says they are off, and they stay off. Say "Audio Split, stop watching" with no window watched: it says no window is being watched.
- [ ] Say "Audio Split, mute me" outside a meeting: it answers for the meeting (no meeting found), and the Mac's microphone is not muted. "Audio Split, mute my microphone" mutes the microphone.
- [ ] Say "Audio Split, remind me in 1.5 hours to call the café": the reminder is set for an hour and a half, and its text keeps the accent. Say "Audio Split, set an alarm for" and a time: it is set.
- [ ] Set a timer for two minutes and lock the screen. Unlock it after three minutes: a tone, then the timer is said as missed, once.
- [ ] Start Watch This Window on a Terminal window that prints a line every few seconds, and lock the screen for a minute: nothing is read at the lock screen. Unlock: the watch is still on and reads the new lines.
- [ ] Keep Audio Awake on, with a Bluetooth headset: lock the screen and leave it for twelve minutes. The log says it is resting, and the headset may sleep. Unlock: VoiceOver's first words are whole again within a few seconds.
- [ ] Audio Hub with "Everything in the left ear" on: play a music station. All of it is in the left ear and the right ear is silent, and loud passages do not crackle. (The first moment may still be in both ears.) Switch to "Everything in the right ear" while it plays: it moves. Switch to Normal Stereo: it is stereo again, with no click or gap.
- [ ] Audio Hub, ear balance fully to one side: the other ear is quieter. Back to the middle: both the same.
- [ ] Audio Hub with the hearing profile on (a loss of 60 at 2,000 and 4,000 hertz in one ear): speech in that ear is clearer and brighter, and nothing crackles or distorts at a normal volume.
- [ ] Audio Hub with one-ear mode on, a LibriVox book (they are in mono): the hub says "This one is in mono" once, the line is in the window, and the book plays in both ears.
- [ ] Audio Hub with one-ear mode on, a few different radio stations: any station the settings can't reach says so once and plays as before. Note which stations those are.
- [ ] Audio Hub with all three settings off: stations, podcasts, books and the news play as they always did.
- [ ] Audio Hub with one-ear mode on: choose a station that does not exist any more (it "can't be played right now"). That is all that is said: nothing about hearing settings follows.
- [ ] Audio Hub with one-ear mode on: start a podcast and press Forward 30 Seconds at once, then pause and play again. It is never called out of reach while it plays in one ear.
- [ ] Audio Hub with the volume limit and the hearing profile both on: a station is still no louder than VoiceOver.
- [ ] Volume limit at 24 decibels below full volume, Mac volume high: play a station in the Audio Hub. It is no louder than VoiceOver. A tone (turn the split off and on) and the Mac's own voice (Settings, with VoiceOver off) are no louder either.
- [ ] Give an app a bass setting and move the stepper while that app plays music: no click.
- [ ] Call captions on during a call; close the lid for a minute and open it: captions show again for what is said next. (The log says so if the capture was built again.)

Documents, camera tools, the assistant and braille (fifth batch):

- [ ] Make an Accessible PDF from a PDF or a photo of a page set in two columns (a newsletter). Read the result: the left column comes whole before the right one, and a title above both comes first. After saving it says columns were found.
- [ ] The same with an invoice or a form with labels on the left and values on the right: it is read row by row, label then value.
- [ ] From a PDF that has text and pictures: after saving it says the pictures are not in the new PDF.
- [ ] Scan and Read, Read a File, with a scanned PDF of 50 pages or more: "Still reading" is said every twenty seconds. Choose a one-page file while it works: the one-page file's text stays when the long one finishes. A very long result says its length, and Open in Doc Reader reads it.
- [ ] Light detector on with a USB camera, then unplug the camera: within about ten seconds the tone stops and it says the camera stopped sending a picture. The same in Scan and Read while it scans.
- [ ] With an iPhone as the camera (Continuity Camera): start Identify Color, Scan and Read and Face Check. The menu and the shortcut keys answer while the camera is being found.
- [ ] Identify Color, and press its key again at once: it says it is still looking.
- [ ] Assistant: ask a question, type a follow-up and press Return before the answer is there. It says it is still working and the follow-up stays in the field.
- [ ] In Spanish, French or German: Settings, Assistant. The Save Key and Remove Key buttons speak of a key to a service ("clave", "clé", "Schlüssel"), not of a keyboard key.
- [ ] Barcode reader with Wi-Fi off: it says the product database could not be reached, and the number is on the clipboard.
- [ ] Text to Braille, uncontracted, with "año café über": the preview shows a sign before each accented letter, and saving reports nothing left out. With contracted chosen and a paragraph of Spanish, a sentence under the grade says the contractions follow English rules.
- [ ] Automatic image descriptions on, resting on a picture the Mac's model declines: it says once that the picture could not be described.

What is said is shown, and what is shown is said (sixth batch, the WCAG findings):

- [ ] With a braille display: turn on Silence VoiceOver and ask for the status. The Mac's voice says it and the braille display shows it. With beeps mode on, there is no beep for it.
- [ ] Turn VoiceOver off and ask for the status: the words show in a strip at the bottom of the screen for a few seconds. In Settings, Low vision, turn off "Show the words on screen when the Mac's own voice speaks": no strip.
- [ ] Turn VoiceOver off and on at the lock screen, unlock, and set a timer for one minute: when it goes off a banner shows, and a notification says VoiceOver is not taking announcements.
- [ ] With VoiceOver off, scan a page in Scan and Read and press Stop Speaking: the Mac's voice stops at once. The same with Stop the Mac's Own Voice in the Speech menu.
- [ ] Command palette: type "mute" and wait a second. It says how many commands and names the first. Type "zzzz" and press Return: it says there are no matching commands. The same in Switch to a Window.
- [ ] Settings, Presets: Restore default presets asks first. Cancel leaves your presets. Restore says the presets were restored.
- [ ] Scan to Accessible PDF: scan a page, press Done and Save, and press Escape in the save panel. It says the pages are still here, and Pages scanned still says 1. Start Over asks first.
- [ ] Timers and Reminders with two timers: Cancel all asks first.
- [ ] In a call, with voice commands off, choose Leave Meeting: Escape answers Stay. With an update on offer from Check for Updates: Escape answers Later.
- [ ] Do It for Me: ask it to press a button, wait two minutes, then press Return. The button is pressed, and "Pressed" is in What happened.
- [ ] Large-print captions at size 96 with a long phrase: the text stays at 96 and takes more lines. Turn on "Show captions at the top of the screen": the strip moves to the top.
- [ ] Light detector: cover the camera, then point it at a lamp. It says dark, then bright or very bright.
- [ ] Settings, Permissions: for a permission not asked yet, press its Ask button and choose Allow. It says the permission is allowed, and the keyboard stays on the same button.
- [ ] Settings, Command keys: give a command the key that Open the Menu has. It says what Open the Menu has now.
- [ ] With the display set to larger text: Settings and Lessons open inside the screen, can be resized, and every row can be reached by scrolling.
- [ ] Doc Reader in a narrow window: the controls are on two rows with their names in full. Try the two steppers in its Display menu.
- [ ] By eye, in the light appearance: the notes under the settings are easy to read, and nothing is cut off where a note now takes more lines.
- [ ] Translate into German with VoiceOver on: the translation is read as German. With a language that is not downloaded and Wi-Fi off: the problem stays in the window.
- [ ] Doc Reader with a French text on an English Mac: it is read by a French voice.
- [ ] Backup and Diagnostics, Import Settings: after you choose a file it asks before it replaces your settings. Escape cancels, and nothing has changed.

## Staying alive

These are the faults that once left the app stuck, slow, or starting itself again. Each takes a minute or two.

- [ ] Open the app's menu with its shortcut (Right Option + M, or the key you chose) and leave it open for a full minute, moving through the submenus. The app must not say it "had stopped responding", and the menu must stay. Press a shortcut such as What's On while the menu is open: nothing happens and the menu stays (while the menu opened with its key is up, the app's shortcuts are not taken, so a finger that slips onto a neighbouring key opens nothing; the log notes "not taken: the app's menu is open"). Press the menu's own key again: no second menu opens on top. Close the menu with Escape: the shortcuts work again at once.
- [ ] Check for Updates when there is one, or Save a Diagnostics Report: leave the dialog unanswered for a minute. The app stays, and the dialog is still there.
- [ ] Open VoiceOver Lessons, start a lesson, then switch to another app without stopping it and type and navigate there for a while. VoiceOver feels as quick as with the lessons window closed. Back in the lessons window, the lesson still takes its keys.
- [ ] Log out and in again (start at login on): within a few seconds the shortcuts work, even with a wireless headset still connecting.
- [ ] Close the lid for a minute and open it: speech is still in its ear a few seconds later. With Keep Audio Awake on, the first words after waking aren't cut off.
- [ ] Open the window switcher from the command palette: it lists the windows of your other apps, and Return brings one forward. In a Zoom, Teams or FaceTime call, ask "Am I muted?". If either says macOS isn't letting the app read other apps' controls, save a diagnostics report and send it: its line "Other apps' controls can be read" should say yes.
- [ ] Open a very long PDF or Word file in Doc Reader. While it opens, the menu (Right Option + M) still opens at once; after a moment the app says "Still opening", then how many paragraphs it loaded.
- [ ] Start Scan and Read and hold nothing up to the camera. After two minutes it says scanning stopped, and the camera's light goes off. Start it again, lock the screen, unlock: the camera is off and the app says why.
- [ ] Lock the screen (Control Command Q). At the lock screen, turn VoiceOver off and on with Command F5, then unlock. Press a split shortcut. The announcement comes in the Mac's own voice, and the same voice then says that this VoiceOver was started while the screen was locked and to press Command F5 twice. Do that: the next announcement is in VoiceOver's voice again. (A VoiceOver started while the screen is locked takes no AppleScript until it is started again, whatever its setting says: found on 1 December 2026.)
- [ ] Turn on Progress Bar Tones. Arrow down Mail's message list for half a minute: VoiceOver answers as quickly as with VoiceOver Audio Split not running. (With 1.4.2 it did not: the app asked Mail about every change it reported.) Do the same in another app with long lists, such as Finder or Messages. Afterwards the log says once that the app in front is being left alone, and the diagnostics report's lines "Progress and indentation tones" and "Questions to other apps" count notifications by the hundred and questions by the handful. Then start a download in Safari: the rising tones are still heard, at most twenty seconds after the bar appears.
- [ ] Turn on call captions with no call running. After fifteen minutes they say they turned themselves off. In a real call, with captions on, let nobody else speak for more than fifteen minutes (present, or mute everyone): captions stay on until the call has ended.
- [ ] In VoiceOver Utility, under General, turn off "Allow VoiceOver to be controlled with AppleScript". Run two commands that speak, a minute or more apart. The Mac's own voice says both, and after the second it explains that VoiceOver is no longer taking announcements and where the setting is. Turn the setting on again: the next announcement is in VoiceOver's voice. (The explanation comes once, then once a day, three times in all.)
- [ ] Copy a very long text (a whole book) and open the Text Checker. The menu still opens at once while it checks; with more than 200 problems the window lists the first 200 and says how many more there are, and Next Problem steps through all of them.
- [ ] Lock the screen for a few minutes and unlock it. Speech history, the focus frame and custom labels carry on as before. If an app started using the camera or microphone meanwhile, the app says so shortly after you are back.
- [ ] Turn on automatic image descriptions (if your Mac offers them), open Settings and move the VoiceOver cursor through it for a minute, then do the same in the menu. The app stays.
- [ ] After a day of use, Save a Diagnostics Report and read its top: "Slow calls made on the main thread" and "Questions about its own windows answered off the main thread" should say none, and "Started again by its watchdog" and "A lot of processor for a long time" should say never. If either says something else, send the report.

## Performance

- [ ] After a few hours with the split on, "App performance" in the command palette reports a small processor share, ideally under 5 percent. Include the number in your feedback.

If something fails, choose **Save a diagnostics report** in the command palette and attach the file. It contains the app's recent log and settings, never your API key or files.
