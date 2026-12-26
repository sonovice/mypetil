import AppKit
import MypetilCore

/// Workspaces, tiles, and keeping windows where the layout wants them.
extension WindowManager {
    // MARK: - Tiling

    func isTileable(_ w: ManagedWindow) -> Bool {
        !w.isFloating && !w.isMinimized && !hiddenApps.contains(w.pid) && !fullScreen.contains(w.id)
    }

    func workspace(containing id: CGWindowID) -> Workspace? {
        workspaces.first { $0.tree.contains(id) } ?? allWorkspaces.values.first { $0.tree.contains(id) }
    }

    func workspace(at point: CGPoint) -> Workspace? {
        workspaces.first { $0.screenFrame.contains(point) }
    }

    var focusedWorkspace: Workspace? {
        focusedID.flatMap(workspace(containing:)) ?? workspace(at: Screens.mouseLocation) ?? workspaces.first
    }

    /// The display a non-tiled window belongs to (by its centre).
    func workspace(showing w: ManagedWindow?) -> Workspace? {
        guard let w else { return nil }
        if let ws = workspace(containing: w.id) { return ws }
        if let f = w.element.frame, let ws = workspace(at: CGPoint(x: f.midX, y: f.midY)) { return ws }
        return workspaces.first
    }

    /// The workspace a window belongs to by its Space (and the display that Space is on).
    func homeWorkspace(of w: ManagedWindow) -> Workspace? {
        let visible = workspace(showing: w)
        guard let space = Spaces.space(of: w.id),
              let display = Spaces.displayID(of: space, in: Spaces.displays())
                ?? visible?.displayID ?? workspaces.first?.displayID
        else { return visible }
        if let active = workspaces.first(where: { $0.key.spaceID == space && $0.displayID == display }) { return active }
        return workspace(for: WorkspaceKey(displayID: display, spaceID: space))
    }

    func workspace(for key: WorkspaceKey) -> Workspace {
        if let ws = allWorkspaces[key] { return ws }
        let ws = Workspace(key: key)
        ws.spaceNumber = spaceNumbers[key.spaceID] ?? 0
        if let screen = NSScreen.screens.first(where: { $0.displayID == key.displayID }) {
            ws.update(screen: screen, config: config)
        }
        allWorkspaces[key] = ws
        return ws
    }

