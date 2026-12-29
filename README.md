<img src="Caffeine.png" width="128" alt="Caffeine icon">

# Caffeine
###### Don't let your Mac fall asleep, until it should.

Caffeine puts a coffee cup in your menu bar and keeps your Mac awake. This fork of
[IntelliScape's Caffeine](https://github.com/IntelliScape/caffeine) adds a mode that keeps it awake only while it
makes sense: on power always, on battery until it's been unplugged too long or the battery runs low. It can also keep
a MacBook awake with the lid closed.

## Install

For Macs with Apple silicon (M1 or later), macOS 12 or later. No permissions to grant.

### From a release

1. Download the zip from [Releases](https://github.com/salihmarangoz/caffeine/releases), unzip it and move
   `Caffeine.app` to Applications.
2. It isn't signed with an Apple Developer ID, so macOS blocks the first open. Click Done, then System Settings →
   Privacy & Security → **Open Anyway**. Or run `xattr -dr com.apple.quarantine /Applications/Caffeine.app`.

### From source

You need Xcode (the full app, not only the Command Line Tools).

```
git clone https://github.com/salihmarangoz/caffeine.git
cd caffeine
./build.sh install
```

`./build.sh install` runs the tests, builds `build/Caffeine.app`, replaces `/Applications/Caffeine.app` and starts
it. A build made on your own Mac opens without the Open Anyway step. To update, `git pull` and run it again.

## Usage

Click the cup to open the menu:

<img src="docs/menu.png" width="355" alt="Caffeine's menu: the three modes, the conditions, the lid and display options">

**Modes**

- **Active** keeps the Mac awake. **Active for** does it for a while; the time left shows next to it, and when it's
  up Caffeine goes Disabled.
- **Conditionally active** keeps the Mac awake on power, and on battery until one of the conditions hits. The cup
  gets a small "C"; it's full while the Mac is kept awake and empty once a condition has hit.
- **Disabled** lets the Mac sleep as usual.

**Conditions** count only on battery. Plugging the charger in keeps the Mac awake again and starts them over. Each
has a submenu with its values and Off; any one that hits is enough.

- **No power for**: how long the Mac may run on battery (15 minutes to 8 hours; 3 hours by default).
- **Battery drops by**: how far the battery may fall after unplugging (10 to 90 points; 50 by default).
- **Battery below**: the lowest level to keep the Mac awake at (10% to 90%; 30% by default).

**The display**, while Caffeine keeps the Mac awake:

- **Keep display awake all the time**: the screen stays on, with no screen saver and no lock, even behind a
  closed lid (the original Caffeine).
- **Keep display awake when lid is open** (the default): the screen stays on while the lid is open and goes to
  sleep when it closes.
- **Allow display sleep**: only the system is kept awake; the screen dims and sleeps as System Settings say.

**Mute speakers when lid is closed** (off by default) silences the Mac's own speakers while the lid is closed, in every
mode, and gives the sound back at the same volume when it opens. Headphones and external displays keep playing.

**Use Low Power Mode when lid is closed** (off by default) turns on macOS's Low Power Mode while the lid is closed, on
battery and on the charger, in every mode. When the lid opens, it goes back to how it was. It needs the one-time setup
below. It shows only on MacBooks where `pmset -g custom` lists `lowpowermode`.

**Preferences**: **Start Caffeine on startup**, and **Remember the last Caffeine choice at login** (on by default;
off, Caffeine starts Disabled). A default duration for Active can be set there too.

## Lid-closed mode

**Prevent sleep when lid is closed** keeps a MacBook awake with its lid closed while Caffeine keeps it awake. macOS
allows that only through `pmset -a disablesleep`, which needs root, so it takes a one-time setup, and so does **Use Low
Power Mode when lid is closed**. Turning either on offers it: click Set Up, and macOS asks for your password (Caffeine
never sees it). If you did the setup before 1.4.0, Low Power Mode asks for it once more. The same from Terminal:

```
sudo /Applications/Caffeine.app/Contents/Resources/lid-setup.sh install
```

It installs two things, and nothing that points into the app:

- a sudoers rule that lets your user, and no one else, run exactly `pmset -a disablesleep`, `pmset -b lowpowermode`
  and `pmset -c lowpowermode` with `0` or `1`, without a password;
- a watchdog (a launchd job, every minute) that turns lid sleep back on whenever Caffeine isn't running, so a crash
  never leaves the Mac unable to sleep. Low Power Mode stays on after a crash until Caffeine starts again.

`sudo .../lid-setup.sh uninstall` removes both; `.../lid-setup.sh status` shows what's there. A MacBook kept awake
with its lid closed in a bag gets warm.

## Development

```
./build.sh            # build/Caffeine.app, ad hoc signed
./build.sh test       # the tests
./build.sh install    # build, then replace /Applications/Caffeine.app and start it
```

Each build is ad hoc signed unless `CAFFEINE_SIGN_IDENTITY` names your own signing identity (with
`CAFFEINE_SIGN_KEYCHAIN` and `CAFFEINE_SIGN_KEYCHAIN_PASSWORD_FILE` if it lives in a keychain of its own). To try the
conditions without unplugging, `defaults write io.github.salihmarangoz.caffeine SimulatedPower "battery 25"` (or
`"ac"`) overrides the power state and `SimulatedLidClosed -bool YES` the lid; `defaults delete` the key to end it.

## Support

Questions and bugs about this fork: [issues](https://github.com/salihmarangoz/caffeine/issues).

Caffeine itself is IntelliScape's work. Their support center is at
https://www.intelliscapesolutions.com/apps/caffeine/support, and if Caffeine is useful to you, you can support its
developers through [their donation page](https://donorbox.org/caffeine) (the app's Donate button goes there too).

## Credits

Tomas Franzén of Lighthead Software wrote Caffeine in 2006, and it was a well known and loved Mac utility for many
years. In 2018 he gave the source code to [IntelliScape](https://www.intelliscapesolutions.com/apps/caffeine) under
an open source license, and they continued it ([IntelliScape/caffeine](https://github.com/IntelliScape/caffeine)).
This fork builds on their 1.1.4. MIT License, see [LICENSE](LICENSE).
