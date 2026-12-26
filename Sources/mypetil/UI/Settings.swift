import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The classic macOS preferences window: icon tabs in the toolbar, right-aligned labels.
/// Every change applies immediately.
@MainActor
final class SettingsWindowController {
    private let store: ConfigStore
    private var window: NSWindow?

    init(store: ConfigStore) {
        self.store = store
    }

    func show() {
        if window == nil { window = makeWindow() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.allowUserInteraction]
        tabs.addTabViewItem(pane(String(localized: "General"), "gearshape", GeneralPane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Tiles"), "square.split.2x2", LayoutPane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Sidebar"), "sidebar.left", SidebarPane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Mouse"), "computermouse", MousePane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Shortcuts"), "keyboard", ShortcutsPane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Open apps"), "arrow.up.forward.app", LaunchersPane(store: store)))
        tabs.addTabViewItem(pane(String(localized: "Exceptions"), "macwindow.on.rectangle", FloatingPane(store: store)))

        tabs.canPropagateSelectedChildViewControllerTitle = true
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func pane<Content: View>(_ title: String, _ symbol: String, _ content: Content) -> NSTabViewItem {
        let host = NSHostingController(rootView: content.padding(.horizontal, 30).padding(.vertical, 22).frame(width: 580))
        // The window follows each pane's size when switching tabs.
        host.sizingOptions = [.preferredContentSize]
        let item = NSTabViewItem(viewController: host)
        item.label = title
        host.title = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }
}

// MARK: - Panes

private struct GeneralPane: View {
    @Bindable var store: ConfigStore
    @State private var confirmsReset = false

    var body: some View {
        SettingsGrid {
            SettingsRow("Start:") { LoginItemToggle() }
            SettingsRow("Updates:") {
                Toggle("Look for new versions once a day", isOn: $store.config.checksForUpdates)
                Hint("Asks GitHub for the latest version. Nothing about you or your Mac is sent along.")
            }
            SettingsDivider()
            SettingsRow("Focus:") {
                Toggle("Border around the active window", isOn: $store.config.showFocusBorder)
            }
            SettingsRow("Border width:") {
                ValueSlider(value: $store.config.focusBorderWidth, range: 1...6, step: 0.5, unit: "pt")
                    .disabled(!store.config.showFocusBorder)
                Hint("The border uses the accent color from System Settings.")
            }
            SettingsRow("Corner radius:") {
                ValueSlider(value: $store.config.windowCornerRadius, range: 0...30, step: 1, unit: "pt")
                Hint("Match it to the corners of your windows, so that border, tabs and previews fit exactly.")
            }
            SettingsDivider()
            SettingsRow("Settings:") {
                HStack {
                    Button("Reset…") { confirmsReset = true }
                    Button("Show file in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Config.fileURL]) }
                }
                .confirmationDialog("Reset all settings?", isPresented: $confirmsReset) {
                    Button("Reset", role: .destructive) { store.reset() }
                } message: {
                    Text("Your app shortcuts and exceptions are kept.")
                }
            }
        }
    }
}

private struct LayoutPane: View {
    @Bindable var store: ConfigStore

    var body: some View {
        SettingsGrid {
            SettingsRow("Between windows:") {
                ValueSlider(value: $store.config.gap, range: 0...24, step: 1, unit: "pt")
            }
            SettingsRow("At the sides:") {
                ValueSlider(value: $store.config.outerGap, range: 0...24, step: 1, unit: "pt")
                Hint("Left and right. At the top, windows reach the menu bar; at the bottom there is just enough room for the focus border.")
            }
            SettingsDivider()
            SettingsRow("Tab bar height:") {
                ValueSlider(value: $store.config.tabBarHeight, range: 24...52, step: 1, unit: "pt")
            }
            SettingsRow("Tab zone:") {
                ValueSlider(value: $store.config.centerZoneFraction, range: 0.2...0.8, step: 0.05, unit: "%", scale: 100)
                Hint("The middle part of a window where a dropped window becomes a tab.")
            }
            SettingsDivider()
            SettingsRow("Maximized window:") {
                Toggle("Stay maximized when switching windows", isOn: $store.config.staysMaximized)
                Hint("The window you switch to fills the space as well, until you restore it.")
                if let shortcut = store.config.shortcuts[.toggleZoom] { Hint("Shortcut: \(shortcut.symbols)") }
            }
        }
    }
}

private struct SidebarPane: View {
    @Bindable var store: ConfigStore

