import AppKit
import SwiftUI

/// A piece of mypetil's on-screen chrome (focus border, preview, tab strip, sidebar): content
/// that can be shown on whatever desktop the user is on.
///
/// macOS sometimes ties a panel to a single desktop although it is meant for all of them, most
/// likely when displays come and go. On every other desktop it then stays invisible, and neither
/// ordering it in again nor setting its `collectionBehavior` frees it. A new panel is not
/// affected, so a stuck one is replaced as soon as it is needed.
@MainActor
final class Chrome {
    private let content: NSView
    private let level: NSWindow.Level
    private let clickThrough: Bool
    private var panel: ChromePanel

    init(_ content: NSView, level: NSWindow.Level, clickThrough: Bool) {
        self.content = content
        self.level = level
        self.clickThrough = clickThrough
        panel = ChromePanel(level: level, clickThrough: clickThrough)
        panel.contentView = content
    }

    var opacity: CGFloat {
        get { panel.alphaValue }
        set { panel.alphaValue = newValue }
    }

    /// Shows the content at `rect` (AX coordinates).
    /// - Parameters:
    ///   - animated: Glide there, if the content is already visible.
    ///   - window: Another app's window to stay directly below, so windows in front of that one
    ///     (floating windows, dialogs) stay in front of the chrome too. Nil: in front of its level.
    func show(at rect: CGRect, animated: Bool = false, below window: CGWindowID? = nil) {
        if isStuckOnAnotherDesktop { replacePanel() }
        panel.setAXFrame(rect, animated: animated && panel.isVisible)
        if let window { panel.order(.below, relativeTo: Int(window)) } else { panel.orderFrontRegardless() }
    }

    /// Moves the content without showing it or changing its place in front of or behind others.
    func move(to rect: CGRect) { panel.setAXFrame(rect) }

    func hide() { panel.orderOut(nil) }

    /// A panel that was never shown has no window number yet and is on no desktop at all.
    private var isStuckOnAnotherDesktop: Bool { panel.windowNumber > 0 && !panel.isOnActiveSpace }

    private func replacePanel() {
        Log.app.notice("Replacing panel \(self.panel.windowNumber), which is stuck on another desktop")
        let stuck = panel
        panel = ChromePanel(level: level, clickThrough: clickThrough)
        panel.alphaValue = stuck.alphaValue
        stuck.contentView = nil
        panel.contentView = content
        stuck.close()
    }
}

/// Borderless, non-activating panel. Clicking it never steals focus from the app the user is
/// working in.
private final class ChromePanel: NSPanel {
    init(level: NSWindow.Level, clickThrough: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        // Not `isFloatingPanel`: it would silently raise the level to .floating, putting focus
        // border and tab strips above floating windows.
        self.level = level
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
        ignoresMouseEvents = clickThrough
        animationBehavior = .none
        // No .fullScreenAuxiliary: chrome must stay out of native full-screen spaces.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    /// AppKit pushes windows out of the menu bar when they are ordered in. Chrome must stay
    /// exactly where it is put: a focus border around a window at the top reaches into it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Positions the panel using AX coordinates.
    func setAXFrame(_ rect: CGRect, animated: Bool = false) {
        let target = Screens.toCocoa(rect)
        guard frame != target else { return }
        // Always through the animator: an immediate move (duration 0) also replaces an
        // animation still in flight, which a plain setFrame would not.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.12 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target, display: true)
        }
    }
}

/// Hosting view that reacts to the first click even though its window is never key.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
