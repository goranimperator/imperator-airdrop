# imperator.mk: the release part that is the same in every Imperator app.
# Generated from the brandbook (brandbook version stamped in CLAUDE.md). Do not edit in an app:
# change the brandbook template and run the brandbook sync instead; the check compares this file.
#
# The app's Makefile defines, before the include:
#   APP_NAME   display name, for example "Imperator AirDrop"
#   ZIP        path of the distributable zip, for example dist/Imperator-AirDrop-$(VERSION).zip
#   dist       a target that builds and packages the zip (the app's own build)
# and may define:
#   PLIST          path of Info.plist (default Resources/Info.plist)
#   RELEASE_NOTES  the GitHub release notes text

PLIST ?= Resources/Info.plist
BUILD_NUMBER ?= $(shell git rev-list --count HEAD)
# `release` commits before it tags, but every variable here expands first, so the tagged build needs
# the count plus that commit. Without the +1 the shipped bundle claims to be one build older than it is.
# `dist` commits nothing, so the plain count is correct there.
RELEASE_BUILD_NUMBER ?= $(shell echo $$(( $(shell git rev-list --count HEAD) + 1 )))

.PHONY: check-version release

check-version:
	@test -n "$(VERSION)" || { echo "Usage: make $(MAKECMDGOALS) VERSION=1.0.0"; exit 1; }

# Bump version, commit, tag, push, publish the GitHub release with the zip attached.
release: check-version
	@git diff --quiet && git diff --cached --quiet || { echo "Working tree dirty -- commit first."; exit 1; }
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(PLIST)
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(RELEASE_BUILD_NUMBER)" $(PLIST)
	$(MAKE) dist VERSION=$(VERSION) BUILD_NUMBER=$(RELEASE_BUILD_NUMBER)
	git add $(PLIST)
	git commit -m "Release v$(VERSION)"
	git tag -a v$(VERSION) -m "$(APP_NAME) $(VERSION)"
	git push origin HEAD
	git push origin v$(VERSION)
	gh release create v$(VERSION) \
		--title "$(APP_NAME) $(VERSION)" \
		--notes "$(RELEASE_NOTES)" \
		"$(ZIP)#$(APP_NAME) $(VERSION) (macOS)"
	@echo "Released v$(VERSION)"
