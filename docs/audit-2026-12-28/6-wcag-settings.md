# WCAG 2.2 at level AAA: Settings, Setup Guide, lessons and training windows, palette, menu, shortcut keys, installer pages

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Source read at commit c0c301b on 28 December 2026. Everything here comes from reading the code; nothing was run, seen or heard.

**How the criteria were applied.** WCAG2ICT, the W3C note on applying WCAG to software, covers levels A and AA only (from knowledge, not looked up). For AAA the same substitutions are used here by analogy: "web page" is a window, "user agent" is macOS and its standard controls. The AAA verdicts are therefore a judgement, not something W3C has laid down.

**Count:** HIGH 0, MEDIUM 5, LOW 8.

## Findings

### 1. The Setup Guide lists fixed US key names, so it is wrong on French and German keyboards and after any key is changed (3.3.5 Help, AAA; 3.3.2 Labels or Instructions, A)
- **Severity and how sure:** MEDIUM, certain from the code.
- **Where:** App/Sources/SetupGuideView.swift:79-94 (the list); App/Resources/Localizable.xcstrings (the French, German and Spanish texts keep the same letters); Installer/resources/conclusion.html ("press M").
- **How it happens:** Shortcuts go by where a key is. On a French keyboard the key marked M sits where a US keyboard has the semicolon, so "M: open the menu" runs Microphone Check, and the keys marked Q and A are exchanged, as are W and Z. On a German keyboard Y and Z are exchanged. The French text says "M : ouvrir le menu". After a key is changed in Settings, the list shows the old one; line 95 says keys can be changed, not that the list shows the defaults.
- **Why it isn't already handled:** CHANGELOG.md:163 says Settings, the menu, the palette and the spoken list follow the keyboard in use. Line 78 of the guide uses the chosen modifier, but lines 79-94 are plain strings. The tutorial does fill in the user's keys; the guide does not.
- **Fix:** build each line from `KeyMap.key(for:)` and `command.title`, as the menu does. In conclusion.html, name the headphones icon and Settings rather than a letter, or add "on a US keyboard".

### 2. The layer key stops waiting after 4 seconds without saying so, and the next key goes to the app in front (2.2.1 Timing Adjustable, A; 2.2.3 No Timing, AAA)
- **Severity and how sure:** MEDIUM, certain from the code.
- **Where:** App/Sources/Hotkeys.swift:503 (the 4 seconds), 453-467 (the check).
- **How it happens:** Press the shortcut key with L and hear "Layer". Press the command's key 5 seconds later. The layer has ended, so the key is passed on: S types an s in a document, or acts as a one-letter command in Mail or on a web page. The layer is the way in for someone who cannot hold two keys at once, who is also likely to be slow.
- **Why it isn't already handled:** there is no setting, no sound and no words when the time is up. SetupGuideView.swift:88, SettingsView.swift:534, Palette.swift:177 and README.md:136 describe the layer and none mentions a limit. Every command can also be reached from the menu and the palette with no limit, which is why this is not HIGH.
- **Fix:** let the layer wait until a key or Escape, or for much longer (20 seconds or more), and say "Layer cancelled" when it runs out. That sentence already exists at line 463.

### 3. In the Practice quiz a task is said once and cannot be asked for again (3.3.5 Help, AAA)
- **Severity and how sure:** MEDIUM, certain from the code.
- **Where:** App/Sources/Practice.swift:118 (said once), 143-147 (every VO key taken), 166-168 (what a wrong try says), 189-193 (Stop is the only button).
- **How it happens:** Start a quiz with VoiceOver on and miss a task because of a noise or another announcement. The task is on the screen (line 199), but while practice runs every VO key is taken, VO Z (repeat) included, so VoiceOver's own commands can't read it. A wrong try says "Not quite. Try again." without the task; the second says the keys, still without the task. The point is lost either way.
- **Why it isn't already handled:** looked for a repeat key or button and found none. Lessons have both (R and Say It Again); Practice does not.
- **Fix:** a Say It Again button and a key such as R, both calling `Announcer.say(prompt(for: drill))`; or say the task again after a wrong try.

