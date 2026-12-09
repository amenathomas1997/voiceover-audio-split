# Contributing

Thank you for helping. VoiceOver Audio Split is built for and with blind and low-vision Mac users, so feedback from people who use VoiceOver every day is the most valuable contribution of all.

## Reporting problems and ideas

- **Bugs:** open an issue with the **Bug report** form. Each field is a plain text box, so it works well with VoiceOver. The most useful details are what you pressed, what you heard, and what you expected.
- **Ideas:** use the **Feature idea** form.
- **Shortcuts** that do nothing or clash with VoiceOver: use the **Keyboard shortcut problem** form.
- **Translations:** use the **Translation fix or new language** form. No code needed.
- **Beta testers:** after going through the [testing checklist](docs/TESTING.md), send results with the **Beta test report** form.
- **TestFlight testers** can also send feedback from the TestFlight app.
- **Security problems:** please email instead of opening an issue (see [SECURITY.md](SECURITY.md)).

## Building the app

You need macOS 14.2 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) **2.45.4**, the version CI uses. For example:

```bash
brew install xcodegen
```

1. Generate the Xcode project. Run this again after adding, renaming or removing files:
   ```bash
   cd App && xcodegen
   ```
2. Open `App/VoiceOverAudioSplit.xcodeproj`, choose your own team under Signing & Capabilities, and run.
3. Development builds use the app ID `com.fullcircleat.VoiceOverAudioSplit.debug`, so they never clash with an installed copy. macOS asks for permissions separately for a development build.

To build an installer package that puts the app in Applications, run `./build.sh` (without `sudo`); see the README's "Installer package" section.

Run the tests with Product > Test, or:

```bash
xcodebuild -project App/VoiceOverAudioSplit.xcodeproj -scheme VoiceOverAudioSplit -destination 'platform=macOS' test
```

The tests run inside a development copy of the app on your own Mac, and they stay out of your way while you work: under tests the app says nothing aloud, plays its sounds silently and puts no window on the screen (`UnderTests`, in `Helpers.swift`). Keep it so. Speak through `Announcer`, play sounds through `Tones`, and show a window with `putOnScreen(takingKeyboard:)`, never with `orderFront`, `makeKeyAndOrderFront` or `orderFrontRegardless` directly. A test during which one of the app's windows is on the screen fails (`Tests/QuietTestRun.swift`). Nor may a test bring up a question from macOS. Read and save the Anthropic key through `APIKey` only: under tests it answers "no key" without asking the keychain, because to the keychain the test copy is another app than the installed one, and asking puts a keychain question on your screen that the test then waits on. A SwiftUI view can be tested without showing it: put it in an `NSHostingView` in a window that is never shown, as `Tests/SettingsTests.swift` does.

To check text recognition and the online services without permission prompts, use a development build:

```bash
open -a "App/build/dd/Build/Products/Debug/VoiceOver Audio Split.app" --args --check-online
```

## Where things are

