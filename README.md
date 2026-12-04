# MacFocus

Menu-bar app that gives each macOS Focus its own **Dock**, **wallpaper** and
**default browser** — with nothing to configure.

Just set things up the normal way while a Focus is on: arrange the Dock, pick a
wallpaper in System Settings ▸ Wallpaper (pictures, Aerials, dynamic — anything),
choose a default browser in System Settings ▸ Desktop & Dock. That Focus
remembers them. Turn the Focus off and your usual setup comes back, remembered
the same way. A Focus used for the first time starts with whatever you have.

Browser switches are silent (no "change default browser?" prompt).

## Install

Download **`MacFocus.zip`** from
[Releases](https://github.com/jeffehobbs/MacFocus/releases), unzip, move
**MacFocus** into `/Applications` and open it. The build is notarized; macOS 26.6+.

Then give it **Full Disk Access** (System Settings ▸ Privacy & Security ▸ Full
Disk Access — the menu has a button for this). macOS only tells apps *which*
Focus is on through its private Focus database, which is protected.

MacFocus turns on Open at Login, since it has to be running to notice Focus
changes.

From source: `brew install xcodegen`, then `./build.sh install`.

## Updates

From 1.4 on, MacFocus checks for updates daily (Sparkle) and has **Check for
Updates…** in its menu. 1.3 and earlier can't update themselves: install 1.4 by
hand once.

To ship one: bump `MARKETING_VERSION` *and* `CURRENT_PROJECT_VERSION` in
`project.yml` (Sparkle compares the build number), run `./release.sh`, then
attach both `MacFocus.zip` and `appcast.xml` to a GitHub release marked Latest.
Installed copies read `releases/latest/download/appcast.xml`.

## How it works

When the active Focus changes (read from `~/Library/DoNotDisturb/DB`, watched
for changes, with scheduled Focuses worked out from their schedules), MacFocus saves the current setup for the Focus being left and
restores the one saved for the next:

| | Saved / restored | Then |
|---|---|---|
| Dock | `persistent-apps` in `com.apple.dock` | restart Dock |
| Wallpaper | WallpaperAgent's `com.apple.wallpaper/Store/Index.plist` | restart WallpaperAgent |
| Browser | http/https handlers in `com.apple.launchservices.secure.plist` | restart `lsd` (public API with prompt as fallback) |

Saved setups live in `~/Library/Application Support/MacFocus/memory.plist`.
Log: `~/Library/Logs/MacFocus.log`.

Simulate a Focus change:

```sh
M=/Applications/MacFocus.app/Contents/MacOS/MacFocus
$M --context Work      # as if the active Focus became "Work"
$M --context none      # as if no Focus were active
```
