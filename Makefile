.DEFAULT_GOAL := app
bundle := dist/AxisZero\ OS.app
app = $(bundle)/Contents

.PHONY: app first-use check preview signed-image check-identity notarize
first-use: bundle := dist/AxisZero\ First\ Use.app
first-use: flags := --scratch-path .build/first-use -Xswiftc -DFIRST_USE
first-use: check
app first-use:
	swift build -c release --arch arm64 $(flags)
	mkdir -p $(app)/MacOS $(app)/Resources
	cp "$$(swift build -c release --arch arm64 $(flags) --show-bin-path)/AxisZero" $(app)/MacOS/AxisZero.new
	mv -f $(app)/MacOS/AxisZero.new $(app)/MacOS/AxisZero
	cp Info.plist $(app)/Info.plist
	cp LICENSE Resources/AxisZero.icns "Examples/Focus Blocks.json" $(app)/Resources/
	@if [ "$@" = first-use ]; then \
		set -e; \
		plutil -replace CFBundleIdentifier -string com.dukeonai.AxisZero.FirstUse $(app)/Info.plist; \
		for k in CFBundleName CFBundleDisplayName; do plutil -replace "$$k" -string 'AxisZero First Use' $(app)/Info.plist; done; \
		for k in NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription NSCalendarsFullAccessUsageDescription; do plutil -remove "$$k" $(app)/Info.plist; done; \
		codesign --force --sign - --timestamp=none --entitlements Resources/FirstUse.entitlements $(bundle); \
		codesign -d --entitlements - --xml $(bundle) > .build/first-use-grants.plist; \
		plutil -convert xml1 .build/first-use-grants.plist; \
		plutil -convert xml1 -o .build/first-use-expected.plist Resources/FirstUse.entitlements; \
		cmp .build/first-use-expected.plist .build/first-use-grants.plist; \
	else \
		codesign --force --sign - --timestamp=none $(bundle); \
	fi
	codesign --verify --strict $(bundle)
	cmp "Examples/Focus Blocks.json" $(app)/Resources/Focus\ Blocks.json

