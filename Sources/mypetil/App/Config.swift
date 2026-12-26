import Foundation
import MypetilCore
import Observation

/// User settings, stored in `~/.config/mypetil/config.json`. Every key is optional.
struct Config: Codable, Equatable {
    /// Bumped when defaults change in a way that should reach existing config files.
    var configVersion = Config.currentVersion
    /// Space between tiles.
    var gap: CGFloat = 6
    /// Space between tiles and the sidebar / right screen edge (not top and bottom).
    var outerGap: CGFloat = 4
    var showSidebar = true
    var sidebarEdge = SidebarEdge.left
    var sidebarWidth: CGFloat = 220
    /// Solid sidebar colour as "#RRGGBB"; nil keeps the translucent system material.
    var sidebarColor: String?
    var tabBarHeight: CGFloat = 36
    /// While a window is maximized, any other one that gets the focus is maximized as well.
    var staysMaximized = false
    /// Coloured frame around the focused window.
    var showFocusBorder = true
    var focusBorderWidth: CGFloat = 2.5
    /// Corner radius of app windows, so the focus border hugs them. macOS 26 rounded
    /// windows considerably; apps with a toolbar are rounder still.
    var windowCornerRadius: CGFloat = Config.defaultWindowCornerRadius
    /// Share of a tile (per dimension) that counts as "middle" when dropping → tab.
    var centerZoneFraction: CGFloat = 0.4
    /// Bundle identifiers whose windows never get tiled.
    var floatingApps: [String] = [
        "com.apple.systempreferences",
        "com.apple.calculator",
        "com.apple.ActivityMonitor",
        "com.apple.archiveutility",
    ]

    var shortcuts = CommandShortcuts.defaults
    /// Shortcuts that open an app, folder or file.
    var launchers: [Launcher] = []

    /// Held while dragging: left button moves a window, right button resizes it. Empty: off.
    var dragModifiers: Modifiers = .option
    /// Dragging a tiled window by its title bar or edge works like the modifier gestures.
    var takesOverNativeDrags = true

    var checksForUpdates = true

    static let currentVersion = 4
    static let defaultWindowCornerRadius: CGFloat =
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))
            ? 16 : 10
    static let sidebarWidthRange: ClosedRange<CGFloat> = 150...420

    /// Space below tiles and sidebar: room for the focus border along the bottom edge.
    var bottomMargin: CGFloat { showFocusBorder ? focusBorderWidth.rounded(.up) : 0 }

    var layoutOptions: LayoutOptions {
        LayoutOptions(gap: gap, tabBarHeight: tabBarHeight)
    }

    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/mypetil/config.json")

    /// The stored settings, or nil if there are none yet.
    static func load() -> Config? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try JSONDecoder().decode(Config.self, from: data).migrated()
        } catch {
            // The defaults are about to be saved: keep the file with the typo for its owner.
            let backup = fileURL.deletingPathExtension().appendingPathExtension("invalid.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            Log.app.error("Invalid config, moved to \(backup.path, privacy: .public): \(error)")
            return nil
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try encoder.encode(self).write(to: Self.fileURL, options: .atomic)
        } catch {
            Log.app.error("Could not save the config: \(error)")
        }
    }

    /// Version 1 wrote all defaults into the file, so untouched old defaults are replaced.
    func migrated() -> Config {
        var c = self
        if c.configVersion < 2 {
            if c.gap == 8 { c.gap = Config().gap }
            if c.outerGap == 8 { c.outerGap = Config().outerGap }
        }
        if c.configVersion < 3, c.tabBarHeight == 28 { c.tabBarHeight = Config().tabBarHeight }
        if c.configVersion < 4 {
            // Version 4 brought more built-in shortcuts; the user's own ones have priority.
            for shortcut in c.launchers.compactMap(\.shortcut) {
                if let command = c.shortcuts.command(for: shortcut) { c.shortcuts[command] = nil }
            }
        }
        // Early versions listed System Settings under two spellings.
        if c.configVersion < 4 { c.floatingApps.removeAll { $0 == "com.apple.SystemPreferences" } }
        c.configVersion = Self.currentVersion
        return c
    }
}

/// The screen edge the sidebar sits at.
enum SidebarEdge: String, Codable { case left, right }

