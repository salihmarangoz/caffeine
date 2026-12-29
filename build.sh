#!/bin/bash
# Builds Caffeine.app into build/, runs the tests, or installs the build.
#
#   ./build.sh            # build/Caffeine.app (Apple silicon only)
#   ./build.sh test       # the condition logic tests
#   ./build.sh install    # build, then replace /Applications/Caffeine.app and start it
#
# The app is signed ad hoc unless CAFFEINE_SIGN_IDENTITY names a signing identity.
# A stable identity keeps macOS's permissions for the app across rebuilds. If the
# identity lives in a keychain of its own, CAFFEINE_SIGN_KEYCHAIN=path and
# CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE=file unlock it first.
set -euo pipefail
cd "$(dirname "$0")"

run_tests() {
	local out
	out=$(mktemp -d)
	clang -fno-objc-arc -Wall -Werror -framework Foundation PowerConditions.m tests/test_conditions.m -o "$out/test_conditions"
	"$out/test_conditions"
	# The real AppDelegate: a timed activation ends in Disabled. It holds a sleep assertion for a few seconds.
	clang -fno-objc-arc -w -framework Cocoa -framework IOKit -framework WebKit -framework ServiceManagement \
		-framework ApplicationServices -framework CoreAudio AppDelegate.m PowerConditions.m LCMenuIconView.m ISToggleSwitch.m \
		tests/test_timed.m -o "$out/test_timed"
	"$out/test_timed"
	defaults delete test_timed 2>/dev/null || true
	clang -fno-objc-arc -w -framework Cocoa -framework IOKit -framework WebKit -framework ServiceManagement \
		-framework ApplicationServices -framework CoreAudio AppDelegate.m PowerConditions.m LCMenuIconView.m ISToggleSwitch.m \
		tests/test_display.m -o "$out/test_display"
	"$out/test_display"
	defaults delete test_display 2>/dev/null || true
	clang -fno-objc-arc -w -framework Cocoa -framework IOKit -framework WebKit -framework ServiceManagement \
		-framework ApplicationServices -framework CoreAudio AppDelegate.m PowerConditions.m LCMenuIconView.m ISToggleSwitch.m \
		tests/test_mute.m -o "$out/test_mute"
	"$out/test_mute"
	defaults delete test_mute 2>/dev/null || true
	rm -rf "$out"
}

build() {
	run_tests >/dev/null
	local derived
	derived=$(mktemp -d)
	xcodebuild -project Caffeine.xcodeproj -scheme Caffeine -configuration Release \
		-derivedDataPath "$derived" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
		ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
		build >"$derived/build.log" 2>&1 || { tail -30 "$derived/build.log"; exit 1; }
	rm -rf build/Caffeine.app
	mkdir -p build
	ditto "$derived/Build/Products/Release/Caffeine.app" build/Caffeine.app
	rm -rf "$derived"

	local identity=${CAFFEINE_SIGN_IDENTITY:--}
	local sign=(codesign --force --timestamp=none --options runtime --entitlements Caffeine.entitlements --sign "$identity")
	if [[ -n ${CAFFEINE_SIGN_KEYCHAIN:-} ]]; then
		if [[ -n ${CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE:-} ]]; then
			# Through security's command mode on stdin: a -p argument would show in ps.
			local password
			password=$(cat "$CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE")
			if [[ $password == *[\"\\]* ]]; then
				echo "The keychain password can't contain \" or \\ (security -i would misread it)." >&2
				exit 1
			fi
			printf 'unlock-keychain -p "%s" "%s"\n' "$password" "$CAFFEINE_SIGN_KEYCHAIN" | security -i >/dev/null
			unset password
		fi
		sign+=(--keychain "$CAFFEINE_SIGN_KEYCHAIN")
	fi
	"${sign[@]}" build/Caffeine.app
	codesign --verify --strict --deep build/Caffeine.app
	echo "Built build/Caffeine.app, signed with: $([[ $identity == - ]] && echo "ad hoc" || echo "$identity")"
}

install_app() {
	build
	# SIGTERM, not an Apple Event: no Automation prompt. The new copy turns lid sleep back on at launch.
	pkill -x Caffeine 2>/dev/null || true
	sleep 1
	rm -rf /Applications/Caffeine.app
	ditto build/Caffeine.app /Applications/Caffeine.app
	open /Applications/Caffeine.app
	echo "Installed /Applications/Caffeine.app"
}

case ${1:-build} in
	build) build ;;
	test) run_tests ;;
	install) install_app ;;
	*) echo "Usage: $0 [build|test|install]" >&2; exit 2 ;;
esac