check:
	mkdir -p .build
	swiftc -swift-version 6 Sources/Core/*.swift Sources/ChatGPTPlan.swift Sources/RoutineAlerts.swift Tests/*.swift -o .build/check
	.build/check

# Require an exact Developer ID Application certificate fingerprint. Never fall back to ad hoc.
check-identity:
	@security find-identity -v -p codesigning | awk '/"Developer ID Application: / && $$2 == ENVIRON["DEVELOPER_ID"] { found=1 } END { exit !found }' || \
		{ echo "Set DEVELOPER_ID to a valid Developer ID Application fingerprint." >&2; exit 1; }

signed-image: check-identity
preview signed-image: check app
preview signed-image:
	@set -eu; stage=$$(mktemp -d dist/preview.XXXXXXXX); \
	trap 'rm -rf "$$stage"' EXIT; \
	name="AxisZero OS Preview"; identity=-; timestamp=--timestamp=none; \
	if [ "$@" = signed-image ]; then name="AxisZero OS Candidate"; identity="$$DEVELOPER_ID"; timestamp=--timestamp; fi; \
	mkdir "$$stage/image"; \
	bundle="$$stage/image/AxisZero OS.app"; \
	mkdir -p "$$bundle/Contents/MacOS" "$$bundle/Contents/Resources"; \
	cp $(app)/MacOS/AxisZero "$$bundle/Contents/MacOS/"; \
	cp Info.plist "$$bundle/Contents/"; \
	cp LICENSE Resources/AxisZero.icns "Examples/Focus Blocks.json" "$$bundle/Contents/Resources/"; \
	codesign --force --sign "$$identity" "$$timestamp" --options runtime --entitlements Resources/AxisZero.entitlements "$$bundle"; \
	codesign --verify --strict "$$bundle"; \
	codesign -d --entitlements - --xml "$$bundle" > "$$stage/grants.plist"; \
	plutil -convert xml1 -o "$$stage/expected.plist" Resources/AxisZero.entitlements; \
	plutil -convert xml1 "$$stage/grants.plist"; \
	cmp "$$stage/expected.plist" "$$stage/grants.plist"; \
	cmp "Examples/Focus Blocks.json" "$$bundle/Contents/Resources/Focus Blocks.json"; \
	ln -s /Applications "$$stage/image/Applications"; \
	cp "Resources/Drag to Applications.txt" "$$stage/image/"; \
	hdiutil create -quiet -fs HFS+ -volname "$${name% Candidate}" -srcfolder "$$stage/image" -format UDZO "$$stage/preview.dmg"; \
	if [ "$@" = signed-image ]; then \
		codesign --sign "$$identity" --timestamp "$$stage/preview.dmg"; \
		codesign --verify --strict "$$stage/preview.dmg"; \
	fi; \
	hdiutil verify -quiet "$$stage/preview.dmg"; \
	mv -f "$$stage/preview.dmg" "dist/$$name.dmg"

# The only target that sends an image to Apple. Use an existing Keychain profile.
notarize:
	@test -n "$$NOTARY_PROFILE" || { echo "Set NOTARY_PROFILE to a notarytool Keychain profile." >&2; exit 1; }
	@test -z "$$(git status --porcelain)" && git rev-parse --verify HEAD || { echo "Use a clean checkout." >&2; exit 1; }
	$(MAKE) signed-image
	@set -eu; image="dist/AxisZero OS Candidate.dmg"; \
	xcrun notarytool submit "$$image" --keychain-profile "$$NOTARY_PROFILE" --wait --output-format plist > dist/notary.plist; \
	plutil -p dist/notary.plist; \
	test "$$(plutil -extract status raw -o - dist/notary.plist)" = Accepted; \
	xcrun stapler staple "$$image"
	$(MAKE) verify-install IMAGE="dist/AxisZero OS Candidate.dmg" DISTRIBUTION=1
	mv "dist/AxisZero OS Candidate.dmg" "dist/AxisZero OS.dmg"
	cd dist && shasum -a 256 "AxisZero OS.dmg" > "AxisZero OS.dmg.sha256" && shasum -a 256 -c "AxisZero OS.dmg.sha256"

.PHONY: verify-install
IMAGE = dist/AxisZero OS Preview.dmg
# Assess both shipped items before stapling only the disposable copy for standalone preflight.
verify-install:
	@set -eu; if [ "$(DISTRIBUTION)" = 1 ]; then \
		xcrun stapler validate "$(IMAGE)"; \
		codesign --verify --strict "$(IMAGE)"; \
		hdiutil verify -quiet "$(IMAGE)"; \
		spctl --assess --type open --context context:primary-signature "$(IMAGE)"; \
	fi; \
	stage=$$(mktemp -d); mount="$$stage/disk"; mkdir "$$mount"; \
	trap 'hdiutil detach -quiet "$$mount" || exit 1; rm -rf "$$stage"' EXIT; \
	hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$$mount" "$(IMAGE)" -quiet; \
	test "$$(readlink "$$mount/Applications")" = /Applications; \
	cmp "Resources/Drag to Applications.txt" "$$mount/Drag to Applications.txt"; \
	if [ "$(DISTRIBUTION)" = 1 ]; then \
		test "$$(diskutil info -plist "$$mount" | plutil -extract VolumeName raw -o - -)" = "AxisZero OS"; \
	fi; \
	bundle="$$stage/AxisZero OS.app"; \
	ditto "$$mount/AxisZero OS.app" "$$bundle"; \
	codesign --verify --strict "$$bundle"; \
	cmp Info.plist "$$bundle/Contents/Info.plist"; \
	for f in LICENSE Resources/AxisZero.icns "Examples/Focus Blocks.json"; do cmp "$$f" "$$bundle/Contents/Resources/$${f##*/}"; done; \
	if [ "$(DISTRIBUTION)" = 1 ]; then \
		spctl --assess --type execute "$$bundle"; \
		xcrun stapler staple "$$bundle"; \
		syspolicy_check distribution "$$bundle"; \
	fi; \
	echo "Verified disk image and copied application."