extension Config {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        configVersion = try c.decodeIfPresent(Int.self, forKey: .configVersion) ?? 1
        gap = try c.decodeIfPresent(CGFloat.self, forKey: .gap) ?? d.gap
        outerGap = try c.decodeIfPresent(CGFloat.self, forKey: .outerGap) ?? d.outerGap
        showSidebar = try c.decodeIfPresent(Bool.self, forKey: .showSidebar) ?? d.showSidebar
        sidebarEdge = try c.decodeIfPresent(SidebarEdge.self, forKey: .sidebarEdge) ?? d.sidebarEdge
        sidebarWidth = try c.decodeIfPresent(CGFloat.self, forKey: .sidebarWidth) ?? d.sidebarWidth
        sidebarColor = try c.decodeIfPresent(String.self, forKey: .sidebarColor)
        tabBarHeight = try c.decodeIfPresent(CGFloat.self, forKey: .tabBarHeight) ?? d.tabBarHeight
        staysMaximized = try c.decodeIfPresent(Bool.self, forKey: .staysMaximized) ?? d.staysMaximized
        showFocusBorder = try c.decodeIfPresent(Bool.self, forKey: .showFocusBorder) ?? d.showFocusBorder
        focusBorderWidth = try c.decodeIfPresent(CGFloat.self, forKey: .focusBorderWidth) ?? d.focusBorderWidth
        windowCornerRadius = try c.decodeIfPresent(CGFloat.self, forKey: .windowCornerRadius) ?? d.windowCornerRadius
        centerZoneFraction = try c.decodeIfPresent(CGFloat.self, forKey: .centerZoneFraction) ?? d.centerZoneFraction
        floatingApps = try c.decodeIfPresent([String].self, forKey: .floatingApps) ?? d.floatingApps
        shortcuts = try c.decodeIfPresent(CommandShortcuts.self, forKey: .shortcuts) ?? d.shortcuts
        launchers = try c.decodeIfPresent([Launcher].self, forKey: .launchers) ?? d.launchers
        dragModifiers = try c.decodeIfPresent(Modifiers.self, forKey: .dragModifiers) ?? d.dragModifiers
        takesOverNativeDrags = try c.decodeIfPresent(Bool.self, forKey: .takesOverNativeDrags) ?? d.takesOverNativeDrags
        checksForUpdates = try c.decodeIfPresent(Bool.self, forKey: .checksForUpdates) ?? d.checksForUpdates
    }
}

// MARK: - Shortcut conflicts

extension Config {
    enum ShortcutOwner: Equatable {
        case command(Command)
        case launcher(Launcher.ID)
    }

    /// The name of something else that uses `shortcut`, if there is any.
    func conflict(for shortcut: Shortcut?, of owner: ShortcutOwner) -> String? {
        guard let shortcut else { return nil }
        if let command = Command.allCases.first(where: { shortcuts[$0] == shortcut && owner != .command($0) }) {
            return String(localized: command.title)
        }
        return launchers.first { $0.shortcut == shortcut && owner != .launcher($0.id) }?.displayName
    }
}

/// The single source of truth for settings: edited by the settings window and the
/// sidebar's resize handle, persisted to disk, and pushed to the window manager.
@Observable
@MainActor
final class ConfigStore {
    var config: Config {
        didSet {
            guard config != oldValue else { return }
            scheduleSave()
            onChange?(config)
        }
    }

    @ObservationIgnored var onChange: ((Config) -> Void)?
    @ObservationIgnored private var saveWork: DispatchWorkItem?

    /// No settings were stored yet: mypetil runs for the first time.
    let isFirstRun: Bool

    init() {
        isFirstRun = !FileManager.default.fileExists(atPath: Config.fileURL.path)
        config = Config.load() ?? Config()
        config.save()   // persists migrations and gives users a file to edit
    }

    /// Starts from `config` without touching the user's file. For tests.
    init(_ config: Config) {
        isFirstRun = false
        self.config = config
    }

    /// Back to the defaults, except for what the user entered item by item.
    func reset() {
        var new = Config()
        new.launchers = config.launchers
        new.floatingApps = config.floatingApps
        config = new
    }

    /// Writes pending changes right away, e.g. before quitting.
    func flush() {
        guard let saveWork, !saveWork.isCancelled else { return }
        saveWork.cancel()
        self.saveWork = nil
        config.save()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveWork = nil
            self?.config.save()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}