### 4. In a lesson on your own, the next step comes 2.5 seconds after a right answer, sooner than the confirmation takes to say (2.2.3 No Timing, AAA; 2.2.1 Timing Adjustable, A)
- **Severity and how sure:** MEDIUM. The timing is certain; that speech is cut off is likely, and needs an ear at ordinary speaking speed.
- **Where:** App/Sources/Lessons.swift:1744-1746. The same kind of fixed wait: 1743 (3.5 seconds after a real VoiceOver command), 1387, 1686, 1763.
- **How it happens:** The app says praise, the keys and the task, then `advance(after: 2.5)` presents the next step, which is posted at high priority and interrupts. By the app's own estimate (`Announcer.speakingSeconds`), all 83 built-in practice steps of this kind need longer than 2.5 seconds; the middle value is 4.2 and the longest 5.8. A fast voice will manage; a beginner's will not. In braille or on the screen the line is also gone after 2.5 seconds.
- **Why it isn't already handled:** CHANGELOG.md:154 says waits now follow the length of what is said. Lines 1118, 1440, 1489 and 1535 do that; these do not. R repeats the new step, not the confirmation.
- **Fix:** `advance(after: Self.wait(toSay: words, atLeast: 2.5))`; Return already goes on sooner elsewhere.

### 5. The tutorial speaks 2.5 seconds after a command, over the very thing the step is about (2.2.3 No Timing, AAA; 2.2.1 Timing Adjustable, A)
- **Severity and how sure:** MEDIUM. The timing is certain; the cut-off is likely, and needs an ear.
- **Where:** App/Sources/Palette.swift:219-231; the summary it cuts is App/Sources/Controller.swift:288-306.
- **How it happens:** Step 3 is "press Space, to hear what's on". Steps 1 and 2 have just turned the split on and changed the balance, so the summary is at least "Speech left, other sounds right. Speech 3 decibels louder", about 4.6 seconds by the app's own estimate, and longer with other settings on. After 2.5 seconds "Well done. That's the status summary" starts. Step 5 does the same. In step 6 it speaks 2.5 seconds after the palette opens, while the user is still being asked to type "battery" there.
- **Why it isn't already handled:** the comment at line 221 says the command's own announcement should come first, but the wait does not look at `Announcer.speakingUntil`, which KeysAtLaunch.swift:69 uses for this.
- **Fix:** wait until `Announcer.speakingUntil` has passed (at least 2.5 seconds); for step 6, go on when the palette closes.

### 6. Skip Step on the tutorial's last step ends the tutorial without a word (4.1.3 Status Messages, AA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/Palette.swift:208, 233-239.
- **How it happens:** On step 7 press Skip Step. `advance(saying: nil)` sets `active` to false and says nothing. The step's text and the three buttons, the pressed one among them, are replaced by Start Tutorial.
- **Why it isn't already handled:** Stop says "Tutorial stopped" and finishing by the keys says "You've finished the tutorial"; only this way out is silent.
- **Fix:** at line 237, say "Tutorial finished" when there is no message.

### 7. In Settings, removing something is said and adding something is not (4.1.3 Status Messages, AA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/SettingsView.swift:357-364 (Add sound settings), 416-422 (Add app preset), 446-452 (Add website), 477-483 (Add call app); App/Sources/Extend.swift:90-95 (Add), 103-108 (Add Shortcut).
- **How it happens:** Choose an app and press Add call app. The new row appears above, the pop-up goes back to "Choose an open app", and the button turns dim under the cursor. Nothing is said. Add sound settings also turns that app down by 3 decibels, which is not said either.
- **Why it isn't already handled:** each Remove beside them says "Removed", and saving a preset is announced (Controller.swift:851). These six have no announcement. The button at Extend.swift:90 is also still called only "Add"; four like it were renamed in December.
- **Fix:** say "Added \(name)" in each, and name the last button Add Script.

