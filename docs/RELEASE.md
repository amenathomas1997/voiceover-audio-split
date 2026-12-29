# Releasing VoiceOver Audio Split

Text to paste into App Store Connect, and the steps for the TestFlight beta (open to anyone, by a public link) and the App Store.

## 1. Before each upload

1. In `App/project.yml`, set a higher `CURRENT_PROJECT_VERSION`. The date and time works well, for example `202610221631`. For a new public version, also raise `MARKETING_VERSION`, for example to `1.1`. Then run `xcodegen` in `App/`. Change these in `project.yml`, not in Xcode: the Xcode project is made from that file, so a version, display name or category typed into Xcode's General tab is lost the next time the project is made. (The app's name and category come from `App/Resources/Info.plist`, whatever the General tab says.)
2. Make sure CI passes on the commit.
3. Run `App/release.sh upload`. An archive made in Xcode itself is the full copy, which App Review refuses (section 10).
4. Add a section for the version to `CHANGELOG.md`.

Keep the Mac open and unlocked from the first step to the last, about twenty minutes. Both `./build.sh publish` and `App/release.sh` read the keychain, and a locked screen closes it; closing the lid locks the screen. Both scripts stop at once on a locked Mac and say so. They do because of what happened on 1 December 2026: the upload, tried on a locked Mac, failed with "Failed to Use Accounts", and Xcode dropped its Apple account from its list. If an upload fails that way on an unlocked Mac, open Xcode > Settings > Accounts: if the account is gone, add it again. The stop was needed on 6 December 2026: the screen had locked itself nine minutes after the release of 1.4.6 was asked for, `./build.sh publish` stopped at once, and nothing was harmed; the release ran once the Mac was unlocked, in under four minutes for both steps.

## 2. App Store Connect: app information

