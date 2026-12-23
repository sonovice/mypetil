import AppKit
import ApplicationServices
import Observation

/// Whether macOS lets mypetil control windows, kept up to date while the app runs.
@Observable
@MainActor
final class AccessibilityPermission {
    private(set) var isGranted = AXIsProcessTrusted()
    @ObservationIgnored var onChange: ((Bool) -> Void)?
    @ObservationIgnored private var timer: Timer?

    init() {
        // Undocumented but long-standing: posted whenever the list in System Settings changes.
        // It arrives slightly before the new state can be read.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { self?.refresh() } }
        }
        scheduleTimer()
    }

    /// Shows the macOS prompt, which also puts mypetil on the list, and opens that list.
    func request() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func refresh() {
        let granted = AXIsProcessTrusted()
        guard granted != isGranted else { return }
        isGranted = granted
        Log.app.notice("Accessibility permission \(granted ? "granted" : "withdrawn", privacy: .public)")
        scheduleTimer()
        onChange?(granted)
    }

    /// Fallback for a missed notification; quick only while the user is about to grant access.
    private func scheduleTimer() {
        timer?.invalidate()
        let interval: TimeInterval = isGranted ? 10 : 1
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
