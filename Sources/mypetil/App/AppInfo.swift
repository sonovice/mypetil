import AppKit
import ServiceManagement

/// Facts about this copy of mypetil and where it lives on the web.
enum AppInfo {
    static let repository = "sonovice/mypetil"
    static let website = URL(string: "https://github.com/\(repository)")!
    static let releases = URL(string: "https://github.com/\(repository)/releases")!
    static let latestRelease = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    /// Nil when running outside an app bundle (`swift run`).
    static var version: String? { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String }
    static var build: String? { Bundle.main.infoDictionary?["CFBundleVersion"] as? String }

    /// A new issue, prefilled with what is needed to understand a report.
    static var newIssue: URL {
        var components = URLComponents(string: "https://github.com/\(repository)/issues/new")!
        let displays = NSScreen.screens.map { "\(Int($0.frame.width))×\(Int($0.frame.height))" }.joined(separator: ", ")
        components.queryItems = [URLQueryItem(name: "body", value: """


        ---
        mypetil \(version ?? "dev") (\(build ?? "–"))
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Displays: \(displays)
        """)]
        return components.url!
    }
}

/// Starting mypetil at login.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Fails when mypetil does not run as an app bundle, or macOS wants the user to approve it first.
    static func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
