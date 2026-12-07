import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct SelectionCapture {
    let text: String
    let mouseLocation: NSPoint
    let sourceApp: NSRunningApplication?
    let bundleID: String?
    let appName: String?
}

@MainActor
final class SelectionMonitor {
    var onSelectionDetected: ((SelectionCapture) -> Void)?
    var onDismissRequested: (() -> Void)?

    private var mouseDownMonitor: Any?
    private var mouseUpMonitor: Any?
    private var keyDownMonitor: Any?
    private var mouseDownPoint: NSPoint?
    private var lastText: String = ""
    private var lastCaptureTime: Date = .distantPast
    private var pendingTask: Task<Void, Never>?

    func start() {
        stop()

        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let pt = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingTask?.cancel()
                self.mouseDownPoint = pt
                self.onDismissRequested?()
            }
        }

        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            let clickCount = event.clickCount
            let endPoint = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingTask?.cancel()
                self.pendingTask = Task { @MainActor [weak self] in
                    await self?.handleMouseUp(endPoint: endPoint, clickCount: clickCount)
                }
            }
        }

        keyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor [weak self] in
                    self?.onDismissRequested?()
                }
            }
        }
    }

    func stop() {
        pendingTask?.cancel()
        pendingTask = nil
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
        if let keyDownMonitor { NSEvent.removeMonitor(keyDownMonitor) }
        mouseDownMonitor = nil
        mouseUpMonitor = nil
        keyDownMonitor = nil
    }

    func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
    }

    private func isPointInsideOwnWindow(_ point: NSPoint) -> Bool {
        NSApp.windows.contains { $0.isVisible && $0.frame.contains(point) }
    }

    /// Apps where sending automatic background ⌘C on mouse drag causes intrusive UI toasts
    /// (e.g. WeChat's "已复制" HUD) or file-selection conflicts (Finder/Desktop).
    private static let noAutoClipboardFallbackBundleIDs: Set<String> = [
        "com.tencent.xinWeChat",
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.systempreferences"
    ]

    /// Non-text Accessibility roles where mouse dragging means box-selecting files/messages/items,
    /// resizing windows, or scrolling — never text selection.
    private static let nonTextAXRoles: Set<String> = [
        "AXTable", "AXOutline", "AXList", "AXCollection",
        "AXImage", "AXScrollBar", "AXSplitter", "AXSlider",
        "AXButton", "AXCheckBox", "AXRadioButton", "AXToolbar",
        "AXMenuBar", "AXMenu", "AXWindow", "AXDesktop"
    ]

    private func isIBeamCursorActive() -> Bool {
        guard let current = NSCursor.currentSystem else { return false }
        if current == NSCursor.iBeam || current == NSCursor.iBeamCursorForVerticalLayout {
            return true
        }
        // Fallback comparison by hotspot & size (macOS sometimes returns distinct NSCursor instances)
        let curSize = current.image.size
        let ibSize = NSCursor.iBeam.image.size
        if curSize == ibSize && current.hotSpot == NSCursor.iBeam.hotSpot {
            return current.image.tiffRepresentation == NSCursor.iBeam.image.tiffRepresentation
        }
        return false
    }

    private func focusedAXRole(app: NSRunningApplication?) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let focusedElement: AXUIElement?
        if let pid = app?.processIdentifier {
            let appEl = AXUIElementCreateApplication(pid)
            var obj: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &obj) == .success, let obj {
                focusedElement = (obj as! AXUIElement)
            } else {
                focusedElement = nil
            }
        } else {
            focusedElement = nil
        }
        guard let el = focusedElement else { return nil }
        var roleObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleObj) == .success {
            return roleObj as? String
        }
        return nil
    }

    private func shouldAllowAutoClipboardFallback(for app: NSRunningApplication?) -> Bool {
        guard AppSettings.shared.useClipboardFallbackForSelection else { return false }
        if let bid = app?.bundleIdentifier, Self.noAutoClipboardFallbackBundleIDs.contains(bid) {
            return false
        }
        // If current cursor is I-beam, user is definitely dragging across text
        if isIBeamCursorActive() {
            return true
        }
        // Otherwise only allow fallback if focused element is explicitly a text/web area and not a list/table/image
        if let role = focusedAXRole(app: app) {
            if Self.nonTextAXRoles.contains(role) {
                return false
            }
            return role == "AXWebArea" || role == "AXTextArea" || role == "AXTextField" || role == "AXStaticText"
        }
        return false
    }

    private func handleMouseUp(endPoint: NSPoint, clickCount: Int) async {
        let settings = AppSettings.shared
        guard settings.autoPopupToolbar else { return }
        guard !settings.isAutoSelectionTemporarilyDisabled else { return }

        // Never trigger auto-selection when clicking/dragging inside our own floating panels or Settings window
        if isPointInsideOwnWindow(endPoint) { return }
        if let start = mouseDownPoint, isPointInsideOwnWindow(start) { return }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        if frontApp.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        if settings.isAppDisabled(frontApp.bundleIdentifier) { return }

        let draggedDistance: CGFloat = mouseDownPoint.map { hypot(endPoint.x - $0.x, endPoint.y - $0.y) } ?? 0
        guard draggedDistance >= 6 || clickCount >= 2 else { return }

        // Capture cursor/role intent right at mouse-up before sleeping
        let allowAutoFallback = shouldAllowAutoClipboardFallback(for: frontApp)

        // Wait briefly for target app to finalize text selection
        try? await Task.sleep(nanoseconds: 140_000_000)
        if Task.isCancelled { return }

        guard let capture = await captureSelectedText(
            mouseLocation: endPoint,
            allowClipboardFallback: allowAutoFallback
        ), !capture.text.isEmpty else {
            return
        }

        if capture.text == lastText && Date().timeIntervalSince(lastCaptureTime) < 0.8 {
            return
        }
        lastText = capture.text
        lastCaptureTime = Date()
        onSelectionDetected?(capture)
    }

    /// Reads selected text from the frontmost app via Accessibility API first,
    /// then falls back to safe clipboard copy + restore for Chrome / Electron / PDF apps.
    func captureSelectedText(
        mouseLocation: NSPoint = NSEvent.mouseLocation,
        allowClipboardFallback: Bool = true
    ) async -> SelectionCapture? {
        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        let appName = frontApp?.localizedName

        if let axText = readSelectedTextViaAccessibility(app: frontApp) {
            let trimmed = axText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return SelectionCapture(
                    text: trimmed,
                    mouseLocation: mouseLocation,
                    sourceApp: frontApp,
                    bundleID: bundleID,
                    appName: appName
                )
            }
        }

        if allowClipboardFallback, let clipText = await readSelectedTextViaClipboard() {
            let trimmed = clipText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return SelectionCapture(
                    text: trimmed,
                    mouseLocation: mouseLocation,
                    sourceApp: frontApp,
                    bundleID: bundleID,
                    appName: appName
                )
            }
        }

        return nil
    }

    private func readSelectedTextViaAccessibility(app: NSRunningApplication?) -> String? {
        guard AXIsProcessTrusted() else { return nil }

        // Enable accessibility tree for Chromium / Electron apps on demand
        if let pid = app?.processIdentifier {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

            var focusedObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
               let focused = focusedObj {
                let axEl = focused as! AXUIElement
                if let str = extractSelectedText(from: axEl) {
                    return str
                }
            }
        }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
           let focused = focusedObj {
            let axEl = focused as! AXUIElement
            return extractSelectedText(from: axEl)
        }
        return nil
    }

    private func extractSelectedText(from element: AXUIElement) -> String? {
        var selectedObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
           let str = selectedObj as? String, !str.isEmpty {
            return str
        }
        // Fallback: read selected text range + full value (helps some native controls)
        var rangeObj: CFTypeRef?
        var valueObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeObj) == .success,
           AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueObj) == .success,
           let rangeVal = rangeObj,
           let fullStr = valueObj as? String {
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(rangeVal as! AXValue, .cfRange, &cfRange), cfRange.length > 0 {
                let ns = fullStr as NSString
                if cfRange.location >= 0 && cfRange.location + cfRange.length <= ns.length {
                    return ns.substring(with: NSRange(location: cfRange.location, length: cfRange.length))
                }
            }
        }
        return nil
    }

    private func readSelectedTextViaClipboard() async -> String? {
        guard AXIsProcessTrusted() else { return nil }

        let pasteboard = NSPasteboard.general
        let backup = PasteboardSnapshot.capture(from: pasteboard)
        let beforeCount = pasteboard.changeCount

        KeySimulator.sendCommandKey(virtualKey: CGKeyCode(kVK_ANSI_C))

        var copied: String?
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 25_000_000)
            if pasteboard.changeCount != beforeCount {
                // Ignore file/image copies (e.g. dragging or multi-selecting files/images)
                let types = Set(pasteboard.types ?? [])
                if types.contains(.fileURL) || (types.contains(.png) && !types.contains(.string)) || (types.contains(.tiff) && !types.contains(.string)) {
                    copied = nil
                } else {
                    copied = pasteboard.string(forType: .string)
                }
                break
            }
        }

        backup.restore(to: pasteboard)
        return copied
    }
}

struct PasteboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        var captured: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var map: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    map[type] = data
                }
            }
            if !map.isEmpty { captured.append(map) }
        }
        return PasteboardSnapshot(items: captured)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let pbItems = items.map { map -> NSPasteboardItem in
            let pbItem = NSPasteboardItem()
            for (type, data) in map { pbItem.setData(data, forType: type) }
            return pbItem
        }
        pasteboard.writeObjects(pbItems)
    }
}

enum KeySimulator {
    static func sendCommandKey(virtualKey: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        usleep(18_000)
        keyUp?.post(tap: .cghidEventTap)
    }

    static func sendKey(virtualKey: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true)
        keyDown?.flags = []
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        keyUp?.flags = []
        keyDown?.post(tap: .cghidEventTap)
        usleep(18_000)
        keyUp?.post(tap: .cghidEventTap)
    }
}
