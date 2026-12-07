import AppKit
import Carbon.HIToolbox

@MainActor
enum TextInjectionService {
    /// Replaces currently selected text in the target app with `newText`.
    static func replaceSelectedText(with newText: String, targetApp: NSRunningApplication?) async -> Bool {
        guard PermissionsHelper.isAccessibilityGranted else {
            PermissionsHelper.requestAccessibilityPrompt()
            return false
        }

        await ensureTargetAppFocused(targetApp)

        let pasteboard = NSPasteboard.general
        let backup = PasteboardSnapshot.capture(from: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(newText, forType: .string)

        // Small settle delay so macOS pasteboard + target app input focus are ready
        try? await Task.sleep(nanoseconds: 50_000_000)
        KeySimulator.sendCommandKey(virtualKey: CGKeyCode(kVK_ANSI_V))

        // Wait generously (450ms) so Electron / Chromium / WeChat async paste reads the translation
        // before we restore the user's previous clipboard contents.
        try? await Task.sleep(nanoseconds: 450_000_000)
        backup.restore(to: pasteboard)
        return true
    }

    /// Inserts `newText` right after the currently selected text without deleting the original.
    static func insertAfterSelectedText(_ newText: String, targetApp: NSRunningApplication?) async -> Bool {
        guard PermissionsHelper.isAccessibilityGranted else {
            PermissionsHelper.requestAccessibilityPrompt()
            return false
        }

        await ensureTargetAppFocused(targetApp)

        let pasteboard = NSPasteboard.general
        let backup = PasteboardSnapshot.capture(from: pasteboard)

        let prefix = newText.contains("\n") || newText.count > 40 ? "\n" : " "
        pasteboard.clearContents()
        pasteboard.setString(prefix + newText, forType: .string)

        try? await Task.sleep(nanoseconds: 50_000_000)
        // Collapse selection to its trailing end without deleting original text
        KeySimulator.sendKey(virtualKey: CGKeyCode(kVK_RightArrow))
        try? await Task.sleep(nanoseconds: 70_000_000)

        KeySimulator.sendCommandKey(virtualKey: CGKeyCode(kVK_ANSI_V))

        try? await Task.sleep(nanoseconds: 450_000_000)
        backup.restore(to: pasteboard)
        return true
    }

    /// Ensures the original app holds keyboard focus without unnecessary activation flicker
    /// if the non-activating floating panel never stole focus in the first place.
    private static func ensureTargetAppFocused(_ targetApp: NSRunningApplication?) async {
        guard let targetApp, !targetApp.isTerminated else { return }

        // If target app is already active (our non-activating panel didn't steal focus), no switch needed!
        if targetApp.isActive {
            return
        }

        // Otherwise explicitly hand focus back and wait until macOS confirms activation (up to 350ms)
        targetApp.activate(options: [.activateIgnoringOtherApps])
        for _ in 0..<14 {
            if targetApp.isActive { break }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        try? await Task.sleep(nanoseconds: 60_000_000)
    }
}