    /// Adds a window to the tree of its Space, splitting the focused tile (or the largest one).
    func tile(_ w: ManagedWindow) {
        guard let ws = homeWorkspace(of: w) ?? focusedWorkspace else { return }
        let near = focusedID.flatMap { ws.tree.contains($0) ? $0 : nil }
        ws.tree.insert(w.id, near: near, bounds: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
        setNeedsLayout()
    }

    /// Removes a window from the tree. Its frame is left alone.
    func untileQuietly(_ id: CGWindowID) {
        if let ws = workspace(containing: id) {
            ws.tree.remove(id)
            replaceLostZoom(on: ws)
        }
        targetFrames[id] = nil
        expectedFrames[id] = nil
        unverified[id] = nil
        parkedTabs.remove(id)
        setNeedsLayout()
    }

    func setFloating(_ w: ManagedWindow, _ floating: Bool) {
        guard w.isFloating != floating else { return }
        w.isFloating = floating
        if floating {
            let ws = workspace(showing: w)
            untileQuietly(w.id)
            if let ws {
                // Float in the middle of the display, comfortably sized.
                let b = ws.tilingBounds
                let size = CGSize(width: max(b.width * 0.6, min(minSizes[w.id]?.width ?? 0, b.width)),
                                  height: max(b.height * 0.7, min(minSizes[w.id]?.height ?? 0, b.height)))
                setFrame(w, CGRect(x: b.midX - size.width / 2, y: b.midY - size.height / 2,
                                   width: size.width, height: size.height).rounded)
                w.element.perform(kAXRaiseAction)
            }
        } else if isTileable(w) {
            tile(w)
        }
        setNeedsLayout()
    }

    /// Picks the workspace of each display's current Space and refreshes all geometry.
    func rebuildWorkspaces() {
        let spaceDisplays = Spaces.displays()
        var numbers: [Spaces.ID: Int] = [:]
        var fullScreenSpaces: Set<Spaces.ID> = []
        for d in spaceDisplays {
            for s in d.spaces {
                numbers[s.id] = s.number
                if s.isFullScreen { fullScreenSpaces.insert(s.id) }
            }
        }
        spaceNumbers = numbers
        followSpaces { Spaces.displayID(of: $0, in: spaceDisplays) }

        let screens = NSScreen.screens
        workspaces = screens.map { screen in
            let current = Spaces.display(for: screen, in: spaceDisplays)?.current ?? 0
            return workspace(for: WorkspaceKey(displayID: screen.displayID, spaceID: current))
        }
        for ws in allWorkspaces.values {
            ws.spaceNumber = numbers[ws.key.spaceID] ?? 0
            if let screen = screens.first(where: { $0.displayID == ws.displayID }) {
                ws.update(screen: screen, config: config)
            }
        }
        // Workspaces of disconnected displays or deleted Spaces hand their windows over.
        let liveDisplays = Set(screens.map(\.displayID))
        for (key, orphan) in allWorkspaces where !liveDisplays.contains(key.displayID)
            || (numbers[key.spaceID] == nil && key.spaceID != 0) {
            allWorkspaces[key] = nil
            for id in orphan.tree.windows {
                if let w = windows[id], let home = homeWorkspace(of: w) ?? workspaces.first { add(id, to: home) }
            }
        }
        targetFrames.removeAll()
        // A native full-screen space belongs to its window alone: no sidebar there.
        let sidebarWorkspaces = config.showSidebar
            ? workspaces.filter { !fullScreenSpaces.contains($0.key.spaceID) } : []
        sidebars.sync(sidebarWorkspaces, config: config)
        setNeedsLayout()
    }

    /// Desktops move to another display when one is connected or disconnected. Their layouts go
    /// with them; left behind, they would no longer belong to any desktop the user can see.
    /// - Parameter display: The display a Space is on now; nil if unknown.
    func followSpaces(display: (Spaces.ID) -> CGDirectDisplayID?) {
        for (key, ws) in allWorkspaces {
            guard let displayID = display(key.spaceID), displayID != key.displayID else { continue }
            allWorkspaces[key] = nil
            // Parked tabs sit in a corner of the old display: park them again on the new one.
            parkedTabs.subtract(ws.tree.windows)
            let newKey = WorkspaceKey(displayID: displayID, spaceID: key.spaceID)
            if let existing = allWorkspaces[newKey], !existing.tree.isEmpty {
                ws.tree.windows.filter { !existing.tree.contains($0) }.forEach { add($0, to: existing) }
            } else {
                ws.key = newKey
                allWorkspaces[newKey] = ws
            }
        }
    }

    private func add(_ id: CGWindowID, to ws: Workspace) {
        ws.tree.insert(id, near: nil, bounds: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
    }

    /// Switching desktops: show that desktop's layout, adopt windows we have not seen yet
    /// and move windows that were sent to another desktop (Mission Control) to its tree.
    func activeSpaceChanged() {
        rebuildWorkspaces()
        observers.keys.forEach(scan)
        for ws in allWorkspaces.values {
            for id in ws.tree.windows {
                guard let space = Spaces.space(of: id), space != ws.key.spaceID, let w = windows[id] else { continue }
                ws.tree.remove(id)
                replaceLostZoom(on: ws)
                parkedTabs.remove(id)
                if isTileable(w) { tile(w) }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication { updateFocus(front.processIdentifier) }
        layoutNow()
    }

    // MARK: - Layout

    func setNeedsLayout() {
        guard !layoutScheduled else { return }
        layoutScheduled = true
        DispatchQueue.main.async { [weak self] in self?.layoutNow() }
    }

    func layoutNow() {
        layoutScheduled = false
        guard !isStopped else { return }
        for ws in workspaces { apply(ws) }
        setNeedsUI()
    }

    func apply(_ ws: Workspace) {
        replaceLostZoom(on: ws)
        ws.layout = ws.tree.layout(in: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
        for g in inOrderOfPlacement(ws.layout.groups, on: ws) {
            for (i, id) in g.windows.enumerated() {
                guard let w = windows[id] else { continue }
                if i != g.activeIndex {
                    park(w, on: ws)
                } else {
                    place(w, in: windowFrame(of: g, on: ws))
                }
            }
        }
    }

    /// The maximized window grows first and the restored one shrinks last, so the other
    /// windows change their size out of sight.
    private func inOrderOfPlacement(_ groups: [GroupLayout], on ws: Workspace) -> [GroupLayout] {
        let front = ws.zoomed ?? focusedID
        let (top, rest) = (groups.filter { $0.activeWindow == front }, groups.filter { $0.activeWindow != front })
        return ws.zoomed != nil ? top + rest : rest + top
    }

    /// Moves a window into its tile; the result is checked a moment later (see `verify`).
    func place(_ w: ManagedWindow, in frame: CGRect) {
        if targetFrames[w.id] == frame, !parkedTabs.contains(w.id) { return }
        parkedTabs.remove(w.id)
        targetFrames[w.id] = frame
        expectedFrames[w.id] = frame
        unverified[w.id] = 0
        setFrame(w, frame)
        scheduleVerify()
    }

    func scheduleVerify() {
        guard !verifyScheduled else { return }
        verifyScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.verify() }
    }

    /// Checks placed windows. A window that is not where we put it gets a second try;
    /// if it still differs, a larger size becomes its learned minimum and a smaller one
    /// (fixed-size windows, character-cell terminals) is centred in its tile.
    func verify() {
        verifyScheduled = false
        guard !isStopped else { return }
        var relayout = false
        for (id, attempts) in unverified {
            guard let w = windows[id], let target = targetFrames[id], !parkedTabs.contains(id) else {
                unverified[id] = nil
                continue
            }
            // An app that does not answer right now gets its frame once it does.
            guard let actual = w.element.frame else {
                if !UnresponsiveApps.contains(w.pid) { unverified[id] = nil }
                continue
            }
            if actual.isClose(to: target) {
                unverified[id] = nil
                continue
            }
            if attempts < 2 {
                unverified[id] = attempts + 1
                setFrame(w, target)
                continue
            }
            unverified[id] = nil
            if let ws = workspace(containing: id),
               learnMinimum(id, requested: target.size, actual: actual.size, limit: ws.tilingBounds.size) {
                relayout = true
            }
            var accepted = actual
            if actual.width < target.width - 20 || actual.height < target.height - 20 {
                accepted.origin = CGPoint(x: target.midX - actual.width / 2, y: target.midY - actual.height / 2).rounded
                w.element.setPosition(accepted.origin)
            }
            expectedFrames[id] = accepted
        }
        if !unverified.isEmpty { scheduleVerify() }
        if relayout {
            targetFrames.removeAll()
            layoutNow()
        }
    }

    func learnMinimum(_ id: CGWindowID, requested: CGSize, actual: CGSize, limit: CGSize) -> Bool {
        var m = minSizes[id] ?? .zero
        var changed = false
        // Never learn more than the display offers; such a value can only be a misreading.
        let width = min(actual.width, limit.width), height = min(actual.height, limit.height)
        if width > requested.width + 2, width > m.width { m.width = width; changed = true }
        if height > requested.height + 2, height > m.height { m.height = height; changed = true }
        if changed { minSizes[id] = m }
        return changed
    }

    /// Hides an inactive tab by moving it (almost) off-screen, like AeroSpace does.
    /// macOS keeps at least a pixel visible; minimizing instead would animate.
    func park(_ w: ManagedWindow, on ws: Workspace) {
        guard !parkedTabs.contains(w.id) else { return }
        let size = w.element.size ?? CGSize(width: 800, height: 600)
        let s = ws.screenFrame
        let probeRight = CGPoint(x: s.maxX + 10, y: s.maxY - 10)
        let rightIsFree = !workspaces.contains { $0 !== ws && $0.screenFrame.contains(probeRight) }
        let origin = rightIsFree ? CGPoint(x: s.maxX - 1, y: s.maxY - 1) : CGPoint(x: s.minX - size.width + 1, y: s.maxY - 1)
        w.element.setPosition(origin)
        parkedTabs.insert(w.id)
        unverified[w.id] = nil
        targetFrames[w.id] = CGRect(origin: origin, size: size)
        expectedFrames[w.id] = w.element.frame ?? targetFrames[w.id]
    }

    func setFrame(_ w: ManagedWindow, _ frame: CGRect) {
        let app = observers[w.pid]?.app ?? .application(w.pid)
        let enhanced = app.bool(AXAttr.enhancedUserInterface) == true
        if enhanced { app.set(AXAttr.enhancedUserInterface, kCFBooleanFalse) }
        defer { if enhanced { app.set(AXAttr.enhancedUserInterface, kCFBooleanTrue) } }
        // Size first so the move is not clamped by the old size, then size again because
        // some apps constrain their size to the display they are currently on.
        w.element.setSize(frame.size)
        w.element.setPosition(frame.origin)
        w.element.setSize(frame.size)
    }
}