### 8. The API key and single items are removed at one press, with no question and no way back (3.3.6 Error Prevention (All), AAA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/SettingsView.swift:603-607 (Remove key), 343-346, 378-382, 406, 441, 466-469; App/Sources/Extend.swift:78-82; App/Sources/Labels.swift:249-252.
- **How it happens:** Remove key is beside Save key. One wrong press empties the Keychain item, and the app never shows the key, so a new one may have to be made at Anthropic. Removing a preset also clears it from every app and website that used it (`forgetMissingPresets`).
- **Why it isn't already handled:** the December fixes made Restore default, Import and removing a student or lesson ask first; these don't, and there is no undo. AA does not require it for single items; AAA does.
- **Fix:** ask first for the key and for a preset that is in use. For the other rows an undo, or nothing, is a fair choice.

### 9. Three spoken notices cannot be turned off (2.2.4 Interruptions, AAA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/KeysAtLaunch.swift:36 and 72 (keys not allowed, at a start, at most every 20 hours); App/Sources/AppDelegate.swift:1153-1166 (menu bar full, once at each start); App/Sources/Hotkeys.swift:312-319 (shortcuts paused, at most hourly).
- **How it happens:** Someone whose menu bar is always full hears the 25-word notice at every login. Someone who chose not to allow the shortcuts is reminded about once a day for good.
- **Why it isn't already handled:** the limits on how often are deliberate and sensible, and downloads, devices, network, battery, camera, clock and updates each have a switch in Settings. These three have none.
- **Fix:** one switch beside the other announcements, "Say when the app's keys or icon are not available", on by default.

### 10. "VO" is used in Settings and the Setup Guide without saying what it means (3.1.4 Abbreviations and 3.1.3 Unusual Words, AAA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/PermissionsSection.swift:267, 269, 270 ("VO F8", "VO F", "VO Space").
- **How it happens:** A new VoiceOver user, or a sighted helper, meets these steps during setup. VO is explained only in the Lessons window (Lessons.swift:1908) and the VoiceOver Commands window (Helpers.swift:327).
- **Why it isn't already handled:** searched the Setup Guide and Settings texts for an explanation and found none.
- **Fix:** in step 1: "press VO F8 (VO is Control and Option held together)".

### 11. The Keys page is one run of 98 pickers under one heading, and the VoiceOver Commands list shows its groups to nobody (2.4.10 Section Headings, AAA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/SettingsView.swift:539-544; App/Sources/Helpers.swift:323-326.
- **How it happens:** To change the key for Doc Reader, a VoiceOver user goes through the pickers one by one; the heading rotor has one stop, "Command keys". In VoiceOver Commands the group (such as Reading or Web) is only in each row's spoken label, so it isn't on the screen and isn't a heading.
- **Why it isn't already handled:** the app's menu already sorts the same commands into submenus; the Keys page uses `Command.allCases` in source order.
- **Fix:** one `Section` with a heading per menu group in both places.

### 12. Some explanations exist only as VoiceOver hints (3.3.5 Help, AAA)
- **Severity and how sure:** LOW, certain from the code.
- **Where:** App/Sources/Lessons.swift:1941 (what R, B, H, S and the numbers do), 1961 (what each lesson teaches), 1969 (Daily Practice); App/Sources/LessonsExtra.swift:876; App/Sources/SettingsView.swift:136 (Command 1 to 9).
- **How it happens:** Someone who reads the screen by eye, or has VoiceOver's hints turned off, gets "Steer lessons with single letters and numbers" with no word on which letters, and lesson titles with no summary.
- **Why it isn't already handled:** this is the reverse of the open item in the December audit (notes that are not hints). `helpText()` notes are visible; these five are not.
- **Fix:** show the letters and the lesson summaries as `helpText()`.

