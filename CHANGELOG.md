# Changelog

## Next

## 1.4, build 202611301051, 30 November 2026

Out on 30 November 2026 as the GitHub release v1.4, which is what the website's download and Check for Updates offer, and, as build 202611301036, uploaded to the App Store for review. It is everything that was to be 1.3 (which went to TestFlight on 23 November and no further) together with the fixes found on 30 November.

- **Fixed: the app going dead after a day or two, often noticed on opening the lid.** Found on a Mac where it had happened: the app was still there, but its menu and every shortcut were dead. Keep Audio Awake kept a headset awake by looping a silent recording through an audio player, and after a day or so that player's audio thread got stuck copying at full speed. It used a whole processor core, kept the Mac from sleeping (the battery went from full to 56% overnight) and held a lock that the rest of the app's sound, and then its main thread, waited on for good. Keep Audio Awake now sends silence straight to the output device, with no player and nothing that can loop.
- **Fixed: VoiceOver feeling slow while the app is running.** Every key pressed on the Mac passes through the app's shortcut listener before VoiceOver or any app gets it. The listener was on the app's main thread, so each key waited for whatever the app was doing at that moment. It now has a thread of its own. Measured: a key passes in about 0.3 thousandths of a second, the same whether the main thread is free or held up for three seconds. A lesson, practice or the typing trainer is asked about a key for a quarter of a second at most; after that the key goes on to the app in front.
- **Fixed: the app seeming not to have started after logging in or waking.** When the Mac's sound devices change (logging in, opening the lid, a headset waking), the app read them on its main thread, and a device that is slow to answer held up the menu and the shortcuts for as long as it took. They are read on a thread of their own now.
- **A watchdog.** If the app stops answering for 45 seconds, or one of its audio threads runs flat out for five minutes, it starts a fresh copy of itself, and the new copy says "VoiceOver Audio Split had stopped responding, so it has started itself again." Not more than once in ten minutes.
- **Less work in the background.** The question the app asks VoiceOver three times a second, for speech history, is prepared once and kept; it used to be made afresh each time, which took a hundred times as long and wrote eighteen lines a second into the Mac's system log. The check for a camera in use keeps one search for cameras instead of making a new one every second.
- **Progress bar tones, like NVDA's.** A short tone rises from low to high as a progress bar in the front app fills. Off until you turn it on in Settings, under Everyday tools, or in the Everyday Tools menu.
- **Indentation tones, for reading code.** When the text cursor moves to a line that is indented differently, a tone plays, a quarter tone higher for each space. "Say This Line's Indentation" says it in words. Works best in Xcode and other native editors.
- **Watch a window.** For a window VoiceOver can't read (an installer, a game, a remote desktop): the app looks at it every four seconds, recognizes its text on your Mac and says the lines that are new. Stops with the same command, when the window goes away, or after fifteen minutes.
- **What's next.** Says the event that's on now and the next one on your calendar; using the command again opens its Zoom, Teams, Google Meet, Webex or FaceTime link. Only https links to those services are opened. Needs calendar access, asked the first time.
- **Siri and Shortcuts.** Fourteen commands are actions for Siri, the Shortcuts app and Spotlight: "Hey Siri, speech left with VoiceOver Audio Split" works without the app listening to the microphone.
- Each has voice commands in all four languages: "watch this window", "what's next", "join my meeting", "progress bar tones", "indentation tones", "say the indentation".

## 1.2, build 202611212125, 22 November 2026

**New in this build of 1.2:** Screen OCR, for reading and clicking text in apps built without accessibility. Fixed: the app ending on its own a day after starting at login, and sound setup freezing the keyboard shortcuts while a wireless headset is asleep. The app now says so when the menu bar has no room for its icon. Plus the fixes from three code audits, listed below.

