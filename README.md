# MacFocus

Menu-bar app that changes three things with your Focus:

- **Dock** — each Focus remembers its own Dock. Arrange the Dock however you
  like while a Focus is on; that's the Dock you get next time. Turning the
  Focus off brings back your usual Dock, which is remembered the same way.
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

1. Give MacFocus **Full Disk Access** (System Settings ▸ Privacy & Security ▸
   Full Disk Access). macOS only tells apps *which* Focus is on through its
   private Focus database, and that's how each Focus keeps its own Dock.
2. System Settings ▸ Focus ▸ *a Focus* ▸ **Add Filter** ▸ **MacFocus** — pick a
   desktop picture and a browser. Anything left unset stays as it was. When the
   Focus turns off, both return to whatever they were before (Aerials and
   dynamic wallpapers included).

MacFocus turns on Open at Login, since it has to be running to notice Focus
changes.

Pictures come from `~/Pictures`, `~/Desktop` and the system Desktop Pictures
folder.

## How it works

| | Apply | Restore |
|---|---|---|
| Dock | on each Focus change, save `persistent-apps` (from `com.apple.dock`) for the Focus being left and write back the one saved for the next, then restart Dock | — |
| Desktop | `NSWorkspace.setDesktopImageURL` on every screen | saved `com.apple.wallpaper/Store/Index.plist`, then restart WallpaperAgent |
| Browser | rewrite `com.apple.launchservices.secure.plist` handlers, restart `lsd`; falls back to the public API (with prompt) if that doesn't take | same |

The active Focus comes from `~/Library/DoNotDisturb/DB` (FocusBrowser 1.0's reader). Saved Docks live in
`~/Library/Application Support/MacFocus/docks.plist`; the pre-Focus picture/browser snapshot in
`baseline.plist` beside it, so a restart mid-Focus still restores. Log: `~/Library/Logs/MacFocus.log`.

Test without a Focus change:

```sh
M=/Applications/MacFocus.app/Contents/MacOS/MacFocus
$M --apply --picture "/System/Library/Desktop Pictures/Sonoma.heic" --browser com.apple.Safari
$M --restore
$M --context Work      # as if the active Focus became "Work" (Dock memory)
$M --context none
```
