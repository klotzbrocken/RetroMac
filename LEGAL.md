# What is in the box, and whose it is

RetroMac recreates the desktops of the 1980s, 90s and 2000s. Some of what it ships was written
for RetroMac, some is free software from other people, and some is the original artwork of the
companies whose machines it imitates. This page says which is which, under what terms, and
whom to write to if you hold rights in any of it and disagree with its presence here.

RetroMac is not affiliated with, sponsored by, or endorsed by Apple, Microsoft, Be, IBM, Silicon
Graphics, Commodore, NeXT, Iomega, id Software, 3D Realms, Raven Software, Blizzard, Namco,
Berkeley Systems, or 20th Century Studios. Their names and products are named here because the
themes are about them. All rights in those names, logos, products and their artwork stay with
Apple, Microsoft and the other owners; RetroMac claims none of them.

## RetroMac's own code

Everything under `Sources/`, `Tests/`, the build scripts and this documentation is
© Maik Klotz and released under the [GNU GPL v3.0](LICENSE). The optional Pro unlock is a way
to support the project; it does not change the licence of anything in this repository.

## Free software RetroMac links or bundles

| What | Where | Licence |
|---|---|---|
| Sparkle (updates) | `Package.swift` | MIT, © Sparkle Project |
| Command Prompt prompt for zsh, the USB device-sound gate, the work area, Aero Snap and Shake, after macOS 7 Ultimate SP1's cmd-zsh, DeviceSoundMonitor, WorkAreaKeeper, SnapController and ShakeDetector | `Sources/System/CmdPrompt.swift`, `Sources/Sounds/DeviceSounds.swift`, `Sources/Dock/WorkAreaKeeper.swift`, `Sources/Desktop/Win7Aero.swift` | GPL-3.0, Kağan Işıldak, [github.com/kaganisildak/macOS-7-Ultimate-SP1](https://github.com/kaganisildak/macOS-7-Ultimate-SP1) |
| Making another app's window key through the window server (`make_key_window`), after AltTab's makeKeyWindow | `Sources/SkyLightBridge/SkyLightBridge.c` | GPL-3.0, lwouis and contributors, [github.com/lwouis/alt-tab-macos](https://github.com/lwouis/alt-tab-macos) |
| Reading badges and requests for attention from Launch Services, after OldMacDoc's BadgeMonitor and AttentionMonitor | `Sources/Dock/LaunchServicesInfo.swift` | MIT, © 2026 edbn, [github.com/kewonit/oldmacdoc](https://github.com/kewonit/oldmacdoc) — full text below |
| DriveSynth from Platter (the virtual drive's sound engine) | `Sources/DriveSynth/` | MIT, © 2026 Jason O'Connell, [github.com/hurtz/platter](https://github.com/hurtz/platter) — full text in `Sources/DriveSynth/LICENSE` |
| Atari ST system fonts 8 × 8 and 8 × 16, GEM's arrow and hourglass mouse forms (Atari TOS 4.04) | `Sources/Desktop/GEM/GEMFont.swift`, `Sources/Desktop/GEM/GEMCursors.swift` (from EmuTOS `bios/fnt_st_8x8.c`, `bios/fnt_st_8x16.c`, `aes/mform.rsc`) | GPL-2.0-or-later, The EmuTOS development team, [github.com/emutos/emutos](https://github.com/emutos/emutos) |
| Px437 IBM VGA 9x16 (text-mode crash screens) | `Resources/Fonts/` | CC BY-SA 4.0, VileR, [int10h.org](https://int10h.org/oldschool-pc-fonts/) |
| PxPlus IBM VGA 8x16 (Notepad, Windows 95 to 2000; the widgets' titles and menus under Atari TOS) | `Resources/Widgets/Notepad/fonts/` | CC BY-SA 4.0, VileR, [int10h.org](https://int10h.org/oldschool-pc-fonts/) |
| ChiKareGo2 (Chicago 12 as a bitmap face: the menus and names of System 6, System 7 and Copland, the Applications widget's list) | `Resources/Fonts/ChiKareGo2.ttf`, `Resources/Widgets/AppFolder/ChiKareGo2.woff2` | CC BY, Giles Booth, [BitFontMaker2 gallery #3780](https://www.pentacom.jp/pentacom/bitfontmaker2/gallery/?id=3780) |
| Retrosmart cursor set (Windows 3.1, 95, Me pointers) | `Resources/Cursors/Retrosmart`, `Resources/Cursors/Windows95` | GPL v3 |
| XP.css caption buttons | `Resources/Chrome/winxp/` | MIT, © 2020 Adam Hammad, Jordan Scales |
| Windows XP High Resolution Icon Pack (30 of the Windows XP theme's icons, redrawn at high resolution) | `Resources/Themes/WindowsXP.retromactheme/icons/` | CC0 1.0, marchmountain, [github.com/marchmountain/-Windows-XP-High-Resolution-Icon-Pack](https://github.com/marchmountain/-Windows-XP-High-Resolution-Icon-Pack). The designs are Microsoft's, as listed below |
| 7.css colours and gradients | `Sources/Desktop/` (drawn natively) | MIT, © 2021 Khang Nguyen Duy |
| Clio Sans '97 Display (Mac OS 9's letters, the stand-in for Charcoal) | `Resources/Fonts/ClioSans97-RetroMac.otf`, modified: accented letters and signs added by `Scripts/clio-sans-accents.py` | MIT, © 2026 clio.css contributors, [github.com/surfine/clio.css](https://github.com/surfine/clio.css) — full text in `Resources/Fonts/ClioSans-LICENSE.txt`. The font file is new, traced from Mac OS 9.0's screen; the design it follows is Charcoal, by David Berlow (Font Bureau) for Apple, and the design may be protected in some countries. Charcoal itself is not in the app, and its name is Apple's trademark |
| three.js (Pipes screensaver, Hover) | `Resources/Widgets/Screensavers/Pipes/lib`, `Resources/Widgets/Hover/scripts` | MIT |
| Flurry-WebGL (Flurry screensaver) | `Resources/Widgets/Screensavers/Flurry` | MIT, © 2014 Roy Adrian Curtis, derived with permission from Calum Robinson's Flurry |
| Starfield Simulation (the Windows 2000 screen saver) | `Resources/Widgets/Screensavers/Starfield` | RetroMac's own canvas port; the simulation's constants and integer arithmetic follow Ilya Kalimulin's macOS port (github.com/ilirium/starfield_simulation_screensaver_win2k_for_macos, MIT, © 2026 Ilya Kalimulin). The Windows saver itself is Microsoft's |
| Stratagus / Wargus / War1gus (the Warcraft engine) | `vendor/peonpad`, `vendor/war1gus` (submodules) | GPL v2 |
| Pac-Man clone (BeOS demo) | `vendor/pacman` | GPL v2, see its README |
| clippy.js agent format (animation tables, sprite sheets and sounds unpacked from the Microsoft Agent files) | `Resources/Agents/`, downloads at a fixed commit | MIT, © 2012 Fireplace, Inc, [github.com/clippyjs/clippy.js](https://github.com/clippyjs/clippy.js). The player in `Sources/Desktop/Companion/` is RetroMac's own; the characters are Microsoft's, as listed below |
| Blur Busters CRT Beam Simulator, as adapted in ShaderBeam (the CRT Beam Simulator preset, ported to Metal) | `Sources/Presets/BeamSimShader.swift` | MIT, © 2024 Mark Rejhon (Blur Busters) & Timothy Lottes, [blurbusters.com/crt](https://blurbusters.com/crt); ShaderBeam adaptation MIT, © 2025-2026 mausimus, [github.com/mausimus/ShaderBeam](https://github.com/mausimus/ShaderBeam) — full texts below |
| WinFile bitmaps (the Windows 3.1 File Manager's file, folder and drive icons) | `Resources/Widgets/FileManager/icons` | MIT, © Microsoft Corporation, [github.com/microsoft/winfile](https://github.com/microsoft/winfile) (`src/bitmap.bmp`, cut into single PNGs, the magenta key made transparent) |
| Shader presets | `Sources/Shaders/`, listed in About ▸ Shader Credits | Per preset: GPL-2.0 (zfast-crt, crt-geom, crt-royale-lite, crt-gdv-mini-ultra, retro-crisis, crt-easymode), MIT (crt-lottes, crt-hyllian-glow), CC BY-NC-SA 3.0 (newpixie-crt), Apache-2.0/MIT (NLO VHS SP, parameters only), and RetroMac's own |

Game engines are not bundled: the Game Library downloads GZDoom, Raze, vkQuake and Yamagi
Quake II from their own release pages when a game needs them, each under its own GPL, and only
the episodes their publishers released to be copied (Freedoom under its BSD-style licence; the
id Software, Raven and 3D Realms shareware episodes under their shareware terms). Emulators
(ares, Dolphin, DuckStation, PCSX2, Stella) are likewise fetched from their projects, never
shipped. Commercial game data always comes from the user's own copy.

### OldMacDoc licence

```
MIT License

Copyright (c) 2026 edbn

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### CRT Beam Simulator licences

The Blur Busters CRT Beam Simulator:

```
MIT License

Copyright 2024 Mark Rejhon (@BlurBusters) & Timothy Lottes (@NOTimothyLottes)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

ShaderBeam, whose adaptation the preset follows:

```
MIT License

Copyright (c) 2025-2026 mausimus

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Artwork that belongs to the companies being recreated

The themes reproduce how those systems looked. That means icons, wallpapers, cursors, sounds
and window chrome that Apple, Microsoft and the others drew, which RetroMac carries as an
**unofficial fan tribute**: no ownership is claimed, nothing is presented as official, and the
files are not offered for any use outside the app. Where a set has a written credit, it is in a
`CREDITS.txt` or `README.txt` next to the files.

| Owner | What RetroMac uses | Where |
|---|---|---|
| Apple | System 6, Mac OS 9, Mac OS X, Snow Leopard, Mountain Lion and Mavericks icons, wallpapers (Mavericks' wave from 512 Pixels' 6K edition of Apple's picture), cursors and boot screens; the icons, desktop patterns and a screenshot of the unreleased Mac OS 8 developer release Copland D11E4 (1996), decoded from its resource forks; the Chicago, Geneva and Courier bitmap faces of System 6; the bomb and Sad Mac of the crash screens | `Resources/Themes/MacOS*`, `Resources/Cursors/Apple*`, `Resources/Cursors/MacOSX`, `Resources/Crashes/` |
| Apple (Remote Play's TV sets) | Ten TV and monitor fronts generated with AI for Remote Play, after the aluminium iMac, the iMac G3, the Macintosh and other screens of their time; three carry Apple's logo, and the look of those machines is Apple's | `Contents/Resources/TVBezels` in the app, copied in at build time and not kept in the repo |
| Microsoft | Windows 3.1, 95, 98, Me, NT 4.0, 2000, XP and 7 icons (2000's and XP's shell icons and 98's and XP's toolbar buttons also in the Explorer; the XP ones taken from winXP, github.com/ShizukuIchi/winXP, MIT for its code, and 98's toolbar bitmap from 98.js, github.com/1j01/98, and from Bevel95, github.com/madkmedia/Bevel95, GPL-3.0 for its code and not for Microsoft's artwork: Internet Explorer 5's icon, which the Windows Gaming PC 99 also gives Safari, Chrome and Firefox, Windows 95's My Computer in the NT 4.0 theme, Windows 95's 16-pixel closed and open folders, and the Cut, Copy, Paste and Undo glyphs of the 95 Explorer's toolbar; its measurements of XP's Turn off computer window and of Windows 7's taskbar pictures are used too, not their artwork), wallpapers and pattern tiles, the Plus! schemes, the XP and 7 cursors, the Start orb, boot screens, the blue-screen wording, and Hover! (the 2013 HTML5 remake Microsoft published at hover.ie) | `Resources/Themes/Windows*`, `Resources/Themes/GamingPC1999.retromactheme/icons`, `Resources/Widgets/Explorer/icons`, `Resources/Cursors/WindowsXP`, `Resources/Cursors/Win98-*`, `Resources/Widgets/Hover` |
| Apple and Microsoft (Windows XP · Aqua) | A fictional mix made for RetroMac, presented by neither company: Mac OS X 10.0's icons, wallpaper and window look with Windows XP's arrangement, pointers and boot screen; sixteen icons and the tray's signs were made for this theme in that style, each named in `icon-sources.json` | `Resources/Themes/WindowsXP-Aqua.retromactheme`, `Resources/Widgets/Tray/XPAqua` |
| Apple and Microsoft (Mac OS X · Luna) | A fictional mix made for RetroMac, presented by neither company: Windows XP's icons, wallpaper and window look with Mac OS X 10.0's arrangement, pointers and boot screen; the Finder's, the folders', the disk's and the toolbar's pictures and the window buttons were made for this theme in that style, each icon named in `icon-sources.json`. Trebuchet MS and Tahoma are the Mac's own, not shipped | `Resources/Themes/MacOSX-Luna.retromactheme`, `Resources/Chrome/macluna` |
| Be Inc. (now ACCESS), Apple and Microsoft (Windows XP · BeOS, Mac OS X · BeOS) | Two fictional mixes made for RetroMac, presented by none of the companies: BeOS R5's yellow tab and gray panels with Windows XP's and Mac OS X 10.0's arrangement, pointers, sounds and names. The icons were drawn for RetroMac in BeOS' perspective (Lastenheft 83), each named in `icon-sources.json`; some show the marks of the programs they stand for, which belong to their owners. Wallpapers and boot pictures were made for the themes. Helvetica is the Mac's own, not shipped | `Resources/Themes/WindowsXP-BeOS.retromactheme`, `Resources/Themes/MacOSX-BeOS.retromactheme`, `Resources/Widgets/Tray/XPBeOS` |
| Microsoft (Office Assistants, Microsoft Agent) | Clippit ("Clippy") and The Genius in the app; F1, Genie, Links, Merlin, Peedy, Rocky and Rover downloaded from clippy.js when picked and kept in Application Support. Bonzi is left out | `Resources/Agents/` |
| Microsoft (Windows sounds) | The start-up, shut-down, log-on, log-off, device and Recycle Bin sounds of Windows 3.1 to 7, not shipped: downloaded on the user's click from the all-windows-sounds collection, github.com/MCPlayer2015/all-windows-sounds (no licence of its own), at a fixed commit, checked against their hashes and kept in Application Support | `Sources/Sounds/WindowsSounds.swift` |
| Be Inc. (now ACCESS) | BeOS icons, the Deskbar and the yellow tab | `Resources/Themes/BeOSClassic.retromactheme` |
| IBM | OS/2 Warp 4 icons and WarpCenter, and the OS/2 Warp 4 word mark on its button, as a vector drawing whose author is not known to us | `Resources/Themes/OS2-Warp.retromactheme` |
| OS/2 icon collections (os2icon4, os2-icon, LotusSmartSuite from the Hobbes archive) | The icons the OS/2 Warp 4 theme gives Mac apps, among them Microsoft's and Lotus's own; no licence found, rights not cleared | `Resources/Themes/OS2-Warp.retromactheme/icons/os2_*.png`, `finder.png`, `mail.png`, `photos.png`, `notes.png`, `calendar.png`, `music.png`, `terminal.png`, and their small versions in `icons/mini` |
| Silicon Graphics | IRIX icons, Toolchest and 4Dwm look | `Resources/Themes/SGI-IRIX.retromactheme` |
| Cloanto / Hyperion | AmigaOS Workbench 4.1 icons | `Resources/Themes/AmigaWorkbench41.retromactheme` |
| NeXT | NeXTSTEP icons and the Workspace shelf | `Resources/Themes/NeXTSTEP.retromactheme` |
| Iomega | The Zip drive in the click-of-death scene (pixel art drawn for RetroMac, of a product whose trade dress is Iomega's) | `Resources/Crashes/zipdrive.png` |
| id Software, Raven, 3D Realms, Blizzard | Game logos in the Game Library | `Resources/GameIcons/` |
| Namco | Pac-Man, as the GPL clone above | `vendor/pacman` |
| Windows NT Workstation 4.0 artwork | A modern high-resolution redraw of the NT 4.0 start-up artwork (author not known to us), with three typing errors set right (`Scripts/nt-wallpaper.swift`) and centred on teal; marked as a reconstruction in the theme's Read Me | `Resources/Themes/WindowsNT4-Workstation.retromactheme` |
| Award Software, Phoenix Technologies, American Megatrends | The names and screen layouts of Award Modular BIOS v4.51PG, Phoenix - AwardBIOS v6.00PG and AMIBIOS (1992), reconstructed in text mode from photographs (no firmware, no original files); the Energy Star mark and Award's ribbon man are drawn anew. The values shown are the Mac's own. Sources: the idea of a walkable setup from [xb-16/BIOS-Emulator-Web-Interface](https://github.com/xb-16/BIOS-Emulator-Web-Interface) (no code used, it carries no licence), the text-mode layout and the Energy Star technique from [ncot.uk](https://ncot.uk/projects/dosdev/lets-recreate-a-90s-pc-bios-boot-screen/) | `Resources/Widgets/Boot` |
| University of California, Berkeley | The SETI@home name and the Classic client's look, redrawn for RetroMac from two contemporary screenshots (no original files shipped); a simulation, not affiliated with the project | `Resources/Widgets/SETI` |
| id Software, Valve, Microsoft / Ensemble, Blizzard, LucasArts, Westwood, Symantec, GameSpy, Ahead, Nullsoft, Netscape, 3dfx | The icons of the games and tools on the Windows Gaming PC 99's desktop, each with its origin and checksum in the theme's `icon-sources.json`, where an icon not yet compared with the boxed version says so (those entries are in German) | `Resources/Themes/GamingPC1999.retromactheme/icons` |
| Wallpapers of the Windows Gaming PC 99 | Nine modern pictures supplied for the theme with motifs of StarCraft, Warcraft III, Diablo (from GameWallpapers.com), Quake II, Tomb Raider, Unreal Tournament, 3dfx, Matrox and AMD, and a Half-Life fan theme's of 1998 with its own read-me; rights not cleared. Also two Quake II pictures after the 1997 originals by Dhabih Eng, regenerated with Gemini, the signature kept; used with the artist's name and source given: [sijun.com/dhabih](https://www.sijun.com/dhabih/) | `Resources/Themes/GamingPC1999.retromactheme` |
| GameSpy Industries | The picture "User Interface" from the help file of GameSpy 3D 2.08 (PC Games CD 06/99), cut into the window's parts; no program code | `Resources/Widgets/GamingTools/gamespy.png` |
| "MS Sans Serif" by "lou" (FontStruct) | The bitmap font of the GameSpy window, from 98.css, with changed letter widths; Creative Commons Attribution-ShareAlike 3.0, the changed font included | `Resources/Widgets/GamingTools/fonts` |
| SiSoftware | The module icons and the toolbar of SiSoft Sandra 99, rebuilt as a page with fixed values; no program code | `Resources/Widgets/Sandra` |
| Berkeley Systems | The Flying Toasters are RetroMac's own drawing of an After Dark idea | `Resources/Widgets/Screensavers/FlyingToasters` |
| 20th Century Studios | The Futurama theme is a fan tribute; its artwork was drawn for RetroMac | `Resources/Themes/Futurama.retromactheme` |
| Chris Torres | Nyanochrome is a one-bit nod to Nyan Cat | `Resources/Widgets/Nyanochrome` |

The Windows 7 icons come by way of the B00merang-Artwork GTK theme, which ships without a
licence file of its own; that, too, is recorded in the theme's `CREDITS.txt`.

## Drawn or written for RetroMac

The crash screens (blue screens, Stop errors, ScanDisk, CHKDSK, the update screens, the
kernel panic curtain), the synthesised sounds (the hard disk, the Zip click, the floppy seek,
Defrag's drive), the theme media players, the Defrag simulation, the widgets, the dock and window
chrome drawing code, the pattern tiles' re-creations where noted, and the README's screenshots
are RetroMac's own. The wording on the crash screens quotes the original messages because a
blue screen that says something else is not a blue screen.

## If you hold rights in something here

Write to the maintainer through [klotzbrocken.de](https://www.klotzbrocken.de) or open an
issue on [GitHub](https://github.com/klotzbrocken/RetroMac/issues). Say which files, and the
files come out in the next release; no argument required. The same address takes corrections
to this page, which is kept as accurate as one person's memory of where things came from allows.