The [README](README.md#project-layout) describes each file. In short:

- **Audio:** `Splitter.swift` captures sound, and `Mixer.swift` routes and processes it.
- **Commands:** `Commands.swift` lists every command and its key, `Hotkeys.swift` turns key presses into commands, and `Controller.run(_:)` carries them out.
- **Windows:** each one is a SwiftUI view, such as `SettingsView`, `DocReaderView` and `AudioHubView`, opened from `AppDelegate`.

**Adding a command:**
1. Add a case to `Command`, with a title. Every letter key is taken, so most new commands have no default key (`nil`); people can give them one in Settings. A default key must not already be used; the tests check this.
2. Handle it in `Controller.run(_:)`.
3. Add a menu item to the submenu it belongs in, in `AppDelegate.menuNeedsUpdate`. Keep the top of the menu for the split.
4. If it has a key, add a line to the setup guide's shortcut list and the README's shortcut table. Describe it in the README either way, and add a step to `docs/TESTING.md`.

## Threads: what must never wait

The app runs all day, and every key pressed on the Mac passes through it. Twelve rules keep it from getting stuck, slowing the Mac down, ending by itself or running on unnoticed; each one comes from a fault that reached users, or would have.

1. **The main thread never asks the sound system, another app, or the camera for anything.** Those can take seconds (a wireless headset asleep, the Mac just woken, an app showing a beach ball), and once took for ever. Core Audio calls go on `AudioSystem.queue` or a queue of their own; the main thread reads `AudioSystem.known`. AppleScript and accessibility questions to other apps go on a background queue. The slow calls check in with `MainThreadRule.check`, which writes any slip to the log and the diagnostics report.
2. **Nothing that waits to be answered is opened from the main queue.** A menu, an alert or a save panel opened inside `DispatchQueue.main.async` (or a `Task` on the main actor) stops the main queue until it is closed. Use `MainRunLoop.perform` to get to the main thread for anything that may open one.
3. **No sound engine is left running, and nothing loops.** An `AVAudioEngine` is made, started and stopped on a queue of its own and stopped when it has nothing to play. Silence and live tones are written as they play (`KeepAudioAwake`, `LiveTone`), never looped through a player. A "configuration changed" notice from an engine is not proof that it stopped: opening an engine can set one off by itself, so check that sound is still arriving before starting afresh, or each fresh start sets off the next (`VoiceCommand.microphoneChanged`).
4. **Off the main thread, the app never asks about its own windows.** macOS answers an accessibility question about this app's own windows inside the app, on the thread that asked, and SwiftUI stops the app when that isn't the main thread (three crash reports from a tester, with automatic image descriptions on and the VoiceOver cursor in Settings). Ask what is at a place on the screen with `AX.element(atMiddleOf:)` only: off the main thread it looks at whose window the place is in first (`ScreenPlace`) and answers nothing for the app's own. A window that lets clicks through is made with `overlayWindow()`, which tells `ScreenPlace` about it.
5. **A sound handed to a player is kept.** A player frees a sound when it is stopped, and the sound system has read one after that, two seconds after a wake, which ended the app. `Tones.start` holds the last few; play sounds through `Tones`.
6. **Work that only matters to someone listening waits while nobody is there.** A repeating check (asking VoiceOver where its cursor is or what it said, looking for a camera or microphone coming on) starts with `guard !Away.isAway`: the Mac asleep, its screen locked, or another user in front. Several features asking VoiceOver the same thing share the answer for a moment (`VoiceOverText.cursorBounds`).
7. **Nothing a person starts is without an end.** A camera is opened through `CameraFeed` (with a `limit:` if it waits for something that may never come) or with a `CameraLimit` of its own, so it goes off at sleep and at the lock. A wait for an answer that has no limit of its own gets one with `TimeLimit.wait`. Something that runs until it is switched off (captions, a recording) says so again now and then, or ends itself when it is plainly forgotten.
8. **Reading a file is not for the main thread.** Read and lay out a document on a queue, with a counter so a load that was overtaken is dropped (`DocReaderModel.open`), and say "still working" if it takes more than a moment (`StillWorking`).
9. **What nobody asked for is asked of another app sparingly.** Every question to another app is answered on that app's main thread, in turn with VoiceOver's own questions to it. The tones once asked the app in front about every notification it sent, as fast as the answers came, and VoiceOver was slow in Mail's message list whenever the app was running (a sample showed the app waiting on Mail 73 percent of the time). Anything that questions another app by itself, on a timer or on that app's notifications, goes through `Sparing` (Sparing.swift): `Sparing.ask(target) { … }`, or `mayAsk` before and `asked` after, with `Sparing.key(pid)` for an app, or a bundle ID for scripts, as the target. A round of questions is then followed by a rest in proportion to how long it took, and all features share one budget for each app. Decide what a skipped round means for the caller: it must look like "not looked at yet", never like "nothing there". A command the user started asks freely.
10. **A microphone is opened by name.** Asking an `AVAudioEngine` for its `inputNode` gets the Mac's own microphone setting ready, before another device can be chosen. When that setting is a Bluetooth headset's microphone (AirPods become it the moment they connect), the headset goes into call mode and back, and all sound drops out for most of a second; voice commands did this every two minutes. Listen through `MicrophoneTap` (MicrophoneTap.swift), which names its device before anything is made ready. Only something that is asked to use the Mac's own microphone setting (Microphone check) may use an engine's input. `--check-microphone` in a development build opens the microphone as voice commands do; read it beside `bluetoothd`'s "coexChanged" lines in the system log, where `hfp:1` is call mode. It also logs how loud what arrived was; with `--long` it listens for twelve seconds, and with `--wired` it opens the first USB microphone instead. (It opens nothing unless that copy of the app already has microphone permission; `--ask` makes it ask, which puts a macOS question on the screen.)
11. **The clipboard is read off the main thread.** What was copied is fetched from the app that copied it, and that can take as long as that app likes (a big range of a spreadsheet, an app showing a beach ball); read on the main thread, the menu and every shortcut waited, and past 45 seconds the watchdog restarted the app. A tool takes the clipboard with `Clipboard.take`, which answers on the main thread with the text, with nothing, or with the news that it is marked secret; a password is never handed to a tool.
12. **An app's windows are listed with `AX.windows(of:)`.** The plain list (`kAXWindowsAttribute`) holds only the windows on the Space in front: none at all for an app on another Space, or with the user in a full-screen app. The app's main and focused windows still answer from there. Asking the list alone, "mute me" said no meeting was open from inside one. And an app with no window in reach is not the same as nothing being open: say which it is.

`python3 App/Tools/check_thread_rules.py` checks the source for these (CI runs it). When it fails on something new, check the new code against the rule it names, then raise the count for that file in the script. It counts, file by file, what the rules are about: waits on the main thread, direct calls to the sound system, audio engines and players, menus and dialogs that wait, cameras opened, an engine's `inputNode`, files read where they stand, and things that repeat. It refuses outright a looping sound, a sound-system listener on the main thread, a statement that adds up more than six parts (the build machine's compiler gives up on those), and small grey help text (use `.helpText()`: 10-point grey is under the contrast WCAG asks for). A count only says that something new of that kind has appeared. Whether the new code keeps the rule is checked by reading it: that a repeating check waits while nobody is there (rule 6), that a file is read off the main thread (rule 8), that another app is asked sparingly (rule 9), that the clipboard is read through `Clipboard.take` (rule 11) and windows listed with `AX.windows(of:)` (rule 12).

