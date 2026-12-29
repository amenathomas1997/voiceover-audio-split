# Part 2: the shell of the app, and what builds and ships it

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Read at c0c301b, 28 December 2026. Nothing was built, run or changed. Paths are relative to the project folder; Swift files are in App/Sources.

Counts: 0 HIGH, 6 MEDIUM, 10 LOW. Findings 6, 10, 11 and 16 rest partly on how macOS behaves and need a device.

### 1. A settings file with a caption size of 0 ends the app at every start
- MEDIUM, certain from the code. By effect it is a crash that comes back at every start and can't be undone from inside the app; it is not HIGH only because no file the app itself writes can hold it: the file must be damaged, hand-made or hostile.
- Where: LowVision.swift:84-86 and 112; CallCaptions.swift:324; Preferences.swift:497 and 592-599; Extend.swift:145; Controller.swift:71
- How it happens: import a .voasettings file with `captionsOn` true and `captionSize` 0 (or a text that is no number, which `store.integer` reads as 0). The app restarts, `Controller.restore()` shows the captions, and `Captions.lines` computes `Int((height - 24) / (0 * 1.25))`. `Int` of infinity stops the program. It happens again at each start.
- Why it isn't already handled: `clampLoadedValues` keeps only duckingAmount, volumeLimitLevel, balanceStep, balanceLimit and earBalance in range. Both caption keys are in `portableKeys`, and neither is in `notByFile`. The Stepper's 20...96 (SettingsView.swift:621) guards only Settings. The tests of `Captions.lines` (DecemberAuditTests.swift:1214-1216) try sizes 40 and 96 only. The division came in with b271353. The same kind of fault, with ducking, was fixed before (CHANGELOG.md:327).
- Fix: clamp captionSize to 20...96 in `clampLoadedValues`, and have `Captions.lines` return 1 when textSize is not above 0. The other numbers a file can bring that are not clamped (readerFontSize, readerLineSpacing, readerRate, focusFrameThickness, clockInterval) could be clamped there too; I found no crash from them.

### 2. The tutorial's first step turns the split off for anyone who has it on the left, and then says the opposite
- MEDIUM, certain
- Where: Palette.swift:169-170 and 181-182, 219-231; Controller.swift:206-208 and 351
- How it happens: with speech already on the left, start the tutorial. Step 1 says "press Left Arrow, to put VoiceOver in your left ear". The key toggles, so the split goes off and the app says "Audio split off". Then the tutorial says "Well done. VoiceOver is in your left ear, and other sounds are in your right ear." The last step, "press the left Arrow again, to turn the split off", now turns it on, and the tutorial says "The split is off."
- Why it isn't already handled: `commandRan` checks only which command ran, not what it did. `start()` doesn't look at `activeSide`. The Setup Guide had the same fault and was given `splitWasOn` (SetupGuideView.swift:15-18); the tutorial was not. The only test (LogicTests.swift:533) checks that the steps name real commands. The words are also wrong with the layouts "speech in both ears" and "other sounds in both ears".
- Fix: at `start()`, if a side is active, turn the split off first and say so; or finish steps 1 and 7 only when `Controller.shared.activeSide` is `.left` and nil respectively.

### 3. Closing the tutorial's window doesn't stop the tutorial: it speaks up the next time the command is used
- MEDIUM, certain
- Where: Palette.swift:185-215 and 249-274 (no `onDisappear`); AppDelegate.swift:1235-1237
- How it happens: start the tutorial, do two steps, close the window with Command W. `Tutorial.shared.active` stays true and its observer stays. Hours later, press Right Option Space for the status: 2.5 seconds on, the app says "Well done. ... Step 4. Hold Right Option and press Q, to quiet everything except VoiceOver", over the answer. It goes on so, step by step, until the tutorial is finished, the app quits, or the window is opened again and Stop Tutorial pressed.
- Why it isn't already handled: `Tutorial.shared` is used nowhere but in this view, so nothing else stops it. `ReusableWindow` lets the view go when the window closes, exactly so that `onDisappear` can stop things, but this view has none. The window's text says you can switch to other apps while you practice; it says nothing of closing it.
- Fix: `.onDisappear { if tutorial.active { tutorial.stop() } }` on TutorialView.

