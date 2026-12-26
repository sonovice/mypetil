import AppKit
import MypetilCore

/// Mirrors the state in tab strips, focus border and sidebar.
extension WindowManager {
    // MARK: - UI

    func setNeedsUI() {
        guard !uiScheduled else { return }
        uiScheduled = true
        DispatchQueue.main.async { [weak self] in self?.refreshUI() }
    }

    func refreshUI() {
        uiScheduled = false
        guard !isStopped else { return }
        var strips: [TabStrip] = []
        for ws in workspaces {
            for g in ws.layout.groups {
                let hasFocus = g.windows.contains { $0 == focusedID }
                // A maximized window covers the tiles; their tab strips would float above it.
                guard let bar = g.tabBarFrame, ws.zoomed == nil else { continue }
                let tabs = g.windows.compactMap { id in windows[id].map { TabStrip.Tab(window: $0, isActive: id == g.activeWindow) } }
                strips.append(TabStrip(frame: bar, windowFrame: g.windowFrame, tabs: tabs, hasFocus: hasFocus,
                                       cornerRadius: config.windowCornerRadius))
            }
        }
        tabBars.show(strips)
        updateFocusBorder()
        sidebars.update(sidebarContent())
    }

    /// Draws the focus border around where the focused window actually is right now, so it
    /// follows the window while it is dragged or resized, and also frames floating windows.
    func updateFocusBorder() {
        // During a gesture the border belongs to the preview (see `updateMove`, `updateResize`).
        if gesture != nil || nativeDrag != nil { return }
        guard config.showFocusBorder, let id = focusedID, let w = windows[id],
              !w.isMinimized, !parkedTabs.contains(id), !fullScreen.contains(id), !hiddenApps.contains(w.pid),
              isOnVisibleSpace(w), let frame = borderFrame(of: w) else {
            focusBorder.hide()
            return
        }
        focusBorder.show(around: frame, width: config.focusBorderWidth, windowCornerRadius: config.windowCornerRadius,
                         below: id)
    }

    /// The window's actual frame; a window resting in its tile shares the border with its tab strip.
    func borderFrame(of w: ManagedWindow, actual known: CGRect? = nil) -> CGRect? {
        guard let actual = known ?? w.element.frame else { return nil }
        if let ws = workspace(containing: w.id), !isMaximized(w.id, on: ws), let g = ws.layout.group(containing: w.id),
           g.tabBarFrame != nil, actual.isClose(to: g.windowFrame, tolerance: 4) {
            return g.frame
        }
        return actual
    }

    func isOnVisibleSpace(_ w: ManagedWindow) -> Bool {
        if let ws = workspace(containing: w.id) { return workspaces.contains { $0 === ws } }
        guard let space = Spaces.space(of: w.id) else { return true }
        return workspaces.contains { $0.key.spaceID == space }
    }

    func sidebarContent() -> [CGDirectDisplayID: SidebarContent] {
        var content: [CGDirectDisplayID: SidebarContent] = [:]
        for ws in workspaces {
            let groups = ws.layout.groups.map { g in
                SidebarGroup(items: g.windows.compactMap { id in
                    windows[id].map { item($0, isActiveTab: id == g.activeWindow, isZoomed: ws.zoomed == id) }
                })
            }
            content[ws.displayID] = SidebarContent(tiled: groups, other: [])
        }
        // Other desktops of each display, so their windows stay reachable.
        for ws in allWorkspaces.values.sorted(by: { $0.spaceNumber < $1.spaceNumber })
        where !ws.tree.isEmpty && !workspaces.contains(where: { $0 === ws }) {
            let items = ws.tree.windows.compactMap { id in
                windows[id].map { item($0, isActiveTab: ws.tree.isActiveTab(id), isZoomed: ws.zoomed == id) }
            }
            let title = ws.spaceNumber > 0 ? String(localized: "Desktop \(ws.spaceNumber)") : String(localized: "Other desktop")
            content[ws.displayID]?.otherSpaces.append(SpaceSection(id: ws.key.spaceID, title: title, items: items))
        }
        let untiled = windows.values
            .filter { workspace(containing: $0.id) == nil }
            .sorted { ($0.appName, $0.id) < ($1.appName, $1.id) }
        for w in untiled {
            // Floating windows of other desktops are not visible here.
            if let space = Spaces.space(of: w.id), !w.isMinimized, !fullScreen.contains(w.id),
               !workspaces.contains(where: { $0.key.spaceID == space }) { continue }
            guard let ws = workspace(showing: w) else { continue }
            content[ws.displayID]?.other.append(item(w, isActiveTab: true, isZoomed: false))
        }
        return content
    }

    func item(_ w: ManagedWindow, isActiveTab: Bool, isZoomed: Bool) -> SidebarItem {
        SidebarItem(id: w.id, title: w.displayTitle, appName: w.appName, icon: w.icon,
                    isFocused: w.id == focusedID, isActiveTab: isActiveTab, isFloating: w.isFloating,
                    isZoomed: isZoomed, isMinimized: w.isMinimized || hiddenApps.contains(w.pid),
                    isFullScreen: fullScreen.contains(w.id))
    }

    /// Hit test for the event tap: the tab under `point`, if any.
    func tab(at point: CGPoint) -> TabHit? { tabBars.hit(at: point) }
}
