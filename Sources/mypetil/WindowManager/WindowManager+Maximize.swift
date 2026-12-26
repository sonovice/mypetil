import AppKit
import MypetilCore

/// Maximizing: one window covers the tiling area of its workspace (`Workspace.zoomed`).
///
/// With `Config.staysMaximized` this is a mode of the workspace: all its tiles have the full
/// size, so changing windows only brings another one to the front and nothing has to be
/// resized. `zoomed` is then the window whose turn it is.
extension WindowManager {
    /// Maximizes a tiled window over its tiling area, or restores it (the focused window by default).
    func toggleZoom(_ requested: CGWindowID? = nil) {
        guard let id = requested ?? currentlyFocusedWindow, let ws = workspace(containing: id) else {
            NSSound.beep()
            return
        }
        // Someone who picks a window from a list wants to see that one, even if it already has
        // the full size behind another.
        let restores = requested == nil ? isMaximized(id, on: ws) : ws.zoomed == id
        ws.zoomed = restores ? nil : id
        ws.tree.activate(id)
        targetFrames.removeAll()
        layoutNow()
        focus(id)
    }

    /// Whether `id` has the size of the whole tiling area.
    func isMaximized(_ id: CGWindowID, on ws: Workspace) -> Bool {
        guard let zoomed = ws.zoomed else { return false }
        return zoomed == id || (config.staysMaximized && ws.tree.isActiveTab(id))
    }

    /// Where the visible window of a tile belongs.
    func windowFrame(of g: GroupLayout, on ws: Workspace) -> CGRect {
        isMaximized(g.activeWindow, on: ws) ? ws.tilingBounds : g.windowFrame
    }

    /// `id` got the focus: it takes over from the maximized window, or ends its turn.
    /// - Returns: Whether the layout has to be applied again.
    func passZoom(to id: CGWindowID, on ws: Workspace) -> Bool {
        guard let zoomed = ws.zoomed, zoomed != id else { return false }
        ws.zoomed = config.staysMaximized ? id : nil
        return true
    }

    /// The maximized window was closed, minimized, moved away or covered by another tab: the
    /// window that is visible now takes over, or everything goes back to its tile.
    func replaceLostZoom(on ws: Workspace) {
        guard let zoomed = ws.zoomed, !ws.tree.isActiveTab(zoomed) else { return }
        ws.zoomed = nil
        guard config.staysMaximized else { return }
        let zOrder = Self.windowZOrder()
        ws.zoomed = ws.tree.windows.filter(ws.tree.isActiveTab)
            .min { (zOrder[$0] ?? .max, $0) < (zOrder[$1] ?? .max, $1) }
    }

    /// Whether the user maximized a window by other means, e.g. by double-clicking its title bar.
    func looksMaximized(_ frame: CGRect, on ws: Workspace) -> Bool {
        frame.width >= ws.tilingBounds.width * 0.97 && frame.height >= ws.tilingBounds.height * 0.97
            && (ws.layout.groups.count > 1 || ws.tree.tabs(of: ws.layout.groups.first?.activeWindow ?? 0).count > 1)
    }
}
