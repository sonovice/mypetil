import AppKit
import MypetilCore

/// Moving and resizing with the mouse, driven by `InputController`.
extension WindowManager {
    // MARK: - Mouse gestures

    enum Gesture {
        case move(MoveSession)
        case resize(ResizeSession)
    }

    struct MoveSession {
        let id: CGWindowID
        let startMouse: CGPoint
        /// What the focus border framed when the drag began (tile incl. tab strip, or the window).
        let startFrame: CGRect
        var plan: DropPlan?
    }

    struct ResizeSession {
        let id: CGWindowID
        let edges: ResizeEdges
        let startMouse: CGPoint
        let startFrame: CGRect
        let workspace: Workspace?
        var desired: CGRect
    }

    func isManaged(_ id: CGWindowID) -> Bool { windows[id] != nil }

    /// Starts dragging `id` (⌥ + left mouse, or a tab pulled out of its strip) grabbed at `point`.
    /// The window itself stays put; the focus border travels with the mouse and snaps onto
    /// the landing spot, and windows that would change size show their new frame.
    func beginMove(_ id: CGWindowID, at point: CGPoint, windowFrame: CGRect? = nil) {
        guard let w = windows[id], let frame = borderFrame(of: w, actual: windowFrame) else { return }
        gesture = .move(MoveSession(id: id, startMouse: point, startFrame: frame))
        overlays.show(moveOverlays(id, plan: nil))
        updateMove(at: point)
    }

    func updateMove(at point: CGPoint) {
        guard case .move(var session) = gesture else { return }
        let plan = dropPlan(for: session.id, at: point)
        let planChanged = plan != session.plan
        session.plan = plan
        gesture = .move(session)
        let border = plan?.preview ?? session.startFrame.offsetBy(dx: point.x - session.startMouse.x,
                                                                  dy: point.y - session.startMouse.y)
        focusBorder.show(around: border, width: config.focusBorderWidth,
                         windowCornerRadius: config.windowCornerRadius, animated: planChanged)
        if planChanged { overlays.show(moveOverlays(session.id, plan: plan)) }
        // After the other tiles, so the ghost stays on top of them.
        // Joining a group as a tab shows the group's tabs, the new one active.
        let style: OverlayItem.Style = plan?.isTab == true ? .tabTarget : .window
        let ghost = plan?.result.group(containing: session.id).flatMap { previewItem($0, style: style) }
            ?? windows[session.id].map { previewItem($0, frame: border) }
        if let ghost {
            overlays.showGhost(OverlayItem(frame: border, style: style, tabs: ghost.tabs, activeIndex: ghost.activeIndex,
                                           tabBarHeight: ghost.tabBarHeight),
                               animated: planChanged, translucent: true)
        }
    }

    func endMove() {
        guard case .move(let session) = gesture else { return }
        cancelGesture()
        if let plan = session.plan {
            performDrop(session.id, plan: plan)
        } else {
            // Released over nothing: make sure the window is (back) in its tile.
            targetFrames[session.id] = nil
            layoutNow()
        }
    }

    // MARK: Native title-bar drags

    func isTiled(_ id: CGWindowID) -> Bool { workspace(containing: id) != nil }

