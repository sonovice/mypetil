import AppKit
import SwiftUI

/// First-run guide: what mypetil does, the permission it needs, and how to use it.
@MainActor
final class IntroductionWindowController {
    enum Step: Int, CaseIterable { case welcome, permission, mouse, keyboard }

    private let store: ConfigStore
    private let permission: AccessibilityPermission
    private var window: NSWindow?

    init(store: ConfigStore, permission: AccessibilityPermission) {
        self.store = store
        self.permission = permission
    }

    func show(_ step: Step) {
        let view = IntroductionView(store: store, permission: permission, step: step) { [weak self] in self?.window?.close() }
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        let window = self.window ?? makeWindow()
        self.window = window
        window.contentViewController = host
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = String(localized: "Introduction")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        return window
    }
}

private struct IntroductionView: View {
    let store: ConfigStore
    let permission: AccessibilityPermission
    @State var step: IntroductionWindowController.Step
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .welcome: WelcomeStep()
                case .permission: PermissionStep(permission: permission)
                case .mouse: MouseStep(modifiers: store.config.dragModifiers)
                case .keyboard: KeyboardStep(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .padding(.top, 40)
            footer
        }
        .frame(width: 680, height: 520)
        .animation(.smooth(duration: 0.25), value: step)
    }

    private var footer: some View {
        HStack {
            Button("Back") { move(-1) }
                .opacity(step == .welcome ? 0 : 1)
                .disabled(step == .welcome)
            Spacer()
            if step == .keyboard {
                Button("Get started", action: close).keyboardShortcut(.defaultAction)
            } else {
                Button("Continue") { move(1) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == .permission && !permission.isGranted)
            }
        }
        .controlSize(.large)
        .overlay { progress }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var progress: some View {
        HStack(spacing: 7) {
            ForEach(IntroductionWindowController.Step.allCases, id: \.self) { s in
                Circle().fill(s == step ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue + 1) of \(IntroductionWindowController.Step.allCases.count)")
    }

    private func move(_ offset: Int) {
        step = .init(rawValue: step.rawValue + offset) ?? step
    }
}

private struct StepHeader: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 500)
        }
    }
}

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 24) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
                .accessibilityHidden(true)
            StepHeader(title: "Welcome to mypetil", text: "Your windows arrange themselves. You decide where they go.")
            VStack(alignment: .leading, spacing: 16) {
                feature("square.split.2x2", "No overlaps, no searching", "Every new window gets its own tile, and the others make room.")
                feature("hand.draw", "Drag instead of memorizing", "Drop a window on an edge to split, in the middle to make tabs.")
                feature("sidebar.left", "Everything in view", "The sidebar lists every window, including those on other desktops.")
            }
        }
    }

    private func feature(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Color.accentColor).frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PermissionStep: View {
    let permission: AccessibilityPermission

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: permission.isGranted ? "checkmark.shield.fill" : "hand.raised.fill")
                .font(.system(size: 60))
                .foregroundStyle(permission.isGranted ? Color.green : .accentColor)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: 90)
                .accessibilityHidden(true)
            StepHeader(title: "Allow mypetil to move windows",
                       text: "macOS asks for your permission before an app may arrange the windows of other apps. mypetil only uses their titles, positions and sizes. It never reads what is inside, and none of this leaves your Mac.")
            if permission.isGranted {
                Label("Permission granted. mypetil is arranging your windows.", systemImage: "checkmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button("Open System Settings") { permission.request() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Turn on “mypetil” under Accessibility. This page continues by itself.")
                        .foregroundStyle(.secondary)
                }
                Text("Already on, but nothing happens? Remove mypetil from the list with − and turn it on again.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct MouseStep: View {
    let modifiers: Modifiers

    var body: some View {
        // The gestures can be switched off; the introduction still shows the usual key.
        let shown = modifiers.isEmpty ? .option : modifiers
        VStack(spacing: 30) {
            StepHeader(title: "Arrange with the mouse",
                       text: "Hold \(shown.symbols) and drag anywhere in a window. A preview shows the result before you let go; Esc cancels.")
            HStack(alignment: .top, spacing: 18) {
                card(.split, shown, "Split", "Drop on an edge of a window to share its space.")
                card(.tab, shown, "Tabs", "Drop in the middle to put windows behind each other.")
                card(.resize, shown, "Resize", "Drag with the right button. The neighbors adapt.")
            }
            Text("Dragging a title bar or a window’s edge works the same way.")
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private func card(_ kind: GestureDemo.Kind, _ modifiers: Modifiers, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            GestureDemo(kind: kind, modifiers: modifiers)
            VStack(spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct KeyboardStep: View {
    @Bindable var store: ConfigStore

    var body: some View {
        VStack(spacing: 24) {
            StepHeader(title: "Or use the keyboard", text: "All shortcuts can be changed in the settings, where you can also add shortcuts for your favorite apps.")
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                row([.focusLeft, .focusRight, .focusUp, .focusDown], "Focus the window next to this one")
                row([.moveLeft, .moveRight, .moveUp, .moveDown], "Swap it with its neighbor")
                row([.toggleZoom], "Maximize / restore window")
                row([.toggleFloating], "Float / tile window")
                row([.nextTab], "Next tab")
            }
            Divider()
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    LoginItemToggle()
                    Toggle("Tell me about new versions", isOn: $store.config.checksForUpdates)
                }
                Spacer()
                Label("You will find mypetil in the menu bar.", systemImage: "menubar.arrow.up.rectangle")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// Commands that differ only in their arrow key share a row.
    @ViewBuilder
    private func row(_ commands: [Command], _ title: LocalizedStringKey) -> some View {
        let shortcuts = commands.compactMap { store.config.shortcuts[$0] }
        if let first = shortcuts.first {
            GridRow {
                HStack(spacing: 3) {
                    KeyCaps(shortcut: first)
                    ForEach(shortcuts.dropFirst(), id: \.self) { KeyCap(KeyNames.label(for: $0.keyCode)) }
                }
                .gridColumnAlignment(.trailing)
                Text(title).font(.system(size: 13))
            }
        }
    }
}

/// "Open at login", with the reason when macOS refuses.
struct LoginItemToggle: View {
    @State private var isOn = LoginItem.isEnabled
    @State private var error: String?

    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { isOn }, set: set))
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                isOn = LoginItem.isEnabled   // may have been changed in System Settings
            }
        if let error { Text(error).font(.callout).foregroundStyle(.secondary) }
    }

    private func set(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            error = nil
        } catch {
            Log.app.error("Login item: \(error)")
            self.error = error.localizedDescription
        }
        isOn = LoginItem.isEnabled
    }
}
