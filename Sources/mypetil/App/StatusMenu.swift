import AppKit

/// The menu-bar item. Built anew whenever it opens, so it always shows the current state.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private unowned let app: AppDelegate

    init(delegate: AppDelegate) {
        app = delegate
        super.init()
        let image = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "rectangle.split.2x2.fill", accessibilityDescription: nil)
        image?.isTemplate = true
        item.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Reflects the state in the menu-bar icon.
    func update() {
        item.button?.appearsDisabled = !app.isTiling
        let status = !app.isPermitted ? String(localized: "mypetil needs access")
            : app.isPaused ? String(localized: "mypetil is paused") : "mypetil"
        item.button?.toolTip = status
        item.button?.setAccessibilityLabel(status)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let update = app.availableUpdate {
            add(String(localized: "Update to \(update.version?.description ?? update.tag)…"), #selector(AppDelegate.downloadUpdate), symbol: "arrow.down.circle")
            menu.addItem(.separator())
        }
        if app.isPermitted {
            add(app.isPaused ? String(localized: "Resume tiling") : String(localized: "Pause tiling"), .togglePause,
                symbol: app.isPaused ? "play" : "pause")
            if app.isTiling {
                add(app.config.showSidebar ? String(localized: "Hide sidebar") : String(localized: "Show sidebar"),
                    .toggleSidebar, symbol: "sidebar.left")
                menu.addItem(.separator())
                menu.addItem(.sectionHeader(title: String(localized: "Active window")))
                add(String(localized: "Maximize / restore"), .toggleZoom, symbol: "arrow.up.left.and.arrow.down.right")
                add(String(localized: "Float / tile"), .toggleFloating, symbol: "macwindow.on.rectangle")
                add(String(localized: "Rotate split"), .rotateSplit, symbol: "rectangle.landscape.rotate")
                menu.addItem(.separator())
                menu.addItem(.sectionHeader(title: String(localized: "All windows")))
                add(String(localized: "Make tiles equal"), .balance, symbol: "square.split.2x2")
                add(String(localized: "Arrange again"), #selector(AppDelegate.retile), symbol: "arrow.clockwise")
            }
        } else {
            add(String(localized: "Allow access to windows…"), #selector(AppDelegate.openIntroduction), symbol: "lock")
        }
        menu.addItem(.separator())
        add(String(localized: "Settings…"), #selector(AppDelegate.openSettings), key: ",", symbol: "gearshape")
        add(String(localized: "Introduction…"), #selector(AppDelegate.openIntroduction), symbol: "questionmark.circle")
        add(String(localized: "Check for updates…"), #selector(AppDelegate.checkForUpdates), symbol: "arrow.triangle.2.circlepath")
        add(String(localized: "Report a problem…"), #selector(AppDelegate.reportProblem), symbol: "ladybug")
        menu.addItem(.separator())
        add(String(localized: "About mypetil"), #selector(AppDelegate.openAbout), symbol: "info.circle")
        add(String(localized: "Quit mypetil"), #selector(NSApplication.terminate(_:)), key: "q", target: NSApp, symbol: "power")
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil, symbol: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = target ?? app
        entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.menu?.addItem(entry)
        return entry
    }

    /// A command, with its current shortcut.
    private func add(_ title: String, _ command: Command, symbol: String) {
        let entry = add(title, #selector(run(_:)), target: self, symbol: symbol)
        entry.representedObject = command
        if let shortcut = app.config.shortcuts[command], let key = KeyNames.character(for: shortcut.keyCode) {
            entry.keyEquivalent = key
            entry.keyEquivalentModifierMask = shortcut.modifiers.eventFlags
        }
    }

    @objc private func run(_ sender: NSMenuItem) {
        if let command = sender.representedObject as? Command { app.perform(command) }
    }
}

/// Never visible for a menu-bar app, but it makes ⌘W, ⌘Q, ⌘C, ⌘V … work in mypetil's windows.
@MainActor
enum MainMenu {
    static func make(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ entries: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (title, action, key) in entries { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        submenu("mypetil", [
            ("Settings", #selector(AppDelegate.openSettings), ","),
            ("Quit", #selector(NSApplication.terminate(_:)), "q"),
        ])
        submenu("Edit", [
            ("Undo", Selector(("undo:")), "z"),
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        submenu("Window", [
            ("Close", #selector(NSWindow.performClose(_:)), "w"),
            ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        ])
        return main
    }
}