### 4. A built-in command takes a key away from one of "Your commands" without a word, while Settings says keys are swapped
- MEDIUM, certain
- Where: SettingsView.swift:537 and 687-704, also 175-177; Commands.swift:371-378 and 383-391; Extend.swift:73-77 and 114-118; AppDelegate.swift:1618; Palette.swift:44
- How it happens: give a script or shortcut of your own a free key. Then, under Command keys, choose that key for a built-in command. Nothing is said. The key now runs the built-in command, and your own command has no working key. The menu and the command palette still name the old key beside your command, and its picker in Settings is set to a value that is not among its choices. "Restore default keys" does the same when your command sits on a default key you had freed. So does an update that brings a new command with a default key on that place.
- Why it isn't already handled: `keyBinding` looks for the other holder only in `KeyMap.commandForKey`, which has built-in commands only, so `keyMoved` is never said. `KeyMap.update` drops the user's key when a built-in has it, but `UserCommand.key` stays saved. A test (LogicTests.swift:428-431) holds that the built-in wins; that is deliberate. That nobody is told is not mentioned anywhere.
- Fix: in `keyBinding`, when `KeyMap.userCommandForKey[newKey]` is set, give that command the old key or none and say so with `keyMoved`. After `KeyMap.update` at launch and after Restore, clear the `key` of any user command that lost it, and say which.

### 5. Both release scripts ship whatever is in the working folder, and never check that it is what was committed
- MEDIUM, certain from the scripts. I found no sign that it has happened.
- Where: build.sh:84-87 and 178-184 (`--target "$(git rev-parse HEAD)"`); App/release.sh:27-35
- How it happens: with an uncommitted edit in App/Sources (half-finished work, or another session editing the same folder), run `./build.sh publish`. The edit is built, signed, notarized and offered to every installed copy. The release's tag points at a commit without it, so the published source is not the source of the installer, and CI never saw what was shipped. `App/release.sh upload` does the same towards TestFlight.
- Why it isn't already handled: neither script calls `git status`. docs/RELEASE.md says to commit, push and see that CI passes, but as steps for a person. GitHub refuses a commit that wasn't pushed, which catches unpushed commits and not uncommitted changes. In the same place: the notes are taken only from a "## Next" section. If it has already been renamed to the version, the release goes out with no notes and no warning.
- Fix: in `publish` and in `upload`, stop when `git status --porcelain --untracked-files=no` prints anything, and also when there are untracked files under App/. In `publish`, stop when the notes from "Next" are empty.

### 6. Opening Settings can wait on a macOS keychain question on the main thread, and the watchdog then restarts the app while the user is answering it
- MEDIUM, likely; needs a device to confirm
- Where: SettingsView.swift:122; Assistant.swift:21-33 and 45-50; Watchdog.swift (45 seconds' patience for a waiting main thread, `restart` from line 290)
- How it happens: save an Anthropic key in the TestFlight copy, then change to the website's copy (or the other way round). To the keychain that is another app, so the first read puts up its password question. The first read is `@State private var hasAPIKey = APIKey.isSet`, made with the Settings view on the main thread. `SecItemCopyMatching` doesn't return until the question is answered. Meanwhile the menu, the dialogs and the announcements that go through the main thread stand still. After 45 seconds the watchdog sees a main thread that waits, ends the app and starts it again: "had stopped responding".
- Why it isn't already handled: the head comment of `APIKey.current` tells of this very question on 7 December and that "the test waits for the answer", but the cure was for tests only. `isSet` remembers the answer, which helps from the second time on. KeysAtLaunch.swift (`signedAs`) notes that the kinds of copy are signed differently. Nothing tells the watchdog about a question on the screen. What I can't tell from the code is whether macOS really asks between these two copies.
- Fix: read `APIKey.isSet` off the main thread in `.task`/`onAppear` and show "checking" until then.

### 7. A settings file can raise the volume limit to almost nothing, although it may not switch it off
- LOW, certain
- Where: Extend.swift:143, 177-181, 208-216 and 236-248; Preferences.swift:324 and 595
- How it happens: with the volume limit on at -20 dB, import a file with `volumeLimitLevel` -1. The limit stays "on" at -1 dB, which limits next to nothing. The import doesn't count it among the settings left as they were, and the "Keep this sound setting?" question, which the same change in Settings raises, doesn't come, because the value is read at the next start.
- Why it isn't already handled: `notByFile` holds only the switch `volumeLimit`. `presetsKeepingLimit` does keep a file's presets from being louder than the level now, for just this reason; the plain setting next to it was missed. No test covers it.
- Fix: in `importData`, while the limit is on, keep the lower of the file's and the present `volumeLimitLevel`.

### 8. Importing any settings file turns the speech history on again for someone who turned it off
- LOW, certain
- Where: Extend.swift:143 and 173-181; Preferences.swift:454 and 484
- How it happens: turn off speech history, then import a file, from someone else or your own older one. An export holds the default (on) too, so nearly every file has it as true. After the restart the app keeps what VoiceOver says again, and the import mentions nothing.
- Why it isn't already handled: the comment above `notByFile` says that things that keep what is on the Mac can't be turned on by a file, and `clipboardHistory` is in that list; `speechHistory` is not. It is kept in memory only, never on disk, which is why this is LOW.
- Fix: add `"speechHistory": true` to `notByFile`. For a fresh Mac nothing changes, since it is on by default.

### 9. "Key removed" is said without looking at whether the keychain removed the key
- LOW, certain that the result is ignored; how often macOS refuses needs a device
- Where: Assistant.swift:60-61; SettingsView.swift:603-607
- How it happens: with the login keychain locked and its question cancelled (or any other refusal), `SecItemDelete` fails. `save("")` returns true all the same, Settings says "Key removed" and shows none. The key is still there, and is found again at the next look.
- Why it isn't already handled: only the adding was given a check ("Key saved" was once said when it wasn't); the deleting was not, and the button doesn't look at the answer.
- Fix: for an empty key return `status == errSecSuccess || status == errSecItemNotFound`, and in the button set `hasAPIKey = APIKey.isSet` and say that it could not be removed when it was refused.

