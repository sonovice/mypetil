import Carbon.HIToolbox
import Foundation
import Testing
@testable import mypetil

private func decode(_ json: String) throws -> Config {
    try JSONDecoder().decode(Config.self, from: Data(json.utf8)).migrated()
}

@Suite struct ShortcutTests {
    @Test func textRoundTrip() throws {
        for text in ["ctrl+alt+t", "ctrl+alt+shift+left", "f13", "cmd+space", "ctrl+key93"] {
            #expect(try #require(Shortcut(text: text)).text == text)
        }
    }

    @Test func rejectsNonsense() {
        for text in ["", "ctrl", "ctrl+", "hyper+t", "ctrl+foo"] { #expect(Shortcut(text: text) == nil, "\(text)") }
    }

    @Test func plainKeysAreNotUsable() {
        #expect(!Shortcut(kVK_ANSI_A, []).isUsable)
        #expect(!Shortcut(kVK_ANSI_A, .shift).isUsable)
        #expect(Shortcut(kVK_ANSI_A, .command).isUsable)
        #expect(Shortcut(kVK_F5, []).isUsable)
    }

    @Test func defaultsAreDistinct() {
        #expect(Set(Command.allCases.map(\.defaultShortcut)).count == Command.allCases.count)
    }
}

@Suite struct ConfigTests {
    @Test func emptyFileGivesDefaults() throws {
        #expect(try decode(#"{"configVersion": 4}"#) == Config())
    }

    @Test func roundTrip() throws {
        var config = Config()
        config.sidebarColor = "#102030"
        config.sidebarEdge = .right
        config.dragModifiers = [.control, .command]
        config.shortcuts[.balance] = nil
        config.shortcuts[.toggleZoom] = Shortcut(kVK_F6, [])
        config.launchers = [Launcher(shortcut: Shortcut(text: "ctrl+alt+t"), path: "~/Downloads"),
                            Launcher(shortcut: nil, path: "/Applications/Safari.app", newInstance: true)]
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
    }

    /// Until version 3, launchers had one key and always used ⌃⌥.
    @Test func migratesLaunchers() throws {
        let config = try decode(#"{"configVersion": 3, "launchers": [{"key": "t", "path": "/a.app", "newInstance": true}, {"key": "", "path": "/b"}]}"#)
        #expect(config.launchers.map(\.shortcut) == [Shortcut(kVK_ANSI_T, [.control, .option]), nil])
        #expect(config.launchers[0].newInstance)
    }

    @Test func existingLaunchersWinOverNewDefaults() throws {
        let config = try decode(#"{"configVersion": 3, "launchers": [{"key": "r", "path": "/a.app"}]}"#)
        #expect(config.shortcuts[.rotateSplit] == nil)
        #expect(config.shortcuts[.toggleZoom] == Command.toggleZoom.defaultShortcut)
    }

    @Test func unknownAndUnreadableShortcuts() throws {
        let config = try decode(#"{"configVersion": 4, "shortcuts": {"balance": "", "toggleZoom": "ctrl+nope", "future": "f1"}}"#)
        #expect(config.shortcuts[.balance] == nil)
        #expect(config.shortcuts[.toggleZoom] == Command.toggleZoom.defaultShortcut)
    }

    @Test func findsConflicts() {
        var config = Config()
        let launcher = Launcher(shortcut: Command.balance.defaultShortcut, path: "/Applications")
        config.launchers = [launcher]
        #expect(config.conflict(for: launcher.shortcut, of: .launcher(launcher.id)) != nil)
        #expect(config.conflict(for: launcher.shortcut, of: .command(.balance)) != nil)
        #expect(config.conflict(for: Command.toggleZoom.defaultShortcut, of: .command(.toggleZoom)) == nil)
        #expect(config.conflict(for: nil, of: .command(.balance)) == nil)
    }
}
