import AppKit
import MypetilCore

/// Reacting to what apps and the user do to windows outside of our own gestures.
extension WindowManager {
    // MARK: - AX events

    func handle(_ event: WindowEvent) {
        guard !isStopped else { return }
        switch event {
        case .windowCreated(let pid):
            scan(pid)
            // Some apps finish configuring new windows (subrole, size) a moment later.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.scan(pid) }
        case .focusChanged(let pid):
            updateFocus(pid)
        case .appHidden(let pid):
            hiddenApps.insert(pid)
            windows.values.filter { $0.pid == pid }.forEach { untileQuietly($0.id) }
        case .appShown(let pid):
            hiddenApps.remove(pid)
            windows.values.filter { $0.pid == pid && isTileable($0) }.forEach(tile)
        case .destroyed(let id):
            forget(id)
        case .moved(let id), .resized(let id):
            frameChanged(id)
        case .minimized(let id):
            windows[id]?.isMinimized = true
            untileQuietly(id)
        case .deminimized(let id):
            guard let w = windows[id] else { return }
            w.isMinimized = false
            if isTileable(w), workspace(containing: id) == nil { tile(w) }
        case .titleChanged(let id):
            guard let w = windows[id] else { return }
            w.title = w.element.string(kAXTitleAttribute) ?? w.title
            setNeedsUI()
        }
    }

    func updateFocus(_ pid: pid_t) {
        guard let app = observers[pid]?.app,
              let id = app.element(kAXFocusedWindowAttribute)?.windowID,
              windows[id] != nil else { return }
        focusedID = id
        if let ws = workspace(containing: id) {
            // Focusing a parked tab (e.g. via Cmd-Tab) makes it the visible one.
            if ws.tree.activate(id) { setNeedsLayout() }
            // Focusing another tile ends a maximized window's turn.
            if let z = ws.zoomed, z != id {
                ws.zoomed = nil
                setNeedsLayout()
            }
        }
        setNeedsUI()
    }

    /// The window that has keyboard focus right now, asked fresh from macOS.
    var currentlyFocusedWindow: CGWindowID? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let id = AXUIElement.application(pid).element(kAXFocusedWindowAttribute)?.windowID,
              windows[id] != nil else { return focusedID }
        return id
    }

    /// Called by the event tap for every left button transition, including ones it passes on.
    func noteMouse(down: Bool) {
        isMouseDown = down
        if !down { lastMouseUp = ProcessInfo.processInfo.systemUptime }
    }

    /// Whether a frame change right now was most likely caused by the user's mouse
    /// (dragging an edge, double-clicking the title bar). Some apps report the final
    /// frame only after the button went up, hence the grace period.
    var mouseRecentlyActive: Bool {
        isMouseDown || ProcessInfo.processInfo.systemUptime - lastMouseUp < 0.5
    }

    /// A window moved or resized. Wait until the user lets go, then react.
    func frameChanged(_ id: CGWindowID) {
        guard let w = windows[id] else { return }
        if syncFullScreen(w) {
            updateFocusBorder()
            return
        }
        if id == focusedID { updateFocusBorder() }
        guard gesture == nil else { return }
        guard workspace(containing: id) != nil, unverified[id] == nil,
              let expected = expectedFrames[id], let actual = w.element.frame,
              !actual.isClose(to: expected) else { return }
        if mouseRecentlyActive { touchedByUser.insert(id) }
        scheduleSettle(id)
    }

    func scheduleSettle(_ id: CGWindowID) {
        settleWork.removeValue(forKey: id)?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settle(id) }
        settleWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    func settle(_ id: CGWindowID) {
        settleWork[id] = nil
        if isMouseDown {
            touchedByUser.insert(id)
            scheduleSettle(id)
            return
        }
        let byUser = touchedByUser.remove(id) != nil
        guard let ws = workspace(containing: id), let w = windows[id], let expected = expectedFrames[id],
              let actual = w.element.frame, !actual.isClose(to: expected), !parkedTabs.contains(id) else { return }

        let center = CGPoint(x: actual.midX, y: actual.midY)
        if byUser, let destination = workspace(at: center), destination !== ws {
            // Dragged onto another display: tile it there.
            moveByTitleBar(w, from: ws, to: destination)
            return
        }
        if ws.zoomed == id {
            // The user un-maximized (or otherwise changed) the maximized window.
            ws.zoomed = nil
        } else if looksMaximized(actual, on: ws) {
            // Title-bar double-click / ⌥-click on the green button.
            ws.zoomed = id
            w.element.perform(kAXRaiseAction)
        } else if byUser, let tile = ws.layout.group(containing: id)?.windowFrame {
            // Dragged an edge: the split boundaries follow, neighbours adapt.
            ws.tree.applyManualResize(of: id, from: tile, to: actual, bounds: ws.tilingBounds,
                                      minSizes: minSizes, options: config.layoutOptions)
        } else {
            // The app moved/resized itself: put it back and verify (may learn a minimum).
            unverified[id] = 0
        }
        // Anything else (e.g. dragged by the title bar) snaps back into its tile.
        targetFrames.removeAll()
        layoutNow()
    }

    /// A window dragged by its title bar onto another display joins that display's layout,
    /// landing where the mouse let go of it (split or tab, as with ⌥-drag).
    func moveByTitleBar(_ w: ManagedWindow, from source: Workspace, to destination: Workspace) {
        let mouse = Screens.mouseLocation
        if destination.screenFrame.contains(mouse), let plan = dropPlan(for: w.id, at: mouse),
           plan.workspace === destination {
            performDrop(w.id, plan: plan)
            return
        }
        source.tree.remove(w.id)
        destination.zoomed = nil
        let near = destination.layout.group(at: mouse)?.activeWindow
        destination.tree.insert(w.id, near: near, bounds: destination.tilingBounds, minSizes: minSizes,
                                options: config.layoutOptions)
        targetFrames.removeAll()
        layoutNow()
        focus(w.id)
    }

    func looksMaximized(_ frame: CGRect, on ws: Workspace) -> Bool {
        frame.width >= ws.tilingBounds.width * 0.97 && frame.height >= ws.tilingBounds.height * 0.97
            && (ws.layout.groups.count > 1 || ws.tree.tabs(of: ws.layout.groups.first?.activeWindow ?? 0).count > 1)
    }

    /// Takes windows out of the layout while in native full screen. Returns true if handled.
    func syncFullScreen(_ w: ManagedWindow) -> Bool {
        let isFull = w.element.bool(AXAttr.fullScreen) == true
        if isFull, !fullScreen.contains(w.id) {
            fullScreen.insert(w.id)
            untileQuietly(w.id)
            return true
        }
        if !isFull, fullScreen.remove(w.id) != nil {
            if isTileable(w) { tile(w) }
            return true
        }
        return isFull
    }
}
