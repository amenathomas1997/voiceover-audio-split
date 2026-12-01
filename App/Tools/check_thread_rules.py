#!/usr/bin/env python3
"""Checks the app's source for the patterns that once left it stuck, slow or restarting
itself, so that none of them comes back unnoticed:

  * a sound-system listener delivered on the main thread (the main thread once waited
    there for good);
  * a looping audio player (one spun a processor core for a day and held the lock the
    rest of the app's sound needed);
  * the keyboard listener on the main run loop (every key on the Mac waited for the app);
  * new direct calls to the sound system, new audio engines, new waits on the main
    thread, and new menus or dialogs: each of these is allowed only in the files listed
    below, where it has been checked. Adding one elsewhere fails here with what to check;
  * a question about what is at a place on the screen, asked past the function that first
    looks whether the place is in one of the app's own windows (answered inside the app on
    the asking thread, such a question ended the app), and a sound handed to a player
    without being kept (the sound system read one that had been freed).

Run from the repository root; exits 1 and lists problems if any."""

import pathlib
import re
import sys

SOURCES = pathlib.Path("App/Sources")

# What may appear where, and how many times at most. A file not listed may not use it.
LIMITS = {
    "a wait on the main thread (DispatchQueue.main.sync)": (
        re.compile(r"DispatchQueue\.main\.sync\b"),
        {"Splitter.swift": 1, "MeetingHelpers.swift": 4, "WindowSwitcher.swift": 1, "AppDelegate.swift": 2},
        "It must only be made from a queue the main thread never waits on, or the two wait on "
        "each other for good. If that holds, add it to LIMITS in App/Tools/check_thread_rules.py.",
    ),
    "a direct call to the sound system": (
        re.compile(r"\bAudioObject(?:GetPropertyData|GetPropertyDataSize|SetPropertyData|HasProperty|IsPropertySettable)\b"),
        {"Splitter.swift": 7, "AudioSystem.swift": 9, "Sensors.swift": 4, "SystemStatus.swift": 2, "VoiceCommand.swift": 3},
        "Use readValue, readArray or readString (they note a call made on the main thread), on a "
        "queue such as AudioSystem.queue, never on the main thread. For the main thread there is "
        "AudioSystem.known.",
    ),
    "an audio engine": (
        re.compile(r"\bAVAudioEngine\(\)"),
        {"Tones.swift": 2, "MicCheck.swift": 1, "VoiceCommand.swift": 1},
        "An engine must be made, started and stopped on a queue of its own, and stopped when it "
        "has nothing to play: one left running is what spun for a day.",
    ),
    "an audio player": (
        re.compile(r"\bAVAudioPlayerNode\(\)|\bAVAudioPlayer\("),
        {"Tones.swift": 2},
        "Players belong to the tone engine in Tones.swift, which stops itself after each sound.",
    ),
    "a menu or dialog that waits to be answered (runModal, popUp)": (
        re.compile(r"\.runModal\(\)|\.popUp\(positioning"),
        {"AccessiblePDF.swift": 2, "AppDelegate.swift": 2, "Braille.swift": 1, "DocumentCheck.swift": 1, "DocReader.swift": 1,
         "Extend.swift": 2, "Diagnostics.swift": 1, "LessonsExtra.swift": 3, "Updater.swift": 1},
        "It must not be opened from a job of the main queue (DispatchQueue.main.async, a Task on "
        "the main actor): the main queue then stands still until it is closed. Open it from "
        "MainRunLoop.perform, or from a button or menu item.",
    ),
    "a question about what is at a place on the screen (AXUIElementCopyElementAtPosition)": (
        re.compile(r"\bAXUIElementCopyElementAtPosition\b"),
        {"AXTools.swift": 1},
        "Ask with AX.element(atMiddleOf:). Off the main thread it first looks whether the place is "
        "in one of this app's own windows: macOS answers such a question inside the app, on the "
        "asking thread, and SwiftUI stops the app there.",
    ),
    "a sound handed to a player (scheduleBuffer)": (
        re.compile(r"\.scheduleBuffer\("),
        {"Tones.swift": 1},
        "Play it through Tones, whose start() keeps the last few sounds: a player frees a sound "
        "when it is stopped, while the sound system may still read it.",
    ),
    "a window that lets clicks through (ignoresMouseEvents = true)": (
        re.compile(r"\bignoresMouseEvents\s*=\s*true"),
        {"LowVision.swift": 1},
        "Make it with overlayWindow(), which tells ScreenPlace about it; otherwise the app takes "
        "what is under it for its own, and the features that follow the VoiceOver cursor find nothing there.",
    ),
}

# What may not appear at all.
FORBIDDEN = [
    (re.compile(r"\.loops\b|\bnumberOfLoops\b"),
     "a looping sound. Send silence or a tone as it plays instead (see KeepAudioAwake and LiveTone)."),
    (re.compile(r"AudioObjectAddPropertyListenerBlock\([^{]*(?:DispatchQueue\.main|\.main\b)"),
     "a sound-system listener on the main thread. Give it AudioSystem.queue or a queue of its own."),
    (re.compile(r"AVAudioEngineConfigurationChange[^{]*queue:\s*\.main[^{]*\{[^}]*\.(?:start|prepare)\(\)"),
     "an audio engine started on the main thread from a configuration change."),
]


def code_lines(text):
    """The lines with their comments taken off (a pattern named in a comment doesn't count)."""
    for number, line in enumerate(text.splitlines(), 1):
        code = line.split("//", 1)[0]
        if code.strip():
            yield number, code


def main():
    problems = []
    for path in sorted(SOURCES.glob("*.swift")):
        lines = list(code_lines(path.read_text(encoding="utf-8")))
        code = "\n".join(line for _, line in lines)
        for what, (pattern, allowed, advice) in LIMITS.items():
            found = [number for number, line in lines for _ in pattern.finditer(line)]
            limit = allowed.get(path.name, 0)
            if len(found) > limit:
                where = ", ".join(str(number) for number in found)
                problems.append(f"{path}: {len(found)} of: {what} (lines {where}); {limit} allowed here. {advice}")
        for pattern, what in FORBIDDEN:
            for match in pattern.finditer(code):
                number = lines[code.count("\n", 0, match.start())][0]
                problems.append(f"{path}:{number}: {what}")
    # The key listener serves every key on the Mac: it has a thread of its own.
    hotkeys = "\n".join(line for _, line in code_lines((SOURCES / "Hotkeys.swift").read_text(encoding="utf-8")))
    if "CFRunLoopGetMain" in hotkeys or "tapCreate" not in hotkeys:
        problems.append("App/Sources/Hotkeys.swift: the key listener must be made on, and served by, its own thread.")
    for path in sorted(SOURCES.glob("*.swift")):
        if path.name != "Hotkeys.swift" and "tapCreate" in path.read_text(encoding="utf-8"):
            problems.append(f"{path}: a second key listener. Keys are listened to in Hotkeys.swift only.")
    if problems:
        print("Thread rules broken:")
        for problem in problems:
            print("  " + problem)
        return 1
    print("Thread rules: no problems.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