    var body: some View {
        SettingsGrid {
            SettingsRow("Sidebar:") {
                Toggle("Show on every display", isOn: $store.config.showSidebar)
                if let shortcut = store.config.shortcuts[.toggleSidebar] { Hint("Shortcut: \(shortcut.symbols)") }
            }
            SettingsRow("Position:") {
                Picker("Position", selection: $store.config.sidebarEdge) {
                    Text("Left").tag(SidebarEdge.left)
                    Text("Right").tag(SidebarEdge.right)
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                .labelsHidden()
                .disabled(!store.config.showSidebar)
            }
            SettingsRow("Width:") {
                ValueSlider(value: $store.config.sidebarWidth, range: Config.sidebarWidthRange, step: 10, unit: "pt")
                    .disabled(!store.config.showSidebar)
                Hint("You can also drag the edge of the sidebar.")
            }
            SettingsRow("Background:") {
                HStack {
                    Toggle("Custom color", isOn: hasOwnColor)
                    ColorPicker("Color", selection: color, supportsOpacity: false)
                        .labelsHidden()
                        .disabled(store.config.sidebarColor == nil)
                }
                .disabled(!store.config.showSidebar)
                Hint("Without a custom color, the sidebar is translucent like in the Finder.")
            }
        }
    }

    private var hasOwnColor: Binding<Bool> {
        Binding(get: { store.config.sidebarColor != nil },
                set: { store.config.sidebarColor = $0 ? "#000000" : nil })
    }

    private var color: Binding<Color> {
        Binding(get: { Color(nsColor: store.config.sidebarColor.flatMap(NSColor.init(hex:)) ?? .black) },
                set: { store.config.sidebarColor = NSColor($0).hexString })
    }
}

private struct MousePane: View {
    @Bindable var store: ConfigStore

    private static let choices: [Modifiers] = [.option, .control, .command, [.control, .option], [.option, .command], [.control, .command]]

    var body: some View {
        SettingsGrid {
            SettingsRow("Hold while dragging:") {
                Picker("Hold while dragging", selection: $store.config.dragModifiers) {
                    ForEach(choices, id: \.self) { Text($0.symbols).tag($0) }
                    Divider()
                    Text("Off").tag(Modifiers())
                }
                .labelsHidden()
                .fixedSize()
                Hint("The left button moves a window, the right one resizes it. Choose another key if an app needs this one for itself.")
            }
            SettingsRow("Title bar and edges:") {
                Toggle("Show previews when dragging them", isOn: $store.config.takesOverNativeDrags)
                Hint("Off: tiled windows move and resize the macOS way and snap back into the layout afterwards.")
            }
            SettingsDivider()
            SettingsRow("Drop on an edge:") { Text("Split the window’s space") }
            SettingsRow("Drop in the middle:") { Text("Add as tab") }
            SettingsRow("Drag a tab:") { Text("Take the window out of its group") }
            SettingsRow("Double-click a title bar:") { Text("Maximize / restore window") }
            SettingsRow("Esc while dragging:") { Text("Cancel") }
        }
    }

    /// A combination set by hand in the config file stays selectable.
    private var choices: [Modifiers] {
        let current = store.config.dragModifiers
        return Self.choices + (current.isEmpty || Self.choices.contains(current) ? [] : [current])
    }
}

private struct ShortcutsPane: View {
    @Bindable var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(Command.Section.allCases) { section in
                    Section {
                        ForEach(section.commands) { command in
                            HStack {
                                Text(command.title)
                                Spacer()
                                ShortcutField(shortcut: $store.config.shortcuts[command],
                                              conflict: store.config.conflict(for: store.config.shortcuts[command], of: .command(command)))
                            }
                        }
                    } header: {
                        Text(section.title)
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .frame(height: 380)
            HStack {
                Hint("Click a shortcut to change it. ⌫ removes it.", maxWidth: .infinity)
                Spacer()
                Button("Restore defaults") { store.config.shortcuts = .defaults }
                    .disabled(store.config.shortcuts == .defaults)
            }
        }
    }
}

private struct LaunchersPane: View {
    @Bindable var store: ConfigStore
    @State private var selection: Launcher.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Open an app, folder or file with a shortcut:")
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach($store.config.launchers) { $launcher in
                        LauncherRow(launcher: $launcher,
                                    conflict: store.config.conflict(for: launcher.shortcut, of: .launcher(launcher.id)))
                    }
                    .onMove { store.config.launchers.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .overlay {
                    if store.config.launchers.isEmpty {
                        Text("Add your first app with +").foregroundStyle(.tertiary)
                    }
                }
                .frame(height: 280)
                ListFooter(removeHelp: "Remove selected shortcut", canRemove: selection != nil, remove: remove) {
                    Button(action: add) { Image(systemName: "plus").frame(width: 24, height: 20) }
                        .buttonStyle(.borderless)
                        .help("Add an app, folder or file")
                        .accessibilityLabel("Add an app, folder or file")
                }
            }
            .overlay(Rectangle().stroke(Color(nsColor: .separatorColor)))
            Hint("With “New instance” the app is started once more, for example to get another terminal window.", maxWidth: .infinity)
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = (url.path as NSString).abbreviatingWithTildeInPath
            store.config.launchers.append(Launcher(shortcut: suggestedShortcut(for: url), path: path))
        }
        selection = store.config.launchers.last?.id
    }

