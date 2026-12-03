---
name: theme-screenshots
description: Screenshot set of RetroMac themes in three variants (clean desktop; main menu open with the pointer on the dock; TextEdit window under the theme's title bar, the Read Me and the main menu). Use whenever Maik asks for screenshots, a screenshot set, or pictures of one or more themes.
---

# Theme screenshot set

Maik wants every theme in three variants:

1. **clean**: the desktop only.
2. **menu**: the theme's main menu open (Start menu, K menu, Apple menu, GEM's APPS) and, on dock themes, the pointer resting on a dock item (magnification and label).
3. **windows**: an empty TextEdit document under the theme's title bar, the theme's Read Me (About screen) and the main menu open.

## Run

```bash
.claude/skills/theme-screenshots/shoot.sh <outdir> <theme-id> [<theme-id> ...]
```

- **Theme IDs** are the `"id"` in `Resources/Themes/*/theme.json`.
- **Output:** files land as `<outdir>/<Bundle>-1-clean.png`, `-2-menu.png` and `-3-windows.png`, 2940 × 1912 from the built-in display. Use the scratchpad as `<outdir>` unless Maik names a place, and send the pictures with SendUserFile.
- **Long runs:** each theme takes about 40 s. Run longer sets with `run_in_background`.
- **Dock item:** `RETROMAC_SHOT_HOVER=<n>` picks the item the pointer rests on (default 3).

## How it works, and what it needs

- **Dev app:** the script runs `/Applications/RetroMac Dev.app`. Run `./build.sh debug` first if the code changed.
- **Restarts:** it starts the app once per variant, using QA hooks in `AppDelegate`:
  - `RETROMAC_AUTOACTIVATE_THEME` turns the theme on.
  - `RETROMAC_OPEN_START_MENU` opens the theme's main menu.
  - `RETROMAC_HOVER_DOCK=<n>` puts the pointer on dock item n.
  - `RETROMAC_OPEN_README` opens the Read Me.
  - `RETROMAC_ONLY_APPS` limits which apps get taskbar buttons and title bars.
  - `RETROMAC_QA_DELAY=<s>` delays the menu, Read Me and dock hooks.
- **What is captured:** only the desktop picture, the menu bar, RetroMac's windows and TextEdit. Maik's own windows never appear, and with `RETROMAC_ONLY_APPS` they also give no taskbar buttons or floating title bars. The floating launcher button is left out.
- **Themes that keep the Mac menu bar** (everything without `"hideMenuBarDefault": true`, including Mac OS and Atari TOS): the menu bar shows the frontmost app, so these are shot with the Finder in front.
  - RetroMac's start hands the front back to Claude, so the script brings the Finder forward after the start.
  - `RETROMAC_QA_DELAY=6` holds the menu, Read Me and dock hooks back meanwhile, because a later switch would close the opened menu.
  - macOS allows this only while Claude is the frontmost app. If Maik is in another app, the script prints "waiting for the Finder in front" and waits up to 5 min: tell him "Cmd-Tab zum Finder".
  - Ask Maik not to use the Mac during the run (about 45 s per theme), since a click elsewhere takes the front. If the Finder loses the front, the script tries the variant again, up to three times.
- **TextEdit:** the script opens an empty document, places it at the right, beside the centred Read Me, closes it without saving and quits TextEdit if it was not running before.
- **Settings:** afterwards it puts back the theme and the boot-screen setting (it sets `bootPhaseMode desktop` while shooting) and quits the dev app.

## Never

- Click, type or move the pointer on Maik's screen. Everything goes through the QA hooks.
- Capture the whole screen with `screencapture`. It shows Maik's private windows.

## Before sending

Look at each picture and tell Maik:

- **Personal details:** the Apple menu says "Log Out Maik Klotz", Windows Me's Start menu "Log Off Maik Klotz...", the K menu's Applications lists his installed apps, the Mac menu bar shows his status icons, and drive icons show his volume names.
- **What did not come out as intended:** for example a menu that closed, or a boot picture still on screen.

## Showcase: one picture per theme, plus an overview page

When Maik wants a single shot per theme (main menu open, Read Me, and a window with a title bar):

```bash
.claude/skills/theme-screenshots/showcase.sh <outdir>/showcase <theme-id> [<theme-id> ...]
python3 .claude/skills/theme-screenshots/overview.py <outdir> <outdir>/overview.pdf
```

- **Windows themes:** Start menu, the Read Me at the right (`RETROMAC_README_RIGHT`) and My Computer (`RETROMAC_OPEN_EXPLORER=`). Windows 3.1 shows Program Manager plus File Manager bottom-left (`RETROMAC_EXPLORER_AT=40,470`).
- **All other themes:** the main menu, the Read Me and an empty TextEdit document under the theme's title bar.
- **Run in halves in the foreground**, 17 themes at most per call (about 25 s each); one background run stopped after the first theme.
- **Overview:** `overview.py` lists the 30 OS themes with year and name (a new theme needs a line there) on a 16:9 page, and the four custom themes smaller in a column on the right.
- **No menu:** System 6 and Mac OS 9.2 Classic have no themed Apple menu, and Halloween, Futurama and both Maiks Favourites have no main menu ⌃Esc could open. Their shots show no open menu.
