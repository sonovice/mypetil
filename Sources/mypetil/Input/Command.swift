import Carbon.HIToolbox
import Foundation
import MypetilCore

/// Everything that can be put on a keyboard shortcut. Raw values are the names in the config file.
enum Command: String, CaseIterable, Identifiable {
    case focusLeft, focusRight, focusUp, focusDown
    case moveLeft, moveRight, moveUp, moveDown
    case nextTab, previousTab
    case toggleZoom, toggleFloating, rotateSplit, balance
    case toggleSidebar, togglePause

    var id: String { rawValue }

    enum Section: CaseIterable, Identifiable {
        case focus, move, tabs, layout, app
        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .focus: "Focus"
            case .move: "Move"
            case .tabs: "Tabs"
            case .layout: "Layout"
            case .app: "mypetil"
            }
        }

        var commands: [Command] {
            switch self {
            case .focus: [.focusLeft, .focusRight, .focusUp, .focusDown]
            case .move: [.moveLeft, .moveRight, .moveUp, .moveDown]
            case .tabs: [.nextTab, .previousTab]
            case .layout: [.toggleZoom, .toggleFloating, .rotateSplit, .balance]
            case .app: [.toggleSidebar, .togglePause]
            }
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .focusLeft: "Focus window to the left"
        case .focusRight: "Focus window to the right"
        case .focusUp: "Focus window above"
        case .focusDown: "Focus window below"
        case .moveLeft: "Move window left"
        case .moveRight: "Move window right"
        case .moveUp: "Move window up"
        case .moveDown: "Move window down"
        case .nextTab: "Next tab"
        case .previousTab: "Previous tab"
        case .toggleZoom: "Maximize / restore window"
        case .toggleFloating: "Float / tile window"
        case .rotateSplit: "Rotate split"
        case .balance: "Make tiles equal"
        case .toggleSidebar: "Show / hide sidebar"
        case .togglePause: "Pause / resume tiling"
        }
    }

    var defaultShortcut: Shortcut {
        let base: Modifiers = [.control, .option]
        let shifted: Modifiers = [.control, .option, .shift]
        return switch self {
        case .focusLeft: Shortcut(kVK_LeftArrow, base)
        case .focusRight: Shortcut(kVK_RightArrow, base)
        case .focusUp: Shortcut(kVK_UpArrow, base)
        case .focusDown: Shortcut(kVK_DownArrow, base)
        case .moveLeft: Shortcut(kVK_LeftArrow, shifted)
        case .moveRight: Shortcut(kVK_RightArrow, shifted)
        case .moveUp: Shortcut(kVK_UpArrow, shifted)
        case .moveDown: Shortcut(kVK_DownArrow, shifted)
        case .nextTab: Shortcut(kVK_Tab, base)
        case .previousTab: Shortcut(kVK_Tab, shifted)
        case .toggleZoom: Shortcut(kVK_ANSI_M, base)
        case .toggleFloating: Shortcut(kVK_ANSI_G, base)
        case .rotateSplit: Shortcut(kVK_ANSI_R, base)
        case .balance: Shortcut(kVK_ANSI_0, base)
        case .toggleSidebar: Shortcut(kVK_ANSI_S, shifted)
        case .togglePause: Shortcut(kVK_ANSI_P, shifted)
        }
    }
}

/// The shortcut of every command; a command may have none. In the config file an empty string
/// switches a shortcut off, and commands that are not listed keep their default.
struct CommandShortcuts: Codable, Equatable {
    private var shortcuts: [Command: Shortcut]

    static let defaults = CommandShortcuts(shortcuts: Dictionary(
        uniqueKeysWithValues: Command.allCases.map { ($0, $0.defaultShortcut) }))

    subscript(command: Command) -> Shortcut? {
        get { shortcuts[command] }
        set { shortcuts[command] = newValue }
    }

    func command(for shortcut: Shortcut) -> Command? {
        Command.allCases.first { shortcuts[$0] == shortcut }
    }

    private init(shortcuts: [Command: Shortcut]) { self.shortcuts = shortcuts }

    init(from decoder: Decoder) throws {
        self = .defaults
        for (name, text) in try decoder.singleValueContainer().decode([String: String].self) {
            guard let command = Command(rawValue: name) else { continue }
            // An unreadable shortcut must not silently become "none".
            if text.isEmpty { self[command] = nil } else if let shortcut = Shortcut(text: text) { self[command] = shortcut }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: Command.allCases.map { ($0.rawValue, shortcuts[$0]?.text ?? "") }))
    }
}
