import AppKit

/// Ties the parts together: permission → input and window manager → menu and windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ConfigStore()
    private let permission = AccessibilityPermission()
    private lazy var updates = UpdateChecker(store: store)
    private lazy var settings = SettingsWindowController(store: store)
    private lazy var introduction = IntroductionWindowController(store: store, permission: permission)
    private lazy var input = InputController(store: store) { [weak self] in self?.perform($0) }
    private lazy var menu = StatusMenu(delegate: self)
    /// Nil while tiling is paused or not permitted.
    private var wm: WindowManager? {
        didSet {
            input.wm = wm
            menu.update()
        }
    }
    private(set) var isPaused = false
    private var signalSources: [DispatchSourceSignal] = []

    var config: Config { store.config }
    var isPermitted: Bool { permission.isGranted }
    var isTiling: Bool { wm != nil }
    var availableUpdate: UpdateChecker.Release? { updates.available }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        replaceOtherInstances()
        installSignalHandlers()
        NSApp.mainMenu = MainMenu.make(target: self)
        // A hanging app must not hold up every window for the default six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.5)

        permission.onChange = { [weak self] granted in
            guard let self else { return }
            if granted {
                self.startTiling()
            } else {
                self.stopTiling()
                self.introduction.show(.permission)
            }
        }
        updates.onChange = { [weak self] in self?.menu.update() }
        menu.update()

        if permission.isGranted { startTiling() }
        if store.isFirstRun || !permission.isGranted {
            introduction.show(store.isFirstRun ? .welcome : .permission)
        }
        updates.start(isFirstRun: store.isFirstRun)
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopTiling()
        store.flush()
    }

    /// There is no Dock icon, so opening the app again is how people look for its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if permission.isGranted { settings.show() } else { introduction.show(.permission) }
        return false
    }

    private func startTiling() {
        if !input.start() { Log.input.error("Could not create the event tap") }
        if !isPaused { resume() }
    }

    private func stopTiling() {
        input.stop()
        wm?.stop()
        wm = nil
    }

    private func resume() {
        guard wm == nil else { return }
        let wm = WindowManager(store: store)
        wm.start(openSettings: { [weak self] in self?.openSettings() })
        self.wm = wm
    }

    /// Two window managers would fight over every window: the one started last wins, so a
    /// freshly installed version replaces the running one.
    private func replaceOtherInstances() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != getpid() }
        others.forEach { $0.terminate() }
        let deadline = Date.now.addingTimeInterval(3)
        while others.contains(where: { !$0.isTerminated }), Date.now < deadline {
            RunLoop.current.run(until: .now + 0.05)
        }
    }

    /// Ctrl-C in the terminal must not leave parked tabs off-screen.
    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
    }

    // MARK: Commands

    func perform(_ command: Command) {
        switch command {
        case .togglePause: togglePause()
        case .toggleSidebar: store.config.showSidebar.toggle(); menu.update()
        case .focusLeft: wm?.focusNeighbor(.left)
        case .focusRight: wm?.focusNeighbor(.right)
        case .focusUp: wm?.focusNeighbor(.up)
        case .focusDown: wm?.focusNeighbor(.down)
        case .moveLeft: wm?.moveFocused(.left)
        case .moveRight: wm?.moveFocused(.right)
        case .moveUp: wm?.moveFocused(.up)
        case .moveDown: wm?.moveFocused(.down)
        case .nextTab: wm?.cycleTab(by: 1)
        case .previousTab: wm?.cycleTab(by: -1)
        case .toggleZoom: wm?.toggleZoom()
        case .toggleFloating: wm?.toggleFloating()
        case .rotateSplit: wm?.rotateSplit()
        case .balance: wm?.balance()
        }
    }

    private func togglePause() {
        guard permission.isGranted else { return introduction.show(.permission) }
        isPaused.toggle()
        if isPaused {
            wm?.stop()
            wm = nil
        } else {
            resume()
        }
    }

    @objc func retile() { wm?.retile() }
    @objc func openSettings() { settings.show() }
    @objc func openIntroduction() { introduction.show(permission.isGranted ? .welcome : .permission) }
    @objc func checkForUpdates() { updates.checkAndTell() }
    @objc func downloadUpdate() { NSWorkspace.shared.open(updates.available?.page ?? AppInfo.releases) }
    @objc func reportProblem() { NSWorkspace.shared.open(AppInfo.newIssue) }

    @objc func openAbout() {
        let link = NSAttributedString(string: AppInfo.website.absoluteString,
                                      attributes: [.link: AppInfo.website, .font: NSFont.systemFont(ofSize: 11)])
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: link])
    }
}