### 10. In the command palette and the window switcher, Return can run another entry than the one just announced
- LOW, likely (that the list keeps its selection while the entry still matches is how SwiftUI lists behave as a rule; not tried)
- Where: Palette.swift:83-91 and 109-112; WindowSwitcher.swift:198-202 and 231-234; Helpers.swift:289-301
- How it happens: open the palette, go into the list and move to "Quiet everything", go back to the field and type "quiet". The app says "3 commands. The first is ...", and the line under the field says "Press Return to run the first". Return runs the entry still selected in the list, not the first.
- Why it isn't already handled: `onSubmit` takes `results.first { $0.id == selection } ?? results.first`, and nothing clears `selection` when the query changes. (A new opening starts afresh: the window's content is remade.) CHANGELOG.md:199 says the point of the announcement was that Return should not run a command you had not heard named.
- Fix: `selection = nil` in both `.onChange(of: query)`.

### 11. "The menu bar is full, so the icon is hidden" is said whenever the icon can't be seen, whatever the reason
- LOW, likely; needs a device to confirm which cases macOS reports
- Where: AppDelegate.swift:881-885 and 1143-1167; Diagnostics.swift:34
- How it happens: ten seconds after the start and three seconds after any change of screens, the check asks whether the icon's window is visible. An app in full screen, the setting that hides the menu bar by itself, a locked screen or a sleeping display hide it too. If it is still so fifteen seconds later, the user is told that the menu bar is full. The diagnostics report says "no, hidden by a full menu bar" in the same cases. Said to a locked screen, it is also used up: it is said once per run.
- Why it isn't already handled: the second look after fifteen seconds was made for a menu bar still settling, not for one that is hidden. There is no `Away.isAway` here, unlike in KeysAtLaunch.swift:68, and no look at whether the menu bar itself is showing.
- Fix: do nothing while `Away.isAway`, and word it as what is known: "The VoiceOver Audio Split icon can't be seen in the menu bar right now. The app is running: press ..." The same for the diagnostics line.

### 12. Check for Updates while the offer is already open puts a second offer on top of it
- LOW, certain from the code
- Where: Updater.swift:208-231 and 265-289
- How it happens: the automatic check opens its offer while you type in another app. Without having noticed it, you say "Audio Split, check for updates" or press its key. A second dialog opens over the first; answered with Later or Download, the first is still there and asks the same again.
- Why it isn't already handled: `busy` guards the asking and the download, but is set to false (line 224) before the dialog opens. The dialog is opened through `MainRunLoop` so that other work goes on, a new check included.
- Fix: keep `busy` true until `offer` returns (`install` sets it again itself).

### 13. The tutorial's "Well done" cuts off the answers it teaches you to listen to
- LOW, certain from the code
- Where: Palette.swift:221-230; Controller.swift:288-306
- How it happens: step 3 says to press Space "to hear what's on". The status is a list of up to ten parts. After 2.5 seconds "Well done. That's the status summary" replaces it, so the learner hears the beginning only.
- Why it isn't already handled: the comment says the command's own announcement should come first, but the wait is fixed. A new announcement cuts off the last; KeysAtLaunch.swift says so, and waits on `Announcer.speakingUntil` for it.
- Fix: wait until `Announcer.speakingUntil` has passed (with 2.5 seconds as the least), as KeysAtLaunch does.

