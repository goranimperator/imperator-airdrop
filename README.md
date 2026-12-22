<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="Imperator AirDrop app icon">
</p>

<h1 align="center">Imperator AirDrop</h1>

<p align="center">
  A macOS menu bar app that turns AirDrop into a drop target. Drag a file onto
  the menu bar icon and it goes straight to the AirDrop share sheet.
</p>

<p align="center">
  <img src="Resources/Screenshot.png" width="340" alt="The Imperator AirDrop menu bar panel">
</p>

## Install

Download the latest zip from [Releases](https://github.com/goranimperator/imperator-airdrop/releases),
unzip, and move `Imperator AirDrop.app` to `/Applications`.

The app is ad-hoc signed, with no Apple Developer ID, so Gatekeeper blocks the
first launch. After moving it to `/Applications`, clear the quarantine flag:

```bash
xattr -dr com.apple.quarantine "/Applications/Imperator AirDrop.app"
```

Or try to open it once, then allow it in **System Settings > Privacy & Security >
Open Anyway**. Right-click and **Open** no longer gets past Gatekeeper on macOS 15
and later.

Requires macOS 27.3 or later, Apple silicon. Built and tested on macOS 27.3.

Install at your own risk. The app is not notarized and carries no Apple
Developer signature, so macOS cannot vouch for it. It is provided as is, with no
warranty, under the [MIT license](LICENSE).

## Use

Everything happens on the AirDrop icon in the menu bar.

**Single click** opens the panel -- Open AirDrop, Updates, Open at Login, About,
and Quit. It waits half a second before appearing, because the app has to know you
are not on your way to a double click. That pause is deliberate, not a hang.

**Double click** (two clicks within half a second) skips the panel and opens the
AirDrop window in Finder.

**Drag files onto the icon** to send them. Hold the drag still over the icon and
after one second AirDrop fires on its own -- macOS shows its green + beside the
cursor while that timer runs. Drop the files instead of waiting and the share sheet
opens immediately.

Some apps write the file only when you drop it. Waiting does not send those: drop
the file on the icon, and the share sheet opens once the app has written it.

**Right click** opens the same panel as a single click, with no delay.

**VoiceOver** and other assistive tools can press the icon too. The panel then opens
at once, with no delay.

**Updates.** Once a day the app asks GitHub whether a newer release is out. If
one is, the **Updates** section of the panel opens itself and shows it with a
**Download** button that opens the release page, and macOS shows one
notification for that version. The section is collapsed otherwise: click
**Updates** to open it, and it holds the **Check for updates** switch and
**Check Now**, which asks straight away. Updating is still by hand: download
the zip, replace the app in `/Applications`, and clear the quarantine flag
again, because a downloaded update meets Gatekeeper exactly like the first
install:

```bash
xattr -dr com.apple.quarantine "/Applications/Imperator AirDrop.app"
```

Type the command rather than copying it from a chat window. A copied line can
come out with curly quotes or a non-breaking space, and `xattr` then answers
"No such file".

## Network and permissions

**Network.** One request a day, for the update check: a `GET` to
`api.github.com/repos/goranimperator/imperator-airdrop/releases/latest`. It
sends nothing but the app's name and version as the User-Agent GitHub requires.
No telemetry, no analytics, nothing about you. Turn it off with the **Check for
updates** switch under **Updates** in the panel; **Check Now** still works with it off, because
that is a request you make yourself. AirDrop itself goes through macOS, not
through the app.

**Notifications.** Asked for the first time there is an update to report, never
at first launch. Deny it and nothing breaks: the update still shows in the
panel.

## Build from source

```bash
make install
```

Cleans, builds, codesigns, installs to `/Applications`, and launches. Other targets:

```bash
make run
```

```bash
make clean
```

```bash
make test
```

Runs the tests in `Tests/` from the terminal. They open no window and use no network.
`make dist` and `make release` run them first.

```bash
make readme-screenshot
```

Opens the panel without a click and replaces `Resources/Screenshot.png` with a capture of
the real panel window. The terminal that runs it needs Screen Recording permission.

## Release

Build a zip without touching git or the remote:

```bash
make dist VERSION=x.y.z
```

Cut a full release -- bumps `Info.plist`, commits, tags `vx.y.z`, pushes, and
publishes a GitHub release with the zip attached:

```bash
make release VERSION=x.y.z
```

Requires the [GitHub CLI](https://cli.github.com) (`brew install gh`, then
`gh auth login`). The working tree must be clean. Tags are `v` plus the version
(`v1.0.0`, or `v1.0.0.1` for a small fix); the release title carries the app name.
The `check-version` and `release` targets live in `imperator.mk`, the release part
every Imperator app shares; the Makefile keeps the build, `dist` and the release notes.

### Deployment target

`MIN_MACOS` in the Makefile sets the oldest macOS the app runs on. It is separate
from the SDK the app is built against, which the `PLATFORM_VERSION` linker flags
stamp from whatever Xcode is installed. AppKit reads that SDK stamp to decide
which generation of controls to draw, so the stamp follows each Xcode upgrade
while the minimum stays at macOS 27.3.

Check both after a build:

```bash
otool -l "build/Imperator AirDrop.app/Contents/MacOS/ImperatorAirdrop" | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"
```

## Layout

| Path | Role |
|------|------|
| `Sources/ImperatorAirdropApp.swift` | SwiftUI entry point |
| `Sources/AppDelegate.swift` | Status bar, menu bar panel, About panel |
| `Sources/MenuBarPanel.swift` | The menu bar panel the app draws itself |
| `Sources/DragStatusView.swift` | Drag-and-drop and click handling |
| `Sources/AirDrop.swift` | Opens AirDrop, sends files, and says why when it cannot |
| `Sources/UpdateChecker.swift` | The daily update check and its notification |
| `Tests/` | What `make test` runs |
| `Resources/` | Icons, the README screenshot and `Info.plist` |
| `Makefile` | Build, install, `dist`, the README screenshot and the release notes |
| `imperator.mk` | The release part shared by every Imperator app, copied from the brandbook |

Hybrid SwiftUI + AppKit: SwiftUI owns the app lifecycle and the panel's content,
AppKit owns everything else.

The menu bar panel is an `NSPanel` the app draws rather than an `NSPopover`, so it
matches what macOS 27 draws for its own menu bar panels: a plain rounded rectangle
with a 16.75 pt continuous corner, no arrow and no open or close animation. Like
those panels, it closes when another app comes to the front.

## License

[MIT](LICENSE) &copy; Goran Imperator