    /// ⌃⌥ + the first letter of the name that is still free.
    private func suggestedShortcut(for url: URL) -> Shortcut? {
        FileManager.default.displayName(atPath: url.path).lowercased()
            .compactMap { $0.isASCII && ($0.isLetter || $0.isNumber) ? Shortcut(text: "ctrl+alt+\($0)") : nil }
            .first { shortcut in
                store.config.shortcuts.command(for: shortcut) == nil
                    && !store.config.launchers.contains { $0.shortcut == shortcut }
            }
    }

    private func remove() {
        store.config.launchers.removeAll { $0.id == selection }
        selection = nil
    }
}

private struct LauncherRow: View {
    @Binding var launcher: Launcher
    let conflict: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: launcher.icon).resizable().frame(width: 18, height: 18)
            Text(launcher.displayName).lineLimit(1)
            if !launcher.exists {
                Text("not found").font(.callout).foregroundStyle(.red)
            }
            Spacer()
            if launcher.isApp {
                Toggle("New instance", isOn: $launcher.newInstance)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
            }
            ShortcutField(shortcut: $launcher.shortcut, conflict: conflict)
        }
        .padding(.vertical, 1)
        .help(launcher.path)
    }
}

private struct FloatingPane: View {
    @Bindable var store: ConfigStore
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Windows of these apps are never tiled:")
            VStack(spacing: 0) {
                List(store.config.floatingApps, id: \.self, selection: $selection) { bundleID in
                    AppLabel(bundleID: bundleID)
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .frame(height: 240)
                ListFooter(removeHelp: "Remove selected app", canRemove: selection != nil, remove: {
                    if let selection { store.config.floatingApps.removeAll { $0 == selection } }
                    selection = nil
                }) {
                    Menu {
                        ForEach(runningApps, id: \.bundleIdentifier) { app in
                            Button(app.localizedName ?? app.bundleIdentifier ?? "?") { add(app.bundleIdentifier) }
                        }
                        Divider()
                        Button("Other app…", action: chooseApp)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuIndicator(.hidden)
                    .menuStyle(.borderlessButton)
                    .frame(width: 24, height: 20)
                    .help("Add app")
                    .accessibilityLabel("Add app")
                }
            }
            .overlay(Rectangle().stroke(Color(nsColor: .separatorColor)))
            if let shortcut = store.config.shortcuts[.toggleFloating] {
                Hint("To float a single window, press \(shortcut.symbols) or right-click it in the sidebar.", maxWidth: .infinity)
            } else {
                Hint("To float a single window, right-click it in the sidebar.")
            }
        }
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return false }
                return !store.config.floatingApps.contains(id) && app.processIdentifier != getpid()
            }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add")
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { add(Bundle(url: url)?.bundleIdentifier) }
    }

    private func add(_ bundleID: String?) {
        guard let bundleID, !store.config.floatingApps.contains(bundleID) else { return }
        store.config.floatingApps.append(bundleID)
    }
}

// MARK: - Building blocks

/// The +/− bar under an editable list.
private struct ListFooter<AddButton: View>: View {
    let removeHelp: LocalizedStringKey
    let canRemove: Bool
    let remove: () -> Void
    @ViewBuilder let addButton: AddButton

    init(removeHelp: LocalizedStringKey, canRemove: Bool, remove: @escaping () -> Void,
         @ViewBuilder addButton: () -> AddButton) {
        self.removeHelp = removeHelp
        self.canRemove = canRemove
        self.remove = remove
        self.addButton = addButton()
    }

    var body: some View {
        HStack(spacing: 0) {
            addButton
            Divider().frame(height: 16)
            Button(action: remove) {
                Image(systemName: "minus").frame(width: 24, height: 20)
            }
            .buttonStyle(.borderless)
            .disabled(!canRemove)
            .help(removeHelp)
            .accessibilityLabel(removeHelp)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

/// Two columns: right-aligned labels, left-aligned controls.
private struct SettingsGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 12) {
            content
        }
        .toggleStyle(.checkbox)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SettingsRow<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        GridRow {
            Text(label)
                .gridColumnAlignment(.trailing)
            VStack(alignment: .leading, spacing: 4) {
                content
            }
        }
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Divider()
            .gridCellUnsizedAxes(.horizontal)
            .padding(.vertical, 4)
    }
}

private struct ValueSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let step: CGFloat
    let unit: String
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: $value, in: range, step: step)
                .frame(width: 200)
            Text(formatted)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
        }
    }

    private var formatted: String {
        let v = value * scale
        return (v.rounded() == v ? "\(Int(v))" : Double(v).formatted(.number.precision(.fractionLength(1)))) + " " + unit
    }
}

private struct Hint: View {
    let text: LocalizedStringKey
    let maxWidth: CGFloat

    init(_ text: LocalizedStringKey, maxWidth: CGFloat = 340) {
        self.text = text
        self.maxWidth = maxWidth
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: maxWidth, alignment: .leading)
    }
}

private struct AppLabel: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            Group {
                if let url {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                } else {
                    Image(systemName: "questionmark.app").resizable()
                }
            }
            .frame(width: 18, height: 18)
            Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
            Spacer()
            Text(bundleID).font(.caption).foregroundStyle(.tertiary)
        }
    }
}
