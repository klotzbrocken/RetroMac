# Making a theme

A RetroMac theme is a folder named `Something.retromactheme` with a `theme.json` inside. That
file is the whole manifest: the dock, the wallpapers, which icon stands for which app, what
lies on the desktop, the boot screen, and how the windows are drawn. Everything else in the
folder is a picture the manifest points at.

This page is the reference for that file. It describes what the current build reads. Keys the
app does not know are ignored on load and **dropped when the theme is saved** from Settings, so
do not keep notes in the manifest.

## Where themes live

| | Path |
|---|---|
| Bundled themes | `RetroMac.app/Contents/Resources/Themes/` (read-only, the source is `Resources/Themes/`) |
| Your themes | `~/Library/Application Support/RetroMac/DockThemes/` |

Settings ▸ Themes ▸ Advanced ▸ **Import…** copies a `.retromactheme` folder into the second
place; **Duplicate** makes an editable copy of a bundled theme there, with a fresh `id`. Both
places are scanned at launch and when the theme list is refreshed.

For a quick round trip while editing, launch the dev build with the theme already on:

```bash
RETROMAC_AUTOACTIVATE_THEME=1 open "/Applications/RetroMac Dev.app"
```

## The folder

```
Windows98.retromactheme/
├── theme.json          the manifest (required)
├── preview.jpg         shown in the theme picker; preview.png also works
├── appIcon.png         small square icon for the launcher's theme strip (icon.png also works)
├── readme.html         optional "About this theme" page, opened from the desktop's readme icon
├── wallpaper.jpg       whatever the manifest names; several files are fine
├── tile-*.png          pattern tiles, if the theme offers any
├── splash.png          boot screen still (or boot.mp4 / boot.gif, see below)
├── icons/              every icon the manifest refers to, PNG, plus CREDITS.txt if borrowed
└── fonts/              .ttf/.otf registered for the process while the theme is on
```

Paths in the manifest are relative to the folder (`wallpaper`, `splashScreen`, …) or to
`icons/` (`iconMappings`, `desktopIcons[].icon`, `dock.startButtonIcon`, `fallbackIcon`). A path
that leaves the folder (`../`, a symlink out) is refused, since RetroMac runs unsandboxed and
imports themes it did not write.

## Identity

```json
{
  "schemaVersion": 2,
  "id": "com.example.windows98-remix",
  "name": "Windows 98 Remix",
  "version": "1.0",
  "author": "You",
  "minAppVersion": "2.9",
  "family": { "id": "microsoft", "name": "Microsoft Windows", "order": 2 },
  "release": { "label": "Windows 98", "year": 1998 },
  "experienceLevel": "full",
  "chrome": { "style": "win98" }
}
```

- **`id`** is the permanent key for every per-theme setting the user makes (wallpaper choice,
  dock position, icon overrides). Lowercase ASCII, digits, `.` and `-`, at most 128 characters,
  reverse-DNS by convention. Never change it once the theme is out. A manifest without one gets
  a generated `legacy.<slug>.<hash>` id, written back into the file on first load.
- **`name`** is what people see. Renaming is safe because nothing keys off it.
- **`minAppVersion`** — the oldest RetroMac the theme works on, compared numerically
  (`"2.9"` = `"2.9.0"`, and `2.10` is newer than `2.9`). A theme that needs a desktop icon type
  or manifest key this build does not have is skipped with a line in the log rather than loaded
  half-way. Leave it out for anything a 2.x understands.
- **`family.id`** groups the picker: `apple`, `microsoft`, `be`, `ibm`, `sgi`, `amiga`, `next`,
  `personal`, `screen`, `concept` (a desktop that never existed; listed under *What if*). `order` sorts families; `release.year` sorts inside one.
