# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

```bash
make install                  # Clean build, kill old process, install to /Applications, launch
make run                      # Clean build, launch from build/
make clean                    # Remove build/
make test                     # Compile Tests/ with the app's sources and run them; dist runs it first
make readme-screenshot        # Open the panel via --readme-screenshot, capture it to Resources/Screenshot.png
make dist VERSION=1.0.0       # Build + zip to dist/ -- no git or remote writes
make release VERSION=1.0.0    # Bump Info.plist, commit, tag, push, publish GitHub release
```

`check-version` and `release` come from `imperator.mk`, the release part every Imperator app shares. It is copied from the brandbook (`docs/drafts/templates/imperator.mk` in `imperator-apps-brandbook`); change it there, not here. Versions may carry a fourth component for a small fix (`1.1.3.1`); `UpdateChecker.isNewer` compares every component.

Always use `make install` after code changes -- it handles killing the old process, cleaning, rebuilding, codesigning, and launching in one step.

`make release` requires `gh` (GitHub CLI) and a clean working tree. Tags are `v` plus the version (`v1.0.0`, or `v1.0.0.1` for a small fix); the app name lives in the release title, not the tag. `CFBundleVersion` is set from the git commit count.

### Before every release

Re-read the whole README and correct anything it now gets wrong. This is a hard
requirement, not a nicety -- v1.0.0 shipped claiming "Requires macOS 13 or later"
while the binary refused to launch below macOS 26.

Verify each claim against the artifact, not against intent:

- Minimum macOS: `vtool -show-build-version` on the built binary must match
  `LSMinimumSystemVersion` and the README. `MIN_MACOS` in the Makefile is what
  actually controls it -- without `-target`, swiftc stamps the build machine's OS.
- Install steps against the real asset name, version numbers, and links.
- Signing and notarization status, and what was genuinely tested versus assumed.

After publishing, download the asset back with `gh release download` and inspect
that copy. A passing local build is not evidence about what users receive.

## Toolchain and SDK

AppKit picks which generation of a control to draw from the `sdk` field in the
binary's `LC_BUILD_VERSION`, not from the macOS it runs on. `-target` alone sets
both `minos` and `sdk` to `MIN_MACOS`, so the stamp would stop following Xcode
upgrades.

The Makefile therefore keeps two values apart:

- `MIN_MACOS = 27.3`: the oldest macOS the app runs on, via `-target`. Matches
  `LSMinimumSystemVersion`. Every Imperator app requires macOS 27.3 (Goran,
  2026-12-19).
- `PLATFORM_VERSION`: `-Xlinker -platform_version` flags that stamp the
  installed SDK separately from the minimum, so the stamp follows each Xcode
  upgrade.

Verify after any build, both numbers:

```bash
otool -l "build/Imperator AirDrop.app/Contents/MacOS/ImperatorAirdrop" | awk '/LC_BUILD_VERSION/,/^$/' | grep -E "minos|sdk"
```

Expect `minos 27.3` and the installed SDK, `sdk 27.3` on Xcode 27.3. Once Xcode
moves on, an `sdk` still equal to `minos` means the linker flags did not take and
every control in the app is the old generation.