    /// Where the window server shows the window right now. Unlike the app's AX frame this is
    /// current during a drag, so the tap can tell at once whether a drag moves the window.
    func frame(of id: CGWindowID) -> CGRect? {
        guard windows[id] != nil,
              let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    /// The user started dragging a tiled window by its title bar, and the event tap stopped
    /// the system's drag. The window goes back to where it was and the drag continues as a
    /// mypetil move, with the same previews as ⌥-drag.
    func beginTitleBarMove(_ id: CGWindowID, grabbedAt point: CGPoint, windowFrame: CGRect) {
        guard let w = windows[id] else { return }
        settleWork.removeValue(forKey: id)?.cancel()
        touchedByUser.remove(id)
        beginMove(id, at: point, windowFrame: windowFrame)
        // AX calls wait for the app; inside the event tap's callback a slow app would get the
        // tap switched off by the system (and mouse-ups lost).
        DispatchQueue.main.async { w.element.setPosition(windowFrame.origin) }
    }

    /// The user started resizing a tiled window at its edge, and the event tap stopped the
    /// system's resize. The window gets its frame back and the resize continues as a mypetil
    /// resize of the same edges, with the same previews as ⌥-resize.
    func beginEdgeResize(_ id: CGWindowID, grabbedAt point: CGPoint, edges: ResizeEdges, windowFrame: CGRect) {
        guard let w = windows[id] else { return }
        settleWork.removeValue(forKey: id)?.cancel()
        touchedByUser.remove(id)
        _ = beginResize(id, at: point, edges: edges)
        // See `beginTitleBarMove`: no AX calls inside the event tap's callback.
        DispatchQueue.main.async { [weak self] in self?.setFrame(w, windowFrame) }
    }

    /// A floating window being dragged or resized natively: the border follows the mouse
    /// directly instead of the window's delayed frame reports.
    func followSystemDrag(_ id: CGWindowID, windowFrame: CGRect) {
        nativeDrag = id
        guard config.showFocusBorder else { return }
        focusBorder.show(around: windowFrame, width: config.focusBorderWidth,
                         windowCornerRadius: config.windowCornerRadius, below: id)
    }

    func endSystemDrag() {
        nativeDrag = nil
        updateFocusBorder()
    }

    /// Starts resizing the window at `point` (⌥ + right mouse). Only a preview is shown
    /// until the button is released.
    func beginResize(_ id: CGWindowID, at point: CGPoint, edges grabbed: ResizeEdges? = nil) -> Bool {
        guard windows[id] != nil else { return false }
        let ws = workspace(containing: id)
        if let ws, isMaximized(id, on: ws) {
            ws.zoomed = nil
            targetFrames.removeAll()
            setNeedsLayout()   // not here: this runs inside the event tap
        }
        guard let frame = ws?.layout.group(containing: id)?.windowFrame ?? self.frame(of: id) else { return false }
        // The grabbed thirds follow what the user sees, which can differ from the tile
        // (e.g. a window larger than its tile because of its minimum size).
        let edges = grabbed ?? ResizeEdges.at(point, in: self.frame(of: id) ?? frame)
        let session = ResizeSession(id: id, edges: edges, startMouse: point,
                                    startFrame: frame, workspace: ws, desired: frame)
        gesture = .resize(session)
        updateResize(at: point)
        return true
    }

    func updateResize(at point: CGPoint) {
        guard case .resize(var session) = gesture else { return }
        let delta = CGVector(dx: point.x - session.startMouse.x, dy: point.y - session.startMouse.y)
        session.desired = session.edges.apply(to: session.startFrame, delta: delta).rounded
        gesture = .resize(session)
        // Like a move: every tile previewed, the resized window's own tile with the focus border.
        let (frame, ghost, others) = resizePreview(session)
        overlays.show(others)
        if let ghost { overlays.showGhost(ghost, animated: false) }
        focusBorder.show(around: frame, width: config.focusBorderWidth, windowCornerRadius: config.windowCornerRadius)
    }

    func endResize() {
        guard case .resize(let session) = gesture else { return }
        cancelGesture()
        guard let w = windows[session.id] else { return }
        if let ws = session.workspace, ws.tree.contains(session.id) {
            ws.tree.applyManualResize(of: session.id, from: session.startFrame, to: session.desired,
                                      bounds: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
            layoutNow()
        } else {
            setFrame(w, session.desired)
        }
    }

    func cancelGesture() {
        gesture = nil
        overlays.hide()
        setNeedsUI()   // puts the focus border back (not right here: may run inside the event tap)
    }

    /// Where `id` would land if released at `point`; nil if nothing would change.
    func dropPlan(for id: CGWindowID, at point: CGPoint) -> DropPlan? {
        guard let ws = workspace(at: point) else { return nil }
        let options = config.layoutOptions
        if ws.tree.windows.allSatisfy({ $0 == id }) {
            guard !ws.tree.contains(id) else { return nil }
            let sim = LayoutTree()
            sim.insert(id, near: nil, bounds: ws.tilingBounds)
            return DropPlan(workspace: ws, target: .emptyWorkspace, preview: ws.tilingBounds,
                            result: sim.layout(in: ws.tilingBounds, minSizes: minSizes, options: options))
        }
        // Tolerate the gaps between tiles so the overlay does not flicker.
        let gap = config.gap + 1
        guard let g = ws.layout.group(at: point)
                ?? ws.layout.groups.first(where: { $0.frame.insetBy(dx: -gap, dy: -gap).contains(point) })
        else { return nil }
        let zone = Zone.at(point, in: g.frame, centerFraction: config.centerZoneFraction)
        if g.windows.contains(id), zone == .center || g.windows.count == 1 { return nil }

        let sim = ws.tree.copy()
        sim.drop(id, onto: g.activeWindow, zone: zone)
        let result = sim.layout(in: ws.tilingBounds, minSizes: minSizes, options: options)
        guard let preview = result.group(containing: id)?.frame else { return nil }
        return DropPlan(workspace: ws, target: .window(g.activeWindow, zone), preview: preview, result: result)
    }

    func performDrop(_ id: CGWindowID, plan: DropPlan) {
        guard let w = windows[id] else { return }
        w.isFloating = false
        for ws in workspaces where ws !== plan.workspace { ws.tree.remove(id) }
        plan.workspace.zoomed = nil
        switch plan.target {
        case .window(let target, let zone):
            plan.workspace.tree.drop(id, onto: target, zone: zone)
        case .emptyWorkspace:
            plan.workspace.tree.insert(id, near: nil, bounds: plan.workspace.tilingBounds)
        }
        targetFrames.removeAll()
        layoutNow()
        focus(id)
    }

    // MARK: Gesture overlays

    /// A preview tile (icon and title) for every tiled window on screen, at the frame it would
    /// have after the drop, so the whole layout reads at a glance. Before a target is found
    /// the dragged window keeps its own tile; its travelling copy is the ghost (see `updateMove`).
    func moveOverlays(_ id: CGWindowID, plan: DropPlan?) -> [OverlayItem] {
        let sourceWS = workspace(containing: id)
        var items: [OverlayItem] = []
        for ws in workspaces {
            let layout: LayoutResult
            if let plan, ws === plan.workspace {
                layout = plan.result
            } else if plan != nil, ws === sourceWS {
                let sim = ws.tree.copy()
                sim.remove(id)
                layout = sim.layout(in: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
            } else {
                layout = ws.layout
            }
            items += previewTiles(layout, excluding: plan == nil ? nil : id)
        }
        // A floating window has no tile; it is previewed where it is.
        if plan == nil, sourceWS == nil, case .move(let session) = gesture, let w = windows[id] {
            items.append(previewItem(w, frame: session.startFrame))
        }
        return items
    }

    /// Where the resized window would end up, its preview tile, and preview tiles for every
    /// other tiled window.
    func resizePreview(_ session: ResizeSession) -> (frame: CGRect, ghost: OverlayItem?, others: [OverlayItem]) {
        var frame = session.desired
        var ghost = windows[session.id].map { previewItem($0, frame: frame) }
        var items: [OverlayItem] = []
        for ws in workspaces {
            var layout = ws.layout
            if ws === session.workspace, ws.tree.contains(session.id) {
                let sim = ws.tree.copy()
                sim.applyManualResize(of: session.id, from: session.startFrame, to: session.desired,
                                      bounds: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
                layout = sim.layout(in: ws.tilingBounds, minSizes: minSizes, options: config.layoutOptions)
                if let g = layout.group(containing: session.id) {
                    frame = g.frame
                    ghost = previewItem(g, style: .window)
                }
            }
            items += previewTiles(layout, excluding: session.id)
        }
        return (frame, ghost, items)
    }

    /// A preview tile (icon and title) for every tile of `layout` except the one showing `id`.
    func previewTiles(_ layout: LayoutResult, excluding id: CGWindowID?) -> [OverlayItem] {
        layout.groups.compactMap { g in g.activeWindow == id ? nil : previewItem(g, style: .window) }
    }

    /// A tile's preview, with all its tabs.
    func previewItem(_ g: GroupLayout, style: OverlayItem.Style) -> OverlayItem? {
        let tabs = g.windows.compactMap { windows[$0].map { OverlayItem.Tab(title: $0.displayTitle, icon: $0.icon) } }
        guard !tabs.isEmpty else { return nil }
        let active = g.windows.filter { windows[$0] != nil }.firstIndex(of: g.activeWindow) ?? 0
        return OverlayItem(frame: g.frame, style: style, tabs: tabs, activeIndex: active,
                           tabBarHeight: g.tabBarFrame?.height ?? config.tabBarHeight)
    }

    /// A single window's preview.
    func previewItem(_ w: ManagedWindow, frame: CGRect) -> OverlayItem {
        OverlayItem(frame: frame, style: .window, tabs: [.init(title: w.displayTitle, icon: w.icon)], activeIndex: 0)
    }
}
