import AppKit

/// A shortcut that opens an app, folder or file.
struct Launcher: Codable, Equatable, Identifiable {
    /// Only identifies the row while the app runs; not stored.
    let id = UUID()
    var shortcut: Shortcut?
    /// An app bundle, folder or file; `~` is expanded.
    var path: String
    /// Start another instance of the app (`open -n`), e.g. for a new terminal window.
    var newInstance = false

    private enum CodingKeys: String, CodingKey { case shortcut, path, newInstance }
    /// Until config version 3 a launcher was one key, always with ⌃⌥.
    private enum LegacyKeys: String, CodingKey { case key }

    init(shortcut: Shortcut?, path: String, newInstance: Bool = false) {
        self.shortcut = shortcut
        self.path = path
        self.newInstance = newInstance
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        newInstance = try c.decodeIfPresent(Bool.self, forKey: .newInstance) ?? false
        if let key = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(String.self, forKey: .key) {
            shortcut = Shortcut(text: "ctrl+alt+\(key)")
        } else {
            shortcut = try c.decodeIfPresent(Shortcut.self, forKey: .shortcut)
        }
    }

    static func == (a: Launcher, b: Launcher) -> Bool {
        a.shortcut == b.shortcut && a.path == b.path && a.newInstance == b.newInstance
    }

    var url: URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }
    var isApp: Bool { url.pathExtension == "app" }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
    var displayName: String { FileManager.default.displayName(atPath: url.path) }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    func open() {
        guard exists else {
            Log.app.error("Launcher target is missing: \(path, privacy: .public)")
            NSSound.beep()
            return
        }
        guard isApp else {
            NSWorkspace.shared.open(url)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = newInstance
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [path] _, error in
            if let error { Log.app.error("Could not open \(path, privacy: .public): \(error)") }
        }
    }
}
