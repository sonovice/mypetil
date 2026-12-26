import AppKit
import MypetilCore

/// Owns all state: known windows, one layout tree per desktop and display, and the UI that
/// mirrors it. The extensions next to this file hold the behaviour by topic.
///
/// Everything runs on the main thread: AX observers and the event tap deliver on the
/// main run loop.
@MainActor
final class WindowManager {
    let store: ConfigStore
    var config: Config { store.config }

    var windows: [CGWindowID: ManagedWindow] = [:]
    /// Every workspace seen so far: one per Space and display. Inactive ones keep their layout.
    var allWorkspaces: [WorkspaceKey: Workspace] = [:]
    /// Desktop numbers as Mission Control shows them, refreshed with the workspaces.
    var spaceNumbers: [Spaces.ID: Int] = [:]
    /// The workspaces currently on screen, one per display.
    var workspaces: [Workspace] = []
    var focusedID: CGWindowID?

    var observers: [pid_t: AppObserver] = [:]
    /// Apps being connected to in the background, and those with news in the meantime.
    var connecting: Set<pid_t> = []
    var rescan: Set<pid_t> = []
    /// The next attempt to reach apps that could not be reached yet.
    var retries: [pid_t: DispatchWorkItem] = [:]
    var hiddenApps: Set<pid_t> = []
    /// Windows in native full screen; they live in their own Space, outside our layout.
    var fullScreen: Set<CGWindowID> = []
    /// Learned minimum sizes: windows that refused to become smaller than this.
    var minSizes: [CGWindowID: CGSize] = [:]

    // Placement bookkeeping.
    /// The frame the layout last asked for (or the parking spot of a hidden tab).
    var targetFrames: [CGWindowID: CGRect] = [:]
    /// The frame we expect the window to have now: the target, or a deviation we accepted
    /// (fixed-size window centred in its tile, learned minimum).
    var expectedFrames: [CGWindowID: CGRect] = [:]
    /// Placements not yet confirmed. Many apps (Chromium, Electron, …) apply AX frame
    /// changes asynchronously, so we check back a moment later instead of reading back at once.
    var unverified: [CGWindowID: Int] = [:]
    var parkedTabs: Set<CGWindowID> = []

    // Reacting to frame changes we did not cause.
    var touchedByUser: Set<CGWindowID> = []
    var settleWork: [CGWindowID: DispatchWorkItem] = [:]
    var isMouseDown = false
    var lastMouseUp: TimeInterval = 0

    /// While the windows that already exist are being discovered: they are not tiled one by
    /// one but arranged as a whole from where they are (see `inferLayouts`).
    var isStarting = false
    /// Apps whose windows have to be known before the start is complete.
    var awaited: Set<pid_t> = []
    /// Where every window was when we started, straight from the window server. Lets windows
    /// of apps that answer late still take their old place; empty once starting is long over.
    var startFrames: [CGWindowID: CGRect] = [:]
    /// Set once by `stop()`: work already scheduled must not touch windows any more.
    var isStopped = false
    /// Undo the subscriptions made in `start`.
    var subscriptions: [() -> Void] = []

    var layoutScheduled = false
    var uiScheduled = false
    var verifyScheduled = false
    var gesture: Gesture?
    /// A floating window dragged by its title bar; the event tap drives its border.
    var nativeDrag: CGWindowID?

    let overlays = OverlayController()
    let focusBorder = FocusBorder()
    let tabBars = TabBarController()
    let sidebars = SidebarController()

    /// The configuration the current state was built with, to diff against changes.
    var appliedConfig: Config

    init(store: ConfigStore) {
        self.store = store
        self.appliedConfig = store.config
    }

    // MARK: - Lifecycle