`SWIFT_FLAGS` in the Makefile optimises with `-O -wmo`, since `swiftc` does neither
unless it is asked to, and builds in Swift 6 language mode with what Xcode 27
gives a new app: `-default-isolation MainActor` plus the upcoming features
`NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and
`MemberImportVisibility` (brandbook, Concurrency settings for app targets). All
code is main actor code unless it says otherwise, and Swift 6 checks that at run
time: a closure AppKit calls off the main thread traps if the compiler took it for
main actor code, often with no warning at build time. Code that runs off the main
thread is marked `nonisolated`, as `LaunchAtLogin.readStatus` is for the login items
service. Each file imports every module whose members it uses.

Measured on macOS 27: a SwiftUI `Toggle` in `.switch` style reports a fitting
size of 54x24pt, and `controlSize` no longer changes it. That is the view's
fitting size, not what macOS draws: the system switch in System Settings is
36x16pt. Both are 2.25:1, so `scaleEffect(0.55)` keeps the system's proportions
and lands at 30x13pt, deliberately smaller than the system control. Do not
rescale to match System Settings pixel for pixel. `scaleEffect` keeps the full
54pt layout width, so the switch is scaled from the side that faces its neighbour:
`.trailing` at the end of a row, `.leading` with 8pt spacing beside the Open at
Login label, so that gap is 8pt as drawn (brandbook 7.2; it drew 19pt from the
centre). The header glyph fills its 16pt image, so it needs no pull-out (9.1).

## Menu bar panel

The menu bar surface is `MenuBarPanel`, an `NSPanel` the app draws itself, not an
`NSPopover`. The measurements and the reasoning live in brandbook section 6.1
(`BRANDBOOK.md` in `imperator-apps-brandbook`); `Sources/MenuBarPanel.swift` only
points there. Do not restate them from memory, read them there.

The short version, all of it measured rather than assumed:

- `MenuBarPanel.cornerRadius = 16.75` with `cornerCurve = .continuous` is the
  corner macOS 27.3 draws on its own menu bar panels: Control Centre's Sound panel,
  read on its alpha silhouette on 2026-12-19, matches it within 0.24px rms, and no
  circular radius comes within 0.7px. The panel's own capture reads exactly the
  radius it is given; there is no offset for the effect view. (Until then it was
  18.25 circular, fitted on macOS 27.0's Wi-Fi panel.)
- `NSPopover` is not an option: it draws 26.25pt from a binary stamped `sdk 27.0`
  and 9.5pt from one stamped `sdk 14.0`, and exposes no radius to set.
- No arrow and no open or close animation. macOS 27's own menu bar panels have
  neither.

`MenuBarPanel` owns its own outside-click monitor, its Escape monitor, the observer
that closes it when the app resigns active (Cmd-Tab, another app in front), and the
exception that leaves the status item's own click to the button. The app installs
none of those itself.

`hidesOnDeactivate` is false (brandbook 6.1): a panel AppKit only hid kept its
monitors, and every click in every other app woke this one until the next click on
the status item. The resign observer closes the panel instead, except while the mouse
button is down on the status item: macOS 27 resigns the app before the item's action
arrives, and closing there let that action open the panel again.

The SwiftUI content paints brandbook 6.1's `.black.opacity(0.15)` over the panel's
`.popover` material. That tint was correctly absent while the app used an
`NSPopover`, which paints its own chrome, and belongs back now that the panel puts
down bare material and nothing else.

Verify the corner on the real window, never on a render:

```bash
screencapture -x -o -l <window id> /tmp/panel.png
```

Compare its corner with a system menu bar panel captured the same way, row by row
on the alpha = 0.5 edge (brandbook 6.1): it should match within about 0.25px rms.

## Architecture

macOS menu bar utility app. Hybrid SwiftUI + AppKit:

- **SwiftUI** -- app lifecycle (`@main` entry point with `@NSApplicationDelegateAdaptor`), and the content of the menu bar panel and the About panel, hosted in AppKit windows
- **AppKit** -- everything else (status bar, drag-and-drop, windows)

Six source files in `Sources/`:

| File | Role |
|------|------|
| `ImperatorAirdropApp.swift` | SwiftUI entry point, delegates to AppDelegate |
| `AppDelegate.swift` | Status bar setup, menu bar panel, About panel, dark mode/accent color |
| `MenuBarPanel.swift` | The menu bar surface: an NSPanel the app draws, with its own dismissal monitors |
| `DragStatusView.swift` | NSView subclass overlaid on status bar button -- handles click detection, drag-and-drop and promised files |
| `AirDrop.swift` | Opens the AirDrop window, sends files, and shows the alerts for when it cannot |
| `UpdateChecker.swift` | Daily check of GitHub's latest release, the update row's state, one notification per version |

Key pattern: `DropTargetView` is added as a transparent subview on `NSStatusBarButton` because status bar buttons don't natively support drag-and-drop. This subview intercepts all mouse and drag events.

## Click Handling

Click detection is manual (no `statusItem.menu` set, because that blocks double-click detection). `DropTargetView` calls back into `AppDelegate` via `onTogglePopover` / `onClosePopover`:

- **Single click** -- 0.5s timer, then toggles the `MenuBarPanel`
- **Double click** -- second click within 0.5s of the first cancels the timer and opens Finder AirDrop
- **Right click** -- toggles the panel immediately, and drops a left click that is still waiting out its window, which would toggle the panel straight back shut
- **Accessibility press** (`AXPress`, what VoiceOver sends) -- goes to the button itself, never to the overlay, so `setupStatusItem()` gives the button a name and `togglePopover` as its action. Mouse clicks stop at the overlay and do not reach that action

The panel hosts `PopoverContentView` (SwiftUI) in an `NSHostingView`. Dismissal is
the panel's own: `MenuBarPanel` installs the outside-click and Escape monitors,
closes when the app resigns active, and leaves a click on the status item to the
button's action, so the toggle does not race its own dismissal.

Double click is detected by comparing `event.timestamp` of consecutive clicks
against the app's own 0.5s window, never from `event.clickCount`. On macOS 27 the
status item receives both clicks of a double click with a `clickCount` of 1, so a
`clickCount == 2` check never matches and double click silently turns into two
single clicks. The window is deliberately not `NSEvent.doubleClickInterval`: that
is a user setting (1.8s on the author's machine) and a single click has to wait
out the whole window before the panel may open. The pending timer is also
invalidated before a new one is scheduled, or two clicks too slow to pair up
schedule two timers and toggle the panel open and straight back shut.

## Tests

`make test` compiles `Tests/` together with the app's own sources, all but the entry
point, into one command line program and runs it. There is no Xcode project and no
test framework: `expect` in `Tests/main.swift` compares and counts. The tests cover
the double-click window, the hover timer, the drop, the text about missing files, and
the update checker against a stand-in for GitHub.

- The clicks and drags run in real time, side by side, because the half second and
  the one second are what they test.
- AppKit hands over promised files only inside a real drop and throws at any other
  time. The tests stop at the answer to the drag, so check a change in
  `DropTargetView.receive(_:with:)` with a real drag.
- A scripted drag needs about eight mouse events over the icon, as a hand gives. After
  fewer, macOS may tell the status item about the drag only on release, or never, and
  then the one second does not start or the drop does not reach the app. Files and
  promised files behave alike, and so did v1.2.0.1.
- macOS leaves an empty `airdrop-tests.plist` in `~/Library/Preferences` after a run.

## Update checker

`UpdateChecker.swift` is the shared Imperator update checker and follows the
brandbook's recipe (`UPDATE-CHECKER.md` in `imperator-apps-brandbook`). Besides the
three per-app constants, two things in `start()` differ. The hourly timer is made with
`scheduledTimer` and a `Task`, which does the same as the recipe's form. And a stored
release is restored one turn later, because this app's accordion does not read `status`
when it appears. Once the accordion takes `initial: true` (brandbook 7.4), restore at
once as the recipe does. The checker is the app's only network traffic, and it is there on
purpose: do not remove it as network code nobody asked for, and do not widen what it
sends.

- One `GET` a day to `api.github.com/repos/goranimperator/imperator-airdrop/releases/latest`,
  with the app's name and version as the User-Agent and nothing else.
- An hourly timer checks once 24 hours have passed since the last *successful*
  check (`lastUpdateCheck`), so a failure retries within the hour.
- A release that was found stays until a successful check says otherwise. It is stored
  (`knownUpdateVersion`, `knownUpdatePage`), so neither a failed check nor a relaunch
  hides it.
- On by default. The **Check for updates** switch under `UPDATES` stores
  `checkForUpdates`; **Check Now** runs even with it off.
- The notification permission is asked only when there is an update to report,
  and `notifiedUpdateVersion` keeps it to one notification per version.
- Links open only for `https://github.com`, because the URL comes from a
  network response. Versions compare numerically per component.
