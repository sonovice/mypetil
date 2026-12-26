import CoreGraphics
import MypetilCore
import Testing
@testable import mypetil

/// What happens to a maximized window when others get the focus or it goes away.
@MainActor @Suite struct MaximizeTests {
    private let bounds = CGRect(x: 0, y: 0, width: 1600, height: 900)

    /// Three tiles, the last one with two tabs (12 active, 13 behind it); window 10 is maximized.
    private func manager(staysMaximized: Bool) -> (WindowManager, Workspace) {
        var config = Config()
        config.staysMaximized = staysMaximized
        let wm = WindowManager(store: ConfigStore(config))
        let ws = wm.workspace(for: WorkspaceKey(displayID: 1, spaceID: 5))
        for id: CGWindowID in [10, 11, 12] { ws.tree.insert(id, near: nil, bounds: bounds) }
        ws.tree.drop(13, onto: 12, zone: .center)
        ws.tree.activate(12)
        ws.zoomed = 10
        return (wm, ws)
    }

    @Test func onlyOneWindowIsMaximizedByDefault() {
        let (wm, ws) = manager(staysMaximized: false)
        #expect([10, 11, 12, 13].filter { wm.isMaximized($0, on: ws) } == [10])
        #expect(wm.passZoom(to: 11, on: ws))
        #expect(ws.zoomed == nil)
    }

    @Test func focusPassesTheFullSizeOn() {
        let (wm, ws) = manager(staysMaximized: true)
        #expect([10, 11, 12, 13].filter { wm.isMaximized($0, on: ws) } == [10, 11, 12])
        #expect(wm.passZoom(to: 11, on: ws))
        #expect(ws.zoomed == 11)
        #expect(!wm.passZoom(to: 11, on: ws))
    }

    @Test func focusDoesNotMaximizeByItself() {
        let (wm, ws) = manager(staysMaximized: true)
        ws.zoomed = nil
        #expect(!wm.passZoom(to: 11, on: ws))
        #expect(ws.zoomed == nil)
        #expect(!wm.isMaximized(11, on: ws))
    }

    @Test(arguments: [true, false]) func closingTheMaximizedWindow(staysMaximized: Bool) {
        let (wm, ws) = manager(staysMaximized: staysMaximized)
        ws.tree.remove(10)
        wm.replaceLostZoom(on: ws)
        #expect((ws.zoomed != nil) == staysMaximized)
        if let next = ws.zoomed { #expect([11, 12].contains(next)) }
    }

    @Test func endsWithTheLastWindow() {
        let (wm, ws) = manager(staysMaximized: true)
        ws.tree.windows.forEach(ws.tree.remove)
        wm.replaceLostZoom(on: ws)
        #expect(ws.zoomed == nil)
    }

    @Test func tilesKeepTheirPlaceUnderneath() throws {
        let (wm, ws) = manager(staysMaximized: true)
        let layout = ws.tree.layout(in: bounds)
        for g in layout.groups { #expect(wm.windowFrame(of: g, on: ws) == ws.tilingBounds) }
        ws.zoomed = nil
        for g in layout.groups { #expect(wm.windowFrame(of: g, on: ws) == g.windowFrame) }
    }
}
