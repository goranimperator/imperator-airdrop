APP_NAME = Imperator AirDrop
BUNDLE = build/$(APP_NAME).app
BINARY = $(BUNDLE)/Contents/MacOS/ImperatorAirdrop
SOURCES = $(wildcard Sources/*.swift)
# Without an explicit -target, swiftc stamps the build machine's OS as the
# minimum, so the binary refuses to launch on anything older. Keep this in sync
# with LSMinimumSystemVersion in Info.plist. Every Imperator app requires macOS
# 27.3 (brandbook, Toolchain and SDK).
MIN_MACOS = 27.3
TARGET = $(shell uname -m)-apple-macos$(MIN_MACOS)

# AppKit picks which generation of controls to draw from the sdk field in
# LC_BUILD_VERSION, not from the macOS it is running on. -target sets both minos
# and sdk to MIN_MACOS, so the stamp would stop following Xcode upgrades. These
# linker flags stamp the installed SDK separately from the minimum.
SDK_VERSION = $(shell xcrun --sdk macosx --show-sdk-version)
PLATFORM_VERSION = -Xlinker -platform_version -Xlinker macos \
	-Xlinker $(MIN_MACOS) -Xlinker $(SDK_VERSION)

# Swift 6 language mode with what Xcode 27 gives a new app: the main actor as the
# default isolation, the two upcoming features behind approachable concurrency,
# and imports that each file names itself (brandbook, Concurrency settings for
# app targets). Code that runs off the main thread says so with `nonisolated`.
# -O and -wmo optimise the build. swiftc does neither unless it is asked to.
SWIFT_FLAGS = -O -wmo -swift-version 6 -default-isolation MainActor \
	-enable-upcoming-feature NonisolatedNonsendingByDefault \
	-enable-upcoming-feature InferIsolatedConformances \
	-enable-upcoming-feature MemberImportVisibility
DIST = dist
ZIP = $(DIST)/Imperator-AirDrop-$(VERSION).zip
# The GitHub release notes. check-version, release and the build numbers come
# from imperator.mk, the release part shared by every Imperator app (brandbook).
RELEASE_NOTES = Menu bar AirDrop utility for macOS. The icon now takes files that an app writes only when you drop them, and the share sheet opens when all of them have arrived. If a file has been moved or deleted, the alert now says so. An update that the app has found now stays in the panel after a failed check and after a relaunch. The app checks GitHub once a day for a newer release and shows it in the panel. Updating is still by hand. Requires macOS 27.3 or later, Apple silicon. Ad-hoc signed with no Apple Developer ID, so Gatekeeper blocks the first launch. After moving the app to /Applications, clear the quarantine flag, and again after every update: \`xattr -dr com.apple.quarantine \"/Applications/$(APP_NAME).app\"\`.

.PHONY: all clean run install test dist readme-screenshot

# The bundle path has a space in it, and make splits a target on spaces: used as
# a target, $(BUNDLE) was two targets and every build compiled and signed twice.
# A stamp file without a space stands in for the bundle.
STAMP = build/.built

all: $(STAMP)

$(STAMP): $(SOURCES) Makefile Resources/Info.plist Resources/AppIcon.icns Resources/AirDropIcon.png Resources/AirDropIcon@2x.png
	@mkdir -p "$(BUNDLE)/Contents/MacOS"
	@mkdir -p "$(BUNDLE)/Contents/Resources"
	swiftc $(SOURCES) $(SWIFT_FLAGS) -target $(TARGET) $(PLATFORM_VERSION) -o "$(BINARY)" -framework Cocoa -framework SwiftUI -framework ServiceManagement
	cp Resources/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(BUNDLE)/Contents/Resources/AppIcon.icns"
	cp Resources/AirDropIcon.png "$(BUNDLE)/Contents/Resources/AirDropIcon.png"
	cp Resources/AirDropIcon@2x.png "$(BUNDLE)/Contents/Resources/AirDropIcon@2x.png"
	codesign --sign - --force --deep "$(BUNDLE)"
	@touch $(STAMP)
	@echo "Built: $(BUNDLE)"

install: clean all
	@killall ImperatorAirdrop 2>/dev/null || true
	@sleep 0.5
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(BUNDLE)" "/Applications/$(APP_NAME).app"
	@echo "Installed: /Applications/$(APP_NAME).app"
	open "/Applications/$(APP_NAME).app"

# The app's own sources, all but the entry point, compiled together with Tests/ and
# run from the terminal. Opens no window and uses no network. macOS prints a sandbox
# line for every file a test reads back from its own pasteboard; it means nothing here.
test:
	@mkdir -p build
	swiftc $(filter-out Sources/ImperatorAirdropApp.swift,$(SOURCES)) $(wildcard Tests/*.swift) $(SWIFT_FLAGS) -target $(TARGET) -o build/airdrop-tests
	@bash -o pipefail -c 'build/airdrop-tests 2>&1 | grep -v sandbox_extension_consume'

clean:
	rm -rf build

run: clean all
	open "$(BUNDLE)"

# Replace the README screenshot with the real panel, captured from its own window
# (material and corners included, not a render). The terminal that runs it needs
# Screen Recording, because screencapture -l does the capture.
readme-screenshot: all
	@"$(BINARY)" --readme-screenshot > build/readme-shot.log & \
	pid=$$!; \
	for i in 1 2 3 4 5 6 7 8 9 10; do sleep 0.5; grep -q panel-window build/readme-shot.log && break; done; \
	win=$$(sed -n 's/^panel-window //p' build/readme-shot.log); \
	if [ -z "$$win" ]; then kill $$pid; echo "no panel window reported"; exit 1; fi; \
	screencapture -x -o -l $$win Resources/Screenshot.png; \
	kill $$pid; \
	echo "Saved: Resources/Screenshot.png (window $$win)"

# Build a distributable zip. Safe -- touches nothing in git, nothing on the remote.
dist: check-version test clean all
	@mkdir -p $(DIST)
	rm -f "$(ZIP)"
	ditto -c -k --sequesterRsrc --keepParent "$(BUNDLE)" "$(ZIP)"
	@echo "Packaged: $(ZIP)"

include imperator.mk
