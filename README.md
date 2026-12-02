# MacFocus

Menu-bar app that changes three things when a Focus turns on, and puts them
back when it turns off:

- **Dock** — the apps in the Dock
- **Desktop picture**
- **Default browser**, silently (no "change default browser?" prompt)

Built on [FocusBrowser](https://github.com/jeffehobbs/FocusBrowser)'s Focus
Filter engine. macOS 26.6+.

## Install

Download **`MacFocus.zip`** from
[Releases](https://github.com/jeffehobbs/MacFocus/releases), unzip, and move
**MacFocus** into **`/Applications`** — not `~/Applications`; macOS only shows
Focus Filters for apps in `/Applications`. The build is notarized.

From source: `brew install xcodegen`, then `./build.sh install`.

## Setup

System Settings ▸ Focus ▸ *a Focus* ▸ **Add Filter** ▸ **MacFocus** — pick Dock
apps, a desktop picture and a browser. Anything left unset stays as it was.
When no Focus with a MacFocus filter is on, the Dock, wallpaper and browser
return to whatever they were before the Focus started (Aerials and dynamic
wallpapers included).

Pictures come from `~/Pictures`, `~/Desktop` and the system Desktop Pictures
folder.

## How it works

| | Apply | Restore |
|---|---|---|
| Dock | `persistent-apps` in `com.apple.dock`, then restart Dock | saved tiles, verbatim |
| Desktop | `NSWorkspace.setDesktopImageURL` on every screen | saved `com.apple.wallpaper/Store/Index.plist`, then restart WallpaperAgent |
| Browser | rewrite `com.apple.launchservices.secure.plist` handlers, restart `lsd`; falls back to the public API (with prompt) if that doesn't take | same |

The pre-Focus snapshot lives in `~/Library/Application Support/MacFocus/baseline.plist`,
so a restart mid-Focus still restores. Log: `~/Library/Logs/MacFocus.log`.

Test without a Focus change:

```sh
M=/Applications/MacFocus.app/Contents/MacOS/MacFocus
$M --apply --dock com.apple.Safari,com.apple.Notes --picture "/System/Library/Desktop Pictures/Sonoma.heic" --browser com.apple.Safari
$M --restore
```
