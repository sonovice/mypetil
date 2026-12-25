import CoreGraphics
import MypetilCore
import Testing
@testable import mypetil

/// Desktops moving between displays when one is connected or disconnected.
@MainActor @Suite struct FollowSpacesTests {
    private let laptop: CGDirectDisplayID = 1, external: CGDirectDisplayID = 2
    private let bounds = CGRect(x: 0, y: 0, width: 1600, height: 900)

    /// A window manager with one layout on Space 5 of the laptop, windows 10, 11, 12 side by side.
    private func manager() -> (WindowManager, Workspace) {
        let wm = WindowManager(store: ConfigStore(Config()))
        let ws = wm.workspace(for: WorkspaceKey(displayID: laptop, spaceID: 5))
        for id: CGWindowID in [10, 11, 12] { ws.tree.insert(id, near: nil, bounds: bounds) }
        return (wm, ws)
    }

    @Test func layoutMovesWithItsDesktop() {
        let (wm, ws) = manager()
        let before = ws.tree.layout(in: bounds)
        wm.parkedTabs = [11, 99]
        wm.followSpaces { _ in external }
        let moved = wm.allWorkspaces[WorkspaceKey(displayID: external, spaceID: 5)]
        #expect(wm.allWorkspaces.count == 1)
        #expect(moved === ws)
        #expect(moved?.displayID == external)
        #expect(moved?.tree.layout(in: bounds) == before)
        #expect(wm.parkedTabs == [99])
    }

    @Test func thereAndBackAgain() {
        let (wm, ws) = manager()
        wm.followSpaces { _ in external }
        wm.followSpaces { _ in laptop }
        #expect(wm.allWorkspaces[WorkspaceKey(displayID: laptop, spaceID: 5)] === ws)
        #expect(wm.allWorkspaces.count == 1)
    }

    @Test func joinsALayoutThatIsAlreadyThere() {
        let (wm, _) = manager()
        let there = wm.workspace(for: WorkspaceKey(displayID: external, spaceID: 5))
        there.tree.insert(12, near: nil, bounds: bounds)
        there.tree.insert(20, near: nil, bounds: bounds)
        wm.followSpaces { _ in external }
        #expect(wm.allWorkspaces.count == 1)
        #expect(there.tree.windows.sorted() == [10, 11, 12, 20])
    }

    @Test func staysWhenNothingMoved() {
        let (wm, ws) = manager()
        wm.parkedTabs = [11]
        wm.followSpaces { _ in laptop }
        wm.followSpaces { _ in nil }   // displays share their desktops, or are not known yet
        #expect(wm.allWorkspaces[WorkspaceKey(displayID: laptop, spaceID: 5)] === ws)
        #expect(wm.parkedTabs == [11])
    }
}