- **Name:** VoiceOver Audio Split
- **Subtitle (up to 30 characters):** Audio control for VoiceOver
- **Category:** Utilities. Secondary category: Productivity.
- **Privacy policy URL:** https://github.com/amenathomas1997/voiceover-audio-split/blob/main/PRIVACY.md
- **Support URL:** https://github.com/amenathomas1997/voiceover-audio-split#readme (public, with the feedback email; opening an issue would need a GitHub account)
- **Contact email:** amena.thomas@fullcircleat.com
- **Copyright:** 2026 Full Circle AT LLC
- **License agreement:** choose a custom agreement and paste the text from [LICENSE-AGREEMENT.md](LICENSE-AGREEMENT.md). It keeps the GPL's rights and adds the terms Apple requires.
- **Promotional text (up to 170 characters):** VoiceOver's speech in one ear, everything else in the other. Plus sound control, reading tools and spoken VoiceOver lessons, all from the keyboard.
- **Keywords (up to 100 characters):** voiceover,screen reader,blind,low vision,accessibility,audio,split,speech,braille,lessons,hearing
- **Description** (of the copy for the App Store, which has no command that reads other apps' controls: see section 10):

> VoiceOver Audio Split puts VoiceOver's speech in one ear and everything else in the other, like the audio split in JAWS. Listen to a meeting, a video or music while VoiceOver keeps talking. It also brings favorite features from JAWS, NVDA and SuperNova to the Mac, and every one of them works from the keyboard.
>
> AUDIO SPLIT
> • Speech in one ear and other sounds in the other, or speech in both ears with other sounds in one.
> • Adjust the balance between speech and other sounds with one key.
> • Calls from Zoom, Teams and FaceTime can stay in both ears or follow the split.
> • Send VoiceOver to a separate device, such as a speaker or a second headset.
>
> CONTROL YOUR MAC'S SOUND
> • Quiet everything except VoiceOver, instantly.
> • Set the volume, ear and tone of individual apps.
> • Switch output devices, and mute every microphone with one key.
> • Presets that switch automatically for each app or website.
> • Keep audio awake, so headphones don't cut off VoiceOver's first words.
>
> HEARING AND CLARITY
> • A speech clarity boost, a leveler for loud media, a volume limit, one-ear mode and ear balance.
> • A hearing profile, from an audiogram or a two-minute listening test, boosts the frequencies you hear less well in each ear.
>
> CALLS AND MEETINGS
> • Call captions show what the other people say in large print, recognized on your Mac.
>
> SPEECH AND READING
> • Speech history, captions of what VoiceOver says, and system status on demand.
> • Doc Reader: large-print reading with the spoken word highlighted, in high-contrast colors.
> • Scan and Read: read printed text with the camera.
> • Screen OCR: read and click text in apps built without accessibility, in shared screens and in videos.
> • Watch a window VoiceOver can't read, and hear when its text changes.
> • An audio hub for radio, podcasts, audiobooks and news.
>
> EVERYDAY TOOLS
> • Read barcodes, QR codes and medicine labels with the camera, identify colors and light, and find an object or a word on a sign.
> • What's next on your calendar, with its meeting link opened for you.
> • Timers and reminders, a clipboard history and a resource monitor.
> • Check Word documents and PDFs for accessibility problems, and make accessible PDFs from scans.
> • Save text as a braille file (.brf) for embossers and notetakers.
> • Record the screen with the Mac's sound and VoiceOver.
> • Hear when an app uses the camera or microphone, a download finishes or a device connects.
>
> LEARN VOICEOVER
> • VoiceOver Lessons: 30 spoken lessons from the very beginning, up to Mail, Pages, Numbers, Keynote, Safari, Messages, Zoom, Teams and braille displays.
> • Learn on your own, with feedback and hints, or with a trainer and a session report.
> • Daily practice on a schedule, and a one-minute challenge.
> • VoiceOver practice and a talking typing trainer.
>
> VOICE COMMANDS
> • Say "Audio Split" and a command, such as "quiet everything" or "what time is it?". Speech is recognized on your Mac.
> • Or use Siri and Shortcuts.
>
> OPTIONAL AI
> • Describe images and videos, ask questions about what's on screen, or identify money, with Apple Intelligence on your Mac, or with Claude and your own Anthropic API key. Everything else works without it.
>
> BUILT FOR THE KEYBOARD
> • The main commands are Right Option and a key. You can change any key, and give a key to any other command. A command palette finds every command by typing, and a setup guide walks you through each permission.
>
> PRIVATE BY DESIGN
> • No accounts, no analytics, no tracking. Audio is processed on your Mac and never recorded.
>
> Available in English, Spanish, French and German. Free and open source under the GNU General Public License.

### What's New in This Version (for an update)

For 1.3:

> New in 1.3:
> • Progress bar tones: a short tone rises as a progress bar fills, so you can hear a download or an installer move along.
> • Indentation tones for reading code, and a command that says how far a line is indented.
> • Watch a window: for a window VoiceOver can't read, hear when its text changes.
> • What's Next: your next calendar event, and its Zoom, Teams, Google Meet, Webex or FaceTime link opened for you.
> • Siri and Shortcuts: "Hey Siri, speech left with VoiceOver Audio Split", or add any of fourteen commands to a shortcut.
> The new tones are off until you turn them on in Settings, under Everyday tools.

## 3. App privacy ("nutrition label")

Answer **Data Not Collected**. The app has no accounts, analytics or tracking, and the developer receives no data. Optional features send requests directly from the user's Mac to third-party services, using the user's own API key for Anthropic. Those aren't collected by the developer. See PRIVACY.md.

## 4. TestFlight: beta app description

> VoiceOver Audio Split puts VoiceOver's speech in one ear and every other sound in the other, like the audio split in JAWS. It also lets you control your Mac's sound from the keyboard: quiet everything but VoiceOver, set the volume of individual apps, switch output devices, mute the microphone, and use presets that switch automatically for each app or website.
>
> It adds hearing and clarity options, speech on demand and speech history, large-print reading and captions, camera text reading, and an audio hub for radio, podcasts, audiobooks and news. Everyday tools read barcodes, QR codes, medicine labels and money, check documents for accessibility, and save braille files. Alerts tell you when an app uses the camera or the microphone.
>
> VoiceOver Lessons teach VoiceOver from the very beginning in 30 spoken lessons, up to Mail, Pages, Numbers, Keynote, Safari, Zoom and Teams, with a mode for learning on your own and one for learning with a trainer. VoiceOver practice and a talking typing trainer help you build speed. Voice commands work hands-free: say "Audio Split" and a command, recognized on your Mac.
>
> Everything works from the keyboard with Right Option and a key, and a setup guide walks you through each permission. Spanish, French and German are included.

## 5. TestFlight: what to test

> Please try the split with headphones: Right Option + Left Arrow or Right Arrow. Then try Right Option + Space to hear what's on, and Right Option + M for the menu, where everything else is grouped in submenus.
>
> New in this build: VoiceOver Lessons (in the menu under Learning), with a spoken welcome that asks whether you're learning on your own or with a trainer. Voice commands: turn them on in Settings, under Voice command, then say "Audio Split, what can I say?" or "Launch VoiceOver training". Many fixes from a full code review, including lessons working with Caps Lock as the VO key, and copy and paste in text fields.
>
> We'd especially like to hear how it works with your headphones, during Zoom, Teams or FaceTime calls, with your own VoiceOver settings, and how the lessons work for someone new to VoiceOver. Send feedback from the TestFlight app, or email amena.thomas@fullcircleat.com.

## 6. Beta App Review and App Review: notes

The **Review Notes** box holds 4,000 characters. Paste the short version into it, and attach the full version below it as a text file (App Review Information > Attachment). Reviewers often ask about these permissions. Both describe the App Store copy (section 10).

### Short version, for the Review Notes box

> VoiceOver Audio Split is an accessibility tool for blind and low-vision people who use the VoiceOver screen reader. It runs in the menu bar: open its menu with Right Option + M. A setup guide opens on first launch. There is no account or sign-in, and nothing to buy.
>
> To test: open the menu (Right Option + M), choose Speech Left, and play any audio. With VoiceOver on (Command + F5), VoiceOver's voice moves to the left ear and other audio to the right. Also try menu > Learning > VoiceOver Lessons, and the command palette (Right Option + Return, type "battery", press Return). AI features that use the user's own Anthropic API key can be skipped; everything else works without one.
>
> Why each permission is needed:
> - Accessibility: global shortcuts with the right Option key so a blind person can use the app from anywhere without a mouse (only the app's own shortcuts are acted on; other keys pass through and are never stored); and clicking the text the user chose in Screen OCR. The app does not read other apps' controls.
> - System audio recording (Core Audio process taps): VoiceOver's speech and other apps' sound are captured separately and played straight back into different ears; call captions recognize call audio on the Mac. Nothing is recorded or stored.
> - Apple Events to VoiceOver (temporary exception for com.apple.VoiceOver): VoiceOver ignores announcements from background apps, so the app asks VoiceOver to speak its status messages in the user's own voice, and reads VoiceOver's last phrase and cursor position for speech history, captions and the focus frame, with VoiceOver's documented AppleScript commands.
> - Apple Events to Safari and Chrome (temporary exception): only if the user sets presets for websites (the current tab's address switches the audio preset) or does the Safari lessons (which check the page the learner opened). Addresses are not stored or sent.
> - Screen recording: only when the user asks to describe an image or video, read the front window's text or watch it for changes (recognized on the Mac), use Screen OCR, or record the screen (saved in the user's Movies folder; the microphone is left out unless the user turns it on).
> - Microphone and Speech Recognition: a five-second microphone check; optional voice commands (off by default, recognized on the Mac only); the user's voice in a screen recording if turned on. Audio is never stored or sent.
> - Camera: reading text, barcodes, colors, light and finding objects, all on the Mac. Pictures are never saved; one picture goes to Anthropic only for the optional money identifier, with the user's own key and consent.
> - Downloads folder (read-only): Settings > Voice and announcements > "Say when a download finishes", and menu > Everyday Tools > Open Latest Download. Movies folder: menu > Everyday Tools > Record the Screen saves the user's own recordings there, and Open the Recordings Folder opens them. User-selected files: opening documents and saving text where the user chooses.
> - Network: optional lookups (Wikipedia, weather, Open Food Facts), internet radio, podcasts, audiobooks and news, and optional AI requests with the user's own Anthropic API key. With Apple Intelligence, the AI features run on the Mac.
> - Calendars (full access, read only): menu > Everyday Tools > What's Next on My Calendar reads the coming week's events on the Mac, only when the user asks, to say the current and next event; asked again, it opens that event's meeting link (https links to Zoom, Teams, Google Meet, Webex or FaceTime only). Nothing is stored or sent, and the calendar is never changed.
> - Siri and Shortcuts actions (App Intents) run the same commands as the keyboard shortcuts.
> - Notifications: timers and reminders the user sets.
> - This build doesn't download or install code; updates come only through the App Store.
>
> The attached file explains each item in more detail.

### Full version, to attach as a file

> VoiceOver Audio Split is an accessibility tool for blind and low-vision people who use the VoiceOver screen reader. It runs as a menu bar app. Open its menu with Right Option + M; a setup guide opens on first launch.
>
> Why each permission is needed:
> - Accessibility: global keyboard shortcuts with the right Option key, so users can control the app from anywhere without a mouse. Only the app's own shortcut keys are acted on; all other keystrokes pass through untouched and are never stored. The permission is also used to click the text the user chose in Screen OCR. The app does not read other apps' controls. During VoiceOver Lessons, VoiceOver practice and the typing trainer, which the user starts, key presses are caught only while that window is in front, so the user can practice them; nothing typed is stored.
> - System audio recording (Core Audio process taps): VoiceOver's speech and other apps' sound are captured separately and played back immediately into different ears. Nothing is recorded or stored.
> - Apple Events to VoiceOver (com.apple.security.temporary-exception.apple-events for com.apple.VoiceOver): VoiceOver ignores accessibility announcements from background apps, so the app asks VoiceOver to speak its status messages ("Speech left, other sounds right") in the user's own VoiceOver voice. It also reads VoiceOver's last phrase and cursor position for speech history, captions and the focus frame. These are VoiceOver's own documented AppleScript commands. No other app is controlled.
> - Screen recording: only when the user asks to describe the image under the VoiceOver cursor, read the text in the front window (on-device text recognition, for shared screens in meetings and apps without accessibility), describe a video frame, or record the screen. Screen OCR, which the user starts, takes one picture of the front window or the screen and recognizes its text on the Mac; the arrow keys then move through the lines and Return clicks the text in the app (a click made with the Accessibility permission, after checking that the window is still there and nothing covers it). The keys are held only while that mode is on, and it ends by itself after a click, after two minutes without a key, and on sleep or lock. Record the Screen, which the user starts and stops with one command, saves a movie in the user's Movies folder; the microphone is left out unless the user turns it on in Settings, and each recording says as it starts whether it is included.
> - Calls and meetings: call captions, which the user turns on, listen to the call apps' sound with a Core Audio process tap and recognize speech on the Mac (SFSpeechRecognizer, on-device only); nothing is recorded, stored or sent.
> - Notifications: timers and reminders the user sets are spoken, and also posted as notifications.
> - Calendars (full access, com.apple.security.personal-information.calendars): "What's Next" reads the coming week's events on the Mac, only when the user asks, to say the current and next event; a second press opens that event's Zoom, Teams, Google Meet, Webex or FaceTime link (https links to those services only). Nothing is stored or sent, and the app never writes to the calendar.
> - Watching a window (started by the user) takes a picture of one window every few seconds with the Screen Recording permission and recognizes its text on the Mac; nothing is kept.
> - App Intents: the main commands are offered to Siri and Shortcuts; they run the same commands as the keyboard shortcuts.
> - Clipboard: "say what you copy" and the clipboard history (the last 20 items, in memory only) are off until the user turns them on, and skip what password managers mark as concealed.
> - Apple Events to Safari and Chrome (temporary exception): if the user sets presets for websites, the app asks the browser for the current tab's address to switch the user's audio preset. In the lessons about Safari, it asks Safari for the address and the number of tabs, to notice when the learner has done the task. Addresses are not stored or sent.
> - Microphone: a five-second microphone check before calls that reports the voice and background noise levels. Nothing is recorded.
> - Speech Recognition and Microphone (optional, off by default): if the user turns on voice commands in Settings, the app listens for the wake word "Audio Split" followed by a command (such as "quiet everything" or "turn on VoiceOver"), and for "Launch VoiceOver training" to open its lessons, using SFSpeechRecognizer with requiresOnDeviceRecognition, through the built-in microphone. Audio is never recorded, stored or sent. A question for the assistant goes to Anthropic as text only if the user has chosen Claude and entered an API key. Commands that change something important ask for a spoken yes first.
> - Downloads folder (read-only): announcing when a download finishes and opening the latest download.
> - Camera: on-device text reading (Scan and Read), a framing check before video calls, a color identifier, a light detector, a barcode and QR code reader, and a medicine label reader. Pictures are never saved or sent, except that the optional money identifier sends one picture to Anthropic with the user's own API key, after the user has allowed image descriptions. The app also tells blind users when another app turns the camera or microphone on, by checking whether those devices are in use; it never receives what they capture.
> - Network: optional lookups (Wikipedia, weather, product barcodes in Open Food Facts), with NSAllowsArbitraryLoadsForMedia only so internet radio and podcast audio that is served over plain http can play, the audio hub (radio, podcasts, LibriVox, news), and optional image descriptions with the user's own Anthropic API key.
> - Continuity Camera: the camera tools can use a nearby iPhone (NSCameraUseContinuityCameraDeviceType).
> - User scripts: the user can add their own AppleScripts to the app's Application Scripts folder (run with NSUserAppleScriptTask) or name a Shortcut (run with the shortcuts:// URL scheme). Nothing runs unless the user adds it.
> - User-selected files (read and write): opening documents in the large-print Doc Reader, and saving recognized text as a text or Word file where the user chooses.
> - Movies folder (com.apple.security.assets.movies.read-write): Record the Screen saves the user's own screen recordings, which the user starts and stops, in Movies, VoiceOver Audio Split Recordings, where they can find them. The app reads nothing else there.
> - On-device AI: with Apple Intelligence, image descriptions and the assistant use Apple's on-device Foundation Models framework; nothing is sent.
> - Anthropic API (optional): image and video descriptions, the assistant and the money identifier use the user's own Anthropic API key, entered in Settings. Nothing is sent without that key, pictures are sent only after the user allows it once, and each request is made only when the user asks. No account with us is needed; the app has no sign-in.
> - Updates: this App Store build doesn't download or install code. Updates come only through the App Store.
>
> To test without VoiceOver: open the menu with Right Option + M, choose Speech Left, and play any audio. With VoiceOver on (Command + F5), VoiceOver's voice moves to the left ear and the other audio moves to the right ear.
>
> Other features to try:
> - VoiceOver Lessons: menu > Learning > VoiceOver Lessons. A spoken welcome asks whether you're learning on your own (press 1) or with a trainer (press 2); Return starts the first lesson. Escape twice stops a lesson.
> - Voice commands: Settings > Voice command > turn on "Always listen for “Audio Split” and “Launch VoiceOver training”". Then say "Audio Split, what can I say?" or "Audio Split, what time is it?". It's off by default.
> - Command palette: Right Option + Return, then type a word such as "battery" and press Return.
> - Features that need an Anthropic API key (described above) can be skipped; everything else works without one.

## 7. Installer package (outside the App Store)

The website's installer is the full app; the App Store and TestFlight copies leave out what reads other apps' controls (section 10). `./build.sh` makes `build/VoiceOver Audio Split.pkg`, which installs the app in Applications. To share it, sign it with Developer ID certificates and notarize it; see the README's "Installer package" section. The App Store and TestFlight builds don't use it.

To publish a new version, raise `CURRENT_PROJECT_VERSION` (and `MARKETING_VERSION` for a new version number) in `App/project.yml`, commit and push, then run (it stops when something in the folder isn't committed, or when CHANGELOG.md has nothing under "## Next"):

```
NOTARY_PROFILE=VoiceOverAudioSplit ./build.sh publish
```

It builds, signs and notarizes the installer, and creates a GitHub release with the changelog's "Next" section as its notes. **Check for Updates** in installed copies then finds it. It relies on two things the script takes care of: the installer is always called `VoiceOver-Audio-Split.pkg`, and the notes end with `Build` and the build number, so a new build of the same version still counts as newer. The website's download button links to `releases/latest/download/VoiceOver-Audio-Split.pkg`, so it always gets the newest one.

## 8. Export compliance

The app's Info.plist sets `ITSAppUsesNonExemptEncryption` to `NO`. It uses only Apple's standard HTTPS, so no export documentation is needed.

## 9. TestFlight testers, by public link

Anyone can join the beta with this link, which the website and the README give:

https://testflight.apple.com/join/4ev98pgj

They open it on their Mac, install the free TestFlight app from the Mac App Store if they don't have it, and choose Accept, then Install. Nobody has to email, and nothing has to be done for each person. The link was made on 30 November 2026, open to anyone, with no limit on numbers (Apple's own limit is 10,000 testers in a group). It only lets people in while its group has a build that has passed Apple's beta review.

How it is set up in App Store Connect, under TestFlight:

- **Public beta**, under External Testing: the group the link belongs to. To change or switch off the link, open the group and choose Manage beside Public Link.
- **Team**, under Internal Testing: Apple doesn't allow an external group until an internal one exists, and that is why it was made. Since 4 December 2026 it holds the developer (the account holder), who so gets every upload in TestFlight a few minutes after it is processed, with no beta review; everyone in Public beta still waits for Apple's beta review. Other people on the App Store Connect team could be added the same way: open the group, choose Add Testers, tick their row, choose Add.
- The eight earlier testers, invited by email before there was a link, were added to Public beta on 30 November 2026, so they get every build the group gets. (They are also still listed under Individual Testers on build 1.4.1 itself, from before the move; that does no harm and needs no upkeep.)

After each upload (`App/release.sh upload`):

1. Wait for the build to finish processing (TestFlight > macOS Builds; about 20 minutes).
2. Open the Public beta group, choose the Builds tab and the add button, and pick the new build. If it asks, write What to Test and submit it for review. The first build of a new version number waits for Apple's beta review (1.4 took a few hours); later builds of the same version usually don't. Until it passes, TestFlight shows testers nothing new, which is not a fault: on the group's Builds tab the build reads Waiting for Review, and it reads Testing once Apple has passed it.

That one step reaches everyone: the people who joined by the link and the eight earlier testers. Nobody needs to be attached to a build by hand any more.

To take a build out of beta review, because a newer one replaces it: under TestFlight, open the build itself and choose Remove from Review at the top. It acts at once, without asking, and the build goes back to Ready to Submit.

To invite one person by email all the same: in the Public beta group, choose Testers, the add button, then Email, and enter the email address of their Apple Account. (The same dialog's Existing choice lists testers already known to the app; in a long list, check that the last row really got ticked before choosing Add.)

## 10. App Store release

Version 1.4.13 (build 202612291708) waits for App Review. It was submitted on 29 December 2026 at 5:34 in the afternoon, a minute after a reply that says the refused exception is gone, what Accessibility is still used for, and where the Movies, Downloads and calendar permissions are used. It took the place of 1.4.8 in the same submission. The description and review notes from sections 2 and 6 were put in, the exception's entry under App Sandbox Information was deleted, and the fifth screenshot (the permissions page, whose small print named features that copy lacks) was taken off; it is still in the Asset Library.

Version 1.4.8 (build 202612091626), submitted on 9 December 2026 at 4:34 in the afternoon, was rejected on 23 December (see "The exception for the accessibility server" below), and a reply was sent on 28 December. Versions 1.4.9 (build 202612281436), 1.4.10 (build 202612281517) and 1.4.11 (build 202612281636) are uploaded and in TestFlight only; 1.4.11 was added to the Public beta group at 4:42 in the afternoon of 28 December, with a What to Test note about the picture descriptions. By the morning of 29 December both 1.4.9 and 1.4.11 had passed beta review (their status reads Testing), so the public link gives 1.4.11. 1.4.10, which makes up words in its picture descriptions, was taken out of beta review a minute later (Remove from Review on the build's own page, which asks nothing further); its status reads Ready to Submit, and no outside tester had received it. Two earlier uploads of 1.4.11, builds 202612281602 and 202612281619, are not to be given to anyone: the first still makes up words, the second is slow with the first photos. Version 1.4.12 (build 202612282144) went out as a GitHub release on 29 December at 9:58 in the morning. It is in the internal Team group, and at 10:05 it was added to the Public beta group, with a What to Test note about reminders, alarms, questions and the longer picture description; by that afternoon it had passed beta review, so the public link gives 1.4.12. Its earlier uploads, every 1.4.12 build with a lower number, are not to be given to anyone either: each has faults that a later one mends. Version 1.4.8 had taken the place of version 1.4.7 (build 202612071632), submitted on 7 December at 4:38 in the afternoon, which had waited two days without a reviewer picking it up and which was without the fixes from the audit of 9 December; only the version number and the build were changed. Version 1.4.7 had taken the place of version 1.4.6 (build 202612061338), submitted on 6 December at 1:46 in the afternoon, which had waited a day without a reviewer picking it up and in which automatic image descriptions said nothing on a photo in Photos' grid; only the version number and the build were changed. Version 1.4.6 had taken the place of version 1.4.5 (build 202612041528), submitted on 4 December at 3:35 in the afternoon, which had waited two days without a reviewer picking it up and in which VoiceOver's speech cut in and out with AirPods on and Voice Commands on; only the version number and the build were changed. Version 1.4.5 had taken the place of version 1.4.4 (build 202612011325), submitted on 1 December at 1:32 in the afternoon, which had waited three days without a reviewer picking it up and in which VoiceOver was slow in busy lists while Progress Bar Tones or Indentation Tones were on; only the version number and the build were changed. Version 1.4.4 had taken the place of version 1.4.3 (build 202612010828), submitted on the morning of 1 December at 8:34, which had waited five hours without a reviewer picking it up and in which call captions could end in the middle of a call; only the version number and the build were changed. Version 1.4.3 had taken the place of version 1.4.2 (build 202611302200), submitted the evening before at 10:24, which had waited ten hours without a reviewer picking it up; there too only the version number and the build were changed, and the description, review notes and App Sandbox Information stayed as they were. Version 1.4.2 was the first to carry the sandbox exception for the accessibility server, with its reason under App Sandbox Information and one more line in the review notes (see below). It had taken the place of version 1.4.1 (build 202611301640), submitted at 5:03 that afternoon, in which the features that read other apps' controls could not work. That one had taken the place of version 1.3 (build 202611231046), which had been submitted on 29 November and still had the faults fixed in 1.4 and 1.4.1 (the app going dead after a day or two, slow keys). That one had replaced version 1.2 (build 202611221820), submitted on 23 November and taken out of review after six days of waiting. No reviewer had picked up any of them before it was replaced; the submissions list shows them as Removed, and a version taken out of review reads "Developer Rejected" until it is submitted again, which is only Apple's name for a withdrawal.

Version 1.4 (build 202611301036) was never in App Review. It was archived and uploaded from Xcode on the morning of 30 November 2026 and went through TestFlight's beta review to the eight testers. Version 1.4.1 was uploaded that afternoon with `App/release.sh upload` and went the same way (see section 9), with a What to Test note about the two faults it fixes. Version 1.4.2 was uploaded that evening the same way and added to the Public beta group (section 9) at 10:25, where it waits for beta review beside 1.4.1; its What to Test note asks testers to try the features that read other apps (the window switcher, the meeting commands, Do It for Me, custom labels, place markers, progress bar tones) and to send a diagnostics report if the app says macOS is refusing. Version 1.4.3 was uploaded on the morning of 1 December and added to the Public beta group at 8:35, where it waits for beta review beside 1.4.2 and 1.4.1; no build had passed beta review for the group at that point. Its What to Test note says it does less work in the background and ends features that could run on, and repeats 1.4.2's request to try the features that read other apps. Version 1.4.4 was uploaded that afternoon and added to the Public beta group at 1:33, where it waits for beta review; its What to Test note names its three fixes (call captions through a whole call, the spoken notice when VoiceOver stops taking announcements, the Text Checker with a very long text) and repeats the same request. By two that afternoon versions 1.4.2 and 1.4.1 had passed beta review (their status reads Testing), so the public link lets people in and gives them 1.4.2. Version 1.4.3 was taken out of beta review at 2:06, since 1.4.4 replaces it: its status went back to Ready to Submit, and it stays in the groups. By 4 December version 1.4.4 had passed beta review too (its status reads Testing), so the public link gives 1.4.4; in App Review it had waited three days without a reviewer picking it up. Version 1.4.5 went out as a GitHub release on 3 December and was uploaded on the afternoon of 4 December (see section 1 for why it took a day more). It was added to the Public beta group at 3:36, where it waits for beta review; its What to Test note names its two fixes (VoiceOver slow in busy lists with the tones on, and why the Mac's own voice speaks, with the cure) and asks testers to move through long lists in Mail, Finder and Messages with Progress Bar Tones on. Nothing had to be taken out of beta review this time, since 1.4.4 had passed it. By 6 December version 1.4.5 had passed beta review too (its status reads Testing), so the public link gives 1.4.5. Version 1.4.6 went out as a GitHub release on 6 December at 1:38 in the afternoon and was uploaded two minutes later; Apple had processed it by 1:45, and it went at once to the internal Team group, which needs no beta review. It was added to the Public beta group at 1:54, where it waits for beta review; its What to Test note names its one fix (VoiceOver's speech cutting out about every two minutes with Bluetooth headphones connected and Voice Commands on) and asks testers to read with VoiceOver for five minutes with such a headset and Voice Commands on, and to try a spoken command. Nothing had to be taken out of beta review, since 1.4.5 had passed it. By noon on 7 December version 1.4.6 had passed beta review too (its status reads Testing), so the public link gives 1.4.6; in App Review it had waited a day without a reviewer picking it up. Version 1.4.7 went out as a GitHub release on 7 December at 4:31 in the afternoon and was uploaded two minutes later; Apple had processed it within three minutes, and it went at once to the internal Team group. At ten past nine that evening it was added to the Public beta group, with a note for testers about the Settings sidebar and automatic image descriptions in Photos; it waits there for beta review, and until that passes the public link gives 1.4.6. By 9 December version 1.4.7 had passed beta review (its status reads Testing), so the public link gives 1.4.7. Version 1.4.8 went out as a GitHub release on 9 December at 4:19 in the afternoon. Its upload had to wait ten minutes: Xcode had lost its Apple account, and the developer signed in again. It was uploaded at 4:29, Apple had processed it within three minutes, and it went at once to the internal Team group. At 4:39 it was added to the Public beta group, with a note for testers about answers from the menu no longer being cut off, about one-ear mode, ear balance and the hearing profile in the Audio Hub (asking how they sound), and about the fixes from the audit; it waits there for beta review, and until that passes the public link gives 1.4.7.

Nothing in the description, the promotional text or the review notes names a version, so replacing one version with another needs only the version number and the build changed.

The app has not been released yet, so the version page has no What's New box; that box appears from the first update on. What was entered for 1.2 and 1.3, so the next version can match it:

- **App Information:** the subtitle, categories and custom license agreement from section 2. Content rights: yes, the app accesses third-party content (radio, podcasts, audiobooks, news, Wikipedia) and has the necessary rights. Age rating: "no" or "none" to every question, which gives 4+.
- **Pricing and Availability:** free. Every country and region except China mainland, which needs a security assessment and an AI services filing first (App Compliance lists both).
- **App Privacy:** the privacy policy URL from section 2, and Data Not Collected, published.
- **Version page:** five screenshots at 2880 by 1800, made with the app's `--screenshots` self-check (Debug build) and a caption added above each; the description from section 2; the short review notes from section 6, without their last line, because no file was attached (attach the full version yourself under App Review Information > Attachment if a reviewer asks for more); under App Sandbox Information, the entitlement `com.apple.security.temporary-exception.apple-events` with the reason for VoiceOver, Safari and Chrome, and, from 1.4.2 to 1.4.8 only, the entitlement `com.apple.security.temporary-exception.mach-lookup.local-name` with the reason given below; release automatically once approved.
- Keywords must not name other products (such as other screen readers): Apple's rules don't allow it.

### The exception for the accessibility server

Found on 30 November 2026: inside the App Sandbox, macOS refuses the lookup of another app's accessibility server (`com.apple.axserver`), so every accessibility question to another app fails at once with "cannot complete", even with the Accessibility permission granted. Apple's engineers say on the developer forums that the Accessibility APIs are not supported in sandboxed apps. Every build up to 1.4.1 was in that state: the meeting commands, the window switcher, Do It for Me, custom labels, place markers, progress and indentation tones and the picture test of automatic image descriptions found nothing in any other app. The app's own windows answer, which is why its self-checks had not shown it.

From 1.4.2 the entitlements carry `com.apple.security.temporary-exception.mach-lookup.local-name` with the single value `com.apple.axserver`. Both builds carry it (the website's and the App Store's use the same entitlements file). App Review looks at every temporary exception and may refuse this one. On the version page, under App Sandbox Information, the add button offers a list of keys; the entitlement was added there for 1.4.2 with this reason:

> VoiceOver Audio Split is an assistive tool for blind and low-vision people who use VoiceOver. With the Accessibility permission the user grants, it reads the names and values of other apps' controls for features the user turns on or asks for (custom labels for unlabeled controls, place markers, a window list, progress bar tones), and presses a meeting app's mute, camera or leave button only on the user's command. Inside the sandbox, the lookup of another app's accessibility server (com.apple.axserver) is refused, so these features cannot work without this exception. It names that one service only; nothing else is opened.

**App Review refused it.** On 23 December 2026 version 1.4.8 (build 202612091626) was rejected, with four points:

1. Guideline 2.4.5(i): the exception `com.apple.security.temporary-exception.mach-lookup.local-name` is "not appropriate and will not be granted".
2. Guideline 2.4.5(i): say how and where the app uses the entitlements for the Movies folder, the Downloads folder and the calendar.
3. Guideline 5.1.1(ii): the question for the Downloads folder needs a reason, with an example (`NSDownloadsFolderUsageDescription`; there was none).
4. Guideline 2.4.5: explain how the app's use of Accessibility helps people with disabilities.

On 28 December the owner chose to ask Apple to reconsider before taking the exception out, and a reply to all four points was sent that afternoon. On 29 December, with no answer yet, the owner chose to take it out of the App Store copy and submit again.

**Two copies of one program, from 1.4.13 on.** The copy for the App Store and TestFlight is signed with `App/Resources/AppStore.entitlements`, the same as the other file without the exception. The app reads its own signature when it starts (`Edition.readsOtherApps`) and leaves out every command that needs the exception (`Command.needsOtherApps`, and `needsOtherApps` in the voice commands), with its settings. The website's installer (`build.sh`) keeps the exception and everything else. The owner decided on 29 December 2026 that TestFlight gets the same app as the App Store, and only the website the full one. A new feature that asks another app about its controls must be marked the same way, and must not be named in the App Store description, the review notes or the texts for testers.

`App/release.sh upload` makes the App Store copy, reads its signature back before it uploads, and stops if the exception is in it. On the version page, choose that build, and under App Sandbox Information delete the entry for `com.apple.security.temporary-exception.mach-lookup.local-name` if one is still there. The full copy can't be tried through TestFlight any more: `./build.sh` makes its installer without publishing anything.

One full build of 1.4.13, 202612291711, went to TestFlight on 29 December before that was decided. It is not to be given to the Public beta group or to App Review.

To check a build: `open -n <app> --args --check-other-apps` on a Debug copy logs whether other apps' controls can be read and how many windows the window switcher finds; `codesign -d --entitlements - <app>` shows whether a built app carries the exception. To run the tests in the App Store copy, add `CODE_SIGN_ENTITLEMENTS=Resources/AppStore.entitlements` to the xcodebuild line: the tests that fail there should all be about commands it leaves out. Not at the same time as the ordinary run, since both use the development copy's settings.

To replace a version that is still waiting for review with a newer one:

1. On the version page, choose "remove this version from review", then Remove. Its status becomes Developer Rejected, and the page can be edited again.
2. Change the version number to the new build's (for example 1.3), and bring the description and review notes up to date.
3. In the Build section, move the pointer over the build's row to show its Delete button, delete the old build, then choose Add Build and pick the new one.
4. Save, then Add for Review, then Submit for Review in the panel that opens. The status should read Waiting for Review.

The steps, for a later version:

Go to App Store Connect > the app > the version (its number must match the build's, for example 1.2), then:
1. Add screenshots (16:10, for example 2880 by 1800). For a menu bar app, use screenshots of the Settings, Doc Reader and Audio Hub windows.
2. Add the promotional text, description, keywords, support URL and copyright from section 2, and the review notes from section 6, with your contact name, phone and email for the reviewer.
3. Under App Information: the subtitle, the categories, the privacy policy URL, the license agreement and the age rating questions (no restricted content; the app has no web browser, no user-generated content and no purchases).
4. Under App Privacy: Data Not Collected (section 3).
5. Under Pricing and Availability: Free, in every country or region.
6. Choose the build, choose whether to release it yourself or automatically once approved, and submit for review.
