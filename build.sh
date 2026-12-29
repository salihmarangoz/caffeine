#!/bin/bash
# Builds Caffeine.app into build/, runs the tests, or installs the build.
#
#   ./build.sh            # build/Caffeine.app (Apple silicon only)
#   ./build.sh test       # the tests
#   ./build.sh install    # build, then replace /Applications/Caffeine.app and start it
#
# The app is signed ad hoc unless CAFFEINE_SIGN_IDENTITY names a signing identity.
# A stable identity keeps macOS's permissions for the app across rebuilds. If the
# identity lives in a keychain of its own, CAFFEINE_SIGN_KEYCHAIN=path and
# CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE=file unlock it first.
set -euo pipefail
cd "$(dirname "$0")"

# One test, built and run. All but the conditions use the real AppDelegate; some hold a sleep assertion
# for a few seconds.
run_test() {
	local out=$1 name=$2
	if [[ $name == test_conditions ]]; then
		clang -fno-objc-arc -Wall -Werror -framework Foundation PowerConditions.m tests/$name.m -o "$out/$name"
	else
		clang -fno-objc-arc -w -framework Cocoa -framework IOKit -framework WebKit -framework ServiceManagement \
			-framework ApplicationServices -framework CoreAudio AppDelegate.m PowerConditions.m LCMenuIconView.m \
			ISToggleSwitch.m tests/$name.m -o "$out/$name"
	fi && "$out/$name"
}

# The tests share nothing (each has its own defaults), so they run at the same time.
run_tests() {
	local out name failed=0
	local names=(test_conditions test_timed test_display test_mute test_lowpower) pids=()
	out=$(mktemp -d)
	for name in "${names[@]}"; do
		run_test "$out" "$name" >"$out/$name.log" 2>&1 &
		pids+=($!)
	done
	local i
	for i in "${!names[@]}"; do
		if wait "${pids[$i]}"; then
			cat "$out/${names[$i]}.log"
		else
			failed=1
			{ cat "$out/${names[$i]}.log"; echo "${names[$i]} FAILED"; } >&2
		fi
		defaults delete "${names[$i]}" 2>/dev/null || true
	done
	rm -rf "$out"
	return $failed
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