- **Fixed, the rest of the third audit's list** (what was noted then and left for later):
  - **The split can no longer freeze the keyboard shortcuts.** Building the split's audio can block for most of a minute while the output device is asleep (measured: a wireless headset with the Mac locked), and it was built on the main thread, which also carries the shortcuts. It is now built, rebuilt and taken apart on its own thread, one job at a time; quitting waits a moment for sound to return to normal and no longer. The same goes for the tones made as they play (light detector, audio mouse, object finder, listening test), the microphone check, the voice command microphone and call captions. The microphone check's tone now sounds once the microphone is really listening.
  - **Stereo goes where the device plays it.** The ears were always sent to an output's first two channels. An audio interface set to another pair in Audio MIDI Setup (outputs 3 and 4, say) now gets the split on that pair, for the main output and the speech device.
  - **Voice commands during a call on loudspeakers.** With a call playing through speakers, the microphone hears the other people too, so one of them could say "Audio Split, unmute me". While a call app has sound running (or a web browser is using the microphone) and the output isn't headphones, commands that reveal you or act for you aren't taken by voice alone: unmuting, camera on, recording, leaving, switching the output, the clipboard history and "find…"; a spoken "yes" isn't taken either. Pressing the Listen for a Voice Command key first still works, since only the person at the Mac can press it, and so do headphones. Muting, camera off, stop recording and questions stay available. It can be switched off in Settings, under Voice command, and a settings file can't switch it off.
  - **Reminders are said once.** A due reminder was spoken by the app and then again by VoiceOver reading the notification banner. While VoiceOver is on, the notification is now filed in Notification Center quietly, with no banner; with VoiceOver off it shows on screen as before. (Filed quietly as Apple documents it; not yet heard on a Mac with notifications allowed.)
  - **"Keep this sound setting?" doesn't take the keyboard.** Asked after a change made with a key or by voice in another app, its window took the keyboard, so whatever was being typed, Return included, went to it and could keep or undo the change by accident. It now only shows itself, and the shortcut key with Return keeps the change and with Escape goes back, from wherever you are. Asked from the app's own windows, it works as before.
  - **Secret clipboard text.** What a password manager marks as secret is said by "say the clipboard" only when asked twice within ten seconds, and isn't loaded into the reader, translation, Braille or the text checks at all.
  - **Screen recordings leave the microphone out unless you turn it on,** and each recording says as it starts whether your microphone is included. (It used to be on until turned off.)
  - **Updates:** the installer's version is read straight from the downloaded file (checked byte for byte against the system's own tool) rather than by running another program, and an installer whose version can't be read is no longer installed on the strength of its signature alone; the download page opens instead.
  - **The internet:** the app's requests keep no cookies and no cache on disk, and every answer has a size limit, so a server that sends far too much can't fill the Mac's memory.
  - **"1 minute", not "1 minutes".** Eighty counted phrases now have wording for one and for several in English, Spanish, French and German (French counts none as one).
  - **Also:** Text Compare numbers sentences the way the text checker does, so "Dr. Lee" or "e.g." no longer pushes every later change a sentence too far, and blank lines aren't counted. Leaving a Zoom meeting no longer says "Left the meeting" when Zoom's question couldn't be answered. Watching a meeting's chat reads one row every two seconds instead of thirty when nothing new has been said. The build's download of XcodeGen is checked against a checksum.