- **`experienceLevel`**: `full` (dock, desktop, windows, boot, everything), `partial`, `minimal`.
- **`chrome.style`** picks how windows, widgets and menus are drawn. One of `win31`, `win98`,
  `winxp`, `xpaqua` (XP's taskbar and Start menu in Mac OS X 10.0's materials), `win7`, `macos6`, `system7`, `macos9`, `macosx` (Mac OS X · Luna wears it too, in XP's colours, told apart by its id), `snowleopard`, `beos`, `nextstep`, `futurama`,
  `cde`, `photon`, `amiga`, `maiksfav`, `default`. There is no "custom" chrome yet; pick the nearest. `cde`
  and `photon` bring Solaris's Front Panel and QNX's shelf and taskbar with them; set
  `dock.dockStyle` to `none` alongside. `amiga` brings the Workbench screen bar along the top and
  the right mouse button for its menus. With `macosx`, `chrome.titleBar: "brushed"` draws 10.4's
  brushed metal across the title bars instead of 10.0's pinstripes (Tiger does).
- **`concept`** (optional, `family.id` `concept` only): `{"host": <theme id>, "look": "beos"}` for a desktop that works like
  one system and looks like another. Known hosts are `com.retromac.microsoft.windowsxp` and `com.retromac.apple.aqua-cheetah`;
  with any other host the theme is drawn by its `chrome.style` alone. Settings stay under the theme's own `id`.

## Dock and taskbar

Everything under `"dock"`. Sizes are points.

| Key | What it does |
|---|---|
| `height`, `iconSize`, `padding`, `spacing` | The bar and the tiles in it |
| `position` | `bottom` (default), `top`, `left`, `right`; `orientation` `horizontal`/`vertical` |
| `fullWidth` | `true` for a taskbar spanning the screen edge |
| `alignment`, `edgeOffset` | Where a floating dock sits (`center`/`left`/`right`, distance from the edge) |
| `backgroundColor`, `backgroundGradientTop/Bottom`, `backgroundImage`, `backgroundImageMode` | The bar's face; hex `#RRGGBB` or `#RRGGBBAA` |
| `borderColor`, `borderWidth`, `cornerRadius`, `shadow*` | Outline and shadow |
| `bevelTopColor`, `bevelBottomColor`, `bevelWidth` | The 3D edge of the Windows 9x bar |
| `pinstripe` | Aqua's fine horizontal texture |
| `separatorStyle` | `"line"`: Mac OS X 10.0's single solid divider, the shelf's full height; `"groove"`: 10.4's dark line between two light ones; absent, Snow Leopard's dashes |
| `runningAppsSeparator` | `false`: running apps not kept in the dock follow the others with no divider of their own, as before Mojave; absent, they get one |
| `squareBottom` | `true`: a bottom dock rounded on top only, with no border along the screen edge it sits on (use with `edgeOffset` 0) |
| `separatorGap` | Room at each divider in points at the theme's icon size, the line in its middle (default: the icon spacing) |
| `launchBounce` | `true`: an application's icon hops while it launches, as the Mac OS X Dock's did |
| `labelStyle` | `"outlined"`: the name above the magnified icon in white with a black outline, no plate (Mac OS X 10.0); absent, a dark rounded plate (10.6) |
| `labelsBelow` | `true`: every icon's name under it, white with a black outline, always shown, and the strip with the depth gadget at the right end (AmigaOS 4's AmiDock) |
| `labelNames` | Names for apps that wear another system's name, bundle id → name (`"com.apple.TextEdit": "NotePad"`); with `labelsBelow` |
| `dockies` | AmiDock's Dockies after the pinned apps: `"clock"` (analog), `"cpu"` (load graph), `"winbar"` (list of open windows) |
| `apps` | The dock as the system came installed: bundle ids pinned after the Finder while the theme is on and taken out again with it (marked `auto`); the user's own stay |
| `subdocks` | AmiDock sub-docks: `[{"name", "icon"?, "apps": [bundle ids]}]`, one tile each that opens its apps in a column above it; those apps leave the main row. `icon` from the theme's icons, `drawer.png` without |
| `showRunning` | `false`: running apps get no tile of their own (only apps with minimised windows do) |
| `shelfStyle` | `flat` or `3d` (Snow Leopard's perspective shelf); `shelfLineColor` |
| `startButton`, `startButtonLabel`, `startButtonIcon`, `startButtonImage`, `startButtonStyle`, `startButtonColor`, `startButtonGradientTop/Bottom` | The Start button; `startButtonImage` is a sprite sheet with three states stacked vertically (normal, hover, pressed); `startButtonStyle` `raised`, `sunken`, `flat` |
| `startMenuStyle` | `classic` (Windows 95/98/Me cascade) or `xp` (Luna's two columns) |
| `taskbarStyle` | `superbar`: Windows 7's taskbar, one icon button per program holding its pin and all its windows, no Quick Launch; the theme's `apps` come first in their order |
| `startMenuPins` | Windows 7's Start menu: the bundle IDs pinned above its line; below it the programs the Mac opened last, ten rows in all. Without it the Start menu lists the dock's pins |
| `showQuickLaunch` | `false` for Windows 95, which had none |
| `startMenuProfile` | Which classic Start menu: `win95` (no Windows Update, Favorites or Log Off), `nt4` (the same with NT's program groups), `win2000` (Search instead of Find, no Favorites or Log Off), `gaming1999` (the desktop's shortcuts under Programs and the Mac's programs in a folder); absent, Windows 98's |
| `startMenuBanner` | The side banner's text, `\|` alternating bold and regular (`"Windows \|2000\| Professional"`); absent, the theme's name |
| `showClock`, `clockFormat`, `clockFontSize` | The tray clock; `clockFormat` in the `h:mm a` / `HH:mm` family |
| `trayVolumeOnly` | `true`: the tray holds the speaker and the clock, without messenger, network and battery |
| `showTrash`, `showUrlLauncher`, `showGrip`, `showDiskFree`, `showLabels` | Extra tiles: trash, an editable URL tile, the BeOS grip, OS/2's disk-free readout, Aqua's name labels |
| `magnification`, `magnificationScale` | Aqua magnification |
| `windowPreview`, `folderStacks` | Hover previews and folder fans |
| `applicationsStack`, `documentsStack`, `stackPreview` | With `folderStacks`: `applicationsStack: false` leaves the Applications folder out, `documentsStack: true` pins ~/Documents too (Snow Leopard), `stackPreview: true` shows a folder's newest files piled up and puts Open in Finder into the grid as its last tile. A folder the user takes off stays off until pinned again by hand |
| `borderStyle` | `pacman` or `doomslayer` — the animated dock borders |
| `dockStyle` | `dock` (default), `controlStrip` (Mac OS 9.2 Classic: a strip of apps), `controlStripModules` (Mac OS 9 (authentic): a Control Strip of system modules — network, battery, media bay, sharing, keychain, colours, resolution, printer, volume, sound source, mirroring — and no dock at all; it needs `icons/controlstrip-left.png` and `controlstrip-right.png` for the tab and the size box, and takes `icons/strip-<module id>.png` (32 px) for a module's picture and `strip-arrow-left/right.png` (24 px) for the scroll arrows), `deskbar` (BeOS), `none` (no bar; Windows 3.1's Program Manager and NeXTSTEP bring their own) |
| `appIcon` | RetroMac's own Dock icon while the theme is on, from `icons/` |

`"icon"` holds `renderStyle` (`smooth` or `pixelated` — nearest-neighbour for 16-colour art),
`reflectionEnabled`, `reflectionOpacity`, `hoverScale`, `hoverAnimationDuration`, and
`monochrome` (`true` desaturates apps the theme has no icon for, as System 6 does).

`"indicator"` is the running-app mark: `style` `dot`, `square`, `triangle`, `glow`, `highlight`
or `none`, plus `color`, `size`, `offset`.

## Icons

```json
"fallbackIcon": "generic.png",
"iconMappings": {
  "com.apple.Safari": "ie.png",
  "com.apple.finder": "finder.png",
  "__folder__~/Downloads": "downloads.png"
}
```

Keys are bundle identifiers; the value is a file in `icons/`. Apps without a mapping get their
real macOS icon (or `fallbackIcon`, or the monochrome treatment). Folder tiles in the dock are
addressed as `__folder__~/Path`, with `~` for the home directory. The user can override any
mapping from the dock's context menu; those overrides are stored per theme `id`, not in the
manifest.

Icons for modern apps can also come as an icon package next to the theme, with the era's own
icons and style adaptations told apart, checked on import and shown on every surface of the
theme. The format is in [ICON-PACKAGES.md](ICON-PACKAGES.md) (German).

## Wallpaper

```json
"wallpaper": "wallpaper.jpg",
"wallpapers": [
  { "name": "Teal", "file": "wallpaper-teal.png" },
  { "name": "Black Thatch", "file": "tile-black-thatch.png", "tiled": true }
],
"wallpaperTiled": false
```

`wallpaper` is the default; `wallpapers` the list Settings ▸ Desktop offers. `tiled: true` on an
option repeats a small pattern edge to edge instead of stretching it; `wallpaperTiled` on the
theme tiles everything (System 6's 8×8 patterns). Tiles are pre-rendered per screen at 1:1
pixels, so supply them at their native size.

A picture that is not tiled goes to macOS as it is, and macOS fills the screen with it in
proportion, cutting the overhang off evenly. Supply it at its native size and keep what matters
near the middle: Windows 7's Harmony is 1920 × 1200 (16:10, shown whole there); on a 16:9 screen
60 of its pixels go at the top and at the bottom, and the flag stays whole (Lastenheft 38, W08).

## The desktop

```json
"desktopIconsSide": "left",
"desktopIconSize": 40,
"desktopIcons": [
  { "name": "My Computer", "icon": "computer.png", "type": "folder", "path": "/", "gridX": 0, "gridY": 0 },
  { "name": "Recycle Bin", "icon": "trash_empty.png", "iconFull": "trash_full.png", "type": "trash", "gridX": 0, "gridY": 6 },
  { "name": "Doom", "icon": "doom.png", "type": "app", "bundleID": "org.gzdoom", "gridX": 1, "gridY": 0 },
  { "name": "ZIP 100 (D:)", "icon": "", "type": "zipdrive", "gridX": 1, "gridY": 8 }
]
```

`gridX`/`gridY` are cells from the top-left (Windows) or top-right (Mac, the default) corner;
leave them out and the icon takes the next free cell. Users can move and remove icons; that
too is stored per theme `id`. The `type` decides what a double-click does:

| Type | Opens |
|---|---|
| `folder` | `path` in Finder (`~` allowed; `RAM:` is a private RAM Disk in the user's temp folder, `SYS:` the Workbench's System drawer — the startup disk where there is no Amiga drawer) |
| `app` | `bundleID`, with optional `args` |
| `url` | `url` in the default browser |
| `webapp` | `url` inside a themed window (the era's chrome around a web page) |
| `sandra` | SiSoft Sandra with the hardware of the Windows Gaming PC 99, which its Theme extras change |
| `shortcut`, `object` | Nothing: a program's shortcut (with the arrow under `desktopStyle` `"windows"`) or a system icon that is only looked at |
| `trash` | The Trash; `iconFull` is shown while it has contents |
| `volumes` | One icon per mounted volume, each with this entry's `icon`, in the rows from this one down |
| `network` | Network Neighbourhood: the Network pane |
| `appfolder` | A themed "Programs" window listing `/Applications` |
| `tvfolder` | The television bookmarks as a folder |
| `readme` | The theme's `readme.html` |
| `screensaver` | Starts the theme's screensaver |
| `defrag`, `zipdrive`, `funstuff`, `pacman`, `sheep`, `expose`, `dashboard` | Era toys: Defrag, the Iomega Zip (click of death), the Windows 95 Fun Stuff CD, Pac-Man, the desktop pet, Exposé, Dashboard |
| `clock`, `cpumonitor`, `calculator`, `notepad`, `nyanochrome`, `tictactoe` | Widgets, as windows on the desktop |
| `printqueue`, `clipboard`, `setup` | Windows 3.1's Main group: the default printer's queue, a Clipboard Viewer, RetroMac's Setup Assistant |
| `unavailable` | A historical program with nothing to start on the Mac, drawn greyed |

Two themes replace the desktop wholesale: `programManager` (Windows 3.1's groups, each a list
of these same entries) and `sgiDesktop` (IRIX's Toolchest, Icon Catalog and Shelf). Copy the
bundled manifest if you need either; the shapes are in `DockTheme.swift`. A program group with
`"installedOnly": true` shows its `app` entries only when the app is installed, gives an entry
with an empty `name` the app's own name, and merges a shortcut the user added for an app it
already lists; `"minimized": true` starts the group as an icon.

```json
"sidebar": { "gadgets": ["clock", "calendar", "cpu"] }
```

`sidebar` puts Windows Vista's Sidebar on the right edge of the main screen, from the top down
to the taskbar, below every window. `gadgets` is what it starts with: `clock`, `calendar` and
`cpu` (processor and memory load from the Mac). The user changes the set with the **+** at
its top.

## Boot, screensaver, the rest of the Mac

| Key | What it does |
|---|---|
| `splashScreen` | Still shown while the theme switches on; `splashFullscreen: true` fills the screen |
| `splashVideo` | An H.264 `.mp4` played full screen with sound instead of the still |
| `splashWelcome` | `true` draws the "Welcome to Macintosh" screen (System 6) |
| `boot.firmware` | The firmware played first when Boot Phases is on "Firmware": `ami92` (AMIBIOS 1992), `award451` (Award Modular BIOS v4.51PG), `award600` (Phoenix - AwardBIOS v6.00PG). A POST with this Mac's real values; DEL enters a setup. PC themes only. The Amiga's is `uboot` (the AmigaOne's U-Boot 1.1.1, a key opens Boot Select). A Mac theme may say `chime`: the start-up chord, then the OS boot |
| `finder` | `"tiger"`: the desktop's folder icons open RetroMac's own 10.4 Finder (metal window, icon, list and column views, real files) instead of the Mac's. `"amiga"`: the Workbench's own drawer windows (one per drawer, free icons, Only icons / All files, `.info` pictures, Snapshot) |
| `boot.os` | An OS boot drawn in text mode instead of the `splash*` keys (`nt4`) |
| `screensaver` | `pipes`, `flowerbox`, `flying-toasters`, `flurry` or `none` |
| `defaultPreset` | The shader preset the theme suggests |
| `menuBarApple` | What covers the Apple menu: `off`, `rainbow`, `aqua`, `aqua-classic`, `hell`, `futurama`, `mono` (solid black, the 1-bit Mac's) |
| `desktopLabel` | How the desktop icons are labelled: `font` (PostScript name of an installed or shipped face — `ClioSans97-RetroMac`, `ChiKareGo2`, `Px437_IBM_VGA_9x16`), `size`, `color`, and `background`, a plate behind the text (Mac OS 9 (authentic): Pixel Operator 16 on `#CFCFE1`). Absent: white system text with a shadow |
| `desktopStyle` | `"windows"`: the desktop behaves like Windows 98's. Icons flow from the top left, each `gridX` group in columns of its own (`gridY` is ignored); the arrow keys move, Return opens, the selected name is navy in a dotted frame and shown whole; no Read Me icon; Settings offers the wallpaper's position |
| `desktopCellWidth` | Width of a desktop icon's cell in points |
| `<icon>-sel.png` | Beside a desktop icon in `icons/`: its selected picture, shown instead of the highlight behind the name (AmigaOS's …Sel images) |
| `menuBar.appleMenu` | `true` makes the Apple cover a menu of its own — Mac OS 9's: About This Computer, Applications, Apple System Profiler, Calculator, Chooser, Control Panels, Favorites, Network Browser, Recent Applications / Documents / Servers, Sherlock 2, Stickies — each pointed at what macOS has today |
| `menuBar.appleMenuStyle` | `"system7"` (System 7.1) or `"macosx"` (Mac OS X 10.0, in Aqua) gives the Apple menu System 7.1's items instead of Mac OS 9's: About This Macintosh, Alarm Clock, Applications ▸, Calculator, Chooser, Control Panels, Key Caps, Note Pad, Scrapbook. Absent: Mac OS 9's |
| `menuBar.applicationMenu` | `true` puts Mac OS 9's Application menu at the right end of the menu bar: the front app's icon, and Hide / Hide Others / Show All / the running apps under it (as far right as macOS lets a status item go) |
| `menuBar.palette` | `"mac256"` draws the theme in the Mac's standard 256-colour table (System 7.1 (authentic)): every icon — desktop, Apple menu, Application menu, Applications window, dock — is resampled to the pixels it is shown at, snapped to the table's nearest colour and given a 1-bit mask; the Control Strip is the 1994 PowerBook strip, drawn in the table's colours; menus are white with the selected row inverted, and a desktop icon's selected name inverts instead of taking the accent colour |
| `menuBar.applicationMenuIconOnly` | `true` shows the front app's icon alone in the Application menu, as System 7.1 did; Mac OS 8.5 added the name beside it (the default) |
| `menuBar.spotlight` | `true` puts Tiger's Spotlight in the menu bar: the blue magnifier, a menu of results from the Mac's own index, Show All in the theme's Finder |
| `menuBar.balloonHelp` | `true` adds System 7's Balloon Help item (the `?` balloon) left of the Application menu; its menu points at macOS's own help |
| `dock.stripModules` | The Control Strip modules this theme shows, by id and in its own order: `appletalk`/`network`, `battery`, `sharing`, `keychain`, `mediabay`, `colours`, `resolution`, `printer`, `volume`, `soundsource`, `mirroring`, `hdspindown`, `power`, `sleep`. Absent: every module (the Mac OS 9 set). System 7.1 (authentic) takes the five of the System 7.5 colour strip: AppleTalk, File Sharing, colour depth, resolution, sound |
| `dock.controlStripStyle` | `"system7"` builds the Control Strip as System 7.5 drew it on a colour Mac, from the original's pixels; absent, Mac OS 9's Platinum strip. Independent of the palette |
| `hideMenuBarDefault` | `true` hides the menu bar while the theme is on (the Windows themes, Amiga, KDE, IRIX, NeXTSTEP) |
| `appearance`, `accentColor` | System appearance (`light`/`dark`) and accent to match when the user allows it |
| `chromeColors` | A Windows colour scheme (title bars, button face, bevels) for the `win98` chrome; the Plus! themes use it |
| `systemTweaks` | Cosmetic `defaults write` entries applied only when the user turns on "Classic Finder", snapshotted and reverted. Only the allow-listed keys in `SystemTweaksAdapter` are accepted |

## Cursors

Cursor sets are not part of the manifest yet. Settings ▸ Themes assigns a bundled set by theme
name (`CursorThemeManager+Classic.swift`); a new theme gets the system pointer until the user
picks a set. A set is a folder of PNGs with a `manifest.json` naming each cursor's `size`,
`hotspot`, `frameCount` and frame `dur`; `Resources/Cursors/` has the bundled ones.

## Checklist before sharing

1. `id` is set and yours; `minAppVersion` names the build you tested on.
2. Every file the manifest names exists, inside the folder, with the exact case.
3. `preview.jpg` is a real screenshot of the theme, 1280 px wide, from the theme-screenshots set.
4. `icons/CREDITS.txt` says where borrowed artwork came from and under what terms. See
   [LEGAL.md](../LEGAL.md) for how RetroMac handles that itself.
5. It loads cleanly: `~/Library/Logs/RetroMac/retromac.log` shows no `[Theme] Failed to load`.
