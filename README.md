![Icon](https://www.intelliscapesolutions.com/img/apps/caffeine/Icon.png)
# Caffeine
###### Don't let your Mac fall asleep.

## This fork

A fork of [IntelliScape's Caffeine](https://github.com/IntelliScape/caffeine) 1.1.4. What's different:

- **A click opens the menu** instead of toggling. The menu has three modes:
  - **Active** keeps the Mac awake (it honours the default duration in Preferences). "Active for" sets a time;
    the time left shows next to it, and when it's up Caffeine goes Disabled.
  - **Conditionally active** keeps it awake on power, and on battery until a condition hits. The cup gets a small "C".
  - **Disabled** lets the Mac sleep.
- **Conditions** (each has a submenu; "Off" turns it off; any one that hits is enough). They count only on battery.
  Plugging the charger in keeps the Mac awake again and starts the counting over.
  - *No power for*: 3 hours by default.
  - *Battery drops by*: since the charger was unplugged, 50 percentage points by default (10 to 90).
  - *Battery below*: 30% by default (10% to 90%).
- **Prevent sleep when lid is closed** (off by default). While Caffeine keeps the Mac awake, closing the lid
  doesn't put it to sleep. macOS allows that only through `pmset -a disablesleep`, which needs root, so it takes a
  one-time setup: turning the option on shows the command, `sudo /Applications/Caffeine.app/Contents/Resources/lid-setup.sh install`.
  It installs a sudoers rule for exactly `pmset -a disablesleep 0|1` (for the user who ran it) and a watchdog that
  turns lid sleep back on whenever Caffeine isn't running. `sudo .../lid-setup.sh uninstall` removes both. A MacBook
  kept awake with its lid closed in a bag gets warm.
- **The display**, under the lid option, one of three: *Keep display awake* (the original Caffeine: screen on, no
  screen saver, no lock), *Allow display sleep when lid is closed* (the default: screen on while the lid is open),
  *Allow display sleep* (only the system is kept awake; the screen dims and sleeps as System Settings say).
- Preferences: "Start Caffeine on startup" (the login item; it was "Automatically start Caffeine at login") and
  "Remember the last Caffeine choice at login" (on by default: Caffeine goes back to the last mode when it starts;
  off, it starts Disabled; it replaces "Activate Caffeine at launch").
- No Accessibility permission: the power assertions Caffeine uses don't need it.
- Help & Feedback opens this fork's [issues](https://github.com/salihmarangoz/caffeine/issues); Donate still goes to IntelliScape.
- Bundle id `io.github.salihmarangoz.caffeine`; macOS 12 or later, Apple silicon and Intel.

Install: download the zip from [Releases](https://github.com/salihmarangoz/caffeine/releases), unzip it and move
`Caffeine.app` to Applications. It isn't signed with an Apple Developer ID, so macOS blocks the first open: click
Done, then System Settings → Privacy & Security → Open Anyway, or run
`xattr -dr com.apple.quarantine /Applications/Caffeine.app`.

Build: `./build.sh` (ad hoc signed; set `CAFFEINE_SIGN_IDENTITY`, and optionally `CAFFEINE_SIGN_KEYCHAIN` and
`CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE`, to sign with your own identity), `./build.sh test` for the condition tests,
`./build.sh install` to replace `/Applications/Caffeine.app`. For testing without unplugging,
`defaults write io.github.salihmarangoz.caffeine SimulatedPower "battery 25"` (or `"ac"`) overrides the power
state, and `SimulatedLidClosed -bool YES` the lid; `defaults delete io.github.salihmarangoz.caffeine SimulatedPower`
ends it.

The original README follows.

Caffeine is a tiny program that keeps your Mac awake, useful for ensuring that long running tasks aren't interrupted by your computer going to sleep.

### Installation

Just drag Caffeine into your Applications folder, then double-click the icon to launch it.

### Usage

Caffeine puts a coffee cup icon in the right side of your menu bar. Click the cup to toggle whether Caffeine is active or not -- a full cup means Caffeine will prevent your Mac from automatically going to sleep, dimming the screen or starting screen savers. An empty cup means your Mac will sleep normally.

![Menubar](https://www.intelliscapesolutions.com/img/apps/caffeine/Menubar.png)

For more control, right-click (or ⌘-click) the icon to show the menu. From here, you can access the preferences window or set a timeout if you only need Caffeine to prevent sleep for a little while.

![Menu](https://www.intelliscapesolutions.com/img/apps/caffeine/Menu.png)

Caffeine is intended to be simple, yet powerful. Options you can configure include whether to start Caffeine automatically every time you start up your Mac, whether Caffeine should activate every time it starts, and a default duration if you always want Caffeine to turn itself off after a set time.

![Preferences](https://www.intelliscapesolutions.com/img/apps/caffeine/Preferences.png)

### FAQ

##### Is this the same Caffeine that I've used before?

Yes! Tomas Franzén of Lighthead Software originally developed Caffeine in 2006, and it has been a well known and loved utility for Mac users for many years. Its simplicity has allowed it to continue working perfectly long after active development had ceased.

In 2018, we reached out to Tomas to inquire if we could continue development of Caffeine, as we believe it fits nicely with our vision of software that is simple, flexible and powerful.

Tomas has graciously provided the source code under an open source license, allowing us to continue developing Caffeine where he left off.

##### Does this work with Mojave (or Catalina)?

Yes, this version has been updated to work with the improved security and privacy controls that Apple released starting with macOS Mojave.

##### How is Caffeine different or better than alternatives (such as Amphetamine, KeepingYouAwake, etc)?

Due to the long period of inactivity for Caffeine, a lot of different and great options have been developed. While the alternatives are great apps and definitely worth your consideration, we believe that Caffeine's power lies in its simplicity and ease of use.

### Support

We're here to help! Common issues, troubleshooting tips and more can be found at https://www.intelliscapesolutions.com/apps/caffeine/support