Development builds have self-checks that run in the real app and write their results to the log; each quits by itself: `--check-launch` (an ordinary start: what the main thread was caught waiting on), `--check-keys`, `--check-watchdog`, `--check-watchdog-modal`, `--check-keep-awake`, `--check-settings-load`, `--check-own-window` (a question about the app's own window from a background thread: it must find nothing, and the app must stay), `--check-tones-kept` (three beeps, still held after their player stopped), `--check-processor` (a thread works flat out; the log must say "High processor use" and name it, and nothing is restarted), `--check-other-apps` (whether macOS lets the app read other apps' controls, and how many windows the window switcher finds: without the sandbox exception for `com.apple.axserver` in the entitlements the answers are "refused" and none), `--check-captions-quiet` (call captions with their fifteen-minute wait cut to eight seconds: with no call they turn themselves off and say so; with `VOAS_CAPTION_PIDS` set to a process that has sound running, such as `afplay` with a silent file, they stay on), `--check-refusal-notice` (for a Mac where VoiceOver is on and its AppleScript setting is off: two announcements, and after the second the Mac's voice must explain why it is speaking), `--check-split` (builds the split for a few seconds with everything turned down to nothing, and logs how sound passed through it: frames a pass, how far ahead it was written, how long it was held; add `--built-in` to build it on the Mac's own speakers when the usual output is asleep; it silences every other sound for those seconds, so not while someone is listening), `--check-chatty` (a window whose sixty labels report a hundred changes a second, none a progress bar, as Mail's message list does: the log must say the app in front is being left alone, and the last line must count a handful of questions for hundreds of changes), `--check-voiceover-start` (says nothing aloud: logs when the running VoiceOver was started, as the app can tell from inside its sandbox, beside the app's own start; compare it with `ps -o lstart= -p $(pgrep -x VoiceOver)`).

## Translations

The app is in English, Spanish, French and German. Every phrase is in `App/Resources/Localizable.xcstrings`, a String Catalog; the permission requests are in `App/Resources/InfoPlist.xcstrings`.

- **Fixing a phrase:** open the catalog in Xcode, choose the language, and edit the translation. Or open an issue with the Translation form and we'll make the change.
- **Adding a language:** in Xcode, select the project, then under Info > Localizations press Add. Xcode adds the language to both catalogs, and you translate each phrase there.
- **Placeholders:** keep `%@` (a name or text) and `%lld` (a number) exactly as they are. If your language needs them in a different order, use `%1$@`, `%2$lld` and so on. A unit test checks that every translation has the same placeholders as the English.
- **Spoken text:** most phrases are spoken by VoiceOver, so keep them short and natural, and avoid symbols and abbreviations that read badly.
- **Short lowercase phrases,** such as "move closer" or "red", are inserted into longer sentences; keep them lowercase where your language allows.

**New text in code:** wrap anything the app shows or speaks in `String(localized:)`, and write whole sentences with interpolation, such as `String(localized: "Copied \(count) phrases")`, rather than joining pieces with `+`, because word order differs between languages. Interpolate whole strings: older versions of Xcode, like the one CI uses, reject a `Substring` (such as `text.dropFirst(4)`) inside `String(localized:)`, so wrap it in `String(...)`. Don't wrap technical text such as bundle IDs, AppleScript, file paths or log messages. The build lists new phrases in the catalog automatically when you open it in Xcode.

## Accessibility rules for changes

Every change must work fully with VoiceOver and the keyboard:

- **Labels:** every control needs a text label that VoiceOver reads. Use standard SwiftUI controls.
- **No mouse-only actions:** every action needs a key or a button.
- **Feedback:** every command gives a short spoken confirmation, and a tone where it helps.
- **Testing:** test with VoiceOver on before opening a pull request, and say in the pull request what you tested.

## Pull requests

- Keep each pull request to one change, and describe what it does and how you tested it.
- CI must pass. It checks that the Xcode project matches `project.yml`, builds Debug and Release, runs the unit tests, and builds the installer package.
- Add unit tests for any logic that doesn't need hardware or permissions.

## License of contributions

The project is licensed under the [GNU General Public License version 3](LICENSE), with an [additional permission](NOTICE) that allows distribution through the App Store and TestFlight. By contributing, you agree that your contribution is licensed under the same terms, including that additional permission.
