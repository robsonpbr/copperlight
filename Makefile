# Signing is ad-hoc (works anywhere, but macOS forgets its permissions on every rebuild) unless TEAM is set:
# then it's your "Apple Development" certificate, which keeps them. Set it once in Local.mk (gitignored):
#   TEAM = ABCDE12345
# or per invocation: make build TEAM=ABCDE12345
-include Local.mk
TEAM ?=
SIGN_IDENTITY ?= $(if $(TEAM),Apple Development,-)
CONFIG ?= Debug
# Builds are for this Mac's chip; make release builds for Apple silicon and Intel.
DESTINATION ?= platform=macOS,arch=$(shell uname -m)
ACTIVE_ARCH_ONLY ?= YES

APP = build/Build/Products/$(CONFIG)/Copperlight.app
XCODEBUILD = xcodebuild -quiet -project Copperlight.xcodeproj -scheme Copperlight -configuration $(CONFIG) -derivedDataPath build \
	-destination "$(DESTINATION)" ONLY_ACTIVE_ARCH=$(ACTIVE_ARCH_ONLY) \
	CODE_SIGN_IDENTITY="$(SIGN_IDENTITY)" $(if $(TEAM),DEVELOPMENT_TEAM=$(TEAM))

# The Developer ID Application certificate releases are signed with (DEVELOPMENT.md, "Releasing"),
# and the notarytool keychain profile used to notarize them. Set RELEASE_IDENTITY=- for an ad-hoc CI build.
RELEASE_IDENTITY ?= Developer ID Application: WISE ACCORD - LDA (FB85N46R6B)
NOTARY_PROFILE ?= copperlight-notary
# Always these names: copperlight.app links to releases/latest/download/. The version lives in the tag.
ZIP = build/Copperlight.zip
DMG = build/Copperlight.dmg

.PHONY: project build run install release dmg test clean strings language translations

# XcodeGen lists source files explicitly, so regenerate every time to pick up added/removed files.
project:
	xcodegen generate --quiet

build: project
	$(XCODEBUILD) build

run: build
	@pkill -x Copperlight && while pgrep -qx Copperlight; do sleep 0.1; done || true
	open $(APP)

# The copy to keep: ~/Applications/Copperlight.app, which "Launch at Login" should point at
# (build/ goes away with make clean). Turn Launch at Login on from this copy's menu.
# It's the optimized Release build; make run and make test stay Debug.
install: CONFIG = Release
install: build
	@pkill -x Copperlight && while pgrep -qx Copperlight; do sleep 0.1; done || true
	rm -rf ~/Applications/Copperlight.app
	mkdir -p ~/Applications
	cp -R $(APP) ~/Applications/
	open ~/Applications/Copperlight.app

# The zip for GitHub Releases: built universal (Apple silicon + Intel), signed with Developer ID and Hardened Runtime,
# notarized with notarytool, stapled, verified, and re-zipped so the stapled ticket ships in Copperlight.zip.
# When RELEASE_IDENTITY is "-" (PR builds in CI), signs ad-hoc and skips notarization.
release: CONFIG = Release
release: TEAM =
release: SIGN_IDENTITY = -
release: DESTINATION = generic/platform=macOS
release: ACTIVE_ARCH_ONLY = NO
release: build
ifeq ($(RELEASE_IDENTITY),-)
	codesign --force --sign - --entitlements Copperlight.entitlements $(APP)
else
	codesign --force --sign "$(RELEASE_IDENTITY)" --options runtime --timestamp --entitlements Copperlight.entitlements $(APP)
endif
	codesign --verify --strict --deep $(APP)
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
ifneq ($(RELEASE_IDENTITY),-)
ifneq ($(NOTARY_PROFILE),)
	xcrun notarytool submit $(ZIP) --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple $(APP)
	xcrun stapler validate $(APP)
	spctl -a -vv $(APP)
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
endif
endif
	@shasum -a 256 $(ZIP)

# Drag-to-Applications DMG built from the signed Release app, then signed, notarized, stapled and verified.
dmg: CONFIG = Release
dmg:
	xcrun swift Tools/DMG.swift $(APP) $(DMG)
ifneq ($(RELEASE_IDENTITY),-)
	codesign --force --sign "$(RELEASE_IDENTITY)" --timestamp $(DMG)
	codesign --verify --strict $(DMG)
ifneq ($(NOTARY_PROFILE),)
	xcrun notarytool submit $(DMG) --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple $(DMG)
	xcrun stapler validate $(DMG)
	spctl -a -t open --context context:primary-signature -vv $(DMG)
endif
endif
	@shasum -a 256 $(DMG)

# In English, whatever this Mac's language: the tests check English text.
test: project
	$(XCODEBUILD) test -testLanguage en

# The English list of every piece of text (Resources/en.lproj/Localizable.strings), from the compiler: a build of its
# own, so text from deleted files doesn't linger. CI fails when the committed list is out of date.
strings: project
	rm -rf build/strings
	xcodebuild -quiet -project Copperlight.xcodeproj -scheme Copperlight -configuration Debug -derivedDataPath build/strings \
		-destination "$(DESTINATION)" ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY="-" SWIFT_EMIT_LOC_STRINGS=YES build
	xcrun swift Tools/Strings.swift english build/strings Resources/en.lproj/Localizable.strings

# A new language's folder, ready to translate: make language CODE=pt-BR
language:
	xcrun swift Tools/Strings.swift new $(CODE)

# How much of each language is translated, and what's missing or no longer in English.
translations:
	xcrun swift Tools/Strings.swift report

clean:
	rm -rf build Copperlight.xcodeproj
