# VoiceOver Audio Split

[![CI](https://github.com/amenathomas1997/voiceover-audio-split/actions/workflows/ci.yml/badge.svg)](https://github.com/amenathomas1997/voiceover-audio-split/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

**JAWS-style audio splitting, and much more, for VoiceOver on the Mac.** VoiceOver's speech plays in one ear and everything else plays in the other. The app also brings over favorite features from JAWS, NVDA and SuperNova. Everything works from the keyboard.

- **Audio split:** speech in one ear and other sounds in the other, with layouts, a volume balance, call handling and speech on a separate device.
- **Sound control:** quiet everything but VoiceOver, set the volume of individual apps, switch output devices, mute the microphone, and use presets that switch automatically for each app.
- **Hearing and clarity:** a speech clarity boost, leveling for loud media, a volume limit, one-ear mode and ear balance.
- **Speech tools:** speech on demand, speech history, captions, say clipboard, and system status.
- **Reading and low vision:** a large-print Doc Reader, camera text reading (Scan and Read), captions and a focus frame.
- **Everyday tools:** barcode, QR code, medicine label and money readers, a color identifier and light detector, a document accessibility check, braille files, camera and microphone alerts, a resource monitor like NVDA's (processor, memory, disk space, battery, uptime, network, busiest apps), and Screen OCR for apps without accessibility.
- **Working with apps:** custom labels for unlabeled controls, place markers on web pages, and Do It for Me.
- **Learning:** VoiceOver Lessons, a 30-lesson course for learning VoiceOver from the beginning, up to Pages, Numbers, Keynote, Safari bookmarks, Messages, Calendar, Finder, Zoom and Teams, braille displays and VoiceOver Utility; trainers can add their own lessons and keep progress for several students; a tutorial for this app's keys; input help; VoiceOver practice; and a talking typing trainer.
- **Fixes for problems AppleVis users report:**
- **Keep audio awake** (in Settings or the menu) plays silence, so headphones and Bluetooth devices like AirPods don't sleep between phrases and cut off VoiceOver's first words.
- **Presets for websites** (in Settings) switch to a preset on a site in Safari or Chrome, which VoiceOver's own activities don't do. While a browser is in front and website presets exist, the app checks the current address every two seconds. The first time, macOS asks to let the app see which site is open.
- **Keys you choose always win.** If a later version adds a command whose default key you already use, the new command waits for you to give it a key.

**Spoken events and clock** (Settings): the app says when a download finishes, when headphones or speakers connect or disconnect, when the network drops or comes back, when the battery is low or charging starts or stops, and, optionally, when the screen locks. A talking clock chimes and says the time every hour, half hour or quarter hour. Scan and Read and the Doc Reader can save text as a text or Word file.

**Find, learn and extend:**
- The **command palette** finds every command, preset and user command by typing. Commands without a key, such as Tutorial, Audio Mouse, Export Settings or App Performance, live there and in the menu, and you can give any of them a key in Settings > Command keys, or choose "No key".
- **Input help** and a spoken **tutorial** (in the menu) teach the keys by practice.
- **Your commands** (Settings): put AppleScripts in the app's scripts folder (Settings > Open Scripts Folder; `~/Library/Application Scripts/com.fullcircleat.VoiceOverAudioSplit`), or name any Shortcut from the Shortcuts app, and give them keys. A script that returns text has it spoken.
- **Export and import settings** (Settings > Backup and diagnostics, or the menu) moves keys, presets, app and website rules and everything else to another Mac in one `.voasettings` file. Consent settings, such as allowing image uploads, stay on each Mac. A file can't switch on anything that records, keeps or sends what's on your Mac (clipboard history, announcing what you copy, reading meeting chat, describing images, the microphone in recordings, the AI in the cloud), or switch off a protection (update checks, the volume limit, "Keep this sound setting?", the voice command guard for calls on speakers): those are left as they are, the app says how many, and you choose them yourself in Settings.

**More tools:** **beeps** while VoiceOver is silenced; **say what you copy**; the **audio mouse**, a tone that follows the pointer, higher at the top of the screen, and left and right in your ears; on-device **translation** of the clipboard or the item under the VoiceOver cursor; and the camera tools prefer a nearby **iPhone** through Continuity Camera.

**Assistive tools** (in the menu and the command palette; give any of them a key in Settings > Command keys):
- **Camera and microphone alerts:** the app says when another app turns the camera on or off, and names each app that starts or stops using the microphone, since you can't see the green or orange light. "Camera and Microphone in Use" says what's on now.
- **Sound for each app:** besides its own volume and ear, an app can sit anywhere between your ears (Settings > Apps, "A position you choose") and have its own bass and treble.
- **Custom labels:** put the VoiceOver cursor on an unlabeled button, choose "Label Item Under VoiceOver Cursor", and type a name. The name is spoken whenever VoiceOver lands on it again.
- **Place markers:** save a spot on a web page, or in an app, with "Add a Place Marker", and come back to it with "Next Place Marker", like JAWS PlaceMarkers.
- **Do it for me:** type what you want, such as "the search field" or "press Play", and the AI on your Mac (or Claude, with your own API key) finds the control in the front window and moves the VoiceOver cursor there. It only presses something after you confirm, and never chooses to press anything that sends, buys, posts or deletes.
- **Document accessibility check:** checks a Word document or PDF for a missing title, missing or skipped headings, pictures without descriptions, tables without header rows, blank lines used for spacing, unclear links, and for PDFs, scanned pages without text, missing tags or language. Each problem comes with how to fix it.
- **Save as braille:** turns text into Unified English Braille, contracted (grade 2) or uncontracted (grade 1), and saves a paged `.brf` file for embossers and notetakers.
- **Barcode and QR code reader:** reads QR codes (links, Wi-Fi details, phone numbers, text) and copies them, and looks up product barcodes in Open Food Facts.
- **Medicine label reader:** reads the largest text first, usually the medicine's name, then the rest, and keeps reading new text as you turn the bottle. Everything it read is copied when you stop.
- **Identify money:** names the banknotes or coins in a camera picture with the AI on your Mac, and says so when it isn't sure. Or with Claude: that needs your own API key and image descriptions allowed.
- **VoiceOver Lessons:** a course for someone new to VoiceOver, in 30 lessons and five levels. Trainers can write their own lessons as `.voalesson` files ([format](docs/CUSTOM-LESSONS.md)), keep progress for several students on one Mac, and export a student's session reports as text or CSV for a counselor.
  - **Basics:** 1. the VO keys and turning VoiceOver on; 2. moving around and pressing things; 3. reading text; 4. menus, the Dock and switching apps; 5. the rotor and item chooser; 6. web pages; 7. Quick Nav; 8. typing and editing text; 9. getting help and staying in control.
  - **Everyday apps:** 10. Finder and files; 11. Safari and websites; 12. dialogs, forms and the keyboard; 13. opening apps and handling windows; 14. Mail; 15. making VoiceOver your own.
  - **Going further:** 16. understanding what VoiceOver says (dimmed, selected, collapsed, rows, hints); 17. writing and saving in TextEdit; 18. Pages; 19. Numbers (cells, formulas, rows and columns); 20. Keynote (slides and playing a slideshow); 21. System Settings; 22. a web errand in Safari; 23. Safari in depth: tabs, adding, organizing and removing bookmarks, the Reading List, history, downloads and private windows.
  - **Everyday apps 2:** 24. Messages; 25. Calendar; 26. managing files in Finder; 27. Zoom and Teams meetings; 28. braille displays; 29. VoiceOver Utility.
  - **Review:** 30. a mixed review.

  **Opening the lessons:** from the menu (Learning), the command palette, or by voice. Turn on **Listen for "Launch VoiceOver training"** in Settings, under Voice command, or in the setup guide. Then saying "Launch VoiceOver training" anywhere on the Mac opens the lessons; in Spanish, French or German, say the same in your language. Speech is recognized on the Mac and never recorded or sent. It listens through the Mac's built-in microphone, so AirPods keep full sound quality; with only a Bluetooth microphone, it waits. The microphone indicator stays on while it listens.

  **A spoken welcome** greets you when the lessons open: "Are you learning on your own, or with a trainer? Press 1… Press 2… or Return to keep your choice." It then says how far you've got and offers to start your next lesson with Return, or Escape to choose from the list.

  **Two ways to learn,** chosen in the spoken welcome or at the top of the lessons window:
  - **On my own** gives more detail, so no trainer is needed:
    - Each lesson starts with what you'll learn and how many steps it has, and every step says where you are ("Step 3 of 9").
    - A wrong press is explained exactly ("You weren't holding the VO keys", "Shift isn't needed", "The key is H, not G"). Hints build up with each miss, and after three misses it offers to skip.
    - A right answer is confirmed with the keys and what they do.
    - The lesson ends with a recap, and advice on whether to repeat it.
  - **With a trainer** keeps prompts short and gives hints only when asked, so the trainer can explain. The window shows notes for the trainer for each lesson (what to demonstrate and what learners find hard), and a session report at the end, with each key right first time, after several tries, or skipped. The report can be copied.

  In both modes, every lesson follows the same teaching pattern:
  1. What you'll learn.
  2. An explanation.
  3. Guided practice: you're told the keys and press them.
  4. A quick check without the keys being said.
  5. One more round on anything missed, so the lesson ends on success.
  6. A recap.

  Keys during a lesson: Return goes on, R repeats, B goes back a step, H gives a hint, S skips, and Escape twice stops. One Escape still closes VoiceOver's rotor or a menu, and while one of those is open, letters and Return go to it. While the lesson window is in front, lessons speak through VoiceOver's own announcement queue, which also shows them on a braille display. Praise after a real VoiceOver command waits until VoiceOver has finished speaking.

  Each lesson explains a skill in plain words, then has you press the keys. Wrong keys are named, and after two misses it says exactly which keys to hold and which to press. For safe commands, VoiceOver really does them once you're right, in the window's practice area (a paragraph, buttons, a checkbox and a text field) and a practice web page (headings, links, a form and a table). Lessons also ask multiple-choice questions, answered with the number keys. Real tasks ("show your Downloads folder in Finder", "save your Pages document as Practice Letter", "open the VoiceOver settings page", "go to apple.com/accessibility", "open a new tab in Safari") are noticed when you've done them, in any app; Return skips one. A few tasks the app can't see, such as adding and removing a Safari bookmark, end when you press Return. Each lesson ends with a quick check; keys you miss are remembered, the review starts with them, and **Practice What I Missed** drills just those. **Daily Practice** brings keys back on a schedule, like flashcards: soon after a miss, then after 1, 3, 7, 14 and 30 days as you keep getting them right. The **One-Minute Challenge** asks as many keys as you can answer in 60 seconds and keeps your best score. The window also has **Words to know** (VO keys, VoiceOver cursor, keyboard focus, interact, rotor, Quick Nav and more) and **More help**: Apple's VoiceOver User Guide, AppleVis, Apple Accessibility support and VoiceOver Quick Start. Caps Lock works if it's your VO key (it counts while held, so Caps Lock switched on for capitals doesn't get in the way). Return goes on, R repeats and Escape twice stops.
- **VoiceOver practice:** the app names a task, such as "go to the next heading", and you press the VoiceOver keys for it. Learn mode says the keys; quiz mode keeps score. Keys are caught while you practice, so nothing moves.
- **Typing trainer:** a talking typing tutor, like Talking Typer or TypingClub. Sixteen lessons add a few keys at a time from the home row, then capitals, numbers, punctuation, words and sentences. Each key is named with its finger and row. A right key plays a soft click (or a soft tone, or nothing, as you choose), and a wrong one plays a gentle low sound and says what you pressed and what to type. Each lesson ends with words per minute and accuracy, your best speed is kept, and there's a one-minute speed test. Finger hints are for the US English keyboard, and the practice words are English. Quick Nav can stay on.

**Voice commands** (Settings > Voice command, or the setup guide; off until you turn them on): say **"Audio Split"**, then a command. In Spanish, French or German, say the command in your language after "Audio Split".
- **Rescue:** turn on VoiceOver; restart VoiceOver (asks first); where am I?; stop talking; speak again; what can I say?
- **Hands-free:** read this page (Scan and Read); what color is this?; read this barcode; read this label; what money is this?; read the window.
- **Sound:** speech left; speech right; split off; quiet everything; sound back; mute my microphone; unmute; next output device (asks first); any preset by name, such as "Meeting preset".
- **Questions:** what time is it?; how's my battery?; system status; what's playing?; what's using my microphone?; what did VoiceOver say?
- **Resource monitor:** resource monitor; processor; memory; disk space; uptime; busiest apps (what's using the processor).
- **Screen OCR:** screen OCR; recognize the screen; OCR the whole screen.
- **Learning:** next lesson; daily practice; repeat that. "Launch VoiceOver training" works without the wake word.
- **Do It for Me:** "find…" or "go to…" and the name of a control, such as "Audio Split, find the search field". It moves the VoiceOver cursor there. If it would press something, it asks "Press it? Say yes or no." With the AI on your Mac nothing is sent. If you chose Claude, your request and the control names go to Anthropic.

Commands that change something important ask "Say yes or no" first. While the app or VoiceOver is speaking, what the microphone hears is ignored, and an answer counts only once you've paused, as a short yes or no on its own, so the app can't answer itself. Speech is recognized on the Mac and never recorded; only "find…" sends what you said, to Anthropic, and only if you chose Claude for it. The app listens through the Mac's built-in microphone, so AirPods keep full sound quality, and the microphone indicator stays on while it listens. To avoid an always-on microphone, leave it off and give **Listen for a Voice Command** a key in Settings > Command keys: press the key, then say a command without "Audio Split".

**During a call on loudspeakers** the microphone hears the other people too, so commands that reveal you or act for you (unmuting, camera on, recording, leaving, switching the output, the clipboard history, "find…") and a spoken "yes" aren't taken by voice alone. Press the Listen for a Voice Command key first, or use headphones; muting, camera off and questions still work. Settings > Voice command has the switch.

**Languages:** English, Spanish, French and German. The app uses your Mac's language (System Settings, General, Language and Region). The translations are new, so please report anything that reads oddly. To add a language, open `App/Resources/Localizable.xcstrings` in Xcode.

**Diagnostics and performance:** "Save a Diagnostics Report" writes the app's recent log, version and settings (never the API key) to a file you choose, for bug reports. "App Performance" says how much processor time and memory the app uses. The [testing checklist](docs/TESTING.md) is for VoiceOver users testing each release.

**Audio hub:** internet radio, podcasts, LibriVox audiobooks and news.

**Safe sound changes:** after a change that could stop you hearing your Mac, such as the output device, one-ear mode, the volume limit or the hearing profile, a window asks "Keep this sound setting?". Press Return to keep it, or Escape to go back. If you do nothing for a minute, it goes back by itself, so a change that took your sound away undoes itself. Everyday keys like speech louder, and presets that switch automatically, don't ask. You can turn it off in Settings, under Where sounds go.

**Calls and meetings** (menu > Calls and Meetings): **call captions** show what the other people in a Zoom, Teams or FaceTime call say, in large print, recognized on the Mac and never recorded. **Meeting helpers** work without leaving where you are: Am I Muted, Mute or Unmute, Camera On or Off, Raise or Lower Hand (by voice, "mute me", "unmute me", "camera on", "camera off", "raise my hand" and "lower my hand" go to that state and do nothing if it's already so; "toggle mute", "toggle video" and "toggle hand" press the button whatever the state), Who's Talking, Read the Chat, new chat messages read aloud as they arrive, and Leave the Meeting, which always asks first. They find the meeting's buttons by name, which can change when Zoom or Teams update, so please report any that stop working.

**Hearing profile** (menu > Sound and Devices > Hearing and Clarity): boosts the frequencies you hear less well, separately for each ear, for VoiceOver and all other sound. Type in the values from an audiogram, or take the two-minute listening test with headphones. It isn't a medical hearing test or a hearing aid.

**More everyday tools:** **timers and reminders** by voice ("Audio Split, set a timer for 10 minutes", "remind me on Friday at 3 pm to call the doctor"), **clipboard history** (the last 20 things you copied; off until you turn it on), a **window switcher** that lists every open window by name, the **object finder** ("Audio Split, look for my cup", or the word on a sign), **accessible PDFs** from scanned pages or picture files, and **contracted braille** (grade 2 UEB, using [liblouis](https://github.com/liblouis/liblouis)).

**AI:** image descriptions, video descriptions, an assistant, Do It for Me and the money identifier use **the AI on your Mac** (Apple's on-device model, on macOS 27 with Apple Intelligence turned on): no key, no cost, and nothing leaves the Mac. Or choose Claude, with your own Anthropic API key, for longer answers (Settings, Assistant and image descriptions). **Describe images automatically** has the AI on your Mac describe a picture as soon as the VoiceOver cursor lands on it, with no key to press, in Photos' grid and large view as on a web page, and then say what you can do with it; it never sends pictures anywhere.

**Record the screen:** one command starts and stops a screen recording with the Mac's sound and VoiceOver (and your microphone, if you turn that on in Settings; each recording says as it starts whether it's included), saved in Movies, VoiceOver Audio Split Recordings, for demos and for showing how to do something with VoiceOver. It needs macOS 15 or later; give it a key in Settings, under Command keys, or say "Audio Split, start recording". **"Audio Split, can you see me?"** checks whether your face is centered for a video call.

**Get it:** [download the installer](https://github.com/amenathomas1997/voiceover-audio-split/releases/latest/download/VoiceOver-Audio-Split.pkg), signed and notarized by Apple (see [Installer package](#installer-package-outside-the-app-store)). Or [join the beta on TestFlight](https://testflight.apple.com/join/4ev98pgj), which gets new versions first: open the link on your Mac, install the free TestFlight app from the Mac App Store if you don't have it, then choose Accept and Install. It needs macOS 14.2 or later, and headphones are recommended.

**The App Store version** is being reviewed by Apple. Apple doesn't let an app there read other apps' controls, so that version, which is also the one on TestFlight from 1.4.13 on, leaves out custom labels, place markers, Do It for Me, the window switcher, automatic image descriptions, progress bar and indentation tones, and the commands that press a meeting app's buttons. The installer has everything described here.

**Privacy:** nothing is collected or recorded. See the [privacy policy](PRIVACY.md).

**Help and feedback:** [email amena.thomas@fullcircleat.com](mailto:amena.thomas@fullcircleat.com?subject=VoiceOver%20Audio%20Split%20feedback) (no account needed), or, with a GitHub account, [open an issue](https://github.com/amenathomas1997/voiceover-audio-split/issues/new/choose). See [CONTRIBUTING.md](CONTRIBUTING.md) to help build it. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## The app (Xcode project, TestFlight)

The main version is a menu bar app in [App/](App/), built with Xcode. The installer on the website and here has all of it; TestFlight and the App Store have a copy that leaves a few commands out (see The App Store version, above). It has no Dock icon. To open its menu, press Right Option + M. The menu is also a headphones icon in the menu bar, which you can reach with VoiceOver by pressing VO-M twice. On Macs with a notch or a full menu bar, macOS may hide that icon for lack of space, most often at login when every menu bar app starts at once; the app then says so and names the shortcut. The shortcut always works. Opening the app again from Spotlight or Finder opens its Settings window.

| Keys | What it does |
| --- | --- |
| Right Option + Left Arrow | Speech left, other sounds right. Press again to turn the split off. |
| Right Option + Right Arrow | Speech right, other sounds left. Press again to turn the split off. |
| Right Option + Up Arrow | Speech louder (turns the split on if it's off) |
| Right Option + Down Arrow | Other sounds louder (turns the split on if it's off) |
| Right Option + Space | Says what's on, such as "Speech right, other sounds left. Speech 6 decibels louder." |
| Right Option + M | Opens the app's menu wherever you are |
| Right Option + Q | Quiets everything but VoiceOver. Press again to bring it back. |
| Right Option + W | Says which apps are playing, such as "Music and Zoom are playing" |
| Right Option + = or - | Makes the app in front 3 dB louder or quieter |
| Right Option + 0 | Mutes or unmutes the app in front |
| Right Option + D | Switches to the next output device and says its name. Virtual devices such as ZoomAudioDevice are skipped. |
| Right Option + X | Mutes or unmutes every microphone at once |
| Right Option + 1 to 9 | Switches to a preset |
| Right Option + S | Silences VoiceOver's voice while VoiceOver keeps working (speech on demand). Press again to bring it back. |
| Right Option + R | Speaks the item under the VoiceOver cursor, even while VoiceOver is silenced |
| Right Option + H | Opens Speech History: what VoiceOver said recently, newest first, to review and copy |
| Right Option + C | Says what's on the clipboard: text, file names, or "An image" |
| Right Option + F | Checks camera framing before a video call: whether your face is centered, at a good distance, and well lit |
| Right Option + L | Layer: press the next key on its own to run its command. It waits 20 seconds, or as long as you like (Settings, Keys). Slash lists the layer keys; Escape cancels. |
| Right Option + I | Describes the image under the VoiceOver cursor, with the AI on your Mac or with Claude, and takes follow-up questions in the Assistant window (like JAWS Picture Smart AI) |
| Right Option + A | Opens the Assistant to ask about using the Mac and VoiceOver (like FS Companion) |
| Right Option + T | Text Checker: finds formatting problems in the clipboard text, each with its sentence, to step through with Command + Up and Down Arrow (like JAWS Text Analyzer) |
| Right Option + G | Opens Research It: dictionary definitions, Wikipedia summaries, and weather |
| Right Option + B | System status: time, battery, network, output device and volume, microphone |
| Right Option + O | Doc Reader: large-print reading window that reads aloud and highlights each word (like SuperNova Doc Reader) |
| Right Option + N | Scan and Read: hold a page up to the camera and hear its text, with spoken guidance; also reads image files and PDFs |
| Right Option + U | Large-print captions of what VoiceOver says, in a floating strip |
| Right Option + Y | Focus frame: a thick, colored frame that follows the VoiceOver cursor |
| Right Option + P | Audio hub: internet radio, podcasts, LibriVox audiobooks, news headlines (like SuperNova Connect) |
| Right Option + J | Play or pause the audio hub |
| Right Option + K | Restarts VoiceOver, the usual fix when Quick Nav stops working or focus gets stuck. Progress is spoken in the system voice while VoiceOver is off. |
| Right Option + E | Compare text: press once with the original copied, then again with the new version copied, to hear every change. Useful after Writing Tools proofreading, which VoiceOver can't review. |
| Right Option + V | Finds a VoiceOver command: type "heading" or "rotor" and hear the keys |
| Right Option + Comma | Reports a bug to Apple: adds your Mac's details to your description, for Feedback Assistant or accessibility@apple.com |
| Right Option + Z | Reads the text in the front window, such as slides shared in a Zoom or Teams meeting or an app VoiceOver can't read, with on-device text recognition |
| Right Option + Left Bracket | Describes what's happening in a video right now, using the optional AI, without leaving the video |
| Right Option + Semicolon | Microphone check: say a sentence, then hear whether you sound clear, too quiet, too loud or noisy |
| Right Option + Period | Opens the latest download |
| Right Option + Right Bracket | Identifies the color of something held up to the camera |
| Right Option + Backslash | Light detector: a tone that rises with the light the camera sees |
| Right Option + Return | Command palette: type a few letters of any command, preset or your own command, then press Return |
| Right Option + Grave Accent | Input help: shortcuts say what they do instead of doing it. Press again to stop. |
| Right Option + Apostrophe | Translates the clipboard on your Mac (macOS 15 or later) |

Every letter key is in use, so newer commands start without a key: the tutorial, VoiceOver practice, the typing trainer, the audio mouse, beeps, custom labels, place markers, Do It for Me, the document check, braille, the barcode, label and money readers, camera and microphone status, export and import, diagnostics, app performance, the resource monitor and Screen OCR. They're in the menu and the command palette.

**Resource monitor** (like NVDA's Resource Monitor add-on): the command speaks a summary of the processor, memory, the startup disk, the battery and how long the Mac has been on. Within eight seconds, press a digit on its own for one part in full: 1 processor (with the busiest core and whether the Mac is running hot), 2 memory (used, free, memory pressure and swap), 3 every disk, 4 battery and its health, 5 macOS version, Mac model, chip and uptime, 6 network and this Mac's address, 7 the apps using the processor most. Each part is also a voice command. "Resource Monitor Window" in the Everyday Tools menu shows all seven; Return refreshes them, updating by itself is a switch (off until you turn it on, so VoiceOver isn't interrupted), and there's Copy and Speak All. Everything is read on the Mac; nothing is sent.

**Screen OCR** (like NVDA's screen OCR and JAWS's Convenient OCR), for apps built without accessibility, shared screens in meetings, remote desktops, games and text in videos: Everyday Tools, "Screen OCR: Front Window" (or "Whole Screen") takes a picture, recognizes the text on your Mac, says how many lines it found and reads the first. Then the Up and Down Arrows move by line, Left and Right by word, Return clicks the text in the app (Shift-Return right-clicks), Home and End go to the first and last line, C copies all the text and Escape leaves. A click gives the keys back to the app, since the screen has changed; capture again to carry on. Before clicking, the app checks that the window is still there and nothing has come in front of the text, and follows the window if it moved; if not, it says so and clicks nothing. VoiceOver's own keys and Command shortcuts pass through untouched; any other key leaves too, as do two minutes without a key, sleep and locking the screen, so the keys are never held for long. "Screen OCR Window" lists every line with a Click button, plus Capture Window, Capture Whole Screen, Copy All and Speak All. Needs Screen Recording permission, like reading the front window.

**Watch a window** (Everyday Tools, "Watch the Front Window for Changes", or "Audio Split, watch this window"): for a window VoiceOver can't read, such as an installer, a game or a remote desktop. The app looks at that one window every four seconds, recognizes its text on your Mac, and says the lines that are new; text that changes at every look, such as a clock, is said now and then rather than every time. It stops with the same command, when the window goes away, or after fifteen minutes. It needs Screen Recording permission, like Screen OCR, and keeps no pictures.

**Progress bar tones** (like NVDA's): turn them on in Settings, under Everyday tools, or in the Everyday Tools menu. A short tone rises from low to high as a progress bar in the front app fills, so you can hear a download or an installer move along without checking it.

**Indentation tones** (like NVDA's, for reading code): when the text cursor moves to a line that is indented differently, a tone plays; each space is a quarter tone higher, so every level of code has its own pitch. "Say This Line's Indentation" says it in words ("Indented 2 tabs"). It works best in Xcode and other native editors; web-based editors report less.

**What's next** (Everyday Tools, "What's Next on My Calendar", or "Audio Split, what's next?"): says the event that's on now and the next one, with how long until it starts. If the event has a Zoom, Teams, Google Meet, Webex or FaceTime link, using the command again opens it ("Audio Split, join my meeting" does the same). Only https links to those services are opened. It asks for calendar access the first time; your calendar is read on your Mac, only when you ask.

**Siri and Shortcuts:** the main commands are actions for Siri, the Shortcuts app and Spotlight, so "Hey Siri, speech left with VoiceOver Audio Split" or "VoiceOver Audio Split quiet everything" works without this app listening to the microphone. In Shortcuts, add "Run a VoiceOver Audio Split Command" to a shortcut or an automation and choose the command: speech left or right, split off, quiet everything, sound back, what's on, speech or other sounds louder, the microphone, what's playing, system status, the resource monitor, what's next, or watch the front window.

Every key can be changed in Settings, under Command keys (like JAWS Keyboard Manager), including giving a key to a command that has none. Choosing a key another command uses swaps the two commands' keys. Digits 1 to 9 always switch presets, and slash always lists the layer keys.

You can change Right Option to Right Command, Right Control or Right Shift in Settings. The key of the same kind on the left keeps working normally. Each change plays a short tone, from the side it describes, and then VoiceOver announces it.

**Menu** (Right Option + M). The split is at the top, and everything else is grouped in submenus; with VoiceOver, Right Arrow opens a submenu and Left Arrow closes it. Each item shows its shortcut, if it has one.
- At the top: what's on now, Speech Left, Speech Right, Audio Split Off, What's On, the balance, Speech Louder, Other Sounds Louder, Quiet Everything But VoiceOver, and the Command Palette
- **Sound and Devices:** Layout, Reset Volume Balance, Lower Other Sounds While VoiceOver Speaks, the app in front (louder, quieter, mute), What's Playing, Next Output Device, Mute Microphone, Microphone Check, Camera and Microphone in Use, **Hearing and Clarity**, and the Audio Hub
- **Presets:** your presets, by number
- **Speech:** Silence VoiceOver, Beeps While VoiceOver Is Silenced, Read Item, Speech History, Say Clipboard, System Status, Large-Print Captions
- **Reading and Text:** Doc Reader, Scan and Read, Read Text in Front Window, Check Clipboard Text, Compare Text, Translate, Check a Document's Accessibility, Save as Braille, Focus Frame
- **Camera:** barcode and QR code reader, medicine label reader, Identify Money, Identify a Color, Light Detector, Check Camera Framing
- **Assistant and Research:** Describe Image, Describe What's Happening in Video, Ask the Assistant, Do It for Me, Research It
- **VoiceOver Help:** Restart VoiceOver, Keep Audio Awake, Find a VoiceOver Command, custom labels, place markers, Report a Bug to Apple
- **Learning:** VoiceOver Lessons, Tutorial, Input Help, VoiceOver Practice, Typing Trainer
- **Everyday Tools:** Open Latest Download, Audio Mouse
- **Your Commands**, once you've added some
- At the bottom: Start at Login, **Backup and Diagnostics** (export, import, diagnostics report, app performance), Settings, Setup Guide and Quit

**Settings window:**

Settings has a sidebar of nine categories on the left, and the chosen category's sections on the right. Move through the sidebar with the arrow keys, or press Command with a category's number from anywhere in the window; VoiceOver's cursor is then put on the category's heading.

1. **General:** Permissions, Backup and diagnostics, Updates, About
2. **Sound:** Where sounds go, Volume, Clearer speech and hearing, Feedback tones
3. **Apps and presets:** Apps, Presets, Automatic presets, Presets for websites
4. **Calls:** Calls
5. **Voice and announcements:** Voice command, Spoken events and clock
6. **Keys:** Command keys (the shortcut key first), Your commands
7. **Tools:** Everyday tools, Custom labels and place markers
8. **Assistant:** Assistant and image descriptions
9. **Low vision:** Low vision

Settings opens on General, and after that on the category it was closed on. What the sections hold:

- **Permissions** (at the top of General): each permission the app uses and what it's for, whether it's allowed, and a button that opens the right page of System Settings. Also buttons for VoiceOver Utility and the setup guide. macOS doesn't let apps check system audio recording, so that one only has the button.
- **Layout:**
  - speech in one ear, other sounds in the other (like JAWS)
  - speech in both ears, other sounds in one ear
  - other sounds in both ears, speech in one ear
- **Keep other sounds in stereo:** music keeps its stereo sound but leans toward its ear, instead of being mixed to mono.
- **Play speech on:** a different output device. For example, VoiceOver plays on AirPods while other sounds play on the speakers.
- **Volume:**
  - how much each key press changes, 1 to 6 dB
  - the largest difference, 6 to 30 dB
  - lowering other sounds while VoiceOver speaks, and by how much
- **Calls:** audio from call apps can be split like other sounds, kept in both ears, or put with VoiceOver speech. Zoom, Teams, FaceTime, Slack, Discord, Webex and Skype are listed by default. You can add any open app or remove one.
- **Feedback tones:** whether to play a short tone with each change, and a beep each time VoiceOver would speak while it's silenced.
- **Clearer speech and hearing:**
  - **Speech clarity boost:** makes VoiceOver easier to understand over loud media by cutting rumble and lifting the frequencies that carry words.
  - **Even out loud media:** turns down sudden loud moments in other sounds.
  - **Volume limit:** keeps all sound below a set level, on top of the Mac's own volume.
  - **One ear:** VoiceOver and all other sound are combined into one ear, for people who hear on one side only. Tones play in that ear too.
  - **Ear balance:** makes one ear up to 12 dB louder than the other.
- **Apps:** give any app its own volume (30 dB quieter to 6 dB louder), mute, ear (left, right, both, the same as other sounds, or a position you choose anywhere from fully left to fully right), and bass and treble (12 dB either way). Helper processes count as part of their app, so this also works for apps such as Zoom that play sound from a separate helper. Safari's sound comes from a WebKit process that other apps share, such as Mail, so a Safari setting also applies to them.
- **Presets:** saved combinations of the split, balance, layout, calls, clarity and hearing settings. Switch with Right Option and a number, or from the menu. "Meeting", "Music" and "Focus" are included, and you can save your own from the current settings.
- **Automatic presets** and **presets for websites** (see below).
- **Spoken events and clock:** downloads, devices, network, battery, screen lock, camera and microphone use, and the talking clock, each on or off.
- **Low vision:** reading colors, Doc Reader and caption text sizes, and the focus frame's color, thickness and flash.
- **Your commands:** AppleScripts and Shortcuts on keys.
- **Custom labels and place markers:** the count of each, place markers to delete, and a button to manage labels.
- **Command keys:** the shortcut key, then a key for every command, or No key.
- **Assistant and image descriptions:** the Anthropic API key and whether pictures may be sent.
- **Backup and diagnostics**, and **About** (version, license, source code, privacy policy).

**Setup guide:** opens on first launch, and later from the menu. It walks through the permissions one at a time and checks each one:
1. Accessibility, for the shortcuts. macOS asks for this by itself only once, the first time the app opens. If it is still missing after that, the app says so when it starts, at most once a day, and tells you where to turn it on.
2. System audio recording, for the split. The guide has a button that turns the split on to trigger the request.
3. VoiceOver's "Allow VoiceOver to be controlled with AppleScript" setting. It's in VoiceOver Utility (VO F8), not in System Settings: in the General category, press VO F, type AppleScript and press Return to reach the checkbox, then VO Space to check it. A test button then says exactly what's missing: VoiceOver is off, the Mac hasn't allowed the app to control VoiceOver, or the checkbox is off.
4. Camera and microphone. macOS only lists an app on those pages of System Settings after the app has asked, so the guide has buttons that ask; choose Allow.

Settings, under Permissions, shows each permission's state. For one the app hasn't asked for yet, the button asks; after that, it opens the right page of System Settings.

**Automatic presets:** in Settings, under Automatic presets, choose a preset for any app, such as Meeting for Zoom. The app switches to it whenever that app comes to the front. You can also choose a preset for all other apps.

**Assistant and image descriptions** use the AI on your Mac, where macOS has it, and nothing is sent. Or choose Claude (`claude-opus-5-5`) through the Anthropic API: add an API key from console.anthropic.com in Settings. It's stored in your Keychain, and requests are billed to that account. Image descriptions send a picture of only the item under the VoiceOver cursor, only when you ask, and only after you allow it once. The picture is taken before the window opens, so VoiceOver's cursor stays on the image. Taking the picture needs screen recording permission. Requests use Anthropic's server-side fallback, so a safety decline is retried on another model instead of failing. **Research It** uses the Mac's built-in dictionary (offline), Wikipedia, and Open-Meteo for weather (free, no account). **Text Analyzer** and **system status** work entirely on the Mac.

**Reading and low vision (inspired by SuperNova):**
- **Doc Reader** shows text in large print in your choice of colors: yellow on black, white on black, black on white, or black on yellow. It reads the text aloud and highlights each word as it's spoken. Command + Return reads or pauses. Command + Left and Right Arrow move by sentence, and Command + Up and Down Arrow move by paragraph. It opens text, Word, RTF, HTML and PDF files, or reads the clipboard.
- **Scan and Read** watches the camera and gives spoken guidance, such as "Text is cut off. Move the page to your left" or "hold the page closer". It reads the text once the page is steady. It also reads image files and PDFs, including scanned pages. All text recognition runs on the Mac with Apple's Vision framework.
- **Captions** and the **focus frame** float above every window and let clicks through. They're left out of screen pictures, so they never appear in image descriptions. Both settings are kept after a restart. Settings > Low vision has the colors, caption size, and frame color and thickness, plus an option to flash the frame when it moves.

**Audio hub:** one window for internet radio (the free Radio Browser directory), podcasts (Apple's podcast directory, then each show's episodes), free audiobooks (LibriVox, chapter by chapter, found by title or author) and news headlines (RSS feeds you can add to; BBC and NPR are included). It needs no accounts. The app can't capture its own sound, because that would feed back into itself, so hub audio isn't moved by the split. It does go silent in quiet mode and follows the balance between speech and other sounds.

**Features inspired by JAWS:** silencing VoiceOver with Read Item on request works like JAWS speech on demand. While VoiceOver is silenced, the app's own announcements use the system voice. Speech history works like the JAWS speech history: it reads VoiceOver's last phrase a few times a second, keeps up to 300 phrases in memory, and never saves them to disk. The camera check works like JAWS Face in View. Pictures are analyzed on the Mac with Apple's Vision framework and never saved or sent anywhere. Speech history and Read Item need "Allow VoiceOver to be controlled with AppleScript".

**AirPods automatic switching:** when AirPods are in your ears and an app such as Zoom is using audio, macOS can take the sound back to the AirPods a second or two after you switch away. For 20 seconds after you press D, the app puts your choice back, up to eight times. If macOS keeps taking it back, VoiceOver explains how to stop it. In System Settings, open your AirPods and set "Connect to This Mac" to "When Last Connected to This Mac".

**Wireless headsets in a call:** many wireless headsets play the same sound in both ears while an app uses their microphone, so the split can't be heard in a meeting. This comes from the headset, and the Mac can't change it. Choose another microphone in the call app, such as the one in your Mac, and keep the headset as its speaker. The app says so when it notices it, both when you turn the split on and when a call begins with the split on. (Settings, under Calls, turns that off.)

**Microphone mute covers every microphone,** because automatic switching can change the active one at any moment. A microphone that connects or becomes active while you're muted is muted straight away. Muting also lasts through a restart of the app.

Capturing audio only runs when something needs it: the split, quiet mode, an app setting, or a clarity or hearing feature. The rest of the time the Mac's sound is untouched. Device switching, microphone mute and "what's playing" never need capture.

The app remembers everything between restarts, except quiet mode, which always ends when the app restarts so sound can't stay muted by accident. VoiceOver announces each change in your own voice settings. If VoiceOver is off or doesn't allow AppleScript control, the app uses the system voice instead.

### Project layout

- `App/Sources/AppDelegate.swift` sets up the menu bar item and menu.
- `App/Sources/Controller.swift` holds the state (ear, balance, start at login), saves it, and applies the settings.
- `App/Sources/Preferences.swift` holds every setting from the Settings window.
- `App/Sources/Splitter.swift` captures the audio, using Core Audio process taps.
- `App/Sources/Mixer.swift` routes each captured sound to each ear or device, and processes it in real time: ducking, speech clarity, leveling, the one-ear mix, ear balance and the volume limit.
- `App/Sources/AudioSystem.swift` handles output device switching, the microphone mute and "what's playing". `App/Sources/HeadsetMicrophone.swift` notices a headset whose own microphone is in use, which can end the split.
- `App/Sources/SpeechTools.swift` has speech history, Read Item and Say Clipboard. It also sends every AppleScript request to VoiceOver through one queue, because NSAppleScript isn't safe to use from several threads at once.
- `App/Sources/Commands.swift` lists every command, its default key, and the keys it can move to. `App/Sources/Hotkeys.swift` turns key presses into commands, and `App/Sources/KeysAtLaunch.swift` decides whether macOS is made to ask for the permission they need.
- `App/Sources/Assistant.swift` has the Claude client, the API key in the Keychain, the screen capture, and the Assistant window. `App/Sources/Research.swift` is Research It. `App/Sources/SystemStatus.swift` has system status and the Text Analyzer.
- `App/Sources/Sensors.swift` (camera and microphone alerts), `App/Sources/AXTools.swift` (reading other apps' controls), `App/Sources/Labels.swift` (custom labels and place markers), `App/Sources/DoItForMe.swift`, `App/Sources/DocumentCheck.swift`, `App/Sources/Braille.swift`, `App/Sources/Readers.swift` (barcode, medicine label and money readers), `App/Sources/Lessons.swift` (VoiceOver Lessons), `App/Sources/Practice.swift` and `App/Sources/TypingTrainer.swift`.
- `App/Sources/Palette.swift` (command palette, input help, tutorial), `App/Sources/Extend.swift` (your commands, settings export and import), `App/Sources/Extras.swift` (beeps, clipboard announcements, audio mouse, translation) and `App/Sources/Diagnostics.swift`.
- `App/Sources/Events.swift` (spoken events and the talking clock), `App/Sources/MicCheck.swift`, `App/Sources/ScreenText.swift` (reading the front window) and `App/Sources/CameraTools.swift` (color identifier and light detector).
- `App/Sources/Watchdog.swift` notices when the app has stopped answering and starts it again. `App/Sources/ThreadRules.swift` holds the rule that the main thread never waits on the sound system or another app, and the way to reach the main thread that isn't held up by an open menu or dialog; `App/Tools/check_thread_rules.py` checks the source for it (see CONTRIBUTING).
- `App/Sources/Rescue.swift` (keep audio awake and restarting VoiceOver), `App/Sources/TextTools.swift` (compare text and the Text Checker) and `App/Sources/Helpers.swift` (the VoiceOver command finder and bug reports).
- `App/Sources/DocReader.swift`, `App/Sources/ScanReader.swift`, `App/Sources/LowVision.swift` (captions and the focus frame) and `App/Sources/AudioHub.swift` are the reading, low-vision and audio hub features.
- Development builds can check text recognition and the online services without any permission prompts:
  ```bash
  open -a "App/build/dd/Build/Products/Debug/VoiceOver Audio Split.app" --args --check-online
  ```
- `App/Sources/FaceCheck.swift` is the camera framing check, and `App/Sources/HistoryView.swift` is the Speech History window.
- `App/Sources/Tones.swift` plays the confirmation tones and the typing trainer's sounds.
- `App/Sources/SettingsView.swift` and `App/Sources/SetupGuideView.swift` are the Settings window and the setup guide.
- `App/Sources/Announcer.swift` sends announcements to VoiceOver.
- `App/Resources/Localizable.xcstrings` and `App/Resources/InfoPlist.xcstrings` hold the Spanish, French and German translations.
- `App/project.yml` defines the Xcode project. After you add or rename files, run `xcodegen` in `App/` (version 2.45.4, the version CI uses). The generated `VoiceOverAudioSplit.xcodeproj` opens normally in Xcode.
- `App/Tools/make_icon.swift` redraws the app icon.
- `App/Tests/` has unit tests for the logic that needs no hardware or permissions: routing for each layout, app positions and tone, balance, quiet and silence modes, command keys and presets, the Text Analyzer and text comparison, Doc Reader and Scan and Read, braille and the document check, QR codes and product names, typing lessons and VoiceOver practice, translations, and more. Run them with Product > Test in Xcode, or:
  ```bash
  xcodebuild -project App/VoiceOverAudioSplit.xcodeproj -scheme VoiceOverAudioSplit -destination 'platform=macOS' test
  ```
- **CI** (GitHub Actions, `.github/workflows/ci.yml`) runs on every push and pull request. It checks that the Xcode project matches `project.yml`, builds the app in Debug and Release, runs the unit tests, and builds the app's installer package, checking that it installs into Applications. Test results and the package are attached to each run. Packages built by CI aren't signed with a Developer ID.
- Development builds have a self-test that tries device switching, the microphone mute and app matching inside the sandbox, then puts everything back:
  ```bash
  open -a "App/build/dd/Build/Products/Debug/VoiceOver Audio Split.app" --args --self-test
  ```
  Results go to the system log under `com.fullcircleat.VoiceOverAudioSplit`.

Team: Full Circle AT LLC (9G2D7CDZ5D). Bundle ID: `com.fullcircleat.VoiceOverAudioSplit`. The app is sandboxed, as TestFlight and the App Store require. It carries two sandbox exceptions: Apple Events to VoiceOver, Safari and Chrome, and the lookup of other apps' accessibility server (`com.apple.axserver`), without which macOS refuses every question about another app's controls even with the Accessibility permission granted. App Review refused the second one, so the copy for the App Store and TestFlight is signed without it (`App/Resources/AppStore.entitlements`) and leaves out what needs it (`App/Sources/Edition.swift`).

### Sending a build to TestFlight

1. **One time:** in [App Store Connect](https://appstoreconnect.apple.com), go to Apps and choose + > New App. Pick macOS, name it VoiceOver Audio Split, and choose the bundle ID `com.fullcircleat.VoiceOverAudioSplit`. Xcode registers that ID the first time you build.
2. Run:
   ```bash
   App/release.sh upload
   ```
   This builds, signs and uploads. It sets the build number from the date and time, so each upload is accepted.
3. In App Store Connect, go to TestFlight. When the build finishes processing (about 20 minutes), add it to the Public beta group, and give it a What to Test note. The first build of a new version number needs Apple's beta review before anyone gets it. The steps are in [docs/RELEASE.md](docs/RELEASE.md), section 9.
4. Anyone can join with the public link, https://testflight.apple.com/join/4ev98pgj: they open it on their Mac, install the TestFlight app from the Mac App Store, and choose Accept, then Install.

To build without uploading anything, run `App/release.sh`. The package goes to `App/build/export/`. Don't send an archive made with Product > Archive in Xcode itself: that is the full app, with the exception App Review refused.

## Installer package (outside the App Store)

**Download:** the newest signed and notarized installer is always at [releases/latest](https://github.com/amenathomas1997/voiceover-audio-split/releases/latest/download/VoiceOver-Audio-Split.pkg). Open it and follow its steps.

**Updates:** copies installed this way check GitHub once a day for a newer version (turn this off in Settings, under Updates). If you choose Later, it doesn't ask again for a week. You can also choose **Check for Updates** in the menu or the command palette, or say "Audio Split, check for updates". It tells you what's new and asks before downloading; the download is checked against the checksum GitHub publishes, and it must be signed with Full Circle AT's Developer ID and notarized by Apple; then Apple's Installer opens. The app closes while it installs and opens again afterwards. Copies from TestFlight or the App Store get their updates there.

**Publishing a release:** `NOTARY_PROFILE=VoiceOverAudioSplit ./build.sh publish` builds, notarizes and publishes the installer as a GitHub release (see docs/RELEASE.md).

To build the installer yourself, for example on your own Macs:

```bash
./build.sh
```

Run it without `sudo`. It needs Xcode, and makes `build/VoiceOver Audio Split.pkg`. Double-click the package: it asks for your password, puts the app in the Applications folder, removes the older script version if it's installed, and opens the app so the setup guide starts. `./build.sh install` builds it and installs it straight away.

- **On the Mac that built it**, the package installs without any warnings.
- **For other Macs**, sign it with your Developer ID. In Xcode, go to Settings > Accounts > Manage Certificates and add a **Developer ID Application** and a **Developer ID Installer** certificate; `build.sh` finds them by itself. To notarize as well, save your notary details once with `xcrun notarytool store-credentials VoiceOverAudioSplit`, then run `NOTARY_PROFILE=VoiceOverAudioSplit ./build.sh`. Without this, other Macs block the package.
- If `build.sh` says the build folder belongs to another account, it was once run with `sudo`. Remove it with `sudo rm -rf build` and run `./build.sh` again.

## The older script version

Before the app, this project was a set of AppleScripts and two small helper apps ("VO Audio Split" and "VO Audio Split Keys") installed in `~/Applications/VoiceOver Audio Split`. That version has been retired, and its source is no longer in this repository (it's still in the Git history). The installer package removes it if it's installed, because its Right Option shortcuts clash with the app's. To remove it by hand, open `~/Applications/VoiceOver Audio Split` and run **Uninstall VoiceOver Audio Split**.

## License

Copyright (C) 2026 Full Circle AT LLC.

VoiceOver Audio Split is free software under the [GNU General Public License version 3](LICENSE) or later. It includes an [additional permission](NOTICE) that allows distribution through the App Store and TestFlight.
