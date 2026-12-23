import AppKit
import MypetilCore
import Observation

/// Looks for a newer release on GitHub, at most once a day, and only tells the user about it:
/// downloading and replacing the app stays in their hands. Nothing about the user is sent.
@Observable
@MainActor
final class UpdateChecker {
    struct Release: Decodable {
        let tag: String
        let page: URL
        var version: Version? { Version(tag) }

        enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url" }
    }

    /// A release newer than this app.
    private(set) var available: Release? {
        didSet { onChange?() }
    }
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private var timer: Timer?

    private static let lastCheckKey = "lastUpdateCheck"
    private static let interval: TimeInterval = 24 * 60 * 60

    init(store: ConfigStore) {
        self.store = store
    }

    /// - Parameter isFirstRun: The user has not seen the switch for this yet: ask GitHub tomorrow at the earliest.
    func start(isFirstRun: Bool) {
        if isFirstRun { UserDefaults.standard.set(Date.now, forKey: Self.lastCheckKey) }
        let timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer.tolerance = 10 * 60
        self.timer = timer
        checkIfDue()
    }

    private func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard store.config.checksForUpdates, AppInfo.version != nil,
              Date.now.timeIntervalSince(last) > Self.interval else { return }
        Task {
            do { try await check() } catch { Log.app.info("Update check failed: \(error)") }
        }
    }

    /// Checks right away and reports the result in a dialog.
    func checkAndTell() {
        Task {
            let alert = NSAlert()
            do {
                try await check()
                if let available {
                    alert.messageText = String(localized: "mypetil \(available.version?.description ?? available.tag) is available")
                    alert.informativeText = String(localized: "You have version \(AppInfo.version ?? "–").")
                    alert.addButton(withTitle: String(localized: "Download…"))
                    alert.addButton(withTitle: String(localized: "Later"))
                } else {
                    alert.messageText = String(localized: "mypetil is up to date")
                    alert.informativeText = String(localized: "You have version \(AppInfo.version ?? "–").")
                }
            } catch {
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Could not check for updates")
                alert.informativeText = error.localizedDescription
            }
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn, let available, alert.buttons.count > 1 {
                NSWorkspace.shared.open(available.page)
            }
        }
    }

    private func check() async throws {
        var request = URLRequest(url: AppInfo.latestRelease, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        UserDefaults.standard.set(Date.now, forKey: Self.lastCheckKey)
        // 404: nothing released yet.
        guard status != 404 else { available = nil; return }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(Release.self, from: data)
        let current = AppInfo.version.flatMap(Version.init)
        available = if let new = release.version, let current, new > current { release } else { nil }
    }
}
