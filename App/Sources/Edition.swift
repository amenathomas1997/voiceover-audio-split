// Edition.swift — what this copy of the app may do. There is one program, signed in two
// ways. The installer from the website and the TestFlight copies carry an exception that
// lets an app in macOS' sandbox ask other apps about their controls. App Review refused
// that exception on 23 December 2026, so the App Store copy is signed without it
// (Resources/AppStore.entitlements). In that copy the commands that need other apps'
// controls are left out of the menu, the command palette, the keys, the settings and the
// voice commands: nothing is offered that could only say that it can't work.

import Foundation
import Security

enum Edition {
    static let exception = "com.apple.security.temporary-exception.mach-lookup.local-name"
    static let accessibilityServer = "com.apple.axserver"

    /// Whether this copy may ask other apps about their controls. It says what the app was
    /// signed for, not whether the user has given the Accessibility permission, and it
    /// can't change while the app runs. What macOS then really answers is `AX.reach`.
    static let readsOtherApps = mayReadOtherApps { name in
        SecTaskCreateFromSelf(nil).flatMap { SecTaskCopyValueForEntitlement($0, name as CFString, nil) }
    }

    /// Only the sandbox stands in the way: a copy built without a signature, as on GitHub,
    /// isn't in one.
    static func mayReadOtherApps(entitlement: (String) -> Any?) -> Bool {
        guard entitlement("com.apple.security.app-sandbox") as? Bool == true else { return true }
        return (entitlement(exception) as? [String])?.contains(accessibilityServer) ?? false
    }
}
