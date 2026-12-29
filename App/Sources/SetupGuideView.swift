// SetupGuideView.swift — shown on first launch (and from the menu): walks
// through the permissions the app needs, checking each one as it goes.

import AppKit
import Combine
import SwiftUI

struct SetupGuideView: View {
    var onDone: () -> Void

    @State private var shortcutsAllowed = Hotkeys.isTrusted
    @State private var cameraAsked = false
    @State private var microphoneAsked = false
    @State private var splitTested = false
    /// The split was on when the guide opened: the step is done, and the guide leaves it
    /// alone. (The step always began as "Turn the split on": with speech on the right,
    /// that moved it to the left ear, and the next press turned the split off.)
    @State private var splitWasOn = Controller.shared.activeSide != nil
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Text(String(localized: "VoiceOver Audio Split puts VoiceOver speech in one ear and other sounds in the other. A few permissions are needed first."))
                Text(String(localized: "New to VoiceOver? VoiceOver Lessons, in the app's menu under Learning, teaches it from the beginning."))
            }

            Section(String(localized: "Step 1: Allow the keyboard shortcuts")) {
                Text(shortcutsAllowed
                     ? String(localized: "Done. Keyboard shortcuts are allowed.")
                     : String(localized: "Not allowed yet. Open Accessibility settings and turn on VoiceOver Audio Split."))
                // The button stays when the step is done: it used to vanish from under
                // the keyboard, a second after the permission was given.
                Button(String(localized: "Open Accessibility Settings")) {
                    // Asking first puts VoiceOver Audio Split in the list, ready to turn on.
                    Permission.accessibility.ask { NSWorkspace.shared.open(Permission.accessibility.settingsURL) }
                }
            }

            Section(String(localized: "Step 2: Allow the sound split")) {
                if splitWasOn {
                    Text(String(localized: "Done. The sound split is already on."))
                } else {
                    Text(splitTested
                         ? String(localized: "If your Mac asked to allow system audio recording, choose Allow. VoiceOver should now be in your left ear. Nothing is recorded or saved.")
                         : String(localized: "Turn the split on once. Your Mac asks to allow system audio recording; choose Allow. Headphones work best."))
                    Button(splitTested ? String(localized: "Turn the split off") : String(localized: "Turn the split on")) {
                        Controller.shared.setSide(splitTested ? nil : .left)
                        splitTested.toggle()
                    }
                }
            }

            Section(String(localized: "Step 3: Hear announcements in VoiceOver's voice")) {
                Text(String(localized: "This needs one checkbox in VoiceOver Utility, which is a separate app from System Settings. Until it's on, announcements use the Mac's standard voice."))
                VoiceOverAppleScriptSteps()
            }

            Section(String(localized: "Step 4: Camera and microphone")) {
                Text(String(localized: "Your Mac only lists VoiceOver Audio Split under Camera and Microphone in System Settings after the app has asked. Ask now, and choose Allow when your Mac asks. They're used for Scan and Read, the camera readers, the microphone check and voice commands."))
                Button(cameraAsked ? String(localized: "Camera: asked") : String(localized: "Ask for the Camera")) {
                    Permission.camera.ask { cameraAsked = true }
                }
                Button(microphoneAsked ? String(localized: "Microphone: asked") : String(localized: "Ask for the Microphone")) {
                    Permission.microphone.ask { microphoneAsked = true }
                }
                Text(String(localized: "If you chose Don't Allow before, your Mac won't ask again: turn VoiceOver Audio Split on in System Settings, Privacy and Security, Camera or Microphone."))
                    .helpText()
            }

            Section(String(localized: "Step 5, optional: Voice commands")) {
                Text(String(localized: "Turn this on to control the app by voice from anywhere: say Audio Split, then a command, such as Audio Split, turn on VoiceOver, or Audio Split, what time is it. Launch VoiceOver training opens the lessons. Your Mac asks to allow speech recognition and the microphone. Speech is recognized on your Mac and never sent."))
                Toggle(String(localized: "Always listen for \u{201C}Audio Split\u{201D} and \u{201C}Launch VoiceOver training\u{201D}"), isOn: Binding(
                    get: { Preferences.shared.voiceCommand }, set: { Preferences.shared.voiceCommand = $0 }))
            }

            Section(String(localized: "Shortcuts")) {
                Text(String(localized: "Hold \(Preferences.shared.modifier.title) and press:"))
                // By the keys chosen and the keyboard in use: written out, the letters were a
                // US keyboard's, and on a French one "M" is Microphone Check.
                ForEach(CommandGroup.allCases) { group in
                    if let keys = group.keyLine() { Text(keys) }
                }
                Text(String(localized: "1 to 9: presets."))
                Text(String(localized: "After the layer key, any of these keys works on its own. Slash lists them; Escape cancels."))
                Text(String(localized: "Describing images and asking the assistant use the AI on this Mac (macOS 27 with Apple Intelligence), or Claude with your Anthropic API key in Settings."))
                Text(String(localized: "Every key can be changed in Settings, under Command keys."))
                Text(String(localized: "The same menu is also in the menu bar as a headphones icon, if there is room for it. Opening the app again from Spotlight or Finder opens Settings."))
            }

            Section {
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .windowSize(width: 520, height: 640)
        .onReceive(timer) { _ in
            let allowed = Hotkeys.isTrusted
            // Said when it happens: the line changed on screen without a word.
            if allowed, !shortcutsAllowed { Announcer.say(String(localized: "Done. Keyboard shortcuts are allowed.")) }
            shortcutsAllowed = allowed
        }
    }
}
