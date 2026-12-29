# Part 1: the sound engine and the things that watch the Mac

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Commit c0c301b. All paths are in `App/Sources/`.
Everything here comes from reading. Nothing was built, run, played or tried on a device.
None of the 19 files has changed since 73ec172 (16 December).

Count: 1 HIGH, 7 MEDIUM, 9 LOW.

### 1. The app goes on saying "Microphone muted" while a microphone that can't be muted is live: one plugged in during the mute, or a connected one that isn't the Mac's default.
- Severity: HIGH by the kind of harm (privacy, and a false statement that matters); it needs a microphone with no settable mute or volume, so it is not common. Certain from the code; a device would confirm it.
- Where: AudioSystem.swift:270 and 276 (what `setMuted` returns is thrown away at launch and when devices change), 320-325 (`micOutcome` passes over a microphone that refused if it isn't the default input). The statement is made at Controller.swift:75-78 (at launch) and 303 (What's On), SystemStatus.swift:79-81, AppDelegate.swift:1454 (the menu's check mark).
- How it happens:
  - Mute with the built-in microphone, then plug in a USB microphone or audio interface that has neither a settable mute nor a settable input volume. macOS makes it the input. The listener tries to mute it, fails, and drops the result. `isMicMuted` stays true, so status and menu say muted while a call hears everything.
  - Or: Zoom is set to such a USB microphone by name while the Mac's default input is the built-in one. The results are `(inUse: true, done: true), (inUse: false, done: false)`, so the outcome is `.muted` and the app says "Microphone muted".
- Why it isn't already handled: the audit of 9 December fixed only the moment of muting, and only for the default input. The test for it (DecemberAuditTests.swift:22-36) covers neither case. No other code reads the microphones' real state back.
- Fix: keep the results in all three places. When a real microphone refuses while muted, say so ("X can't be muted from here and can still be heard") and put the same in What's On and System Status.

### 2. When the audio couldn't start, only the split key says so; Quiet Everything, Silence VoiceOver, app mute and volume, and What's On still announce things that aren't happening.
- Severity: MEDIUM. Certain.
- Where: Controller.swift:335-340 (`toggleQuiet`), 468-473 (`toggleSilence`), 691-706 (front app's volume and mute), 288-306 (`announceStatus`); 125 (`useSystemVoice = speechSilenced`); 157-160 (the quiet retry); Splitter.swift:749-764 (nothing is posted for 20 seconds after it).
- How it happens: the engine has failed to build, for whatever reason (`couldNotStart` is true). Press Quiet Everything: "Everything but VoiceOver is quiet", and everything is still heard. Press Silence: "VoiceOver silenced", VoiceOver keeps talking, and the app switches to the Mac's own voice, so two voices talk at once. With the split off, What's On begins "Audio split off" (Controller.swift:261 returns before the check at 263) and goes on to "Volume limit on" with nothing being limited.
- Why it isn't already handled: `setSide` (Controller.swift:184-201) asks `couldNotStart` and retries with an answer; none of the others do. The "couldn't start" notice comes at the first failure, not at these presses.
- Fix: send these commands through the same `couldNotStart` / `retry(then:)` check as `setSide`, and have `announceStatus` say it whenever the engine is needed and couldn't start.

### 3. Only the first nine app rules, in alphabetical order, ever work; from the tenth on they are ignored while the app says "X muted".
- Severity: MEDIUM (it needs ten rules, but then a tool silently doesn't work). Certain.
- Where: Splitter.swift:628 (`appRuleIDs.filter(isUsableRule).prefix(Mixer.maxSources - 3)`), Mixer.swift:51 (`maxSources = 12`), Controller.swift:691-706 (says it worked), Preferences.swift:581-585 and SettingsView.swift:726-736 (sorted by name; a rule set back to normal stays in the list and still uses a place), SettingsView.swift:326-366 (no limit is mentioned).
- How it happens: the limit is applied to the rules that exist, not to the apps that are playing. With ten rules, muting an app late in the alphabet (Zoom) says "Zoom muted" and changes nothing, even if none of the first nine is open. Adding a rule for an app early in the alphabet pushes the last one out, so an app that was muted is heard again.
- Why it isn't already handled: there is no message, log line, test or document about the limit (README, docs, CHANGELOG and tests were searched).
- Fix: apply the limit after matching, counting only rules that change something and whose app has a sound process, and say so when more than nine are left.

### 4. With a speech device chosen that is also the Mac's current output, the app says "Speech on X, other sounds on the other device" although both play on X, split left and right.
- Severity: MEDIUM. Certain.
- Where: Controller.swift:254-257 (`speechDeviceName` asks only whether the device is connected), 264 (the sentence), 283 (the tone), 218 (the headset-microphone notice needs `speechDeviceName == nil`); Splitter.swift:653-655 (the engine drops the speech device when it is the output).
- How it happens: choose AirPods under "Play speech on". macOS makes them the default output when they connect, or Next Output Device lands on them. Speech is now in one ear and other sounds in the other, in the same AirPods, but the split key, What's On, the menu and presets all say two devices, with the "both ears" tone. The notice that the headset's microphone is in use (so both ears may sound the same) never comes either, though this is the case it was written for.
- Why it isn't already handled: `AudioSystem.Known` doesn't hold the current output's UID, so nothing on the main thread can compare the two.
- Fix: keep the default output's UID in `Known` (set in `look()`), and return nil from `speechDeviceName` when they are equal.

### 5. Microphone Check says "After the tone, say a sentence", but with feedback tones turned off no tone comes, and it then says "I couldn't hear you."
- Severity: MEDIUM. Certain.
- Where: MicCheck.swift:38 (the instruction), 91-93 (the cue is `Tones.play`), 119-120 (the verdict); Tones.swift:91-92 (`guard Preferences.shared.playTones else { return }`).
- How it happens: turn off "Play a short tone with each change", run Microphone Check, and wait for the tone. The five seconds pass in silence, and the user is told to check that the microphone is selected and not muted, when nothing is wrong with it. The cue is also dropped when the output is slow to answer (Tones.swift:76-89).
- Why it isn't already handled: nothing else marks the start of listening.
- Fix: play this one tone whatever the setting, or say "Speak now" when tones are off.

### 6. In the Audio Hub, after "Finished: X" or "X can't be played right now", Play says "Playing" and nothing plays.
- Severity: MEDIUM. Certain for an item that failed; likely for one that finished (AVPlayer does not start again from the end without a seek; from knowledge, not tried).
- Where: AudioHub.swift:252-266 (both only set `playing = false`; `nowPlaying` stays), 283-290 (`togglePlay` calls `player.play()` and says "Playing"), 520-521 (the button stays enabled).
- How it happens: let an episode end, or choose a station that can't be reached, then press Play or the Hub's key: "Playing", silence, and the button now reads Pause. Also, nothing observes `AVPlayerItem.failedToPlayToEndTimeNotification`, so a stream that breaks off midway goes silent without a word, with the button still on Pause.
- Why it isn't already handled: no code seeks to the start or loads the address again; the only observers are `status == .failed` and played-to-end.
- Fix: on Play after the end, seek to zero first; after a failure, play the address again; observe failed-to-play-to-end and say it.

### 7. The Resource Monitor's "On for ..." leaves out all the time the Mac was asleep.
- Severity: MEDIUM (every laptop, every time; the harm is small). Certain.
- Where: ResourceMonitor.swift:51 and 79 (`ProcessInfo.processInfo.systemUptime`).
- How it happens: a MacBook started ten days ago and used five hours a day is said to have been on for about two days. README.md:164 promises how long the Mac has been on.
- Why it isn't already handled: the app's own Away.swift:46-48 says that this clock stands still while the Mac sleeps; the Resource Monitor doesn't allow for it.
- Fix: count from `kern.boottime` (sysctl).

### 8. The listening test and Microphone Check go on after a fixed time, before their own instructions have been spoken; the listening test cuts off "Press Return as soon as you hear each one. Press Escape to stop."
- Severity: MEDIUM. Certain that the times are fixed and too short by the app's own estimate; whether a given user hears it cut depends on their speech rate, so a person has to confirm.
- Where: HearingProfile.swift:166-170 (9 seconds), 196-208 (then "Left ear, 250 hertz" is announced); MicCheck.swift:38-40 (4.5 seconds).
- How it happens: the listening test's instructions are 37 words, 15.8 seconds by `Announcer.speakingSeconds`. At 9 seconds the first step is announced, and as Controller.swift:235-238 notes, whichever is said second cuts the first one off. The lost part is how to answer and how to stop. Microphone Check's sentence is 12 words, 5.8 seconds by the same estimate: on loudspeakers the end of VoiceOver's own sentence can be measured as the user's voice.
- Why it isn't already handled: `Announcer.speakingUntil` exists and `ResourceMonitor.listenForDigit` waits for it; these two don't.
- Fix: wait until `Announcer.speakingUntil` plus a moment.

### 9. Tones that are made as they play (listening test, light detector, object finder, audio mouse) ignore the volume limit.
- Severity: LOW. Certain for the listening test, light detector and object finder. The Audio Mouse matters only at the very lowest limits (its level is 0.1).
- Where: Tones.swift:367-434 (`LiveTone.open` never sets the mixer's volume; the ordinary tones do at 166); HearingProfile.swift:214-220 (rises to -10 dBFS); CameraTools.swift:476 (0.12, about -18.4 dBFS); ObjectFinder.swift:444 (0.12); Extras.swift:201 (0.1).
- How it happens: with the limit at -24, the light detector plays about 5.6 dB over it and the listening test up to 14 dB over. The listening test is over at any limit below -10. Settings says "Keeps all sound below this level to protect your hearing" (SettingsView.swift:297).
- Why it isn't already handled: the app's own sound doesn't pass the limiter. CHANGELOG.md:178 lists the sounds since held to the limit; these aren't in it.
- Fix: set the mixer's volume in `LiveTone.open` by the limit, as `Tones` does, and end the listening test's rise at the limit.

### 10. The listening test, run while the output is at 16 kHz or lower, saves a hearing loss at 8 kHz that isn't there and boosts it on every output.
- Severity: LOW. Certain by arithmetic; that a given headset is at 16 kHz in call mode needs a device.
- Where: HearingProfile.swift:141-154 (takes whatever rate the device has), 240 on (the tone), 214-220 (a tone never heard counts as loud), 225-236 (saved and turned on).
- How it happens: with a Bluetooth headset in call mode at 16 kHz, the 8 kHz tone is sin(n x pi), which is zero at every sample. It is silent, counts as not heard, and the saved profile boosts 8 kHz by up to 25 dB afterwards on all outputs. At 8 kHz the 4 kHz tone is silent too.
- Why it isn't already handled: only a change of output during the test stops it.
- Fix: refuse, and say why, when the rate is too low for the highest tone.

### 11. "Charging, 80 percent" is said whenever power is connected, also when the battery isn't charging.
- Severity: LOW. Certain.
- Where: Events.swift:197 (`charging` means only that the power source is AC), 210-211.
- How it happens: connect power with the battery full or held at 80 percent by macOS: "Charging, 80 percent". System Status says "on power" at the same moment.
- Why it isn't already handled: SystemStatus.swift:41-44 tells the two apart; this event doesn't.
- Fix: use `kIOPSIsChargingKey` for the words.

### 12. "Download finished: ..." is said for any new name in Downloads, such as a file renamed, moved in, saved there or unzipped.
- Severity: LOW. Certain.
- Where: Events.swift:60-70 and 89-98 (compares names only).
- How it happens: rename a file in Downloads in Finder: "Download finished: new name".
- Why it isn't already handled: only partial and empty files are left out.
- Fix: compare file identity as well as name (cures renames), and ask for the download mark (quarantine) before calling it a download.

### 13. What's Playing is partly in English in German, French and Spanish.
- Severity: LOW. Certain.
- Where: Controller.swift:743 (`+ " are playing"`), AudioSystem.swift:387 ("a web page"), 396 ("a system sound"), 195 ("Another device"), 44 and 72 ("Microphone").
- How it happens: two apps play, or a web page does, and What's Playing is pressed on a Mac in German.
- Why it isn't already handled: these aren't in `String(localized:)` and Localizable.xcstrings has no entry for them; "%@ is playing" is translated.
- Fix: make them localized strings; the sentence with "are playing" as a whole.

### 14. Back 30 Seconds and Forward 30 Seconds do nothing and say nothing for a live station, though the buttons are enabled.
- Severity: LOW. Certain.
- Where: AudioHub.swift:306-310 (returns without a word when the duration isn't a number), 522-523 (enabled whenever something is chosen).
- How it happens: play a radio station and press either button.
- Why it isn't already handled: neither the button nor the function tells the user.
- Fix: disable them for a live stream, or say that it can't be skipped.

### 15. Undoing a change of output says "Everything is back as it was" even when the old device has gone.
- Severity: LOW. Certain that the result isn't looked at; rare.
- Where: Controller.swift:757-764 (the result of `setDefaultOutput(before)` is ignored), SoundSafety.swift:67-77 (says it at once, before the change has even been tried on the devices queue).
- How it happens: Next Output Device from a headset to the speakers, the headset goes off within the minute, then Escape or no answer. The output stays where it is and the app says it went back.
- Why it isn't already handled: `restore` returns nothing, so `undo()` can't know.
- Fix: say it only once the restore has worked, or say that the earlier device isn't there any more.

### 16. On an audio interface whose stereo pair lies above channel 16, the whole Mac goes silent when the split is turned on.
- Severity: LOW (rare hardware), but complete silence for a VoiceOver user. Likely from the code; needs a device to confirm.
- Where: Mixer.swift:52 (`maxChannels = 16`), 292 (routes above it are skipped), 446-465 (that pair is passed over); Splitter.swift:187-202 and 840 (the pair is accepted up to the device's own channel count), 772 (the taps mute the originals).
- How it happens: an interface with more than 16 outputs, with a pair such as 17 and 18 chosen for stereo in Audio MIDI Setup. The originals are muted, nothing is written to the pair, passes keep counting, and nothing is reported.
- Why it isn't already handled: no check compares the pair with `maxChannels` before the taps mute anything.
- Fix: raise `maxChannels`, or throw the "couldn't start" error when the pair doesn't fit.

### 17. The talking clock can speak just before the hour, say the minute before, and speak again on the hour.
- Severity: LOW. A guess until heard on a Mac.
- Where: Events.swift:238-247 and 251-258.
- How it happens: the timer counts on the machine's clock. If the wall clock is set back a few milliseconds while it waits, it fires just before the boundary: the time spoken is `Date()`, 9:59, and `nextClockTime(after: Date())` returns the same 10:00 again.
- Why it isn't already handled: the check at line 240 is for being up to 90 seconds off either way; it doesn't stop an early one.
- Fix: speak `next`, and work out the following time from the later of `Date()` and `next`.

## Read and found sound

**Read in full, every line:** Splitter, Controller, Mixer, AudioHub, HubSound, AudioSystem, HearingProfile, Tones, SoundSafety, MicrophoneTap, HeadsetMicrophone, MicCheck, Away, Sparing, Events, ResourceMonitor, Sensors, Rescue, SystemStatus.

**Read in part, to follow calls:** ThreadRules, Announcer, Preferences, SettingsView, AppDelegate, Updater, VoiceCommand, Extras (Audio Mouse), CameraTools (light detector), ObjectFinder (tone), Extend, AppActions, Watchdog, the tests for the microphone outcome and mono output, Localizable.xcstrings.

**Looked at hard, no defect found:**
- Taking the engine down: stop, destroy the IO proc, destroy the aggregate device, destroy the taps, in that order, on one queue. No path found that leaves one behind while the app runs. At quit it waits 1.5 seconds at most.
- The audio thread of the split: no allocation, lock wait or Objective-C call found in the render path; the filters' lock is only tried, never waited for.
- Handing settings from the main thread to the audio thread, and the order of updates when sources change.
- Listeners added and removed; the Keep Audio Awake IO proc; the microphone tap's and the Hub's shaper's retain and release.
- No output device at all: returns quietly, and the device listener builds it again.
- Modal windows holding up the main queue: all go through `MainRunLoop.perform`.
- Clipping with one-ear mode or the hearing profile and the limit off is real, but already in the last audit's open list.

**A note, not a finding:** `MicrophoneTap.heard` (MicrophoneTap.swift:145) makes a new buffer, so allocates memory, on the microphone's real-time thread at every pass. The rule for such threads is not to. No harm was found: at worst Voice Commands would miss a moment of sound under heavy load.

**Not judgeable from the code:**
- What the taps do when System Audio Recording is refused: whether they fail, or deliver silence while muting the originals.
- A default output that is itself an aggregate or Multi-Output device.
- The Mac's sound service restarting. Nothing listens for it by name; the device and process lists probably change and cover it. Not verified.
- Real behaviour with headsets, sleep and wake.
- Apple's headers were not opened, because the brief keeps the reading inside the repository.
