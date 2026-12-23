import AppKit
import MypetilCore

/// What the user can ask for: from the keyboard, the sidebar, tabs or the menu.
extension WindowManager {
    // MARK: - Commands

    func focus(_ id: CGWindowID) {
        guard let w = windows[id] else { return }
        if w.isMinimized { w.element.set(kAXMinimizedAttribute, kCFBooleanFalse) }
        if hiddenApps.contains(w.pid) { w.app?.unhide() }
        if let ws = workspace(containing: id) {
            var changed = ws.tree.activate(id)
            if let z = ws.zoomed, z != id { ws.zoomed = nil; changed = true }
            if changed { layoutNow() }
        }
        w.element.set(kAXMainAttribute, kCFBooleanTrue)
        w.element.perform(kAXRaiseAction)
        (observers[w.pid]?.app ?? .application(w.pid)).set(kAXFrontmostAttribute, kCFBooleanTrue)
        focusedID = id
        setNeedsUI()
    }

    /// Floats a tiled window or tiles a floating one (the focused window by default).
    func toggleFloating(_ id: CGWindowID? = nil) {
        guard let id = id ?? currentlyFocusedWindow, let w = windows[id] else {
            NSSound.beep()
            return
        }
        setFloating(w, !w.isFloating)
        layoutNow()
    }

    /// Maximizes a tiled window over its tiling area, or restores it (the focused window by default).
    func toggleZoom(_ id: CGWindowID? = nil) {
        guard let id = id ?? currentlyFocusedWindow, let ws = workspace(containing: id) else {
            NSSound.beep()
            return
        }
        ws.zoomed = ws.zoomed == id ? nil : id
        ws.tree.activate(id)
        targetFrames.removeAll()
        layoutNow()
        focus(id)
    }

    // MARK: Keyboard navigation

    /// Focuses the tile next to the focused window, across displays if need be.
    func focusNeighbor(_ direction: Direction) {
        guard let id = currentlyFocusedWindow, let ws = workspace(showing: windows[id]) else {
            // Nothing focused (or not one of ours): start with the first tile.
            if let first = focusedWorkspace?.layout.groups.first?.activeWindow { focus(first) } else { NSSound.beep() }
            return
        }
        if let next = ws.tree.neighbor(of: id, direction, in: ws.layout) {
            focus(next)
        } else if ws.layout.group(containing: id) == nil, let tile = ws.layout.groups.first?.activeWindow {
            focus(tile)   // from a floating window back to the tiles
        } else if let next = workspace(direction, of: ws).flatMap({ entryTile(of: $0, coming: direction) }) {
            focus(next)
        } else {
            NSSound.beep()
        }
    }

    /// Swaps the focused tile (with all its tabs) with its neighbour, or sends the window to
    /// the display on that side.
    func moveFocused(_ direction: Direction) {
        guard let id = currentlyFocusedWindow, let ws = workspace(containing: id) else {
            NSSound.beep()
            return
        }
        ws.zoomed = nil
        if let other = ws.tree.neighbor(of: id, direction, in: ws.layout) {
            ws.tree.swap(id, other)
        } else if let destination = workspace(direction, of: ws) {
            let near = entryTile(of: destination, coming: direction)
            ws.tree.remove(id)
            destination.zoomed = nil
            destination.tree.insert(id, near: near, bounds: destination.tilingBounds, minSizes: minSizes,
                                    options: config.layoutOptions)
        } else {
            NSSound.beep()
            return
        }
        targetFrames.removeAll()
        layoutNow()
        focus(id)
    }

    /// The workspace on the display next to `ws`.
    private func workspace(_ direction: Direction, of ws: Workspace) -> Workspace? {
        direction.nearest(to: ws.screenFrame, among: workspaces.filter { $0 !== ws }.map { ($0, $0.screenFrame) })
    }

    /// The tile one meets first when entering `ws` in `direction`.
    private func entryTile(of ws: Workspace, coming direction: Direction) -> CGWindowID? {
        let groups = ws.layout.groups
        let tile = switch direction {
        case .left: groups.max { $0.frame.maxX < $1.frame.maxX }
        case .right: groups.min { $0.frame.minX < $1.frame.minX }
        case .up: groups.max { $0.frame.maxY < $1.frame.maxY }
        case .down: groups.min { $0.frame.minY < $1.frame.minY }
        }
        return tile?.activeWindow
    }

    func cycleTab(by offset: Int) {
        guard let id = currentlyFocusedWindow, let ws = workspace(containing: id),
              let next = ws.tree.cycleTab(of: id, by: offset) else {
            NSSound.beep()
            return
        }
        layoutNow()
        focus(next)
    }

    /// Side by side becomes stacked and vice versa.
    func rotateSplit() {
        guard let id = currentlyFocusedWindow, let ws = workspace(containing: id) else {
            NSSound.beep()
            return
        }
        ws.zoomed = nil
        ws.tree.toggleSplitAxis(of: id)
        targetFrames.removeAll()
        layoutNow()
    }

    // MARK: Windows

    func toggleMinimized(_ id: CGWindowID) {
        guard let w = windows[id] else { return }
        w.element.set(kAXMinimizedAttribute, w.isMinimized ? kCFBooleanFalse : kCFBooleanTrue)
    }

    func close(_ id: CGWindowID) {
        windows[id]?.element.element(kAXCloseButtonAttribute)?.perform(kAXPressAction)
    }

    func balance() {
        workspaces.forEach { $0.tree.balance() }
        targetFrames.removeAll()
        layoutNow()
    }

    /// Re-applies every frame and rediscovers windows; a cure for drift.
    func retile() {
        minSizes.removeAll()
        targetFrames.removeAll()
        observers.keys.forEach(scan)
        layoutNow()
    }

    func resizeSidebar(to width: CGFloat, final: Bool) {
        let clamped = min(max(width, Config.sidebarWidthRange.lowerBound), Config.sidebarWidthRange.upperBound)
        if final {
            store.config.sidebarWidth = clamped.rounded()
        } else {
            sidebars.preview(width: clamped)
        }
    }
}
