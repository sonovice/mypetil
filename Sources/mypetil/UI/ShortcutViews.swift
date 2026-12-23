import AppKit
import SwiftUI

/// A shortcut drawn as key caps.
struct KeyCaps: View {
    let shortcut: Shortcut

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(shortcut.modifiers.symbols.map(String.init).enumerated()), id: \.offset) { KeyCap($1) }
            KeyCap(KeyNames.label(for: shortcut.keyCode))
        }
        .accessibilityElement()
        .accessibilityLabel(shortcut.symbols)
    }
}

struct KeyCap: View {
    let label: String
    var isLit = false
    init(_ label: String, isLit: Bool = false) {
        self.label = label
        self.isLit = isLit
    }

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 5)
            .frame(minWidth: 22, minHeight: 22)
            .foregroundStyle(isLit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isLit ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// Click, press keys, done. ⎋ keeps the old shortcut, ⌫ removes it.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    /// What else uses this shortcut, if anything.
    var conflict: String?
    @State private var recorder = Recorder()

    var body: some View {
        HStack(spacing: 6) {
            if let conflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("Already used for “\(conflict)”")
                    .accessibilityLabel("Already used for “\(conflict)”")
            }
            Button { recorder.isActive ? recorder.stop() : recorder.start { shortcut = $0 } } label: {
                Group {
                    if recorder.isActive {
                        Text("Press keys…").foregroundStyle(Color.accentColor)
                    } else if let shortcut {
                        Text(shortcut.symbols).foregroundStyle(.primary)
                    } else {
                        Text("None").foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 12))
                .frame(width: 104, height: 21)
                .background(Color(nsColor: .controlColor), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(recorder.isActive ? Color.accentColor : Color(nsColor: .separatorColor),
                                      lineWidth: recorder.isActive ? 2 : 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click and press the new shortcut. ⌫ removes it, ⎋ cancels.")
        }
        .onDisappear { recorder.stop() }
    }

    /// Listens to the keys while recording; mypetil's own shortcuts are off meanwhile.
    @Observable
    @MainActor
    final class Recorder {
        private(set) var isActive = false
        @ObservationIgnored private var monitor: Any?
        @ObservationIgnored private var resignObserver: Any?
        /// Only one field records at a time.
        private static weak var current: Recorder?

        func start(_ done: @escaping (Shortcut?) -> Void) {
            Self.current?.stop()
            Self.current = self
            isActive = true
            InputController.isRecordingShortcut = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                let pressed = Shortcut(Int(event.keyCode), Modifiers(event.modifierFlags))
                switch pressed.text {
                case "escape": self.stop()
                case "delete", "forwarddelete": done(nil); self.stop()
                default:
                    guard pressed.isUsable else { NSSound.beep(); return nil }
                    done(pressed)
                    self.stop()
                }
                return nil
            }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
        }

        func stop() {
            guard isActive else { return }
            isActive = false
            if Self.current === self { InputController.isRecordingShortcut = false }
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            monitor = nil
            resignObserver = nil
        }
    }
}