- The repo must stay public: `releases/latest` answers 404 to an
  unauthenticated request for a private repo.
- Overwriting a release (moving its tag) briefly makes `releases/latest` point
  at the previous release or answer 404, and the checker counts that as a
  failed check. Users already on that version number are never told about the
  overwrite, so ship user-facing fixes as a new version.

The update rows sit behind a collapsed `UPDATES` accordion (brandbook 7.4), the
last band of the panel body above the footer divider. It opens itself once per
launch when an update first appears, because that panel row is the only place an
available update shows once notification permission is denied. It opens and
closes without animation, in the same step as the panel resize. The panel's
height follows its content: `AppDelegate.refitPanel()` resizes an open
panel in place, top edge fixed.

Verify end to end against the real release: stamp an older
`CFBundleShortVersionString` into the installed copy, re-sign ad-hoc, delete
`lastUpdateCheck`, `notifiedUpdateVersion`, `knownUpdateVersion` and
`knownUpdatePage`, launch, and expect
`defaults read com.goranimperator.ImperatorAirDrop lastUpdateCheck` to print a
timestamp and the panel to show the published version. `make install` puts the
real build back.

## AirDrop

Uses `NSSharingService(named: .sendViaAirDrop)`. Auto-triggers after 1s hover during drag (reads URLs from drag pasteboard via timer). While a file is held over the icon macOS shows its own green + beside the pointer, because `DropTargetView.dragOperation(for:)` answers `.copy`; the app draws no badge. Once the hover has opened AirDrop the answer turns to `.generic`, which takes the + away.

