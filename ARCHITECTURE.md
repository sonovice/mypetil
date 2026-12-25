# How mypetil works

```
Sources/MypetilCore/        pure layout logic: no AppKit, fully tested
  LayoutTree.swift            binary tree: splits (axis + ratio), tab groups as leaves
  Inference.swift             derives a tree from existing window positions
  Geometry.swift              drop zones, resize edges, neighbors
Sources/mypetil/
  App/                        lifecycle, permission, settings model, menu, update check
  WindowManager/              state and behavior: AX events → tree → window frames
  Input/                      event tap for mouse gestures and shortcuts, commands, launchers
  AX/                         Accessibility wrapper, one observer per app
  UI/                         sidebar, tab strips, previews, focus border, settings, introduction
Resources/                  Info.plist, icon, German texts, disk image background
docs/                       the website (index.html)
```

`AppDelegate` ties the parts together. The `InputController` runs as long as the permission is granted. The `WindowManager` can be stopped and replaced at any time: pausing stops it, and resuming starts a new one that takes over from where the windows are.

## Principles

**The tree stores intent.** Split axes, ratios and the order of tabs, nothing else. `layout(in:minSizes:)` computes the rectangles anew each time, and minimum sizes win over ratios. When the window that forced its minimum is closed, the wanted ratio applies again.

**The windows are the storage.** No layout is written to disk. At start, `Inference` rebuilds it from the window positions: windows with the same frame become a tab group. Hidden tabs are parked in a corner of the screen, so quitting brings them back first.

**Never wait for other apps where it hurts.** An Accessibility call waits until the other app answers, and a sleeping one can take seconds.
- Inside the event tap's callback there are no such calls at all. If the callback is slow, macOS switches the tap off and mouse-ups get lost.
- Connecting to an app and listing its windows happens in the background, one queue per app.
- An app that let a call time out is left alone until it answers a probe (`UnresponsiveApps`).

**Layouts belong to desktops, not displays.** macOS moves desktops between displays when one is connected or disconnected; `followSpaces` moves their layouts along.

**Chrome never takes the focus.** Sidebar, tab strips and previews are non-activating panels. Tab strips and the focus border sit directly below the window they belong to, so floating windows stay on top. All of it is shown through `Chrome` (Panels.swift), which replaces a panel that macOS has tied to a single desktop; such a panel would stay invisible everywhere else.

**Apps apply frames late or not at all.** `verify` looks again a moment later, tries twice, and then learns the minimum size or centers the window in its tile.

## Private macOS functions

There is no public way to do these things. All of them only read, work with System Integrity Protection on, and are used by other window managers as well:

| Function | Purpose |
|---|---|
| `_AXUIElementGetWindow` | window id of an Accessibility element |
| `_AXUIElementCreateWithRemoteToken` | elements of windows on other desktops |
| `CGSCopyManagedDisplaySpaces`, `CGSCopySpacesForWindows` | desktops and the windows on them |

Because of them, and because sandboxed apps cannot control other apps' windows, mypetil cannot be offered in the Mac App Store.

## Building

```sh
scripts/bundle.sh --debug        # builds build/mypetil.app; without --debug optimized
open build/mypetil.app           # replaces a running mypetil
xcrun swift test                 # tests
scripts/check-localization.sh    # is every text translated?
```

Use `xcrun`: a toolchain installed with swiftly does not match Xcode's SDK. The icon needs Xcode 26 or later.

macOS ties the Accessibility permission to the signature. `bundle.sh` signs with your *Apple Development* certificate, so the permission survives rebuilds. The released app is signed with a *Developer ID* instead: when you switch between the two, remove mypetil from the Accessibility list with − and allow it again.

Logs: `log stream --level info --predicate 'subsystem == "com.sonovice.mypetil"'`

**Texts** are written in English in the code. The German ones are in `Resources/de.lproj/Localizable.strings`.

## Releasing

1. Raise the number in `VERSION` and commit.
2. `MYPETIL_NOTARY_PROFILE=<profile> scripts/release.sh` builds, signs and notarizes `build/mypetil-<version>.dmg`. The script explains how to set up the profile.
3. `gh release create v<version> build/mypetil-<version>.dmg --generate-notes`

The app compares its version with the tag of the latest GitHub release, so the tag has to be `v` + `VERSION`.

## Ideas from other projects

| Idea | From |
|---|---|
| A new window halves the focused one; window ids; windows of other desktops | [yabai](https://github.com/koekeishiya/yabai) |
| Hidden tabs are parked in the corner instead of minimized | [AeroSpace](https://github.com/nikitabobko/AeroSpace) |
| Drop zones: the edge splits, the middle makes a tab | [FancyWM](https://github.com/FancyWM/fancywm), [Pop Shell](https://github.com/pop-os/shell) |
| Switching off `AXEnhancedUserInterface` while moving windows | yabai, [Amethyst](https://github.com/ianyh/Amethyst) |
| Resizing with a key and the right mouse button | i3, bspwm |