### 14. Clear in the Clipboard History window speaks twice, and the second cuts off the first
- LOW, certain
- Where: ClipboardHistory.swift:54-57 and 136-140
- How it happens: press Clear. `history.clear()` says "Clipboard history cleared." and the button says "Cleared" right after, so "Clip... Cleared" is heard.
- Why it isn't already handled: `clear()` announces for the voice command too; the button's own words were left in.
- Fix: remove the `Announcer.say` in the button.

### 15. After a restart by the watchdog with the microphone still muted, the reason for the restart is cut off
- LOW, certain from the times in the code, rare
- Where: Watchdog.swift:352-354; Controller.swift:75-80
- How it happens: "VoiceOver Audio Split had stopped responding, so it has started itself again." begins four seconds after the start, and "Your microphone is still muted from last time" at six seconds, two seconds into it.
- Why it isn't already handled: only the shortcuts' reminder waits for others to finish.
- Fix: let the microphone notice wait on `Announcer.speakingUntil` in the same way.

### 16. Siri may be able to have the calendar read aloud, or the microphone unmuted, on a locked Mac
- LOW, a guess until tried on a device
- Where: AppActions.swift:49, 53 and 59-73; Agenda.swift:85-109. (AppActions.swift was not in my list; I read it for control from outside.)
- How it happens: with macOS set to allow Siri while locked, someone at the locked Mac says "What's next on my calendar with VoiceOver Audio Split". The app says the event's title and time aloud. The action for the microphone turns it on again.
- Why it isn't already handled: `RunSplitCommand` sets no `authenticationPolicy`, and as far as I know Apple's default is to allow it always. `Agenda.whatsNext` and `toggleMicrophone` don't look at whether the screen is locked. Whether Siri on the Mac runs another app's action while locked is what must be tried.
- Fix: `static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication`, or refuse `whatsNext`, `watchWindow` and unmuting while the screen is locked.

## Read and found sound

Read in full: AppDelegate, Hotkeys, Commands, KeysAtLaunch, Watchdog, Updater, Preferences, SettingsView, PermissionsSection, Palette, WindowSwitcher, Diagnostics, ThreadRules, Extend, Net, SetupGuideView, HistoryView, ClipboardHistory (.swift), ObjCExceptions.h/.m, BridgingHeader.h, AppActions.swift, Info.plist, the entitlements, App/project.yml, build.sh, App/release.sh, Installer/ (both scripts and the pages), .github/workflows/ci.yml, and the three check scripts in App/Tools.

No defect found in:
- **The keyboard listener:** pairing of key down and key up, repeats, the layer, answer keys, the hand-over to lessons with its time limits, secure keyboard entry.
- **The watchdog's judgement:** waiting against working, sleep, modal loops, the ten minutes between restarts (finding 6 is about what it is not told).
- **The updater's checks before anything is opened:** host and path, size, SHA-256, Developer ID team, notarization, and that the installer's own version is newer. A wrong or hostile answer gets no further than a refused download.
- **Outside control:** Info.plist has no URL scheme. Your Commands runs only scripts that lie in the app's scripts folder, and Shortcuts by name.
- **Logs and reports:** the log takes no text of the user's in the lines I read, and the diagnostics report leaves out `personalKeys` and the API key. The Debug-only checks do log what they read on the screen (AppDelegate.swift:454); they are not in a release build.
- **CI:** XcodeGen is checked by its hash, the project against project.yml, and I found no step that passes without testing.
- **notarytool:** if notarizing is refused, `stapler staple` fails and `set -e` stops the script before publishing.

Looked into and dropped:
- `pkill -x` in the installer's preinstall with a name longer than 16 characters: `pgrep -x` with that name finds the running app on this Mac, so it works.
- A phrase marked "stale" in the catalog is skipped by one check and counted by the other: there is one such phrase, and it is used only in a Debug self-test.
- An automatic preset writing old values over an import in the three seconds before the restart: too little time and too little effect.

Not judgeable from the code:
- Whether the shortcuts come back when the Accessibility permission is taken away and given back while the app runs. The listener is then only switched on again every ten seconds (Hotkeys.swift:323-331), never made anew. docs/TESTING.md:138 does this but checks only that the notice goes away, not that a shortcut works afterwards. Worth adding to that step.
- Whether macOS puts the listener ahead of VoiceOver in every case.

Not read: App/Tools/make_icon.swift (draws the icon; not part of a build's result), and the test files beyond the places named above.

Seen outside my part: Controller.swift:743 adds " are playing" in English in every language.