Promised files (`NSFilePromiseReceiver`) are files the source writes only once they are
dropped. They wait for the drop, because AppKit hands them over at no other time.
`receive(_:with:)` gives each drop a folder of its own in the temporary directory and
sends when every file has arrived. The app never deletes those folders, since AirDrop
may still be sending from them. macOS clears its temporary folder by itself, of files
older than three days (`com.apple.bsd.dirhelper`).

`AirDrop.send` first checks that every file is still there, because AirDrop turns a
missing file down without a reason. The check is `fileExists`: `checkResourceIsReachable`
says yes to a broken link. Finder drags a file by its number on the disk
(`file:///.file/id=...`), so a file deleted during the drag has no name left, and the
alert says "The file" instead. Alerts wait for the next turn of the run loop: `runModal`
inside the drop holds up the app the file came from until someone clicks OK.

## Brand Guidelines

Follows the Imperator Apps BrandBook (`github.com/goranimperator/imperator-apps-brandbook`):

- Brand color: `#A01818` (RGB 160, 24, 24)
- Dark mode forced: `NSApp.appearance = NSAppearance(named: .darkAqua)`
- Accent override: `UserDefaults.standard.set(0, forKey: "AppleAccentColor")`
- Bundle ID: `com.goranimperator.ImperatorAirDrop`
- All UI text in English, and so are release notes, tag messages, and everything else user-facing
- Ad-hoc codesigning required (`codesign --sign - --force --deep`)

## Resources

PNG assets in `Resources/` -- menu bar icon (AirDropIcon), app icon (AppIcon.icns). Menu bar icon uses `isTemplate = true` for system tinting.

## Git

- `origin` -> `git@github.com:goranimperator/imperator-airdrop.git` (public). The
  only remote; the GitLab one was removed when the repo moved.
- Commit messages in English