- **Fixed, from a third code audit** (five reviews: audio that can throw or stall, days of uptime, keys and clicks, security, and the logic of the big features):
  - **Screen OCR's arrow keys work.** macOS marks every arrow, Home and End key with the Fn flag, and the first version treated Fn as a modifier, so those keys went to the app underneath and only Return did anything. Also: a click is checked first (the window still there, the same size, nothing in front of the text; it follows a window that moved) instead of pressing whatever is at that spot now; the keys go back to the app after a click; C is found by the letter it types, on any keyboard layout; Caps Lock switched on no longer leaves the mode stuck; the mode ends by itself after two minutes without a key, on sleep and on locking the screen; "Clicked" is no longer said when the permission to click is missing; and a capture that never comes back can't block the next one. The picture is now exactly the window's frame (no shadow, not cut off at the screen's edge, no pointer over the text).
  - **Sounds no longer freeze the keyboard shortcuts.** Starting a sound on a wireless headset that has gone to sleep can take most of a minute (measured on the Mac this is built on), and tones were started on the main thread, which also carries the shortcuts. Tones and Keep Audio Awake now run on their own threads, and a tone that would arrive late is dropped. Keep Audio Awake comes back after the output changes (it used to stay off until the app was restarted).
  - **Audio listeners are really removed.** Removing one of Apple's block listeners from Swift silently does nothing, so every rebuild of the split left its device listeners behind, still firing, for as long as the app ran; after AirPods had switched to call mode once, the stale ones forced needless rebuilds (dropouts). They are now removed for real, with a test that proves it.
  - **The split recovers by itself.** A setup that failed (a device still reconnecting after waking) is tried again 3 and 15 seconds later instead of waiting for something else to change, and after waking, if no sound is passing through, the audio is built again. One sample that isn't a number, from any app, can no longer turn all sound (VoiceOver included) into a pop and silence when the hearing profile or an app's bass and treble are on.
  - **VoiceOver or a browser that has stopped answering holds things up for 10 seconds, not 2 minutes,** and is then left alone for 20 seconds, so announcements fall back to the Mac's own voice instead of queueing.
  - **Voice commands:** "mute me", "unmute me", "camera on", "camera off", "raise my hand", "lower my hand" and "stop recording" now go to that state. They used to press the button whatever the state, so "mute me" while muted unmuted you and "camera off" while off turned the camera on. "Toggle mute", "toggle video" and "toggle hand" still just press it. A spoken yes or no counts only once you've paused, as a short answer on its own, so the app can't take "say yes" from its own question. Always-on listening comes back by itself when the microphone returns (after waking, or opening the lid).
  - **Timers and reminders:** "at noon" said in the afternoon was set for midnight, and "tomorrow at 12" for the midnight that starts the day; "cancel the 10 minute timer" and "how long is left on my timer" started a new timer; "1.5 hours", "seventy five minutes", "treinta y cinco minutos" and "one hundred twenty minutes" were all heard as 5 or 20. Reminders that came due while the Mac slept are said 12 seconds after waking, not at once, so headphones and VoiceOver are back to say them. The talking clock stays on the quarter hours after sleep.
  - **Do It for Me:** a press you declined, or didn't answer, could still fire the next time you pressed Return in its window; an offer now lasts a minute, is withdrawn when you change the request, say no or reopen the window, and the control is read again before pressing, so a page can't swap it after its name was read out. The real name is said before the AI's words. Long pages no longer come back as "no controls found".
  - **Reading:** the label reader treated "250 mg tablets" as a repeat of a partial "50 mg tablets" and never said the real dose. Braille dropped the capital sign after a number ("A4B" read as A42) and capitals after a hyphen. The Doc Reader opened web pages with WebKit, which fetched their pictures and styles from the internet; it now reads the page's own text only, in any text encoding. The text checker counts Windows line endings and one word or line correctly, and doesn't flag the space French puts before ; : ! and ?. Scan and Read says "hold the page further away" instead of "move it left and move it right".
  - **Meetings:** the first message in a chat that was empty when watching began was never read. Call captions follow a change of output device mid-call.
  - **Lessons:** the two Safari tab tasks could never be finished (the script that counts tabs had never compiled; every script the app sends is now compiled in a test). After a real task in another app, the lesson waits for you to come back and press Return instead of moving on without you. Practice-area tasks no longer say "Done!" straight away on a second run. Skipped questions count in the score. A lesson file with a huge number no longer ends the app. The listening test ignores a Return before the tone starts, and stops, saving nothing, if the headphones change mid-test (it used to finish in silence and switch on a profile that boosted everything).
  - **The camera finder** understands "where's my phone", "busca mi teléfono", "où est mon téléphone" and "wo ist meine Brille" (it used to look for those words as written text).
  - **Privacy and safety:** a settings file can't switch on what records, keeps or sends things, or switch off a protection; presets and app rules in a file stay within the ranges Settings allows. Logs and the diagnostics report no longer carry device names, preset names, script names or which app a preset switched for. The microphone permission text and PRIVACY.md now say that a screen recording can include your voice, and that a place marker on a web page keeps that page's address on your Mac. The updater only accepts this project's own downloads on GitHub and refuses an installer that isn't newer than the installed app; an update offered unasked no longer takes a stray Return as "Download and Install". The installer's clean-up of the old script version runs as you, not as root.
  - Also: reading what was copied moved off the main thread (copying a large spreadsheet range could freeze typing with "say what you copy" on); accessibility questions to a busy app give up after one second everywhere, not six; the shortcut listener is switched back on if macOS turns it off; Research It uses Wikipedia in the app's language.