### 13. After importing settings, the app restarts after 3 seconds, in the middle of its longest message (2.2.3 No Timing, AAA; 4.1.3 Status Messages, AA)
- **Severity and how sure:** LOW. The timing is certain; the loss is likely, and only when the Mac's own voice speaks (VoiceOver off, or refusing the app's announcements).
- **Where:** App/Sources/Extend.swift:288-297.
- **How it happens:** The sentence saying that privacy or safety settings in the file were left out is about 31 words, some 13 seconds by the app's estimate, and longer when lesson progress was left out too. The app ends after 3 seconds and takes its voice and its on-screen words with it. Nowhere else says that something was left out.
- **Why it isn't already handled:** the wait is a fixed 3 seconds. VoiceOver itself goes on speaking after the app ends, so with VoiceOver the message should survive.
- **Fix:** show the result in an alert with one button, and restart when it is pressed.

## The AA fixes of December

Checked in the code, and still in place: help text in the ordinary text colour (Helpers.swift:110); a permission that turns to allowed is said and its row keeps one button; the Setup Guide says when the shortcuts are allowed; Restore default and Import ask first and Escape cancels; swapping keys is said; search results are said after a pause; choices written out as radio buttons; every lesson key has a button, and the letters can be turned off; the Typing Trainer shows mistakes; the second-level headings. The key names that follow the keyboard are in place everywhere except the Setup Guide (finding 1). Nothing that changed in these files since 9 December broke an AA criterion. Findings 6 and 7 are AA points that December's check did not list.

## Every AAA criterion

