<img width="395" height="163" alt="screenshot" src="https://github.com/user-attachments/assets/03ea24eb-8b5e-4b75-891c-658220fb390a" />

# MacFocus

Menu-bar app that gives each macOS Focus its own **Dock**, **wallpaper** and
**default browser**, with zero-config.

Just set things up the normal way while a Focus is on: arrange the Dock, pick a
wallpaper in System Settings ▸ Wallpaper (pictures, Aerials, dynamic — anything),
choose a default browser in System Settings ▸ Desktop & Dock. That Focus
remembers them. Turn the Focus off and your usual setup comes back, remembered
the same way. A Focus used for the first time starts with whatever you have.


## Install

Download **`MacFocus.zip`** from
[Releases](https://github.com/jeffehobbs/MacFocus/releases), unzip, move
**MacFocus** into `/Applications` and open it. The build is notarized; macOS 26.6+.

Then give it **Full Disk Access** (System Settings ▸ Privacy & Security ▸ Full
Disk Access — the menu has a button for this). macOS only tells apps *which*
Focus is on through its private Focus database, which is protected. 

I expect this will start to be a pain soon.

MacFocus turns on Open at Login, since it has to be running to notice Focus
changes.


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
