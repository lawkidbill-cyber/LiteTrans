import AppKit
import SwiftUI

/// Non-activating floating panel that supports hover tracking even while inactive
/// without stealing focus from the target app's input box until a text field is explicitly clicked.
final class FloatingPanel: NSPanel {
    var allowsKeyWindow: Bool = true

    init(contentRect: NSRect, allowsKeyWindow: Bool = true) {
        self.allowsKeyWindow = allowsKeyWindow
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isMovableByWindowBackground = true
        self.acceptsMouseMovedEvents = true
        self.animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool {
        allowsKeyWindow
    }

    override var canBecomeMain: Bool {
        false
    }

    func focusForTextInput() {
        guard allowsKeyWindow else { return }
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        makeKeyAndOrderFront(nil)
    }

    /// Smoothly resizes the panel to match updated SwiftUI content while keeping its top edge anchored.
    func resizeToFitContent(animated: Bool = false) {
        guard let contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let fitting = contentView.fittingSize
        guard fitting.width > 50, fitting.height > 40 else { return }

        let oldFrame = frame
        let newWidth = max(fitting.width, 448)
        let newHeight = fitting.height

        guard abs(oldFrame.width - newWidth) > 2 || abs(oldFrame.height - newHeight) > 2 else { return }

        // Keep top-left anchored so card grows downward naturally
        let topY = oldFrame.maxY
        var newOrigin = NSPoint(x: oldFrame.minX, y: topY - newHeight)

        let screen = self.screen ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            newOrigin.x = max(visible.minX + 8, min(newOrigin.x, visible.maxX - newWidth - 8))
            newOrigin.y = max(visible.minY + 8, min(newOrigin.y, visible.maxY - newHeight - 8))
        }

        let targetFrame = NSRect(origin: newOrigin, size: NSSize(width: newWidth, height: newHeight))
        setFrame(targetFrame, display: true, animate: animated)
    }

    func positionNear(anchor: NSPoint, preferAbove: Bool = true, verticalOffset: CGFloat = 14) {
        let size = frame.size
        let targetScreen = NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = anchor.x - size.width * 0.35
        var y = preferAbove ? (anchor.y + verticalOffset) : (anchor.y - size.height - verticalOffset)

        if preferAbove && (y + size.height > visible.maxY - 8) {
            y = anchor.y - size.height - verticalOffset
        } else if !preferAbove && (y < visible.minY + 8) {
            y = anchor.y + verticalOffset
        }

        x = max(visible.minX + 10, min(x, visible.maxX - size.width - 10))
        y = max(visible.minY + 10, min(y, visible.maxY - size.height - 10))

        setFrameOrigin(NSPoint(x: x, y: y))
    }

    func positionCenteredOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: visible.midX - frame.width / 2,
            y: visible.midY - frame.height / 2 + 60
        )
        setFrameOrigin(origin)
    }
}

/// Hosting view that enables instant first-click interaction on inactive floating panels.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// Reliable AppKit hover tracker that works even inside inactive floating panels (`activeAlways`).
struct AlwaysActiveHoverModifier: ViewModifier {
    let onHoverChanged: (Bool) -> Void

    func body(content: Content) -> some View {
        content.background(AlwaysActiveTrackingView(onHoverChanged: onHoverChanged))
    }
}

private struct AlwaysActiveTrackingView: NSViewRepresentable {
    let onHoverChanged: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onHoverChanged = onHoverChanged
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.onHoverChanged = onHoverChanged
    }
}

private final class TrackingNSView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        self.trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }
}

extension View {
    func alwaysActiveHover(_ onChange: @escaping (Bool) -> Void) -> some View {
        modifier(AlwaysActiveHoverModifier(onHoverChanged: onChange))
    }
}