- **1.2.6 Sign Language:** does not apply. No recorded video or audio in these windows.
- **1.2.7 Extended Audio Description:** does not apply, same reason.
- **1.2.8 Media Alternative:** does not apply, same reason.
- **1.2.9 Audio-only (Live):** does not apply. No live audio in these windows.
- **1.3.6 Identify Purpose:** does not apply to native windows, which have no markup; the standard controls give their roles. The two installer pages have no landmark, which matters little on a page of four paragraphs.
- **1.4.6 Contrast (Enhanced):** partly; needs a person for two things. These windows set no text colour of their own. Measured in December, light and dark: help text 14.5 and 12.3 to 1, labels 16.6 and 12.9, button names 11.0 and 9.2, menu values 12.9 and 11.1, all above 7. Practice web page: black on white 21 to 1; links about 9.4 to 1 if WebKit's usual blue (from knowledge). To check by eye: the grey example text in the two search fields (Palette.swift:81, Helpers.swift:313), usually about 1.8 to 1 on white (from knowledge, not measured), and the Settings sidebar, 4.3 to 1 in an off-screen picture the December audit itself does not trust. Both are the Mac's own colours.
- **1.4.7 Low or No Background Audio:** does not apply. No recorded speech.
- **1.4.8 Visual Presentation:** fails in part, and a full pass would work against macOS. Text is not justified, and Settings scrolls downwards only. There is no choice of colours, no 1.5 line spacing, and help lines run to roughly 85 characters where 80 is the limit (estimated from 560 points). Standard Mac windows offer none of this; the Doc Reader does for documents.
- **1.4.9 Images of Text (No Exception):** passes. No pictures of text; symbols sit beside words.
- **2.1.3 Keyboard (No Exception):** passes. Only standard controls; no click-only or drag-only action found. Tab reaches every control only with the Mac's Keyboard navigation on, which is a system setting.
- **2.2.3 No Timing:** fails. Findings 2, 4, 5 and 13. The One-Minute Challenge is timed by its nature, and the same keys can be practised without a clock. "Keep this sound setting?" goes back after 60 seconds as a safety net, and can be turned off.
- **2.2.4 Interruptions:** partly. Most announcements and the update offer have switches; three do not (finding 9).
- **2.2.5 Re-authenticating:** does not apply. No sign-in or session.
- **2.2.6 Timeouts:** passes. Nothing is lost by doing nothing, except an unconfirmed sound change, and that question says its 60 seconds.
- **2.3.2 Three Flashes:** passes in these windows. One setting on the Low vision page needs a person: with the focus frame on, "Flash the focus frame when it moves" (on by default) dims and brightens it at every move, up to about six times a second while VO Right Arrow is held (LowVision.swift:215, 255-260), with no limit on the rate. The frame itself is off by default. A limit of two a second would settle it. The frame belongs to the other reviewer's part.
- **2.3.3 Animation from Interactions:** passes. No motion animation in these windows.
- **2.4.8 Location:** passes. The sidebar's selection and a heading name the category; lessons, practice and the tutorial say which step of how many.
- **2.4.9 Link Purpose (Link Only):** passes. Every link names where it goes.
- **2.4.10 Section Headings:** partly (finding 11). All other windows have headings per section.
- **2.4.12 Focus Not Obscured (Enhanced):** partly; needs a person. The app's captions and spoken-words strip lie over other windows and can cover the focused control. The user turns them on or off, and captions can move to the top.
- **2.4.13 Focus Appearance:** passes by the exception for an unchanged system focus ring; its look needs a person.
- **2.5.5 Target Size (Enhanced):** passes by the exception for unchanged standard controls. They are smaller than 44 by 44 points; making them that large would go against macOS. No custom small targets found.
- **2.5.6 Concurrent Input Mechanisms:** passes. Nothing limits keyboard, pointer or voice.
- **3.1.3 Unusual Words:** partly. The Lessons window has "Words to know"; Settings and the Setup Guide do not (finding 10).
- **3.1.4 Abbreviations:** fails in part. VO in setup (finding 10); API and OCR are not spelled out either, though OCR's title explains what it does.
- **3.1.5 Reading Level:** passes as an estimate. A Flesch-Kincaid count of the English texts gives about grade 5 to 7 for Settings, the Setup Guide and Lessons, and lower for the rest. A few single sentences reach 14. Translations not measured.
- **3.1.6 Pronunciation:** does not apply. No word found whose meaning depends on how it is said.
- **3.2.5 Change on Request:** passes. Windows open when asked for; the update offer can be turned off; the Setup Guide opens at each start until Done; an import says beforehand that the app will restart.
- **3.3.5 Help:** partly. Nearly every setting has a visible note; findings 1, 3 and 12 are the gaps.
- **3.3.6 Error Prevention (All):** partly. Restore, Import, and removing a student or lesson ask first; the API key and single rows do not (finding 8).
- **3.3.9 Accessible Authentication (Enhanced):** passes. The app has no sign-in; the API key can be pasted. The password during installation is asked by Apple's Installer.

## Read and found sound

**Read in full:** SettingsView, PermissionsSection, SetupGuideView, Helpers, Palette, Extend, Hotkeys, Commands, AppDelegate, LessonsExtra, Practice, TypingTrainer, Announcer, SoundSafety, LowVision, Preferences, KeysAtLaunch; docs/AUDIT-2026-12-09.md; both installer pages. Lessons.swift too, except that very long lines between 660 and 960 (lesson texts) were read cut at 700 characters.

**Read in part:** Controller.swift (the status summary, saving a preset, running a command), Labels.swift (only the section shown in Settings), and, by search only, Updater.swift, build.sh and the string catalog.

**Not judgeable from code, needs a person:**
- The focus ring, and where the keyboard goes when a pressed button is replaced (Start and Stop in the tutorial and Practice, the lesson list when a lesson starts).
- The installer pages in Dark Mode: they set no colours, so if Installer draws them on a dark background the text could be black on dark. This is a guess; I don't know what Installer does.
- Whether findings 4, 5 and 13 are heard as cut off at the user's own speaking speed.