    func start(openSettings: @escaping () -> Void) {
        AppObserver.sink = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        sidebars.actions = SidebarActions(
            focus: { [weak self] in self?.focus($0) },
            toggleFloating: { [weak self] in self?.toggleFloating($0) },
            toggleZoom: { [weak self] in self?.toggleZoom($0) },
            minimize: { [weak self] in self?.toggleMinimized($0) },
            close: { [weak self] in self?.close($0) },
            openSettings: openSettings,
            hide: { [weak self] in self?.store.config.showSidebar = false },
            resize: { [weak self] width, final in self?.resizeSidebar(to: width, final: final) }
        )
        store.onChange = { [weak self] new in self?.apply(config: new) }
        overlays.cornerRadius = config.windowCornerRadius
        rebuildWorkspaces()

        let workspace = NSWorkspace.shared.notificationCenter
        subscribe(workspace, NSWorkspace.didLaunchApplicationNotification) { wm, n in n.app.map { wm.observe($0) } }
        subscribe(workspace, NSWorkspace.didTerminateApplicationNotification) { wm, n in
            n.app.map { wm.forgetApp($0.processIdentifier) }
        }
        subscribe(workspace, NSWorkspace.didActivateApplicationNotification) { wm, n in
            guard let app = n.app else { return }
            let pid = app.processIdentifier
            wm.observe(app)   // in case it did not answer before
            wm.scan(pid)
            wm.updateFocus(pid)
        }
        subscribe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { wm, _ in wm.activeSpaceChanged() }
        subscribe(.default, NSApplication.didChangeScreenParametersNotification) { wm, _ in wm.rebuildWorkspaces() }

        isStarting = true
        startFrames = Self.windowFrames()
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.startFrames = [:] }
        let apps = NSWorkspace.shared.runningApplications
        apps.forEach { observe($0) }
        // Most apps answer within milliseconds, sleeping ones after seconds: wait only for those
        // with a window on screen. Whoever is later still gets its old place.
        awaited = Self.ownersOfVisibleWindows().intersection(connecting)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.arrangeFoundWindows() }
        if awaited.isEmpty { arrangeFoundWindows() }
    }

    private func arrangeFoundWindows() {
        guard isStarting, !isStopped else { return }
        isStarting = false
        awaited = []
        inferLayouts()
        if let front = NSWorkspace.shared.frontmostApplication { updateFocus(front.processIdentifier) }
        layoutNow()
        discoverWindowsOnOtherDesktops(of: Set(observers.keys))
    }

    private func subscribe(_ center: NotificationCenter, _ name: Notification.Name,
                           _ react: @escaping @MainActor (WindowManager, Notification) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated { if let self { react(self, notification) } }
        }
        subscriptions.append { center.removeObserver(token) }
    }

    /// Hands all windows back to the user and removes everything mypetil draws. A stopped
    /// window manager is not restarted; a new one takes over from where the windows are.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        gesture = nil
        subscriptions.forEach { $0() }
        subscriptions.removeAll()
        settleWork.values.forEach { $0.cancel() }
        AppObserver.sink = nil
        store.onChange = nil
        // Maximized windows would look like overlapping windows or tabs to the next start.
        for ws in allWorkspaces.values {
            for g in ws.layout.groups where isMaximized(g.activeWindow, on: ws) {
                if let w = windows[g.activeWindow] { setFrame(w, g.windowFrame) }
            }
        }
        restoreParkedWindows()
        observers.removeAll()
        overlays.hide()
        focusBorder.hide()
        tabBars.show([])
        sidebars.removeAll()
    }

    /// Brings parked tabs back on screen so nothing is lost when mypetil stops. They land on
    /// their tab's frame, so the next start recognises the tab group again.
    private func restoreParkedWindows() {
        for ws in allWorkspaces.values {
            for g in ws.layout.groups {
                for id in g.windows where parkedTabs.contains(id) {
                    if let w = windows[id] { setFrame(w, g.windowFrame) }
                }
            }
        }
        parkedTabs.removeAll()
    }

    func apply(config new: Config) {
        // Apps added to / removed from the floating list change their windows right away.
        let oldConfig = appliedConfig
        appliedConfig = new
        overlays.cornerRadius = new.windowCornerRadius
        for w in windows.values {
            guard let bundle = w.bundleID else { continue }
            let was = oldConfig.floatingApps.contains(bundle), now = new.floatingApps.contains(bundle)
            if was != now { setFloating(w, now) }
        }
        rebuildWorkspaces()
    }

    // MARK: - Arranging existing windows

    /// Turns the arrangement the windows had at start into layout trees, one per workspace, so a
    /// restart of mypetil keeps windows where they are as far as possible. Runs again when
    /// more of these windows become known; a layout changed since then is only added to.
    func inferLayouts() {
        let zOrder = Self.windowZOrder()
        var byWorkspace: [ObjectIdentifier: (ws: Workspace, windows: [ManagedWindow])] = [:]
        for w in windows.values where isTileable(w) && workspace(containing: w.id) == nil {
            guard let ws = homeWorkspace(of: w) else { continue }
            byWorkspace[ObjectIdentifier(ws), default: (ws, [])].windows.append(w)
        }
        let frontToBack = { (a: ManagedWindow, b: ManagedWindow) in
            (zOrder[a.id] ?? .max, a.id) < (zOrder[b.id] ?? .max, b.id)
        }
        for (ws, found) in byWorkspace.values {
            guard ws.tree.isEmpty || ws.inferredLayout == plainLayout(of: ws) else {
                found.sorted(by: frontToBack).forEach(tile)
                continue
            }
            let all = (ws.tree.windows.compactMap { windows[$0] } + found).sorted(by: frontToBack)
            let frames = all.map { w in (id: w.id, frame: startFrames[w.id] ?? w.element.frame ?? ws.tilingBounds) }
            ws.tree.rebuild(from: frames, in: ws.tilingBounds, options: config.layoutOptions)
            ws.inferredLayout = plainLayout(of: ws)
        }
        setNeedsLayout()
    }

    /// The layout as the tree describes it, whatever the windows' minimum sizes make of it.
    private func plainLayout(of ws: Workspace) -> LayoutResult {
        ws.tree.layout(in: ws.tilingBounds, options: config.layoutOptions)
    }

    /// Windows on other desktops are invisible to `kAXWindowsAttribute`, so at start they would
    /// be missing from the sidebar until their desktop is visited. They are found in the
    /// background and arranged from where they are, like the windows on screen.
    /// - Parameter pids: Apps that are already connected; later ones get their turn when they are.
    func discoverWindowsOnOtherDesktops(of pids: Set<pid_t>) {
        let visibleSpaces = Set(workspaces.map(\.key.spaceID))
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var wanted: [pid_t: Set<CGWindowID>] = [:]
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, windows[id] == nil,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let space = Spaces.space(of: id), !visibleSpaces.contains(space) else { continue }
            wanted[pid, default: []].insert(id)
        }
        for (pid, ids) in wanted {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let found = RemoteWindows.find(ids, of: pid)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.adoptWindowsOnOtherDesktops(found, of: pid) }
                }
            }
        }
    }

    private func adoptWindowsOnOtherDesktops(_ found: [WindowSnapshot], of pid: pid_t) {
        guard !isStopped, observers[pid] != nil else { return }
        adopt(found, pid: pid)
    }

    /// The frame of every ordinary window on any desktop.
    private static func windowFrames() -> [CGWindowID: CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.reduce(into: [:]) { frames, info in
            guard (info[kCGWindowLayer as String] as? Int) == 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return }
            frames[id] = CGRect(dictionaryRepresentation: bounds)
        }
    }

    private static func ownersOfVisibleWindows() -> Set<pid_t> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return Set(list.lazy.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
    }

    /// Position of every on-screen window in the window stack, front-most first.
    static func windowZOrder() -> [CGWindowID: Int] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var order: [CGWindowID: Int] = [:]
        for (i, info) in list.enumerated() {
            if let id = info[kCGWindowNumber as String] as? CGWindowID { order[id] = i }
        }
        return order
    }

    // MARK: - Discovery

    /// Subscribes to an app and learns about its windows, in the background: an app that sleeps
    /// or hangs must not hold up the others.
    func observe(_ app: NSRunningApplication, attempt: Int = 0) {
        let pid = app.processIdentifier
        guard !isStopped, app.activationPolicy == .regular, pid != getpid(), !app.isTerminated,
              observers[pid] == nil, connecting.insert(pid).inserted else { return }
        retries.removeValue(forKey: pid)?.cancel()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let start = ContinuousClock.now
            let observer = AppObserver(pid: pid)
            let windows = observer?.listWindows(known: [])
            Log.windows.info("""
                \(app.bundleIdentifier ?? "pid \(pid)", privacy: .public): attempt \(attempt + 1) \
                \(windows == nil ? "failed" : "connected", privacy: .public) after \((.now - start).description, privacy: .public)
                """)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.isStopped else { return }
                    self.connecting.remove(pid)
                    let needsRescan = self.rescan.remove(pid) != nil
                    if let observer, let windows, !app.isTerminated {
                        self.observers[pid] = observer
                        if app.isHidden { self.hiddenApps.insert(pid) }
                        self.adopt(windows.new, pid: pid)
                        if needsRescan { self.scan(pid) }
                        if !self.isStarting { self.discoverWindowsOnOtherDesktops(of: [pid]) }
                    } else if !app.isTerminated {
                        self.retry(app, afterAttempt: attempt)
                    }
                    if self.isStarting, self.awaited.remove(pid) != nil, self.awaited.isEmpty { self.arrangeFoundWindows() }
                }
            }
        }
    }

    /// Freshly launched or not answering: tries again, less and less often. Never gives up,
    /// because without Accessibility the app's windows stay outside of the layout.
    private func retry(_ app: NSRunningApplication, afterAttempt attempt: Int) {
        let pid = app.processIdentifier
        let delay = min(0.2 * pow(2, Double(attempt)), 30)
        if attempt == 7 {
            Log.windows.notice("""
                \(app.bundleIdentifier ?? "pid \(pid)", privacy: .public) (\(pid)) still cannot be reached through \
                Accessibility; restarting it may be the only cure
                """)
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.observe(app, attempt: attempt + 1) }
        }
        retries[pid] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Syncs our window list for one app with what Accessibility reports, in the background.
    func scan(_ pid: pid_t) {
        guard let observer = observers[pid] else {
            if connecting.contains(pid) { rescan.insert(pid) }
            return
        }
        let known = Set(windows.values.lazy.filter { $0.pid == pid }.map(\.id))
        observer.queue.async { [weak self] in
            guard let list = observer.listWindows(known: known) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.isStopped, self.observers[pid] === observer else { return }
                    self.adopt(list.new, pid: pid)
                    // Windows on other Spaces are missing from the list but still exist.
                    let vanished = known.filter { !list.ids.contains($0) && !Spaces.windowExists($0) }
                    vanished.forEach(self.forget)
                    if !vanished.isEmpty { self.setNeedsLayout() }
                }
            }
        }
    }

    /// Takes new windows under management.
    func adopt(_ snapshots: [WindowSnapshot], pid: pid_t) {
        let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        var hasOldWindows = false
        for snapshot in snapshots where windows[snapshot.id] == nil {
            let w = ManagedWindow(snapshot, pid: pid,
                                  isFloating: !snapshot.isResizable || config.floatingApps.contains(bundleID))
            windows[w.id] = w
            observers[pid]?.watch(w.element, id: w.id)
            if snapshot.isFullScreen { fullScreen.insert(w.id) }
            if startFrames[w.id] != nil { hasOldWindows = true } else if isTileable(w), !isStarting { tile(w) }
        }
        guard !snapshots.isEmpty else { return }
        if hasOldWindows, !isStarting { inferLayouts() }
        // The focus notification of a new window often arrives before we know the window.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { updateFocus(pid) }
        setNeedsUI()
    }

    func forget(_ id: CGWindowID) {
        guard let w = windows.removeValue(forKey: id) else { return }
        untileQuietly(id)
        observers[w.pid]?.unwatch(id)
        minSizes[id] = nil
        fullScreen.remove(id)
        touchedByUser.remove(id)
        settleWork.removeValue(forKey: id)?.cancel()
        if focusedID == id { focusedID = nil }
        setNeedsUI()
    }

    func forgetApp(_ pid: pid_t) {
        windows.values.filter { $0.pid == pid }.map(\.id).forEach(forget)
        observers[pid] = nil
        retries.removeValue(forKey: pid)?.cancel()
        hiddenApps.remove(pid)
        setNeedsLayout()
    }
}

private extension Notification {
    /// The app an `NSWorkspace` notification is about.
    var app: NSRunningApplication? { userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
}
