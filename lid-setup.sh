#!/bin/bash
# One-time setup for Caffeine's "Prevent sleep when lid is closed".
#
# macOS lets no app keep a closed MacBook awake; only root can, with
# `pmset -a disablesleep 1`. This script, run once with sudo, installs:
#   - a sudoers rule that lets the user who ran it (and no one else) run exactly
#     `pmset -a disablesleep 0` and `pmset -a disablesleep 1` without a password;
#   - a watchdog (a launchd job, every minute) that turns lid sleep back on when
#     Caffeine isn't running, so a crash never leaves the Mac unable to sleep.
# Nothing it installs points into the app bundle.
#
#   sudo ./lid-setup.sh install     # set up (for the user running sudo)
#   sudo ./lid-setup.sh uninstall   # remove everything and turn lid sleep back on
#   ./lid-setup.sh status
set -euo pipefail

SUDOERS=/etc/sudoers.d/caffeine-lid
LABEL=io.github.salihmarangoz.caffeine.lidwatch
PLIST=/Library/LaunchDaemons/$LABEL.plist

need_root() {
	if [[ $EUID -ne 0 ]]; then
		echo "Run it with sudo: sudo \"$0\" $1" >&2
		exit 1
	fi
}

install() {
	need_root install
	local user=${SUDO_USER:-}
	if [[ -z $user || $user == root ]]; then
		echo "Run it with sudo from your own account, not as root." >&2
		exit 1
	fi
	if [[ ! $user =~ ^[A-Za-z0-9._-]+$ ]]; then
		echo "Unexpected user name: $user" >&2
		exit 1
	fi

	local tmp
	tmp=$(mktemp)
	cat > "$tmp" <<EOF
# Caffeine (github.com/salihmarangoz/caffeine): lets $user turn lid-closed sleep off and on.
$user ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
EOF
	if ! /usr/sbin/visudo -cqf "$tmp"; then
		rm -f "$tmp"
		echo "The sudoers rule didn't pass visudo; nothing installed." >&2
		exit 1
	fi
	/usr/sbin/chown root:wheel "$tmp"
	/bin/chmod 0440 "$tmp"
	/bin/mv "$tmp" "$SUDOERS"

	cat > "$PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>io.github.salihmarangoz.caffeine.lidwatch</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/sh</string>
		<string>-c</string>
		<string>/usr/bin/pgrep -qx Caffeine || { /usr/bin/pmset -g | /usr/bin/grep -Eq '^ *SleepDisabled[[:space:]]+1' &amp;&amp; /usr/bin/pmset -a disablesleep 0; }; exit 0</string>
	</array>
	<key>StartInterval</key>
	<integer>60</integer>
	<key>RunAtLoad</key>
	<true/>
</dict>
</plist>
EOF
	/usr/sbin/chown root:wheel "$PLIST"
	/bin/chmod 0644 "$PLIST"
	/bin/launchctl bootout system "$PLIST" 2>/dev/null || true
	/bin/launchctl bootstrap system "$PLIST"

	if /usr/bin/sudo -u "$user" /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0; then
		echo "Done. Turn on \"Prevent sleep when lid is closed\" in Caffeine's menu."
	else
		echo "Installed, but $user still can't run pmset without a password. Is /etc/sudoers.d included in /etc/sudoers?" >&2
		exit 1
	fi
}

uninstall() {
	need_root uninstall
	/bin/launchctl bootout system "$PLIST" 2>/dev/null || true
	/bin/rm -f "$PLIST" "$SUDOERS"
	/usr/bin/pmset -a disablesleep 0
	echo "Removed. Lid sleep is back on."
}

status() {
	[[ -f $SUDOERS ]] && echo "sudoers rule: $SUDOERS" || echo "sudoers rule: not installed"
	[[ -f $PLIST ]] && echo "watchdog: $PLIST" || echo "watchdog: not installed"
	if /usr/bin/pmset -g | /usr/bin/grep -Eq '^ *SleepDisabled[[:space:]]+1'; then
		echo "lid sleep: off (SleepDisabled 1)"
	else
		echo "lid sleep: on"
	fi
}

case ${1:-} in
	install) install ;;
	uninstall) uninstall ;;
	status) status ;;
	*) echo "Usage: sudo $0 install | sudo $0 uninstall | $0 status" >&2; exit 2 ;;
esac