- **The app says so when the menu bar has no room for its icon.** MacBook Pros with a notch hide the status items that don't fit, silently, and at login, with every menu bar app starting at once, the headphones icon is often one of them, so the app seemed not to have started. Ten seconds after starting, and whenever the screens change, the app checks whether its icon is really on screen; if not, it says the app is running and which key opens its menu (Open the Menu, Right Option M by default). The diagnostics report notes it too.
- **Fixed: the app ending on its own, a day after starting at login.** A sound played after the headset had gone to sleep or the Mac had woken (a sensor alert, in both crash reports) could end the app with an audio error, so it looked as if it hadn't started at login. Sounds now reconnect to the output first, and an audio error is logged and retried once instead of being fatal. Keep Audio Awake has the same protection.
- **Screen OCR, like NVDA's screen OCR and JAWS's Convenient OCR.** For apps built without accessibility, shared screens in meetings, remote desktops, games and text in videos. Everyday Tools, Screen OCR: Front Window (or Whole Screen) takes a picture, recognizes the text on your Mac, and then the Up and Down Arrows move by line, Left and Right by word, Return clicks the text under the cursor in the app (Shift-Return right-clicks), Home and End go to the first and last line, C copies all the text and Escape leaves. VoiceOver's own keys and Command shortcuts pass through untouched, and any other key leaves. The Screen OCR window lists every line with a Click button, Copy All and Speak All. Voice: "Audio Split, screen OCR" or "OCR the whole screen". No key by default: choose one in Settings, Keys.
- **Fixed, from a second code audit:**
  - Closing a window now really stops what it was doing: the camera after Scan and Read, Scan to PDF or Find an Object; the listening test; the permissions check in Settings. (Windows are kept for reuse, and their views weren't told they had closed.) Reopened windows start fresh: the command palette empty, the window list reloaded.
  - Command W closes and Command M minimizes any of the app's windows.
  - Saved presets, reminders, labels, place markers, call apps and your own commands survive a new version adding a field; one unreadable entry no longer throws the rest away. Students and lesson reports that can't be read are kept aside instead of written over.
  - Numbers in an imported settings file are kept within the ranges Settings allows, so a file can't make other sounds louder during speech or silence the Mac.
  - The resource monitor's digits now wait until the summary has been spoken, VoiceOver's own keys pass through during the wait, and it can no longer take the keys away from a lesson that started meanwhile. Sizes are said in words ("23.9 gigabytes"). The window's Refresh can't get stuck after closing it mid-refresh.
  - Privacy: the address of the website in front is no longer written to the log when a website preset switches. The diagnostics report leaves out your hearing profile, sites, apps, labels, markers and scripts. The Do It for Me text and PRIVACY.md now say that the text shown in the window is sent along with the control names.
  - In Do It for Me, Return in the request field confirms a pending press instead of asking again.
  - The assistant says "Thinking" when asked, and replies are labelled "Assistant", not "Claude", since the AI on your Mac may have answered.
  - Test Announcement speaks its result with the Mac's own voice when VoiceOver's connection isn't working, which is exactly when you can't hear it otherwise.
  - The listening test says which ear and tone is next. Several devices connecting at once are announced in one sentence. Removing an app rule, preset, site, label or marker says "Removed".
  - Check for Updates tells a busy GitHub, a missing download page and a full disk apart from a lost connection.
  - Undoing a hand-chosen preset also restores which side speech goes back to; a cancelled automatic image description can be described later; restarting VoiceOver twice at once is ignored; the network state is read safely; the translation check in CI now catches placeholders in the wrong order.

## 1.2, 3 November 2026

- **AI on your Mac:** image and video descriptions, the assistant, Do It for Me and the money identifier can use Apple's on-device model (macOS 27 with Apple Intelligence): no API key, no cost, and nothing leaves your Mac. Choose in Settings, under Assistant and image descriptions; Claude with your own key is still there for longer answers.
- **Describe images automatically:** when the VoiceOver cursor rests on a picture for a second, the AI on this Mac describes it, with no key to press. Great for going through photos. Turn it on in Settings, the Assistant menu, or say "Audio Split, describe images automatically".
- **Record the screen:** one command starts and stops a recording of the screen, with the Mac's sound and VoiceOver, and your microphone if you like, saved in Movies, VoiceOver Audio Split Recordings (macOS 15 or later). Give it a key in Settings, under Command keys, or say "Audio Split, start recording".
- **"Audio Split, can you see me?"** runs the camera framing check by voice: whether your face is centered, at a good distance and well lit.
- **Resource monitor,** like NVDA's Resource Monitor add-on: one command speaks how busy the processor is, memory used and free, space on the startup disk, the battery and how long the Mac has been on. Press 1 to 7 right after it for one part in full: processor (busiest core, whether the Mac is running hot), memory (pressure and swap), every disk, battery health, macOS version and Mac model, network and address, and the apps using the processor most. Each part is a voice command too ("Audio Split, memory", "what's using the processor"), and a window in Everyday Tools shows them all; Return refreshes it, and it only updates by itself if you turn that on, so VoiceOver isn't interrupted. Give the command a key in Settings, under Command keys.
- **Fixed, from a code audit:**
  - The hearing profile did nothing unless the split or another sound feature was already on.
  - "Keep this sound setting?" after a preset chosen by hand put back the layout and the other settings but not the split or the balance; and its window was never freed.
  - Spoken yes-or-no questions (restart VoiceOver, switch output, leave the meeting, Do It for Me's press) often heard nothing, because the app's own question was still being discounted when the answer came. A microphone change during a question is handled too.
  - "Audio Split, find a window" opened Do It for Me instead of the window switcher.
  - Do It for Me no longer sends what's typed in text fields (only their labels), always says which control it is about to press, using the app's own name for it, and can't crash on an odd answer from the AI.
  - A picture taken for the AI on this Mac is never sent to Anthropic with a later follow-up unless sending pictures is allowed in Settings.
  - Describing images automatically now cancels when the cursor moves on, and can't describe one picture under another's name.
  - Pressing the recording key again while the movie was being saved reported a good recording as failed; it now says it is still saving. Quitting while recording finishes the movie first.
  - The listening test restarted within nine seconds skipped a tone.
  - Timers between whole minutes were rounded ("a minute and a half" became 2 minutes). Reminders follow a time-zone change without a relaunch.
  - Practice's closing score counted the unanswered task. The Braille window no longer picks up a password manager's copy, translates off the main thread so typing stays smooth, and says when a file had to be uncontracted.
  - In lessons, Command-Tab, Command-Q, Command-W, Command-H and Command-M always work during practice, so you can leave.
  - The setup guide said the AI features need an Anthropic key; they don't on macOS 27. "List Timers and Reminders" and "Cancel the Last Reminder" are in the menu.
  - CI now fails if a new string is missing from the translation catalog, and the system audio permission text is checked and translated again.
## 1.1, 28 October 2026

- **Fixed: the app closed as soon as it opened on some Macs with voice commands on** (seen on a MacBook Air with macOS 27). Connecting to the microphone could fail with an error the app didn't catch. Now, if the microphone can't be used, voice commands stay off and say why, and the rest of the app works. The microphone check is protected the same way.
- **Keep this sound setting?** After a change that could stop you hearing your Mac (the output device, one-ear mode, ear balance, the volume limit, the hearing profile, the layout, call audio, ducking, the speech device, or a preset chosen by hand), a window asks whether to keep it. Return keeps it; Escape, closing the window, or doing nothing for 60 seconds puts everything back. "Audio Split, keep it" and "Audio Split, go back" work too. Everyday keys and automatic presets don't ask. Turn it off in Settings, under Where sounds go.
- **Clearer permissions:** for camera, microphone, speech recognition and controlling VoiceOver, the buttons in Settings and the setup guide now ask your Mac directly, because macOS only lists an app on those pages after it has asked. The setup guide explains step by step where VoiceOver Utility's AppleScript checkbox is, and its test says exactly what's missing.
- **Six new lessons** in a fifth level, Everyday apps 2: Messages, Calendar, managing files in Finder, Zoom and Teams, braille displays, and VoiceOver Utility. The course now has 30 lessons.
- **Lessons by trainers:** write a lesson as a `.voalesson` file and import it (docs/CUSTOM-LESSONS.md).
- **Students:** keep progress for several learners on one Mac, and export each one's session reports as text or CSV.
- **Call captions:** see what the other people in a Zoom, Teams or FaceTime call say, in large print, recognized on your Mac. "Read the Last Caption" speaks the newest one, and the transcript can be copied.
- **Meeting helpers:** Am I Muted, Mute or Unmute, Camera On or Off, Raise or Lower Hand, Who's Talking, Read the Chat, new chat messages read as they arrive, and Leave the Meeting (which always asks first), for Zoom, Teams and FaceTime, without leaving where you are.
- **Hearing profile:** boost the frequencies you hear less well, for each ear, from an audiogram or a quick listening test.
- **Contracted braille:** braille files can now be contracted (grade 2) Unified English Braille, using liblouis.
- **Timers and reminders:** "Audio Split, set a timer for 10 minutes", "remind me at 3 pm to call the doctor". They survive a restart.
- **Clipboard history:** the last 20 things you copied, to hear and copy again (off until you turn it on).
- **Window switcher:** every open window by name, filtered as you type.
- **Object finder:** look for a person, a pet, a cup, a door or a word with the camera, with left, ahead and right guidance.
- **Accessible PDFs:** scan pages, or a picture or PDF file, into a PDF with real text, headings, a title and a language.
## 1.0.2, 25 October 2026

- **Safer updates:** Check for Updates now installs an update only if it's signed with Full Circle AT's Developer ID and notarized by Apple, as well as matching its checksum.
- **Feedback by email:** Settings, About has "Email a problem or an idea", so no GitHub account is needed. Reporting on GitHub is still there for people who have an account.
- **Clearer permission messages:** the microphone and speech recognition prompts now describe the "Audio Split" voice commands, and say that only "find" requests are sent, to Anthropic.

## 1.0.1, 24 October 2026

- **Check for updates:** the app looks on GitHub once a day for a newer version, or when you choose Check for Updates in the menu, the command palette, Settings, or say "Audio Split, check for updates". It asks before downloading, checks the download, then opens Apple's Installer. Copies from TestFlight or the App Store update there instead.
- Coming from 1.0: install this version by hand once, from the download below. After that, updates come from Check for Updates.
- Installers built in folders that macOS adds Finder information to (such as Documents) now sign correctly.

## 1.0, 24 October 2026 (first GitHub release)

- **Audit fixes:**
  - Voice commands ignore the app's and VoiceOver's own speech, so reading "VoiceOver Audio Split" or the help no longer sets off a command.
  - "Launch VoiceOver training" needs a word like launch or open, and doesn't restart an open lesson.
  - One-word commands such as "time" or "help" work only on their own.
  - A press asked for by voice is confirmed by a spoken yes, which must come after the question.
  - Lessons work with Caps Lock switched on, and Caps Lock counts as VO only while it's held.
  - Escape and letters reach VoiceOver's rotor and menus during lessons; Escape twice stops a lesson.
  - Keys pressed before a step has been said no longer count as answers.
  - Quick-check scores and reports no longer count retries or repeated questions as right first time.
  - The one-minute challenge and the typing speed test end on time.
  - Practice works with Caps Lock as the VO key and only takes keys while its window is in front.
  - Automatic presets keep working after a restart, after restoring defaults, and after choosing a preset by hand.
  - Copy and paste work in text fields.
  - The talking clock no longer repeats non-stop in the hour the clocks go back.
  - The document check handles table of contents headings, empty lines between tables, tables in tables, and password-protected PDFs.
  - Braille files include more symbols and say how many characters were left out.
  - A mono main device no longer silences one side of a separate speech device; failed audio setups don't retry in a loop.
  - Smaller fixes to the camera readers, Doc Reader, downloads, podcasts, diagnostics, the tutorial and the installer.

- **Keep audio awake,** so the first words VoiceOver says aren't cut off by sleeping headphones.
- **Restart VoiceOver** with one key (Right Option + K).
- **Compare text** to hear every change between two versions (Right Option + E).
- **Text Checker** steps through each formatting problem with its sentence (Right Option + T).
- **Presets for websites** in Safari and Chrome.
- **Find a VoiceOver command** (Right Option + V), and **report a bug to Apple** (Right Option + Comma).
- Keys you choose are no longer replaced when a new command uses the same default key.
- **Spoken events:** downloads finished, devices connected and disconnected, network lost and back, low battery and charging, and screen locked. Also a **talking clock**.
- **Read the front window's text** (Right Option + Z), for shared screens and apps without accessibility.
- **Describe what's happening in a video** (Right Option + Left Bracket).
- **Microphone check** (Right Option + Semicolon) and **open the latest download** (Right Option + Period).
- **Color identifier** (Right Option + Right Bracket) and **light detector** (Right Option + Backslash).
- Save scanned or Doc Reader text as a text or Word file.
- **Command palette** (Right Option + Return), **input help** (Right Option + Grave Accent) and a spoken **tutorial**.
- **Your commands:** AppleScripts and Shortcuts on keys. **Export and import settings.**
- **Beeps** while VoiceOver is silenced, **say what you copy**, the **audio mouse**, and **on-device translation** (Right Option + Apostrophe, macOS 15).
- Camera tools prefer a nearby **iPhone** (Continuity Camera).
- **Diagnostics report**, **app performance**, and a testing checklist for VoiceOver testers.
- Any command can be set to "No key"; some new commands have no key by default.
- **Camera and microphone alerts:** hear when another app turns the camera on or off, or starts or stops using the microphone, and which app it is.
- **Sound for each app:** a position anywhere between your ears, and bass and treble.
- **Custom labels** for unlabeled controls, and **place markers** to jump back to a spot on a web page.
- **Do it for me:** ask for a control by name and the VoiceOver cursor goes there; pressing always asks first.
- **Document accessibility check** for Word documents and PDFs, and **save as braille** (.brf, uncontracted UEB).
- **Barcode and QR code reader**, **medicine label reader** and **money identifier**.
- **VoiceOver practice:** learn and quiz modes for VoiceOver's keys.
- **Typing trainer:** talking lessons from the home row up, finger hints, words per minute and accuracy, best scores, and a one-minute speed test. A soft click for each right key (or a soft tone, or no sound), and a gentle low sound for a wrong one.
- **In Spanish, French and German:** the app follows your Mac's language. Translations are new; corrections from native speakers are welcome.

- **Voice commands with the wake word "Audio Split":** rescue (turn on or restart VoiceOver, where am I, stop talking), hands-free camera readers, sound control, quick questions, learning, presets by name, and "find…" for Do It for Me. Risky commands ask for a yes or no. A push-to-talk command listens for one command without the wake word or an always-on microphone.
- **"Launch VoiceOver training":** an optional voice command that opens the lessons from anywhere, recognized on the Mac through the built-in microphone.
- **A spoken welcome** to the lessons: choose on your own (1) or with a trainer (2), then Return starts your next lesson.
- **VoiceOver Lessons, on your own or with a trainer:**
  - **On your own:** fuller explanations, step numbers, exact feedback on wrong keys, hints that build up, praise that names the keys, recaps, and advice on what to do next.
  - **With a trainer:** short prompts, hints on request, trainer notes for every lesson, and a session report that can be copied.
  - **Both modes:** every lesson states its goals, ends its quick check with one more round on anything missed, and lets you go back (B), get a hint (H) or skip (S). Lessons speak through VoiceOver's announcement queue, so they also appear on braille displays and don't cut VoiceOver off.
- **VoiceOver Lessons:** a 24-lesson course in four levels for learning VoiceOver from the beginning, through Finder, Safari, dialogs, Spotlight, Mail, customizing VoiceOver, what VoiceOver's descriptions mean, TextEdit, Pages, Numbers, Keynote, System Settings, and Safari tabs, bookmarks, Reading List and history. It adds multiple-choice questions, daily spaced practice and a one-minute challenge. It has explanations, real practice in a practice area and on a practice web page, real tasks it notices you doing in any app, step-by-step hints after two misses, quick checks, remembered mistakes with Practice What I Missed, a glossary, links to more help, and saved progress. VoiceOver Lessons and VoiceOver Practice go by the letter typed, so French (AZERTY) and German (QWERTZ) keyboards work. The setup guide points new VoiceOver users to it.
- **Fixes from a full code audit:**
  - Sound: AirPods in a call (and other one-channel devices) no longer lose one ear; silencing VoiceOver no longer silences calls set to go with speech; connecting a device rebuilds the sound once instead of several times; a split that can't start now says so; choosing speakers yourself is no longer undone.
  - Keys: held shortcut keys no longer leak repeats to VoiceOver; closing VoiceOver practice or the typing trainer always gives the keys back; practice can't score twice, and the trainer only takes keys while its window is in front.
  - Camera: tools can't leave the camera on when stopped quickly, can't start twice while macOS asks for permission, and say so if the camera sends no picture.
  - Reading and documents: the medicine label reader no longer skips dosing lines; the document check reads PDF tags and language properly, finds headings in non-English Word documents, and no longer reports empty table cells, page breaks or decorative pictures; large or damaged Word files can't crash it.
  - Other: pictures sent for descriptions are sized to fit, plain-http radio streams and podcast feeds play, playback failures are announced, "Say what you copy" never reads passwords copied from a password manager, Firefox downloads are announced when they finish, "C++" searches work, and Do It for Me always acts on the app you came from and can't press twice.
- **Permissions in Settings:** see what the app is allowed to do, and open the right page of System Settings for each permission.
- **An easier menu:** the split stays at the top, and everything else is grouped in submenus: Sound and Devices, Presets, Speech, Reading and Text, Camera, Assistant and Research, VoiceOver Help, Learning and Everyday Tools.
- **Installer package for the app:** `./build.sh` now builds an installer that puts the app in the Applications folder and removes the older script version, whose shortcuts clashed. The older script version is retired and its source removed.

## 1.0 (beta), October 2026

First public beta.

- **Audio split:** VoiceOver in one ear and other sounds in the other. Layouts with speech or other sounds in both ears, stereo other sounds, VoiceOver on a separate device such as AirPods, lowering other sounds while VoiceOver speaks, and call apps kept in both ears or with VoiceOver.
- **Sound control:** quiet everything but VoiceOver, volume, mute and ear for each app, what's playing, output device switching, muting all microphones, and presets that switch automatically for each app.
- **Hearing and clarity:** a speech clarity boost, leveling for loud media, a volume limit, one-ear mode and ear balance.
- **Inspired by JAWS and NVDA:** speech on demand (silence VoiceOver, then Read Item), speech history, say clipboard, camera framing check, Text Analyzer, Research It, system status, layer key, and customizable keys.
- **Optional AI:** describe the image under the VoiceOver cursor, and an assistant for Mac and VoiceOver questions, using Claude with your own Anthropic API key.
- **Reading and low vision, inspired by SuperNova:** Doc Reader, Scan and Read, large-print captions and a focus frame.
- **Audio hub:** internet radio, podcasts, LibriVox audiobooks and news headlines.
- A setup guide, spoken confirmations and tones, and every command available from the keyboard and the menu.
