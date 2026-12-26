<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>

<h1 align="center">mypetil</h1>

<p align="center">Windows that fall into place: a tiling window manager for macOS you use with the mouse.</p>

Every new window gets its own tile, and the others make room. Drop a window on the edge of another one to split its space, or in the middle to put both behind each other as tabs. A sidebar lists every window, including those on other desktops.

Requires macOS 14 or later, on Apple silicon or Intel. English and German.

## Install

Download the disk image from the [releases](https://github.com/sonovice/mypetil/releases), drag mypetil to *Applications* and open it. An introduction explains the first steps and the one permission it needs: macOS lets an app move other apps' windows only if you allow it under *System Settings → Privacy & Security → Accessibility*.

mypetil lives in the menu bar and has no Dock icon.

## Mouse

| Gesture | Effect |
|---|---|
| <kbd>⌥</kbd> + drag | Move a window. Drop it on an edge to split, in the middle to add it as a tab. |
| <kbd>⌥</kbd> + right-button drag | Resize. Grab a corner region to move the corner, a side region to move that side. |
| Drag a title bar or window edge | The same, without a key. |
| Click, drag or close a tab | Switch to it, take the window out of the group, close the window. |
| Double-click a title bar | Maximize within the tiling area, or restore. |
| <kbd>Esc</kbd> while dragging | Cancel. |

While you drag, every window is shown as a preview in the size it will have. Nothing moves until you let go. If another app needs <kbd>⌥</kbd>, choose a different key in the settings.

## Keyboard

| Shortcut | Effect |
|---|---|
| <kbd>⌃⌥</kbd> <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd> | Focus the window next to this one, also across displays |
| <kbd>⌃⌥⇧</kbd> <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd> | Swap it with its neighbor, or send it to the next display |
| <kbd>⌃⌥</kbd> <kbd>⇥</kbd> / <kbd>⌃⌥⇧</kbd> <kbd>⇥</kbd> | Next / previous tab |
| <kbd>⌃⌥</kbd> <kbd>M</kbd> | Maximize / restore |
| <kbd>⌃⌥</kbd> <kbd>G</kbd> | Float / tile |
| <kbd>⌃⌥</kbd> <kbd>R</kbd> | Rotate the split |
| <kbd>⌃⌥</kbd> <kbd>0</kbd> | Make tiles equal |
| <kbd>⌃⌥⇧</kbd> <kbd>S</kbd> | Show / hide the sidebar |
| <kbd>⌃⌥⇧</kbd> <kbd>P</kbd> | Pause / resume tiling |

To work with one maximized window at a time, switch on *Settings → Layout → Stay maximized when switching windows*: whichever window you go to then fills the space, until you restore it.

All of them can be changed. Under *Settings → Open apps* you can add shortcuts that open an app, folder or file.

## Good to know

- **Your arrangement survives a restart.** mypetil reads where the windows are and builds the layout from that.
- **Every desktop and every display has its own layout.**
- **Minimum sizes are respected.** macOS does not tell what the smallest size of a window is, so mypetil learns it: the first time, a window may be too large for its tile for a moment.
- **Dialogs and windows of fixed size float.** You can add apps to *Exceptions* that should never be tiled.
- **Full screen** is left alone: such a window has its desktop to itself, without a sidebar.
- **Desktop widgets** below the sidebar are covered by it, because macOS does not let apps reserve space there. Move them, or put the sidebar on the right.
- **Clicking a window on another desktop** in the sidebar takes you there if *System Settings → Desktop & Dock → When switching to an application, switch to a Space with open windows* is on.

The settings are stored in `~/.config/mypetil/config.json`.

## Privacy

mypetil uses the titles, positions and sizes of your windows to arrange them. It does not read their contents, record your screen or store any of this. It listens to the keyboard only to recognize its own shortcuts.

The only network connection is the daily look for a new version, a plain request to GitHub. You can switch it off in the settings.

## Uninstall

Quit mypetil from the menu bar and move it to the trash. To remove the settings too, delete `~/.config/mypetil`.

## Development

See [ARCHITECTURE.md](ARCHITECTURE.md) for how mypetil works, how to build it and how to make a release.
