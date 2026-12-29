#!/usr/bin/env python3
"""The app is signed in two ways (Sources/Edition.swift): the App Store copy lacks the one
exception App Review refused. Whatever else the app is allowed must be the same in both, or
a feature would work in one copy and fail in the other without a word. Run from anywhere."""
import pathlib
import plistlib
import sys

resources = pathlib.Path(__file__).resolve().parent.parent / "Resources"
EXCEPTION = "com.apple.security.temporary-exception.mach-lookup.local-name"


def read(name):
    return plistlib.loads((resources / name).read_bytes())


full, store = read("VoiceOverAudioSplit.entitlements"), read("AppStore.entitlements")
problems = []
if EXCEPTION in store:
    problems.append("AppStore.entitlements carries the exception that App Review refused.")
if full.pop(EXCEPTION, None) != ["com.apple.axserver"]:
    problems.append("VoiceOverAudioSplit.entitlements should carry the exception for com.apple.axserver alone.")
store.pop(EXCEPTION, None)
for key in sorted(full.keys() | store.keys()):
    if full.get(key) != store.get(key):
        problems.append(f"{key} differs between the two files.")
if problems:
    sys.exit("\n".join(problems))
print("The two entitlements files differ only in the exception.")
