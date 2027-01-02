# Changelog

All notable changes to RetroMac are documented here. For older releases and the
downloadable DMGs, see the [GitHub Releases](https://github.com/klotzbrocken/RetroMac/releases).

## Unreleased

### New
- **Programs that ask for attention, as each system showed it.** Under Tiger, Snow Leopard, Mountain Lion and Mavericks the icon bounces in RetroMac's dock. In the Windows taskbars the program's button flashes: pressed and raised under 95 and NT 4.0, in the selection colour under 98, Me and 2000, in orange from XP on, and from 98 on it stays lit until you go to the program. A hidden dock or taskbar comes out for it. Mac OS X 10.0 and the systems without such a dock show nothing, as they did. If you turned the Mac's Dock bouncing off, RetroMac keeps still too.

### Fixes
- **The Mac's Dock stays away when a program asks for attention.** Hidden under a theme, it still pushed the bouncing icon in from the screen's edge. Your own setting comes back with the Dock.
- **Badges without Accessibility.** The numbers on icons of running programs come straight from macOS and no longer need the permission. Only a program that is not running, such as the App Store with its updates, still does.

## 3.5.1

### Fixes
- **All Programs under Windows XP · Aqua and Windows XP · BeOS.** The list closed before the pointer could reach it, as the way there led over the rows of the right column. It now lies on that column as in Windows XP, and lists in this menu open and close under the pointer after XP's 0.4 seconds; a click still opens them at once.

## 3.5

### New
- **Windows XP · BeOS and Mac OS X · BeOS.** Two more desktops that never existed. In both BeOS R5 decides how it looks: a yellow tab only as wide as its title, with the desktop showing beside it, plain gray panels, dark selections and icons drawn in BeOS' angled perspective, documents by their kind included. Under the first, Windows XP decides how it works: Start menu in two columns, Quick Launch, one button for each window, the tray, My Computer with its drives in groups, the task pane and the address row, and the buttons at the right; the picture in the tab is the window's menu. Under the second it is Mac OS X 10.0: the menu bar with the Be sign as its system menu, the Finder with its toolbar and three views, the Dock with magnification and the genie, and the buttons at the left with their signs under the pointer. Clock, Calculator, Notepad, CPU Monitor, Run, the Task Manager and other programs' title bars follow.
- **What if.** The desktops that never existed have a place of their own in the Themes menu, in Settings and in setup, before Other: Mac OS X · Luna and Windows XP · Aqua moved there. Quick Access has a fourth tab for them; the tabs you already have stay as you set them.
- **A theme without its dock.** Settings ▸ Complete the look ▸ Dock & taskbar (Taskbar & Start menu under the Windows themes) ▸ Use the Mac's Dock keeps the theme and leaves its dock or taskbar out; the Mac's own Dock stays where it is and takes the minimised windows ([#20](https://github.com/klotzbrocken/RetroMac/issues/20)).
- **A theme changes softly.** The old desktop fades to black, the switch happens in the dark behind a line that names the theme, and the new desktop fades in, about a second more in all, a little longer where the Finder has to restart; Escape ends it at once, as it ends a boot screen; a boot screen, where one is on, covers the switch as before. The new desktop starts bare: all open windows, RetroMac's own included, go minimised into its dock or taskbar. Nothing is closed, hidden programs stay hidden and full-screen windows stay on their Space; without Accessibility the programs are hidden instead, and so is a program whose window cannot be minimised, such as an Open dialog.

### Fixes
- **Two crashes.** A help tag in some theme bars and menus could be read after it was gone, and a theme shown on chosen Spaces only could stop RetroMac over a window that had never been on screen.
- **Windows and the Workbench's screen bar.** A maximised window of RetroMac's own and the title bars drawn on other programs' windows no longer go under it.
- **Windows under the dock.** A window maximised a second time stayed under the theme's dock or taskbar, and when Accessibility was allowed only after RetroMac had started, the programs already open were not kept clear of it until they or RetroMac started again ([#22](https://github.com/klotzbrocken/RetroMac/issues/22)).
- **Fewer restarts at a theme switch.** Going to or from the classic Mac themes restarted the Mac's Dock and the Finder up to three times in a row; the hidden Dock is now left alone and the Finder restarts once at most.
- **Light and dark on Automatic.** On a Mac set to Automatic, choosing Follow System or turning a theme off could bring back last night's dark in the middle of the day. macOS now decides by the time of day.

## 3.4

### New
- **Mac OS X · Luna.** The counterpart of Windows XP · Aqua, and as fictional: Mac OS X 10.0 decides how it works, Windows XP how it looks. One blue menu bar at the top shows the menus of the program in front; the flag in its green corner opens the system menu. Windows have XP's blue bar and frame with close, minimize and zoom at the left and the button at the right that puts the toolbar away. The Finder shows the Mac's real disks and folders as icons, list or columns under a toolbar with Back, Location, Computer, Home, Applications and Sherlock. The Dock is blue, with a white triangle under every open program, magnification, the genie, your Documents folder and the Recycle Bin as Trash; hold a program for its windows, Show In Finder and Quit. It stands under Other and leaves the settings of Mac OS X and Windows XP alone.
- **Windows XP · Aqua.** A desktop that never existed: Windows XP decides how it works, Mac OS X 10.0 how it looks. The taskbar is white porcelain with the blue apple as Start, Quick Launch, one button for each window and a list behind » for those that do not fit; the Start menu has XP's two columns in white; the signs at the right show the Mac's real network, volume, battery and drives, and eject a drive. Windows carry the three gems at the left with their icon beside the title, a double-click fills the screen above the taskbar, and a minimized window flies as a genie into its own button and out of it again (a second click on the way turns it back). My Computer, Run, the Task Manager, Alt+Tab, the volume slider and the Shut Down question have the same look. It is marked as a concept, and the settings of Windows XP and Mac OS X neither change it nor are changed by it.
- **Stream Deck.** An iPhone or iPad in the same Wi-Fi can be a Stream Deck instead of a TV: the Remote Play window, now TV & Stream Deck, starts an invitation as TV & Radio or Stream Deck, and each connected device switches between the two from the Mac or from itself, its TV's station and settings kept while it is a deck. The deck has six app keys, Shader and Live Wallpaper (one at a time), Rescue Desktop, Crash, four theme favourites, the time and a 25-minute timer that runs on the device. It controls the Mac only after the Mac allowed it: the device shows a six-digit number, the Mac's window the same number with Allow and Deny, and Crash is allowed separately, off unless ticked. Saving a new Key Layout (six apps and four themes for every deck, a pick that another key holds swaps the two), Revoke Control, locking the Mac and disconnecting take the control back. A repeated command runs only once, and a crash the deck started ends when its connection does. The deck looks like the Mac's theme in 23 designs, Windows 3.0 to 7 and System 6 to Mavericks, or neutral or any of them by choice under View. The connection is unencrypted like the TV's, so use it only on your own network.
- **Paper.** A new effect under its own menu line between Shader Presets and Shader Options makes the screen look like paper: a still paper grain and tone laid over the screen, click-through and without screen recording, and macOS's own grayscale filter for the desaturation, in five profiles (Classic, Sepia, Kaleido, Gallery and Matte, the first start), each keeping its own paper tone, warmth, grain and desaturation until Reset profile. Settings ▸ Shader ▸ Presets & Effects shows Paper with a live preview and its four sliders, Screen & Apps where it applies (all displays or one, which leaves the desaturation off since macOS's filter reaches every display) and the apps it pauses for while they are in front; the menu offers the profiles, Show Original and Resume Paper while it runs, App Exceptions… and Paper Settings…. A profile picked with the shader off only becomes the choice; the Shader switch starts it. Paper stays through a theme change, pauses while the Mac sleeps or is locked, needs no licence and is never used for a single window, the camera, the viewport or the TV. A color filter you turned on yourself is left alone and wins, and one you change or turn off while Paper runs stays as you set it until you turn Paper on again. If the one display Paper is set to is unplugged, Paper pauses instead of moving to the others, and it waits until the display is back or another is chosen; after sleep, a lock and another user's session it returns only once all of them are over.
- **Worn CRT.** A new Premium shader among the Broken Screens: an office tube after twenty years, still in use. The phosphor has yellowed and is weaker in two places, a loudspeaker has left its magnet stain in the upper right corner, and scratches, a wiped arc and dust sit at the rim, while the middle stays clear to read. Nothing in it moves, so it rests while the picture stands still, and the picture is not bent, so a click lands where it is seen.
- **Copland opens its own windows.** Under Mac OS 8 (Copland) the hard disk and folders no longer open in today's Finder, which stays one command away as Show in Finder: a folder opens in a D11E4 window with the number of items, the space used and the space available, one window per folder, and a folder that is empty, refused, gone or unreadable says which. File ▸ New Folder and Rename type the name in the turquoise field; the folder is made once, on Return, Escape leaves nothing and a taken name overwrites nothing. A selected icon is darkened with its name white on black, on the desktop and in the window, and the full Trash stays full. The Apple menu has its own list without Sherlock 2 (Find… is in the File menu), About This Computer names the theme and the real Mac apart, and Desktop Patterns shows the ten patterns with a preview.
- **Mavericks has its own lights and shelf.** Mac OS X Mavericks shared its traffic lights, small title bar and dock measures with Lion and Mountain Lion. It now has lights of its own, drawn for RetroMac after a 10.9 window, in five states: the three show their signs together while the pointer is over the group, only the held one darkens, losing the front cancels a press, and a button the window does not offer stays visible but faint. That holds in web apps, players, widgets and on other apps' windows. The dock's shelf follows a 10.9.0 dock: a thinner front face under a white edge, slightly flatter ends, a wide white running light set in the front and a fainter reflection. A dock icon also stops hopping when its program cannot start or quits first.
- **Mavericks uses every display, and its stacks are sharper.** With separate Spaces each display has the theme's menu bar, faint on those not in use, and with the dock's display on Automatic the dock comes to another one when the pointer pushes down again at its lower edge. A folder's pile in the dock is painted once, sharp up to the full zoom, instead of again at each size. On a side dock the open stack stands beside its tile and points at it.
- **Windows Vista has its own taskbar, Start menu and Explorer.** Vista borrowed Windows 7's measures. Its taskbar is now 30 points high with the orb standing above it, Quick Launch, one labelled button per window and a one-line clock; short of room it folds starters away, narrows the buttons, groups a program's windows and lists the rest. Resting on a button shows that one window. The Start menu has Vista's proportions, All Programs inside its column, the account picture that follows the pointer and a Sleep button; Computer groups the drives by kind, with Favorite Links, a folder tree and a list of recent pages. A new installation's Vista desktop starts with the Recycle Bin alone; existing desktops stay as they are.
- **Windows 7 shows the window behind the card.** Rest the pointer on one of the pictures above a taskbar button and that window alone stands where it really is, the others as glass outlines; move to the next picture and the view follows, leave and everything is as it was. Only a click changes windows. The arrow keys, Return and Escape work in an opened group. The Aero Peek switch now covers the strip at the right, Alt+Tab and the pictures. The stream player's card has Stop, Pause and Mute under its picture and says whether it plays. A new installation's desktop has the Recycle Bin alone, with the programs and games under All Programs.
- **Macintosh Glass.** Two new Lite effects give the screen a compact Mac's tube glass, without screen recording and drawn once: the picture falls off toward the edges and corners and the top has a soft sheen, while the middle stays as it is; Shader Options ▸ Intensity makes it fainter. Macintosh Glass keeps the colors, Macintosh Glass B&W turns on macOS's grayscale filter, which reaches every display and app.
- **System 6 has the Macintosh's own gray desktop.** It starts with a soft version of the one-dot checkerboard its boot picture already shows, and with Macintosh Glass B&W instead of B&W Noir, so its effect needs no screen recording and small or greyed-out text stays easier to read. Change Wallpaper also offers the sharp Original Gray and the former pattern; a wallpaper or effect you chose yourself stays.
- **Windows XP asks in its own window before it leaves.** Turn Off Computer and Log Off in XP's Start menu open "Turn off computer" and "Log Off Windows", drawn for RetroMac after XP's: Stand By, Turn Off and Restart, or Switch User (greyed out with the reason) and Log Off. Behind them the screen slowly turns gray, as it did then; that needs the Screen Recording permission, without it the screen stays as it is. Cancel has the focus, and Escape or another program coming to the front cancels too. Sizes and times are [Bevel95](https://github.com/madkmedia/Bevel95)'s measurements.
- **Windows 7's taskbar pictures move as they did.** They fade in and rise after half a second, slide over to the next button with their cards fading into the new ones, and fade out once the pointer is away. With Reduce Motion they come and go at once.
- **Two more Quake II wallpapers for the Windows Gaming PC 99**, after Dhabih Eng's pictures of 1997 ([sijun.com/dhabih](https://www.sijun.com/dhabih/)).

### Fixes
- **Each Mac theme writes in its own typeface.** Mac OS 9 is in Charcoal's letters now (Clio Sans '97 from clio.css, a free font traced from Mac OS 9's screen, with accented letters added), where window titles fell back to today's system font and menus to Chicago; desktop names, the Finder, Spotlight, Launchpad, folder pop-ups and error messages of the Mac OS X themes are in Lucida Grande, and System 6's names, small programs and Read Me in Chicago. The widgets and both Mac OS 9 Read Mes follow. Mac OS X · Luna keeps Tahoma, and Copland and System 7 their Chicago.
- **Shut Down and Log Off ask first under every Windows theme.** In the Start menus of Windows 95 to 2000, Me, XP and Longhorn 4051 one click sent the command to the real Mac without a question from RetroMac. Now the same question comes first that Vista and Windows 7 already ask (XP has its own window).
- **"Welcome to Macintosh." is written in Chicago.** The boot picture asked for the font by a name that does not exist and used the Mac's own bold; its picture now also comes up once like a tube, unless Reduce Motion is on.
- **Mavericks' empty desktop has its menu.** A right-click on it did nothing, as RetroMac hides the Finder's desktop and put nothing in its place; it now opens the same menu as under the other Mac OS X themes, on every display. Change Wallpaper also offers Galaxy and Lion beside the wave.
- **Vista's and Windows 7's desktops come without the Printer.** Settings ▸ Complete the look ▸ Desktop puts it there.
- **Windows 7's taskbar pictures keep to their window.** A group opened by a click stays until you answer it, instead of giving way to the next button under the pointer; a click on a picture never reaches another window of the same name or minimises one that came to the front meanwhile; closing one leaves the others open; and a jump list is no longer covered by a late picture.
- **A click into Windows 7's Start search keeps the text.** Only its × clears it.
- **Vista's and Windows 7's energy buttons do what they say.** The lock logged you out. Lock and Switch user are now greyed out with the reason, as macOS gives apps no supported way, and log out, restart and shut down name the real Mac and its consequences first, with Cancel as the default.
- **A removed disk no longer leaves an empty Explorer window.** The window returns to Computer; under Vista it says which disk went.
- **Dock folders that are gone say so.** A click on a folder or document that no longer exists did nothing; it now says the original is missing and offers Remove from Dock. An open stack also closes with a click into one of RetroMac's own windows, and choosing another display for the dock takes effect at once.
- **Copland's window parts react and fit.** The close, zoom and collapse boxes show their pressed picture and let go when the pointer leaves or the window loses the front; the scroll box is as long as it looks and reaches both ends; zoom stays on the window's own display. Titles, names and push buttons follow D11E4's bitmap letters and corners.
- **The shortcut for the menu bar works at the first press.** Under a theme that hides the Mac's menu bar, such as Windows Vista, the first press of "Toggle menu bar visibility" did nothing and only the second showed the bar. It also shows a bar you had macOS hide yourself, which it never did.
- **Hiding your Mac's own desktop icons is easier to find.** Settings ▸ Complete the look ▸ Desktop offered "Widgets" or "My desktop", which did not say so. The choice is now called Desktop icons, with Theme icons or My Mac's icons, and says that your own are hidden while the theme is on.
- **The themes' own menu bars follow the Mac's more closely.** Notification Center's icon in Mountain Lion's and Mavericks' bar did not open it on macOS 27, where another part of macOS now has the menu bar's items. An app that takes a moment to start gets its menus in the theme's bar once it has them, instead of leaving the Mac's bar there until the next click. While a background helper is in front, the bar keeps the menus of the app the Mac's menu bar belongs to.
- **The Mac themes' own menu bar has a switch.** System 6, System 7.1, Copland, Mac OS 9 and the Mac OS X themes draw their bar over the Mac's, which covers the Mac's status items, and nothing turned that off. Settings ▸ Complete the look ▸ Desktop ▸ Menu bar now has "Theme's own menu bar": off keeps the Mac's menu bar. "Tint the menu bar" is offered only where the tint shows, which it did not under the theme's bar.
- **macOS's color filter comes back as it was.** B&W, Amber and Green Lite and Paper now share one owner of the filter: it keeps your own setting from before the first change, including the grayscale strength, across switching between them, leaves a filter you had on alone, lets go without a restore when someone else changes it meanwhile, and after a crash the watchdog or the next launch restores it, only while the filter still shows RetroMac's change. macOS sometimes put part of the older state back when two changes came within a tenth of a second, which could leave the screen gray with every effect off; each change is now read again a second later and repeated if needed.
- **The Printer no longer lies on the Trash.** With several disks on the desktop the column under System 7.1 and the other themes with the Trash in the bottom corner was full, and the Printer, or the last icon of the column, took the Trash's place and hid it; it now goes to the next column.
- **The traffic lights stay on while a window is resized.** Under Snow Leopard and the other themes with their own lights, the lights went off a window for a moment after each resize, until their place was measured again; the old place now holds until the new one is known.
- **Other apps hear of a new look only when there is one.** With Match appearance on, RetroMac set light or dark and the accent colour again each time it applied the theme, also after a changed setting or display, and told every open app to take on its colours again although nothing was different. It now writes and announces only what differs.
- **Amber and Green Lite tint as they should.** They handed macOS the hue and strength as the wrong number type, so macOS stored a value of almost zero instead of amber or green, which also broke the Color Tint settings in System Settings.
- **Remote Play's intensity slider works.** Its code sat inside a comment, so the picture filter's intensity never changed from the device.
- **The title bars' real traffic lights stay covered.** With the experimental title bars or a theme's own lights on, the Mac's lights flashed for a moment at each tab switch, as in Safari, which raises its window over RetroMac's cover. The cover now stands above the window in front while nothing else lies over that spot, and a new tab takes over the last one's cover until its own is ready.
- **The title bars answer the first click.** A click on a button or a double-click left a drag half begun, which held up the next move under the menu bar; and after a failed look at the real lights an invisible cover could catch a click. A title now follows a tab or document change in the same window, and moving a window costs less work.
- **RetroMac's own windows look inactive behind others.** Under NeXTSTEP, System 6, System 7, Mac OS 9, Windows XP and Windows 7 they always looked like the front window.
- **RetroMac's own windows minimise into the Dock.** Under Mac OS X 10.0 to 10.6 the Finder's and the folders' windows went into the hidden Mac Dock, where nothing brought them back. They now get a tile beside the Trash like other apps' windows, and a click brings them back.
- **Yellow and green do what the Mac's did.** Under Tiger and Snow Leopard yellow on Retro TV and on folder windows minimises instead of rolling the window up, and green on Retro TV switches between the window's size and one that fits what plays. The Finder there has the pill that puts toolbar and sidebar away.
- **Retro TV's full screen shows the picture alone** in a theme's drawn frame too, and a double-click on the picture leaves it.
- **Snow Leopard's dark dock has a dark rim** instead of a light grey one, and a rolled-up Mac OS 9 window has its lower edge.

## 3.3.1

### Fixes

- **The Mac's Dock no longer shows up under a theme's dock or taskbar.** 3.3 shrank the hidden Mac Dock to its smallest for Mission Control, and every new size brought it back out, tiny under RetroMac's dock until the pointer at the screen edge magnified it (8 of 8 launches). The Dock now keeps its own size (a Mac that still has the small one gets its size back), and RetroMac checks every two seconds whether the Dock is out anyway and puts it away, at most three times until it is hidden again, so Mission Control is left alone. In Mission Control the Mac's Dock shows at its own size again.

## 3.3

### New
- **Remote Play (Premium).** Retro TV on an iPhone, iPad or another computer’s browser in the same Wi-Fi: the Remote Play icon in the flyout opens the RetroMac TV window with a QR code, the device scans it and plays at once, muted until its first tap. The picture sits in a TV set that matches the theme, one of ten (an aluminium iMac under Snow Leopard, a wooden living-room set and more), turned to portrait when the device is, or the screen alone if you prefer. Each device gets its own station, picture filter and orientation, the window lists them with a live preview and disconnects one or all, and a code is valid for two minutes. The stations are your Retro TV bookmarks with HLS addresses, fetched over https where a bookmark says http; the connection is unencrypted, so use it only on your own network.
- **MacAmp in RetroHub.** RetroHub's apps offer alexrel's MacAmp, Winamp 2.95 rebuilt in Swift with every classic skin, internet radio, the Media Library and MilkDrop; it has no Developer ID, so RetroMac asks before installing it.
- **Windows 3.0.** A new theme shows Windows 3.0 (May 1990) as it looked on first start (Lastenheft 65): a grey desktop, Program Manager centred with a tenth of the screen above it and Main open with its seven programs, File Manager's name chosen, Accessories and Games as icons below on the white work area with its yellow dots, and every title navy and teal checkered when active, all measured from the 640 × 480 templates and scaled to the screen (1.5 points a pixel on a 1440-point screen, 2 from 1800). The icons are Windows 3.0's own; Paintbrush and Solitaire open the web versions from 98.js.org, Notepad, Calculator and Clock RetroMac's own, and Terminal, Recorder, PIF Editor and Reversi stay greyed, as nothing on the Mac answers to them. It starts without a boot screen and plays no 3.1 sounds. Every installed program is reached through Applications… at the end of the Program Manager's control menu: a group window that opens on demand with Office as it was in autumn 1990 (Word 1.1, Excel 2.1d and PowerPoint 2.0 in their own icons) and the other standard apps of today first, then the rest of your programs alphabetically and the Retro-Printer, and is gone again when closed. The arrow keys move between the icons and Enter opens one; a StartUp group never starts anything here. Its Task List is 3.0's own, framed in the title's checkerboard with the bold system font, listing the programs in the order their windows lie on screen and the Program Manager last; End Task asks first with the program's name, and a program that has quit since the list opened is never swapped for another. File → Run… opens 3.0's Run dialog: a starter's name or DOS file name (NOTEPAD.EXE), an installed app or a path opens, Browse… picks from Applications, Run Minimized is offered where the Mac can keep the program hidden, and anything else stays in the line with 3.x's "Cannot find file" message. While either dialog is open, the Program Manager's titles turn white.
- **Alt+Tab as Windows had it.** In Windows 95 to XP and Longhorn 4051 the window switcher's keys (⌃⌥Tab unless changed in Settings ▸ Shortcuts) bring up Windows' own panel while they are held (Lastenheft 64a, W02): a grey raised panel, or XP's Luna one, with the theme's icon for every window front to back and the minimized ones after them, the next one framed, its title in the sunken line below, 7 columns and 3 rows at most and scrolling on by rows. Each press moves on, Shift goes back, letting go brings the window forward and a minimized one back, a quick press switches at once without the panel, and Esc cancels. Its size follows the XP references (330 × 193 with 21 windows, 322 × 160 in Luna with 12). Vista and 7 show Windows Flip instead: one glass panel (Basic's solid blue without glass) with the title on top, a picture of each window with its program's icon at the corner and the desktop as the last target, sized off Vista's (736 × 168 with five), up to 7 a row and more rows below; 7 also peeks after half a second, the chosen window alone on the desktop and the others as glass outlines. Pictures and Peek only with Screen Recording already granted, otherwise the icons stand in. With ⌘ added to the keys (Windows' Win+Tab) Vista and 7 show Flip 3D: the desktop behind, the windows as a stack in perspective at their own sizes, the current one in front at the lower right and the others up and to the left, each hanging from its left edge so a small window behind a large one still shows, each press turning the stack and letting go taking the front one, the mouse wheel turning it too and a click taking a card; ⌃⌘ with the same key (Ctrl+Win+Tab) keeps the stack open once the keys are let go, Tab and ⇧Tab or the wheel turning it, Return or a click taking a window and Esc or a click beside the cards closing it, as Vista's Quick Launch button Switch between windows does, which leads Vista's Quick Launch in a drawn icon of three turned windows; only with glass and Screen Recording, otherwise Flip.
- **The taskbar's own menu.** A right-click on the free taskbar of Windows 95 to 7 opens that Windows' menu in its words and order (Lastenheft 64a, W07): Cascade, Tile Horizontally and Vertically (Vista's and 7's Show Windows Stacked and Side by Side), Minimize All Windows up to 2000 and Show the Desktop from XP, one Undo of the last arrangement, Toolbars with Quick Launch from 98 (7's Superbar has none), Task Manager where RetroMac has it and Properties; on the clock Adjust Date/Time comes first. Windows arranges the open program windows in the screen's free area, beside RetroMac's taskbar. 95 to 2000 draw it in their grey menu. RetroMac's own rows moved into a RetroMac Taskbar submenu at the foot, without the Dock heading.
- **Windows' own tray pictures.** Every Windows from 95 to 7 shows the speaker, the network and the battery from its own modules, 16 pixels as extracted (Lastenheft 64a, W08a). 95, NT 4.0, 98, the Gaming PC 99 (98 SE) and Me show no network, as they only had a dial-up icon; 2000, XP and 4051 their LAN monitor (XP its wireless one on Wi-Fi), Vista its monitors with the globe and 7 its LAN screen or one to five bars, never full bars without a known signal. Vista's and 7's speaker follows the level, with no red sign at zero, and XP's, Vista's and 7's overflow button is the original one, XP's in its Luna colour.
- **Windows 95 on a PC of its time.** Theme extras for Windows 95 have a hardware simulation, off unless turned on, with its processor (486 DX4-100 to Pentium II 233), memory (8 to 64 MB), graphics card (Standard VGA at 16 colours, S3 Trio64 at 256, Matrox Millennium at High Color) and IDE disk (540 MB to 2.1 GB) to choose; the Pentium 120 with 16 MB, a 1.08 GB disk and the S3 Trio64 is the one measured, and the others wait longer or shorter from it. On the Pentium 120, RetroMac's own Explorer reads a folder for 300 ms the first time and from memory after that, My Computer looks for its drives for two seconds once, and Notepad takes half a second to its caret the first time, with the hourglass after 150 ms; the disk is heard through the drive sound and seen on a disk light beside the speaker in the taskbar, whose menu (also Shift+F10 once it is clicked) has the hardware information, a restart of the virtual PC (POST and Windows' start once more, the Mac and its windows untouched) and the setting. The Award POST, setup and hardware information show that PC instead of the Mac, and with Quick POST off it boots as long as one did: the Windows logo 11 seconds after the first readable POST, the desktop at 30, the logo in 4:3 with black at the sides and its strip moving on, the monitor dark for 700 ms at each change of signal, and switched on cold its picture comes up with the brightness while the Trinitron degausses. Theme extras show the PC's beige case: its power button starts the whole thing in the small preview, long POST, logo and a desktop at work with My Computer, C:, Program Files and Notepad, the case's POWER and HDD lights with it, without saving anything or touching a real file. A picture file's "Open in RetroMac Preview" in the Explorer shows it in the graphics card's colours, 16, 256 or High Color (two test pictures are put in Pictures/RetroMac, never over a file there): two side by side share Windows' palette of 20 fixed and 236 free colours, the one in front gets its colours and the other makes do with what is left, redrawn from the untouched file at every change. Nothing else waits: the Mac, its apps, its files and the Open and Save dialogs are as they were. Notepad no longer reloads when it is opened again, so nothing typed is lost.
- **Show, Hide Others and Open at Login in the dock menu.** A hidden app's menu offers Show instead of Hide, Option turns Hide into Hide Others, and the Options submenu of 10.5 to 10.9 has Open at Login again, ticked when the app opens at login.
- **The dock in full-screen apps.** In a full-screen app the dock was hidden outright while the Mac's own stayed parked, so there was no dock at all. It now waits out of sight and slides in at its edge, as the Mac's Dock does there.
- **The printer is an LQ-850 at work.** The Dot Matrix Printer window (document 61) shows a desk printer after the Epson LQ-850: the paper comes up behind the platen band by band while the head crosses the columns actually struck, on the same clock as the sound. ON LINE pauses a job at the end of its band and resumes it there, jobs that come meanwhile wait in order, and off line FORM FEED, LINE FEED (held, six lines a second), LOAD/EJECT, the platen knob and the paper lever move the paper; the lamps show power, ready, paper out and on line. The case has the photograph's proportions, its panel small at the right of the front flap; the key under the pointer or the focus is named with its state beside the printer, and the free field above SelecType, or the whole panel when it is too small to hit, opens it at full size. The SelecType keys set FONT, PITCH and CONDENSED for a test page that goes through the same dots and sound and gives the document back afterwards, Preview shows the whole page to scroll and zoom, the queue and settings open from a button in narrow windows, and closing the window asks before it cancels jobs. The output stays RetroMac's nine-pin simulation.
- **Windows sounds, to download.** Settings, Sounds, and the Startup sequence page of a Windows theme in Complete the look fetch Microsoft's own recordings of Windows 3.1 to 7 once on your click (8.5 MB, not part of RetroMac) and plays them under the Windows themes: start-up after the boot screen, shut down when the theme goes off or RetroMac quits, log on and off when the Mac is unlocked and locked, a device in and out, and the Recycle Bin emptied, each one switched on its own, and every theme only with its own version's sounds, where that version had them. The Recycle Bin on a Windows desktop can be emptied from its own menu now.
- **A printer on the desktop.** Every theme with a desktop of its own puts a Printer beside its icons, and Complete the look, Desktop, switches it off or, on the empty desktops of NeXTSTEP, CDE, IRIX, QNX and Mavericks, on: it opens RetroMac's dot matrix printer, never the Mac's print queue, takes a free cell, keeps its place and its choice per theme, and goes again with Remove without touching anything else. Every theme draws it in its own style; the Atari keeps it on its GEM desktop and Windows 3.1 in Program Manager's RetroMac group, beside its Print Manager.
- **Firefox in the theme's colours.** Under Snow Leopard and Windows 95, 98, Me, NT 4.0, XP, Vista and 7, the new Match Firefox option in Complete the look gives Firefox the theme's frame, tabs and toolbar through RetroMac's own add-on, follows when the theme changes, pauses when you pick another Firefox theme yourself, and leaves Firefox without a second RetroMac title bar; Firefox learns only which theme is on.
- **Two more broken screens.** Pixel Errors lays short, offset bright lines over the midtones in one corner of an LCD, strongest on blue and cyan and next to nothing on black and white; LCD Image Retention leaves the faint ghost of a taskbar, or of a menu bar and a dock, that fades by half every 25 seconds and is gone after two minutes, without recording the screen.
- **Six more themes bring their pointers.** Windows 98 in its standard scheme and the Gaming PC 99 take Windows 95's, which 98 kept; Longhorn 4051 takes XP's; KDE 1 and Solaris 8 the core X11 pointers from X.Org's cursor font; BeOS the hand and its kin from Haiku.
- **Fifteen everyday apps look the part in every theme.** Firefox, Webex, Zoom, Cyberduck, VLC, JDownloader, 1Password, WhatsApp, Spotify, Gemini, Things 3, Obsidian, Notion, AppCleaner and CleanMyMac get an icon of each theme's time in all 35 themes: the app's own icon of that era where one existed, otherwise drawn in the theme's style.
- **Mac OS X: minimised windows get tiles of their own,** beside the Trash, the window in small with its app's icon in the corner, as the Dock had them; a click brings the window back out of its tile. Going and coming back, the window bends and pours like the genie in half a second, slowing into the tile as Snow Leopard's did, and the window is live again the moment it lands, unless Reduce Motion is on. From Snow Leopard on, Settings ▸ Look offers "Minimize windows into application icon", as 10.6 did.
- **Dark versions of Mac OS X 10.0, Snow Leopard and Mavericks.** A new Appearance setting under Settings, Complete the look, Windows & appearance offers Light, Dark and Follow System. Light stays the default, as the systems shipped; the dark looks are RetroMac's own design, and each theme remembers its choice.
  - **Indigo Aqua (10.0):** pinstriped ink blue, a glossy blue selection and a flat blue dock whose dark triangles stand on a lighter strip of glass.
  - **Graphite (Snow Leopard):** satin graphite bars and a smoked glass shelf with a bright front edge and short reflections.
  - **Slate (Mavericks):** petrol slate bars and satin glass that lets the wallpaper's wave through.
  - The choice covers title bars, menus, the menu bar, the dock, its stacks, the desktop widgets, Spotlight, Snow Leopard's Finder, About This Mac and the Read Me. Windows behind lose gloss and colour. With macOS's Reduce transparency the same materials are opaque.
- **Complete the look.** The first page in Settings now holds everything that belongs to a theme. A small desktop shows every choice at once, and nothing on your Mac changes until Apply. Discard drops it all, and leaving with open changes asks first.
  - **Desktop:** RetroMac's widgets or your own Finder desktop, which no longer lie on top of each other; which widgets and icons, and the background with a picture and a position for each.
  - **Dock, taskbar and Start menu:** size, place and behaviour, and the pinned items in their order, with icons of your own.
  - **Windows & appearance:** the colours of Windows XP, Vista and 7, Light and Dark, title bars, and what the theme changes in macOS itself.
  - **Startup sequence:** firmware, boot screen and chime for this theme with a preview in the small desktop, and the BIOS setup, which can be used right there.
  - **Theme extras:** what only this theme has, and the apps and games that fit it, installed and set up in place. A game asks how you want to play it: with the files of your own copy, or the shareware or demo where there is one.
  - **Themes** can be switched on the page. Each keeps its changes until you apply or discard them. Every option says whether it is for this theme or for all of them.
- **New theme: Windows Gaming PC 99.** A Windows 98 SE as it stood under many desks in December 1999, next to the Windows 98 theme and with settings of its own.
  - **Desktop:** the system's icons, nine games and nine tools in columns on the left, over the Quake II wallpaper. They can be reached with the arrow keys. My Computer and My Documents open your Mac's files in the Windows 98 Explorer, Network Neighborhood opens the Mac's network.
  - **The games start on your Mac** once they are set up; until then a double-click opens the setup, which asks for the files of your own copy and installs the engine with them: vkQuake, Yamagi Quake II, Xash3D FWGS for Half-Life, DevilutionX for Diablo, ScummVM for The Curse of Monkey Island, OpenXWA for X-Wing Alliance (Apple silicon) and OpenTS for Tiberian Sun. Quake and Diablo also install their shareware, Quake II its demo. StarCraft is Blizzard's own Mac version, through Battle.net. Age of Empires has no Mac version yet and opens nothing.
  - **Norton Commander, Netscape and Winamp** open Nimble Commander, Reframe in Netscape's look and Ferramp, or offer them when they are missing.
  - **Norton Utilities, Regedit, GameSpy 3D and Nero** can be used, on that PC alone: nothing of your Mac is read or changed. In Regedit you create, rename, change, find and delete keys and values, which are still there the next time, and "Restore Registry" brings the first state back. GameSpy 3D 2.08 opens with the session from its own help file and lets you change sources and filters, sort, refresh and add servers. Nero puts compilations together, saves them and burns them in a simulation. Norton Utilities, in its own silver frame, runs its tools from WinDoctor to Speed Disk. Tweak UI opens on its Mouse page, to look at like the 3dfx and DirectX tools and the Recycle Bin.
  - **SiSoft Sandra** opens from the desktop and the Start menu with its 46 modules and reports that PC: an Athlon at 750 MHz, 256 MB, a Matrox Millennium II and two Voodoo2 cards in SLI. Settings, Complete the look, Theme extras changes its hardware, from the processor to the drives, to that of the PC you had, and Norton Utilities and Regedit report the same one. Nothing is read from your Mac.
  - **Wallpapers:** twelve, from Quake II and Diablo to 3dfx, Matrox and AMD, marked as from the period or modern. Each is shown whole on any screen; "Position" in Settings, Complete the look, Desktop fills, centers or stretches it instead.
  - **Your Mac's programs** are in Start, Programs, "Programs on This Mac" and in Quick Launch.
- **Windows XP, Vista and 7 come in their own colours.** Choose them in Settings, Complete the look, Windows & appearance, or with "Customize Appearance…" in the desktop's right-click menu, which opens a preview with two windows, the Start menu and the taskbar. Nothing changes until Apply, which dresses open windows, taskbar and Start menu together, without setting the wallpaper or playing the boot again. Each system remembers its own choice.
  - **Windows XP:** Luna in Default (blue), Olive Green or Silver, from title bars, taskbar, tray and Start menu to Explorer's task pane. The Start button stays green.
  - **Windows Vista:** Windows Vista Basic, or Windows Aero in its eight glass colours. The taskbar stays black, and a maximized window's title bar darkens.
  - **Windows 7:** Windows 7 Basic, or Aero Glass in its sixteen colours, which also tint the taskbar and the Start menu.
  - **Glass colours:** Both Aero styles have transparency, intensity and a mixer for hue, saturation and brightness. macOS's Reduce Transparency draws the glass solid while it is on.
  - **Your current look stays** until you choose one. Other programs' title bars take the colour, but macOS cannot show the desktop through them where the program's own bar is solid.
- **System 6, System 7.1, Copland, Mac OS 9 and Mac OS X have their own menu bars.** Each draws the era's bar over the whole Mac menu bar, with the apple, the front app's real menus in the era's style (the Finder's on the desktop) and the era's right end:
  - **System 6:** a white bar with the black apple and its own Apple menu of desk accessories, and nothing at the right.
  - **System 7.1:** the balloon with the app's own Help, and the app's icon.
  - **Copland:** the keyboard flag, Help and the app's icon.
  - **Mac OS 9:** the clock, then the app's icon and name, with Help among the menus as in 8.5 to 9.
  - **Mac OS X (Cheetah, Tiger, Snow Leopard, Mountain Lion, Mavericks):** the era's bar, from 10.0's pinstripes to Mavericks' light grey, Lucida Grande with the application's name in bold, the blue selection, and at the right the clock (a click shows the date) and, from Tiger on, Spotlight; Tiger also has the Displays menu, showing the screen's resolution and opening the display settings. From Tiger on the bar shows Wi-Fi (AirPort in Tiger and Snow Leopard), the speaker with a volume slider and the horizontal battery with its level and charging bolt, each only where the Mac has it; Wi-Fi and the battery show their state and open their settings. Mountain Lion and Mavericks add Notification Center's list icon at the far right.
  - **Showing the Mac's bar:** RetroMac's icon at the right end shows the Mac's own bar, with its clock, Control Center and status items, until the pointer leaves the menu bar. When an app's menus would run under the right end, as on a display with a notch, the Mac's bar takes over.
- **The Windows taskbars show the network and the battery.** Windows 95 to Me and XP put the network icon before the messenger, with a red mark when there is no connection, and on a Mac with a battery its level; XP shows a monitor with radio waves over Wi-Fi. Vista and 7 draw signal bars over Wi-Fi, a monitor for a cable, the speaker as loud as the Mac is, and the battery. Longhorn's Sidebar shows the same in its tray. A click opens the Network or Battery settings, and the clock no longer takes clicks meant for these icons.
- **Every theme's preview in Settings is a real screenshot of it.** All 34 themes show the 3.2 screenshot set, with the theme's menu open, its Read Me and a window in its title bar, where some showed an old picture, a strip of the dock or a placeholder.
- **A pin dragged off a Mac OS X dock goes in a puff of smoke.** Let go away from the dock, the icon is removed with the poof Mac OS X played; the app stays installed and keeps running if it ran, and dragged back the icon keeps its place. Mountain Lion and Mavericks want it held off the dock for a moment first, so a quick slip does not remove it. Finder and the Trash stay.
- **Files dropped on the dock go where Mac OS X sent them.** Held over the middle of an app's icon, a file darkens the icon when the app can open it and opens in it on release; an app that cannot open it is no target and the drop does nothing. Let go between icons, the file or folder is kept on the right beside the stacks, as a reference that opens with a click while the original stays where it was. In Snow Leopard, files held on a running app's icon for a second open Exposé for its windows; resting on a window for half a second brings it forward so the drag ends in that window.
- **The Mac OS X docks' menus follow their generation.** A tile's menu lists the app's windows first, the front one ticked and a minimized one marked with a diamond, each brought back on its own. Below them Cheetah and Tiger have Keep in Dock or Remove from Dock, Show in Finder, Hide and Quit; Snow Leopard, Mountain Lion and Mavericks gather the dock settings under Options and add Show All Windows. Holding the Option key turns Quit into Force Quit, and Change Icon and the dock position sit in a RetroMac submenu. Holding a tile opens this menu, except in Snow Leopard, where it shows the app's windows in Exposé as 10.6 did.
- **Six more games in RetroHub's Games tab:** Half-Life, Diablo, The Curse of Monkey Island, X-Wing Alliance, Tiberian Sun and StarCraft, with the setup the Windows Gaming PC 99's desktop opens, under any theme.
- **Nimble Commander and twinc are in RetroHub's Apps tab.** Two-panel file managers run from the keyboard: one a Mac app, the other Walter van der Heiden's blue panels in a Terminal window, which RetroMac installs and opens there. "Complete the look" offers twinc under Windows 3.1 to XP and OS/2.
- **DOpusMac is in RetroHub's Apps tab.** Michael Braun's rebuild of the Amiga's Directory Opus 4 for the Mac, for Apple silicon. It is not signed with a Developer ID, so RetroMac asks before installing it.
- **OS/2 Warp 4's Programs folder is a Workplace Shell window.** It opens as an icon view with the Presentation Manager title bar, Folder, Edit, View, Selected and Help, and every installed app on white. The historical 32-pixel icons keep their pixels.
- **OS/2 Warp 4 gives 23 Mac apps icons of its time.** Finder, Safari, Mail, Photos, Notes, Calendar, System Settings, Music, Terminal and Codex now take theirs from the OS/2 icon collections and the Warp 4 desktop as well, and Microsoft 365 has one. Each has a second, smaller drawing for the WarpCenter, where Word, PowerPoint, Microsoft 365, Outlook, Pages and Numbers are redrawn to stay readable.
- **Hide the notch.** On a MacBook with a notch, Complete the look, macOS integration offers the resolution that stops below the camera, so the top of the screen runs straight across as on the computers the themes come from. It is off unless chosen, holds for the login session only, and the display gets its own resolution back when the theme goes off, RetroMac quits, or the next launch after a crash.

### Changed
- **A smaller RetroMac flyout.** Its switches and buttons moved into one row of icons at the foot: Settings, CRT Shader, Live Wallpaper, Crash Now, Desktop Companion, the Apple logo (each click the next style), Remote Play, Rescue Desktop and Quit. An icon is coloured while its function is on and grey while it is off, a padlock marks the Pro ones, and each names itself in a tooltip and to VoiceOver; Crash Now stays greyed in themes without a crash. The shader list shows above the row while the CRT shader is on.
- **Each Mac OS X Dock's own tile menu.** The tile menus of 10.0, 10.4, 10.8 and 10.9 now point down at their tile as Snow Leopard's do (Lastenheft 64b, M05): 10.0 and 10.4 a pinstriped Aqua menu in a light grey line with a little window before each title, starting at the tile as in a picture of the day, 10.8 and 10.9 Lion's light menu centred over it. 10.0 offers only what its pictures show (the windows, Show In Finder, Quit, Keep In Dock for a program not kept), 10.4 has Open at Login with its tick on the top level between Keep in Dock or Remove from Dock and Show in Finder. A dock at the side keeps the Mac's menu.
- **Snow Leopard's Dock menu is its own.** On a bottom dock the menu of an app now opens as 10.6 drew it, measured on a 10.6 screenshot: a near-black box in a light line with rounded corners and a pointer down to the tile, white Lucida Grande 12. It is RetroMac's drawn menu, so the arrow keys, Return, Escape and VoiceOver work in it, and Option shows Force Quit and Hide Others as the menu opens.
- **A second display has no menu bar under System 6 to 9 and Rhapsody.** Those themes turn Reduce Transparency on, so macOS's bar there stood solid and modern. It is now covered with the top of that display's own wallpaper, as a second screen of the day ran to its top; the Mac's bar comes through while the pointer is at the top or one of its menus is open, and in a full-screen app.
- **The menu bars of Snow Leopard, Mountain Lion and Mavericks take the wallpaper's colour.** Their bars were translucent: measured on reference shots, they take about half the hue of the wallpaper under them and keep their own brightness, so Snow Leopard's bar over Aurora is faintly purple. RetroMac drew them neutral grey; it now tints them the same way, across the bar as the wallpaper changes (after CopyCat).
- **Dock magnification, the genie and the Control Strip run with the display.** They move once per refresh of the screen they are on, 60 times a second here and 120 on ProMotion, instead of on a timer that ran at 120 and did every layout twice per frame on a 60 Hz screen.
- **The Mac OS X themes leave the Mac's minimise effect alone.** RetroMac plays the genie itself, under every Mac OS X theme and whatever the Mac's own effect says; only Reduce Motion turns it off. Writing Genie there fought the Scale RetroMac keeps while the Mac's Dock is hidden and restarted the Dock; an effect that was never set is removed again when the Dock comes back.
- **3.5 MB smaller.** Pictures, icons and a font that several themes ship identically are kept once and shared, as Tiger already shares Cheetah's.
- **Mac OS X 10.0 and Tiger: the pill shows and hides the toolbar,** as it did then, through the app's own Show/Hide Toolbar command (⌥⌘T). It no longer rolls the window up; Mac OS X had no such thing. A window without a toolbar has no pill, its hint says Hide Toolbar or Show Toolbar as the toolbar stands, and while the app has the command switched off the pill is dimmed.
- **Copland and Rhapsody minimise the way macOS does.** Their windows no longer zoom away to the top of the screen. Rhapsody's Applications window rolls up to its title strip in place, as DR2's File Viewer did, from its title-bar box, from the new Miniaturize Window in the Window menu or with ⌘M, and comes back the same three ways.
- **Less work in the background.** The dock badges, the list of minimised windows and the title bars pause while the displays sleep or the screen is locked. The dock badges also do less every two seconds. The list of windows behind the taskbars and docks follows the windows' own events and checks every five seconds only for one it missed, not every one and a half.
- **Lighter minimise.** The still that hides macOS's own minimise covers only the window and its way to the Dock, not the whole screen, and a window flying into its taskbar button is no longer photographed.
- **The WarpCenter is sharp on modern displays.** The OS/2 Warp word mark, the drive gauge and the clock are drawn at the display's own resolution in place of enlarged pixels, on a medium grey bar, and the programs' icons keep their pixels.
- **The WarpCenter can stand at the top or the bottom.** Choose it in Settings, Complete the look, Taskbar & Start menu; menus, desktop objects and zoomed windows follow. A new install starts with it at the top, as Warp 4 did; yours stays at the bottom until you move it.
- **OS/2 Warp 4's Find opens the Finder's search,** and Templates has a picture in the Warp menu.
- **Settings are tidied into four areas:** Complete the look, Shader, Features (Sounds, Webcam, TV & Streaming, Screensaver, Desktop companion, Games, Crashes, Favourite) and General (startup and language, Spaces and displays, shortcuts, permissions, recovery, about). Every option is still there, each in one place. The sidebar shows its symbols alone until you unfold it with the button at its top.
- **Hiding the menu bar or the desktop icons with the shader** lasts as long as the shader runs and no longer changes what a theme has chosen.
- **The Setup Assistant no longer asks about the macOS menu bar.** The theme picked at its end set the bar its own way, so the switch did not hold. Settings, Shader hides the bar for as long as the shader runs.
- **Ferramp is the Winamp of the Windows themes,** in place of Re:Amp: Jonas Millard's rebuild of Winamp 2 with equalizer, playlist editor and classic skins, which RetroMac installs from RetroHub. It is not signed with a Developer ID, so RetroMac asks first. An installed Re:Amp stays on your Mac and where you pinned it.
- **Every Apple and Windows theme has its logo in the menu bar's Themes menu.** System 7.1, Windows 3.1, Vista, 7 and Longhorn had none. NeXTSTEP no longer carries the 💯.
- **Internet Explorer has its light blue True Color icon in Windows 98,** on the desktop, in the taskbar and in the Start menu, in place of the dark one for 16 colours.
- **The Windows 2000 theme recommends Macsplorer first** in "Complete the look", the rebuild of its own Explorer.
- **The shader rests while the picture stands still.** It was drawn 30 to 120 times a second even with nothing moving on screen. Now a still picture is drawn once a second, and a change still shows at once. This helps the full-screen effects that do not move by themselves, zfast CRT, CRT Era and TFT Era among them, the same effects on the Live Wallpaper, and the LCD and Scanlines Lite overlays. Effects with flicker, grain or tape noise, the beam simulator and a fading afterglow run on as before.
- **Windows 2000 has the taskbar sizes of Windows 95 to Me:** Original (28 points), Standard (35, the new default) and Large (42). Icons, text, clock and Start menu grow with it, and the desktop while the sizes are linked. A size you had chosen yourself stays.
- **Quick Launch shows where it takes a program.** While you drag one over the taskbar in Windows 98, Me, 2000, XP, Vista and Windows Gaming PC 99, Quick Launch lights up, makes room even when it is empty, and shows a line where the program will go. Programs come from the Finder, the RetroMac desktop and the classic Start menu; one that is pinned already moves instead of staying put. Let go over the window buttons, nothing is pinned, and a document held over a pinned program opens in it or does nothing.

### Fixed
- **Moving to another disk keeps changed files.** A file or folder changed while it was being copied to another volume is no longer deleted afterwards: RetroMac keeps the source, puts the copy beside it and says so.
- **A floppy never falls back to an old state.** Its safety copy gets its name only once complete and is put aside after a successful write, so a crash or a failed clean-up can no longer bring back an older or half-made disk; with more than one copy left, RetroMac keeps both and refuses to write. Undo now records a floppy write only once it has really succeeded, with Windows 3.1's short names.
- **Importing a ROM again keeps the file you kept.** After "Remove (keep file)" a new import never deletes what lies in the library folder: the same game is taken up again, a different one gets a free name, and a failed copy says why instead of "already in your library". An unreadable library list is kept aside instead of being overwritten by an empty one.
- **Moving RetroMac to Applications is safe.** Another app of the same name there is left alone, the new copy is put in place in one step and the old one goes to the Trash only then, and RetroMac quits only once the moved copy has started.
- **Changed dock icons switch together.** Saving icons into a theme no longer leaves a mix of old and new ones after an error, and two apps whose IDs differ only by a dot or an underscore no longer share one icon file.
- **The TV window keeps playing when the shader changes.** Switching to or from None no longer restarts or rebuffers the station, and a website keeps its page; a late size report of the previous station no longer resizes the next one, an internet radio address without an extension now plays as a stream, and the window draws only when a new frame or a moving shader needs it.
- **The Windows start menu opens at once.** It shows the default picture right away and your account picture as soon as it is read, instead of waiting for it.
- **The printer's PDF link stays its own.** Turning the PDF Services link on or off no longer touches another app's link whose ID only begins the same.
- **No light line under the Mac themes' menu bar.** On a display with a notch macOS reports its menu bar a point shorter than it is (32 against 33 under macOS 27), so the bar RetroMac draws for Mac OS X, Mac OS 9 and Rhapsody left the Mac's last point showing as a light line; both now cover the bar's full height.
- **SETI@home's telescope in the theme's own menu bar.** In the Mac themes that draw their own menu bar the green telescope now sits there, left of the system's items, blinking and opening its menu as before, instead of in the Mac's bar behind it. It is now pixel art of the time, 16 by 16: a green dish with its feed and mount in colour for System 7 to Mac OS 9, and for Mac OS X one glyph in the bar's ink like the system's own menu extras, white while its menu is open.
- **Mission Control is macOS's own again.** RetroMac's menu bar and its Apple step aside while Mission Control is open, so its row of desktops shows in full. The Mac's Dock, which Mission Control always shows, is at its smallest while a theme hides it, so it lies wholly behind RetroMac's dock, and is put away again until it stays away (the size made it come out, also while it was still restarting at RetroMac's launch); its own size comes back on a Space without the theme, when RetroMac lets it go and after a crash.
- **The dock no longer stalls while something is dragged.** The Trash's state was asked of the Finder even during a drag, when the Finder answers nothing, and the dock could wait up to three seconds; the last answer now stands until the button is let go.
- **The classic menu bar follows a Mac menu bar set to hide automatically.** It stayed up for good and covered the top of full-height windows; now it comes down while the pointer is at the top or a menu is open and goes again, as the Mac's bar does.
- **The dock's Trash counts what was trashed on other disks.** With Full Disk Access it looked only in the home folder's Trash, so a file trashed from a USB stick left the dock's Trash empty while the Finder's was full.
- **Files dropped on the dock's Trash or a folder go there.** They were pinned as new icons beside the Trash instead. On the Trash they now go to the Mac's Trash, where the Finder can put them back; on a folder stack they move into it on the same disk and are copied onto another, Option copying and Command moving as in the Finder, with RetroMac's progress, replace question and Undo.
- **A dock list one build cannot read is kept.** RetroMac and RetroMac Dev share the list of pinned apps; a build that could not read it put the default apps over it, wiping the other build's pins. It is now kept aside beside the list, and every item that can still be read stays in the dock (as CopyCat keeps its own).
- **The classic Mac themes make windows opaque at once.** "Classic Finder" turned on Reduce Transparency only where System Settings shows it, so apps already open kept their glass; it now sets the switch the system reads too and announces it the way System Settings does, and a running Finder's sidebar turns solid on the spot (the way CopyCat does it). If macOS refuses the change, as a managed Mac may, RetroMac says so once and offers the switch in System Settings instead of leaving the windows glass unsaid.
- **Windows title bars no longer trail a minimised window.** Minimize in a taskbar button's menu, Aero Snap's Win+Down and KDE's taskbar now minimise through the bar's own button, so the bar leaves first instead of sitting over the shrinking window, and under Windows XP, Vista and 7 the whole window shrinks into its taskbar button as it did there, while 95 to 2000 keep their caption flying alone, no longer with the bar standing where it was for half a second; and a maximised or restored window's bar moves with it at once instead of following a moment later.
- **A theme with fewer pointers no longer keeps the last theme's.** Going straight from a theme with a full set to one with only an arrow left the other pointers of the first theme on screen; those are the Mac's again now.
- **A slow app no longer holds up the dock.** A click on its icon or its window asked the app on RetroMac's main thread, so the dock stopped answering until the app did. The app is asked aside now, and a click on another app meanwhile is not undone by its late answer. Which apps are running is also read aside, as macOS answers that slowly while an app comes to the front, and the dock's magnification stuttered meanwhile.
- **The dock's magnification eases out evenly.** A slow pointer in the empty margin beside the icons made it shrink faster the more the mouse reported, and turning back started from a size that was not on screen. Side docks also show their divider before the stacks and the Trash, and every divider moves with the icons beside it.
- **RetroMac's Applications window rolls back down where it was.** Rolled up and opened again, it came back with its top edge higher by the height it had lost.
- **⌘M reaches the right window.** RetroMac minimises only the window in front that wears its title bar; in a dialog, an app left out of the title bars or right after switching apps the app gets ⌘M itself, and a disabled Minimize stays disabled.
- **Two windows minimised one right after the other both leave cleanly.** The second no longer took away the still that hides the first one's way out, nor did a late answer for the first take away the second's.
- **A minimised window comes back out of its icon.** Under the Mac OS X themes it grew out of the hidden Mac Dock, somewhere beside the theme's dock icon.
- **Rhapsody: a program whose last window was closed opens a new one** when picked from the program list at the right end of the menu bar.
- **Minimising shows one animation.** Under the Mac OS X themes a window of some apps also flew past, the way macOS minimises, beside the one into its dock icon.
- **Title bars come back after a change of Space.** A bar made while the Space was still changing stayed on the Space left behind.
- **Rhapsody: a program that quits leaves the menu bar.** Its icon and name stayed at the right end.
- **A rolled-up window no longer flashes.** Under Mac OS 8, 9 and Rhapsody the square over the real traffic lights flickered over the bar left behind.
- **Reduce Motion is respected.** With it on, RetroMac no longer plays its own minimise animations; macOS fades the window out.
- **Maximized windows reach the top edge in the Windows themes** while RetroMac hides the Mac menu bar, where an empty strip could stay. Beside a camera housing the Explorer's title colour fills the strip and its buttons sit below it.
- **OS/2 Warp 4's widgets and apps have title bars of one size.** Clock, calculator, Notepad, CPU monitor and the Programs folder had a lower bar with smaller buttons and type than the windows of other programs. The Read Me wears the same bar and frame in place of a blue gradient. The marks for hide, restore and maximize follow the original pixel for pixel, and a widget no longer shows a button that does nothing. Notepad's frame no longer runs off its right and bottom edge.
- **The green button in the Mac OS X themes fills the screen down to the dock.** The window stopped about 100 points above it, at the room the dock keeps for magnified icons, and beside a dock at the left or right it lost much of its height.
- **A click in the dock goes to the Space an app's windows are on.** On some Macs the app got the focus and the Space stayed where it was. Needs the Accessibility permission.
- **The Windows 95 to 2000 taskbars have the originals' edges.** Start stays pressed in while its menu is open, black over grey with the label moved along and, except in 2000, the dotted frame. Buttons, clock and the bar itself draw edges one pixel wide, where they had been two and blurred at the Standard size without Retina.
- **Right-click on a taskbar button offers what works for that window.** Explorer, Notepad, Calculator and RetroMac's other windows have Restore, Minimize and Close, where the Explorer's button offered to quit the Finder. Maximize fills the desktop instead of going full screen, commands a window does not have are grey, and without Accessibility a program can be minimized and restored.
- **A theme's Read Me that is taller than the screen** opens at its beginning with its title bar in view, and no longer runs under the taskbar.
- **Notepad in the Windows 95 to 2000 themes:** its title and About box no longer run together on a screen without Retina resolution.
- **The shader comes back when macOS interrupts the screen recording.** Where it used to freeze on one display or switch off, RetroMac now tries up to four times within eight seconds and shows the plain desktop meanwhile. Stopping the recording from macOS's own menu still turns the effect off.
- **No white shimmer around the menu bar in the Apple themes.** They turn on macOS's "Show menu bar background" and put it back as it was when you leave them or quit.
- **The NeXTSTEP TV player miniaturizes.** Its miniaturize box started a window drag; it now puts the player away as a miniwindow tile, the stream playing on, and a double-click on the tile brings the same player back.
- **Turning a theme on from Settings works from the plain Mac desktop.** With no theme running, "Show theme now" stored the pick and did nothing else. Apply now switches to the theme exactly as picking it from the menu does, dock, wallpaper, shader and widgets included.
- **Mac OS 6, Mac OS 9, Cheetah and Tiger widgets match the other windows' title bars.** Mac OS 6 widgets drew a 22 to 24 point bar with a double line, larger boxes and an oversized title; they now draw the 20 point bar, 15 point boxes and Chicago 12 of the other windows. The title bars over other apps in Mac OS 6 and System 7 had fallen back to a smaller stand-in for Chicago and now use Chicago 12. The Mac OS 9 Clock and Notepad titles are Charcoal 13 like the rest, and the Calculator wears the same Mac OS 9 and Cheetah bars as the Clock instead of a look of its own.
- **Snow Leopard, Mountain Lion and Mavericks widgets wear the title bar the other apps' windows wear.** Clock, CPU Monitor, Notepad, Calculator, Applications and the web-app and Finder windows drew a 22 point bar with 14 point lights, while every other window showed macOS's 32 point bar under RetroMac's 15 point lights. They now share those 32 points and put the lights where they sit on the other windows, keeping the 10.6 and 10.9 colours.
- **Desktop icons in the Mac OS X themes are no larger than in Windows.** Cheetah, Tiger, Snow Leopard, Mountain Lion, Mavericks, Futurama, Halloween and both of Maik's Favourites took their dock's 52 to 60 points for the desktop as well; their desktop icons are now 48 points like XP, Vista and 7. The icon size slider still applies.
- **RetroMac takes 4.8 MiB less space.** About 2,500 theme and widget images are stored more tightly; every pixel, palette and colour profile is unchanged.
- **Games this Mac cannot run are no longer offered.** The bundled Pac-Man and the Warcraft engine and extractors are built for Apple silicon, and Pac-Man needs a recent macOS; on an Intel Mac or an older system they stayed in the menu and failed to start. RetroMac now reads each program before it offers it and leaves out what this Mac cannot load, noting the reason in the log.
- **A game download that fails says so.** Shadow Warrior, Freedoom, Quake and the Quake II demo closed their window without a word when the server sent an error page in place of the file. All seven free episodes now load the same way, stop when the connection stalls, and name the file that is missing.
- **RetroMac checks the developer of more programs it installs.** For Reframe, RetroFind, Nimble Commander, twinc and vkQuake the signature must now come from their own developer, not only carry the program's name.
- **Retro TV no longer writes a channel's full address into the log.** A custom channel's address can carry a password or token; the log now names only its scheme and host.
- **The diagnostics log no longer names your license's e-mail address.** It stood there after an activation, and so in any report copied from About.
- **Dock stacks get their previews back.** A file whose Quick Look preview had failed once, or had been dropped from memory, kept showing its plain icon until RetroMac restarted; it is asked for again now, a failed one after a minute. Folders taken out of the dock, or no longer shown as a pile, also stop being watched instead of holding on to a file handle each.
- **Square window corners leave a corner setting of your own alone.** RetroMac treated any window-corner value of 0.5 as its own, so a value you had set yourself was dropped on restore and after a crash. It now records the value it writes and only ever removes that one.
- **A shader that cannot record the screen no longer claims to be on.** With several displays, RetroMac reported the effect active even when no display could be recorded; it now turns the shader off with the reason, and when only some displays fail it says which ones. When macOS ends a running recording (a display unplugged, the permission withdrawn), the effect no longer freezes on its last picture: it goes off, and a hidden menu bar and Dock come back.
- **A virtual camera switched off while it was still starting stays off.** During the first activation of the camera extension the menu already showed the camera on, but a click could not switch it off, and the extension's late answer started the camera seconds afterwards anyway; the same went for a late answer to the camera permission. Switching off now cancels a start that is still waiting, and turning on the shader does too.
- **Replacing and renaming never write over a file nobody asked about.** A "Replace" in RetroMac's file windows now holds for the very item you were asked about: if another one has its place by the time the old one goes to the Trash, or takes the free name right after, it stays untouched, the incoming file returns to where it was (or RetroMac says where it is) and the conflict is reported. Renaming refuses a name that was taken in the same moment.
- **Undo and redo only touch the item they worked on.** They used to go by name, so undoing a copy could send another file to the Trash that had taken the copy's name. Each step now remembers the item itself, and another one in its place stops the undo.
- **A stopped undo or redo goes on where it stopped.** After a conflict or a cancel the steps not done yet were lost; they now stay in the list, the message names the file and how many steps are done, and the next try continues there without repeating anything.
- **A malformed print job can no longer quit RetroMac.** The dot matrix printer checks every announced length before it uses it, takes up to 256 MB per job, refuses anything else by closing that one connection, and reads large jobs as they arrive instead of from the start each time.
- **The dot matrix printer can be started again after it failed.** When it found no free port twice, it stayed marked as running until RetroMac was restarted.
- **A copy can no longer delete a file that appeared at its destination meanwhile.** If something else took the name while RetroMac's file windows were copying, the failed copy removed that newcomer. Copies now go in under a hidden name of their own and take the real name only if it is still free; otherwise the operation reports the conflict and only its own partial copy goes. A failed move across disks keeps its source. Copying a large folder also walks it once instead of twice before the first bytes move.
- **The dock's magnification no longer drops for a moment when you switch apps.** Every change of the front window or of a window title had the dock build all its icons anew within 1.5 seconds, and a magnification under the pointer collapsed and grew again. The icons are now rebuilt only when a minimized window comes, goes or is renamed; Windows taskbars, whose buttons show titles and the front window, still follow every change.
- **A click on an app in the Mac docks brings back the right window.** It used to unminimize every minimized window of the app at once; now, as Apple's 2009 guidelines describe, nothing comes back while one of its windows is still open, and otherwise only the window minimized last. The others stay in the dock until they are picked one by one.
- **A shader that cannot leave itself out of the recording no longer starts.** If macOS gave RetroMac no way to keep its own effect out of the screen capture, the overlay recorded everything, itself included, and the shader ran over its own picture again every frame, darker and more smeared each time. It now says so and stays off, and a start that fails takes its overlay windows down again instead of leaving them over the screen.

## 3.2.1

### New
- **Vista's own windows match its programs.** Computer, Documents and every folder open in the Aero Explorer with breadcrumb, search and navigation pane, without 7's Libraries and Homegroup, where they had opened in XP's; Windows Media Player and Notepad wear the same caption as the program windows, 30 points high with three equal buttons hanging from the top edge.
- **The fan has lost its grey fringe.** macOS drew the window's shadow round every icon and name in it, a ragged grey edge; the fan now keeps only the soft shadow under each icon.
- **A dock on the left or right magnifies the way a bottom dock does.** The grown column stays centred where it rests instead of sliding along with the pointer, and its icons grow from the screen edge inward.
- **Snow Leopard's open stacks agree with each other.** The List view has Options at its foot with the tile's Sort by, Display as and View content as, the choice ticked and kept for that stack; it opens above a bottom dock and beside a side one, and the tile shows its arrow while it is open. Open in Finder from any view, and a folder picked in the fan, open in the theme's own folder window; the grid comes back to where it was scrolled after a subfolder; and a stack fades in unless Reduce Motion is on.
- **NeXTSTEP stacks its windows as NeXT did.** Loose app icons and miniwindows now lie under every window, so a window dragged over them takes the clicks; the File Viewer and the Librarian are ordinary windows; the Dock stays in front, and an Alternate-click (⌥) on the cube lets windows cover it until the same click brings it back; the Workspace menu sits in front of the Dock, its open submenus and alerts in front of both.
- **Mountain Lion speaks for 10.8.5.** About This Mac now says Version 10.8.5 on any Mac (Mavericks says 10.9.5), with processor, memory and startup disk still read from this Mac and the foot saying so; windows wear 10.7–10.9's lighter title bar with its regular-weight title; and the Read Me notes that Notification Center stays where today's macOS keeps it, on the right of the menu bar.
- **NeXTSTEP's icon grid meets the screen's left edge and the Dock at once.** Its columns are spread so the first stands at the left edge and the last beside the Dock, its rows from the Recycler up to the Workspace tile, and an icon placed on the earlier grid steps onto this one.
- **Snow Leopard's stacks show on the dock what they list first when opened, and Chrome, ChatGPT and Claude sit at the size of the icons beside them.** A Documents or Downloads tile piles up to three of the stack's first items in the order its Sort by sets (Downloads by Date Added, Documents by Date Modified): the first in front, the next ones straight behind and peeking out above and to the right. A folder takes part with Snow Leopard's folder or the icon it was given, an app as its icon, a picture or PDF as its preview in a white frame kept inside the tile, and a stack holding only one thing shows just that. The three app icons had filled their tile to the edge and stood out larger than Safari and the folders.
- **NeXTSTEP's app icons and miniwindows line up with the Dock.** The grid they snap to is laid from the Dock: the last column stands right beside the Dock's tiles and the bottom row level with the Recycler, where before it ran from the screen's left edge and never met the Dock.
- **NeXTSTEP's dock and Workspace menu reach the top of the screen** on a Mac with a camera notch, where they stood 37 points down under the hidden menu bar.
- **NeXTSTEP's File Viewer opens real folders, and Librarian finds files.** A folder shortcut on the desktop, the dock's Home and Open in the stacks open the folder in the File Viewer: the path pane shows the machine, me and each folder down to the open one and takes you back with a click, a double-click or Return opens a folder or file, File ▸ New Folder makes one in the open folder, a folder dragged onto the shelf stays there until it is dragged off or removed from its menu, and a folder RetroMac may not read says so in the status line. Two apps of one name in NextApps carry the folder they are in. The dock's Librarian is now a search of the files on your Mac, from the dock or Tools ▸ Librarian, with its dots while it is closed, and the Info Panel names the RetroMac it runs in.
- **NeXTSTEP draws today's programs in its own style.** Claude, ChatGPT, Chrome, Firefox, Microsoft 365, Word, Excel, PowerPoint, Outlook, OneNote, Keynote, Pages, Numbers, Reminders and Messages show new drawings in NeXT's paper, metal and wood tones, lit from the top left, on their silver tiles, in the File Viewer and on the desktop; an icon you picked yourself still comes first.
- **An open stack's dock tile turns into the arrow that closes it.** In Snow Leopard, Mountain Lion and Mavericks a clicked Applications, Documents or Downloads stack shows the pale glass square with the arrow pointing down while it is open, as 10.6 drew it, and the folder or its pile comes back when it closes.
- **Streams in Windows Vista and Windows 7 open in Windows Media Player.** Vista shows Media Player 11 with "Now Playing" chosen: the dark tab band above the picture (Library lists the channels) and the band below it with the station, "Live" or the place in the stream, the round blue play button, mute, volume and full screen. Windows 7 shows Media Player 12's compact window: the picture fills it, and the controls float over its foot while the pointer moves, a control has the keyboard or the stream is paused, and fade while it plays. Both sit in Aero glass with the joined minimize, maximize and red Close. Previous and next go to the neighbouring channel in your list and stay grey where there is none; a stream that can be wound gets a position slider; a stream that fails shows what went wrong and Retry. Tab walks the controls, and F7 mutes, F8 and F9 set the volume, Ctrl+P plays and Alt+Enter goes full screen, as in the real players. Web bookmarks keep their own controls, and in every TV window a web page's text fields now get the space bar and arrow keys.
- **NeXTSTEP hides the Mac's menu bar**, as the Windows themes do: NeXT's own Workspace menu at the top left is the only menu on screen while the theme is on.
- **NeXTSTEP works like 3.3's Workspace.** In the Dock one click selects a tile and a double-click runs it; Mail and Librarian (now the Mac's Dictionary, the heir to NeXT's Webster's) start and come forward, and their "…" shows only while they are not running; a docked app gets no second loose icon. The Recycler shows NeXT's black ball while the Trash holds something, and the Workspace menu's Empty Recycler empties it after asking. The File Viewer's left button miniaturizes it into a miniwindow beside the Dock that a double-click brings back as it was; its title bar is black only while it has the keyboard; in its list one click selects and a double-click (or Return, or Open… in the menu) opens. App icons and miniwindows share the bottom rows and no longer land on each other, and an icon left on a monitor that is gone comes back on screen. Info Panel shows the theme's Read Me, which now names 3.3 as the version shown, and Log Out says what it does before it turns the theme off.
- **NeXTSTEP keeps your desktop shortcuts and lists every program.** A shortcut put on NeXT's desktop (from the Game Library, or an app dragged there) now shows, though the theme brings no desktop icons of its own; before it was saved and never drawn. The File Viewer's Applications list the same programs as the Windows start menus, now with ~/Applications, the Utilities and apps inside makers' folders (such as /Applications/Adobe …), and each opens the copy that was found, also where two apps share a name.
- **All Programs on Windows 7 opens at once.** The Explorer window of all programs took seconds with the busy pointer, because every program's picture went to the window in all its sizes up to 1024 pixels; it now goes at the one size shown, and the folder of 59 programs is there in about a third of a second.
- **Windows 7's Start menu and Explorer windows look like 7's glass.** Shut down and its arrow now sit side by side as two glass buttons with a gloss on top and a light line at the foot, and the account picture has 7's domed glass frame: white on top, a cyan glow at the foot. Explorer's frame is the same translucent glass as the title bars of other programs, with the desktop blurred behind it, and its minimise, maximise and Close are one group of three like theirs, with a fully red Close.
- **Snow Leopard opens folders in a 10.6 Finder of its own.** Macintosh HD on the desktop, Open in Finder in a stack and every other folder the theme opens come up in RetroMac's Finder window as 10.6 drew it: the silver toolbar right under the title bar with Back and Forward, the three views, the action menu and the search field, the sidebar in DEVICES (the mounted disks), SHARED (Network) and PLACES (Desktop, home, Applications, Documents, Movies, Music, Pictures, Downloads), today's folder pictures, and "n items, … available" at the foot; minimise and zoom work on its title bar. QA: RETROMAC_OPEN_ABOUT runs the Apple menu's About This Mac, RETROMAC_OPEN_STACK=<path> opens a folder's stack as a grid, and RETROMAC_OPEN_EXPLORER opens the theme's own Finder where it has one. It is Tiger's Finder in 10.6's dress, so files open, rename and go to the Trash the same way.
- **Snow Leopard's dock brings 10.6's three stacks.** Applications, Documents and Downloads, Documents and Downloads showing their newest files piled up as 10.6 did by default, and the grid ends with Open in Finder as its last tile with the curved arrow, opening the folder it is showing, a subfolder too. A stack you take off the dock stays off after a restart or a theme change, a folder you pin again by hand stays pinned, also in themes without stacks (before, they took away a Downloads or Applications folder pinned by hand), and turning Show Downloads or Show Applications on in Settings brings a removed one back.
- **Snow Leopard's Apple menu is 10.6.8's after Lastenheft 39.** The apple in the menu bar is the dark monochrome one, the first group reads About This Mac, Software Update… and App Store… (Tiger keeps Mac OS X Software…), and Force Quit… always shows ⌥⌘⎋, the keys of the window it opens, instead of naming the program in front. About This Mac opens a silver window of its own with Mac OS X and Version 10.6.8 over this Mac's processor, memory and startup disk, its foot saying that the version is the theme's and the hardware this Mac's. Without Accessibility access, Force Quit… in the Mac OS X themes now says why it can't open the Force Quit window and offers the setting or Activity Monitor, where it used to open Activity Monitor without a word.
- **Windows 7's taskbar becomes the Superbar after Lastenheft 38.** Each program has one icon button for its pin and all its windows, Quick Launch is gone: a pin at rest is the icon alone and lights up under the pointer, a running program sits on glass, the one in front brighter, and more than one window shows a second edge behind; the buttons are measured on a Windows 7 screenshot (58 by 36 at a pitch of 62 in the 40-point bar). A click starts a pinned program, brings its window forward or minimizes it, and with several windows lists them to choose from; a second window never moves its program, an unpinned program goes with its last window, and what has no room goes into the » list. Out of the box Internet Explorer, Windows Explorer and Windows Media Player are pinned, the latter two with Windows 7's own icons, and a theme pin you unpin stays off. The right-click menu offers Close all windows for several.
- **Windows 7's Superbar shows thumbnail previews of a program's windows.** Resting the pointer on a running program's button opens a glass box above it with a card per window, measured on a Windows 7 screenshot: the window's icon and title, a live picture of the window refreshed every second, and under the pointer a red close box that closes the window through its own close button, so the program asks about unsaved work. A click on a card brings that window forward; with several windows a click on the button opens the cards and keeps them until a click elsewhere or Escape. RetroMac's own windows (Explorer, Notepad and the others) have their pictures too. Without the Screen Recording permission the cards are their title rows alone.
- **Windows 7's Superbar buttons open their jump list.** A right-click or the context-menu key opens a light Aero list above the button, measured on a Windows 7 screenshot: Recent holds the program's recent documents as macOS keeps them, newest first (only those still there, at most ten, the group left out when there are none), Tasks the program's own commands for a new tab, a new window and a new private window (⌘T, ⌘N, ⇧⌘N) under the names the program gives them, only when it is running and offers them, and below a line the program itself, Pin or Unpin and Close window or Close all windows. Starting and pinning work with the program closed and without Accessibility; the arrow keys, Return and Escape work in the list.
- **Windows 7's Start menu follows Lastenheft 38.** The left column holds the pins (Internet Explorer), a line and the programs the Mac opened last, ten in all, and a program with recent documents has an arrow that shows them in the right column under Recent. All Programs scrolls inside the menu with the wheel, a thin scroll bar and the arrow keys, and its folders open and close where they are instead of doing nothing. Search also finds documents by name in their own group. The arrow beside Shut down is now its own button that only opens the options (Switch user and Lock greyed, the Mac has no call for them, Log off, Restart, Sleep); before, it shut the Mac down. Vista's arrow beside its power button gets the same options.
- **Windows 7's Explorer is its own after Lastenheft 38.** Until now Windows 7 drew its Explorer as XP's. It opens on Libraries, measured on a Windows 7 screenshot: 7 points of glass round an 832 by 540 window, the caption buttons alone on top, round Back and Forward buttons, a breadcrumb whose segments go back up (a click beside them turns it into the path to type), Refresh and a search box that finds file names through Spotlight as you type, the command bar with Organize, New folder (New library greyed in Libraries, Open Control Panel in Computer), views, a preview pane and help, the navigation pane with Favorites (Desktop, Downloads, Recent Places), Libraries (Documents, Music, Pictures and Videos are the Mac's folders of those names, Movies for Videos), Homegroup, Computer and Network, tiles with a free-space bar for the disks, and the details pane at the foot. The library, folder, computer, network and other icons are Windows 7's own from the audit packages (icons/win7/README.txt). Maximised, the frame loses its edges. Vista keeps the XP look.
- **Windows 7's tray and maximised windows.** The tray's glyphs and two-line clock are light on the blue glass, as on Windows 7, and the date follows the Mac's own order (06.12.2026 in German) instead of M/d/yyyy always. A maximised Explorer window of any Windows theme now ends just above the taskbar instead of running under it.
- **Windows 7's Superbar, Peek and Explorer get the corrections of Lastenheft 41.** Close window and Close all windows in the jump list close only windows they can reach one by one and never quit the program; without Accessibility the entry says what it does, Quit and the program's name. When a program has more windows than readable cards fit on the screen, the preview becomes a scrolling list of titles with the arrow keys, Return and Escape. Under the pointer a Superbar button lights in its icon's colour, warm yellow for the Explorer, centred where the pointer is, on a button in front too. Aero Peek outlines RetroMac's own Explorer windows along with other programs' windows. The Explorer shows the start-up volume as 7's system drive with the flag, other disks and optical drives with their Windows icons, and Downloads and Recent Places with icons of their own (a folder with an arrow, a folder with a clock); docs in Resources/Widgets/Explorer/icons/win7/README.txt say where each icon comes from. The jump list's and the Start menu's documents are headed Recent, as macOS keeps them by when they were opened, and the Start menu's left column lists only programs macOS opened last, read from Spotlight's last-used dates where macOS's Recent Items list can't be read (before, the column was empty then). The taskbar's notice without Accessibility says what it means and is a button for VoiceOver, and the preview says why it has no pictures without Screen Recording.
- **Music in Windows 7's and Vista's Start menu opens the streams.** As 7's "Display as a menu" had it, Music has a small arrow and opens a menu beside it under the pointer or with a click: the streams, each opening in the stream window, then Open Music Folder.
- **Windows 3.1 gets its Task List and a Program Manager after Lastenheft 35.** Ctrl+Esc, a double-click on the free desktop or Switch To in the Program Manager's system menu opens the Task List with every running program, the Program Manager first: Switch To (Enter or a double-click) brings the choice forward with its minimized windows restored, End Task asks the program to quit the normal way so it asks about unsaved documents, Cancel and Esc close it, Cascade and Tile arrange the programs' windows (greyed without Accessibility) and Arrange Icons lines up the desktop's icons. The desktop shows an icon only for a program with a minimized window (a hidden one without Accessibility), and it goes once the last one is restored; a double-click restores it. A fresh profile opens Main with File Manager, Control Panel, Print Manager (the default printer's queue), Clipboard Viewer (what the clipboard holds, as it changes), MS-DOS Prompt, Windows Setup (RetroMac's Setup Assistant), PIF Editor (greyed, nothing on the Mac to start) and Read Me (the theme's readme), with Accessories, Games, an empty StartUp, Applications and a RetroMac group for the clock, CPU, TV and RetroMac's games as icons below; StartUp's programs run once when the theme is picked. Applications lists the thirteen reference apps in the template's order and Safari, Mail, Photos and Music, only those installed, under the Mac's own names where Windows had none, merges an added shortcut into the starter it duplicates and keeps deleted starters deleted. The Program Manager maximizes and restores, its system box opens the system menu on a click and is Exit Windows on a double-click (after the confirmation, leaving only the RetroMac session), Options holds Auto Arrange and Minimize on Use while Window holds the arrangement, and its menu bar, title, white group windows, wider icon spacing and fonts follow the template; two new 32-pixel drawings stand for Windows Setup and PIF Editor.
- SGI IRIX 6.5 is rebuilt after Lastenheft 34 and its two templates: the Toolchest stands at the top left for good (Desktop, Selected, Find, System, Help), its menus open beside their row in IRIX's greys and Helvetica oblique, Selected stays grey until an object is chosen and then offers what that object can do, and Find holds File QuickFind and Search For Files (a Finder search) plus the Icon Catalog and its four pages; the Icon Catalog is one 4Dwm window (title, menu box, minimize and maximize, a menu bar with Page, Selected, Sort, View and Help, coloured page buttons, scroll bar, page tabs, an item count) that keeps its page and place, comes forward when opened again and lists every installed app under Applications, the thirteen standard apps first; System Disk, Home and the Dumpster (empty and full) stand down the right edge and can be moved, each minimized window joins them as its own object that restores that window alone, real windows wear a 4Dwm title bar and frame, and the theme gets 24 FTI objects from IRIX 6.5.22, mapped to Word, Excel, PowerPoint, Outlook, OneNote, Keynote, Pages, Numbers, Reminders, Messages, ChatGPT, Claude, Microsoft 365, Mail, Safari, Terminal and more.

- **Windows 3.1 knows thirteen of today's apps by their icon.** Microsoft 365, Keynote,
  Numbers, ChatGPT and Claude get new 32-pixel drawings in Windows 3.1's palette, OneNote the
  old Notepad pad, Outlook the mail and Pages the Write icon; Word, Excel, PowerPoint, Reminders
  and Messages keep theirs.
- **BeOS R5's Deskbar stays bottom left, compact, as in R5's left-bottom position.** The tray
  with Mailbox, Processor, Pac-Man and the clock is on top, the yellow grip below it, then the
  Be logo and a newly drawn blackboard. The Be logo opens the Be menu above it: Find… opens a
  Finder search, Show Replicants shows or puts away the clock and Pulse, Configure Be Menu…
  opens the Be menu's own folder (Home, Documents and Downloads to start with, anything you add
  is listed), Recent Applications keeps apps you have quit, and Applications lists every
  installed app, scrolling when it is taller than the screen. The blackboard lists Tracker and
  each running app once; a click on an app opens its windows, minimized and hidden ones greyed,
  with Hide All, Show All and Close All. Submenus open at their entry, marked in dark grey.
  The desktop starts with Boot Disk, home and Trash in a row, the clock shows its clock, the CPU
  starter is Pulse, and the widgets wear the windows' yellow tab. Microsoft 365, Word, Excel,
  PowerPoint, Outlook, OneNote, Keynote, Pages, Numbers, Reminders, Messages, ChatGPT and Claude
  get BeOS-style icons. The Deskbar corner and shortcut settings are gone.
- **OS/2 Warp 4 gets its desktop objects and Presentation Manager windows.** OS/2 System,
  Assistance Center, Connections, Programs and WebExplorer stand down the left, with TV, Clock and
  CPU as Warp-style objects beside them and the Shredder at the bottom right. A selected object
  shows the halftone behind it. OS/2 System and Templates open as Warp menus, and a right-click
  on the desktop opens the desktop's menu. Windows get PM's title bar as Warp 4 drew it: the
  app's icon as the system menu at the left (a double-click closes), the title in a sunken
  blue box, and Hide, Restore and Maximize at the right. The clock, calculator, Notepad and CPU
  monitor wear the same frame.
- **OS/2 Warp 4 gets its WarpCenter.** A bar of its own along the bottom, measured off a Warp 4
  desktop pixel for pixel: the Warp button with the desktop's objects (Assistance Center,
  Connections, OS/2 System with Drives and System Setup, Programs with every installed app,
  Templates, WebExplorer, Shredder), the Window List with one row per window, Lockup, Find and
  Shut down, the drive gauge (a click shows the next drive), object trays you fill by dragging
  apps or folders onto them and switch between, the info button and the clock. Word, Excel,
  PowerPoint, Pages, Numbers, Keynote, Outlook, OneNote, Reminders, Messages, ChatGPT and
  Claude wear icons from period OS/2 collections.

### Fixed
- **Snow Leopard's dock looks more like 10.6's.** The running light is a brighter white-blue point sitting further below the icon on the shelf's front, the reflections fade out smoothly instead of in a straight ramp, and the divider between programs and folders is the real dock's wide zebra crossing of light bars that widen and spread towards the front, with more room around it; the glass floor is as deep as in 10.6 (nine tenths of an icon's picture) and the icons stand with their middle on its back edge, at rest as when magnified, the glass is clearer at the back and brightens towards the front instead of looking milky, the reflections are stronger, the running light is smaller and the icons and folders sit a little closer together, as Maik compared against 10.6.6 screenshots.

- **Windows 3.1's Task List leads back to the Program Manager.** Switch To on its Program Manager row now leaves the Manager in front with the keyboard, where macOS had handed the front straight back to the previous program as the list closed, and a click into the Program Manager or the desktop closes the list instead of leaving it open over them, as Maik reported.
- **Windows 3.1's Task List scrolls properly.** Its scroll bar was drawn upside down (arrows the wrong way, bevels lit from below) and inset from the list's edge, the thumb could not be dragged and every small trackpad movement jumped a whole row; it now sits on the list's border the right way up, the thumb drags, the track pages and the trackpad moves a row per row's height, as Maik reported.

- **Windows 3.1 reaches every program, keeps one size and face, and its Program Manager comes to the front.** Applications lists every other installed program after the reference apps (in the theme's icon or Windows' program-group picture, never the Mac's), as Maik found no way to the rest; the title bars of programs, the File Manager, the group windows and the Program Manager now share the Program Manager's 26-point caption with 20-point boxes, and their menu bars and menus one face (Arial, as the templates) at 14 points with the same navy highlight; and the Program Manager has a window of its own, so a click into it (or Switch To on its Task List row) brings it and a restored group like Applications in front of the other programs, while the desktop's icons stay on the desktop and it goes back there when minimized.

- **Windows 3.1's running-program icons hold together and open their program again, and the Mac menu bar hides.** A moved icon left its name behind at the bottom of the screen, because the label was placed on the screen's bottom edge rather than under its icon; a click brought nothing forward since macOS 14 ignores a background app's plain activation, so the icons now take the Dock's path (minimized windows restored, front window raised); and the theme never asked for the menu bar to hide, unlike every other Windows theme.

- **QNX's taskbar and Solaris's Front Panel sit on the bottom edge again.** They took their place
  from the room the Mac's Dock left, measured before RetroMac had put that Dock away, and could
  stay 45 points up with the desktop showing underneath.

## 3.2

### New

- **Six new Premium shaders.** Water Damage (liquid creeping into the panel at one corner: a
  dim sheet, a capillary tongue along the bezel, a bright reservoir and drying deposits, as a Lite
  overlay drawn once), Broken LCD (zones of
  dead and coloured columns, a pink stripe, stuck pixels), CRT Damage (a weak red gun,
  misconvergence with a ghost image, a line across the glass) and Broken CRT (the same tube without
  the cyan cast), drawn after photos of real defects; CRT Mattias, RetroMac's own take on Mattias' Shadertoy CRT look; and the CRT Beam
  Simulator, Blur Busters' rolling scan with phosphor fade by way of ShaderBeam, for sharper motion
  on fast displays: a 60 Hz tube from 120 Hz up, a 50 Hz one on 100 Hz monitors (greyed out on
  60 Hz screens, where it falls back to CRT Lite). The five broken screens have their own group.
- **A dot matrix printer (Premium).** RetroMac › More › Dot Matrix Printer… strikes any PDF as a nine-pin
  printer did, after the Epson LX-350's 144 dots per inch: the page's layout, type and graphics
  kept, grey halftoned into dots, each dot a soft round strike through the ribbon, the head's passes
  showing as bands, optionally on continuous paper with tractor holes; saved as a PDF or a page as
  PNG, or sent on to a real printer with Print on paper…. Its window is built in the look of Settings:
  the printer drawn as one with the name it has in the Print dialogs, the paper coming out of it,
  beside it the queue (how far the job is, what waits, each waiting job to be taken out), the
  documents shown before with their times, and the switches in two groups, those for the printout
  and those for where the printer shows up on the Mac; an empty printer says the three ways to
  give it paper; a PDF dropped on the window or chosen while a page prints waits its turn. It is a real printer as well: while RetroMac runs, RetroMac Dot Matrix stands in
  every app's Print dialog beside the Mac's own printers and is chosen like one, with paper size and
  pages set there; macOS drives it with its own AirPrint driver, nothing is installed, and it is
  reachable from this Mac only. Turned on in the window, Print as Dot Matrix (RetroMac) also sits in
  every app's Print dialog under PDF, and Open With takes PDFs too. Print runs the paper out band by band with the
  printer's sound, made from the page's own dots: the head crosses only the struck columns and
  rattles louder the more pins fire, blank lines are skipped, each band ends with the line feed;
  a document from the Print dialog starts printing at once. A simulation, not matched to a real
  printout yet.
- **Windows 3.1 gets its File Manager.** Program Manager's File Manager, the Run box's winfile and
  the Finder open it instead of the Mac's Finder: "File Manager - [C:\*.*]" with the drive bar and the
  volume label, the directory tree open down to the folder shown, the files by name or with all
  details, sorted four ways, the status bar with the space left. Open, Move…, Copy…, Delete…,
  Rename…, Properties…, Create Directory… and Label Disk… work; dragging moves on the same drive
  and copies to another, as in 3.1. Its icons are Microsoft's own, from the open-source WinFile.
  On the floppy it writes 8.3 names, showing first which long names it shortens.
- **A floppy drive.** On Windows 3.1, 95, 98, Me, NT 4.0 and 2000, on System 6 and System 7.1 (as on
  an SE/30 or IIci with the 1.44 MB SuperDrive) and on Atari TOS, More › 3.5" Floppy Emulator… in
  the RetroMac menu opens the drive and a box of labelled disks: take a new one, label it, put it in the drive and
  copy files and folders onto it. The window draws the drive, with the disk in its slot, how full it
  is and where the theme shows it, and the disks as disks with their labels and the room left on each;
  one green button inserts the chosen disk or ejects the one in the drive. A disk holds what a formatted 1.44 MB disk held, counted cluster by
  cluster as FAT12 did (224 root entries, long names included, every folder's own entries in
  clusters of its own); a selection that doesn't fit is refused whole, a move within the disk needs
  no extra room. Folders open in place, made with New Folder in the Explorer or TOS's File menu.
  Eject puts the disk back in the box with its files, and Save as ZIP… saves them as a ZIP.
  On the Macs the disk appears on the desktop under the hard disk with its label, takes files
  dropped on it (or answers that an additional K must be thrown away first) and is ejected by
  dragging it to the Trash. Windows 95 to 2000 open it as A: in My Computer, 3.1 in File Manager's drive bar, TOS as drive A in a GEM window with scroll bars, full and
  size box; an empty drive and a full disk answer in each system's own words, and the drive makes
  its sound on every real access.
- **Atari TOS 4.04: a full desktop keeps SYSTEM, APPS and TRASH** and puts volumes behind More…,
  which is also in the File menu; a pinned program on an ejected disk stays, dimmed and not reachable,
  until the disk returns; every other screen gets the GEM desktop with its own APPS icon, and APPS
  opens on the screen it was called from.
- **Atari TOS 4.04: the widgets wear GEM's window gadgets** instead of System 6's; the Options menu
  gains Desktop Configuration (window borders, title bars, moving windows, free memory) and Set Video
  (the theme's scale); GEM's own surfaces show EmuTOS's arrow, and an hourglass while APPS first loads.
- **Japanese.** Settings › General › Language switches RetroMac between English and 日本語 and
  offers a restart; on a Mac set to Japanese RetroMac starts in Japanese by itself. All of
  RetroMac's own interface is translated: every Settings tab, the menu-bar menu, the messages, the
  setup assistant with its Boot Phases stops, Welcome and What's New, About, the game library, the
  crash scenarios, the desktop's right-click menus and every theme's Read Me. The themes keep the
  words of the systems they recreate.
- **Streams under My Music.** In the Start menus of Windows 95, 98, Me, 2000, XP and Longhorn, My
  Music (Music in Longhorn's) lists your TV bookmarks; one click opens the stream, and the Music
  folder itself is at the end of the list. In 95 to 2000 it heads the Documents menu.
- **Streams in the desktop's own media player.** Settings › TV now offers two windows: the theme
  player, which is what streams open in unless you choose otherwise, and the normal window. The theme player is the media player of the active desktop drawn round the stream.
  Windows 95 has its Media Player, measured off a running copy: the navy caption, the File, Edit,
  Device, Scale and Help menus, the film in its sunken well, the track with its pointed thumb and
  scale (only when the stream can be wound), the three groups of grey buttons that press in, and
  the status field with the time or "Live". Windows 98 has Windows Media Player 6.4: the picture in
  its black well, the thin seek bar, the flat buttons that rise under the pointer with Play checked
  while it plays, the volume wedge, and the black Show, Clip and status panels where loading and
  buffering are reported, so the picture stays free. Windows Me has Windows Media Player 7 in its
  default skin, Now Playing: the metal case round the picture and the playlist, the feature
  taskbar on the left with Now Playing chosen and the rest greyed, the round Play/Pause that turns
  blue under the pointer, Stop, the seek and volume bars and the full-screen button. Windows XP has
  Windows Media Player for Windows XP (version 8), its blue default skin: the Luna caption joined
  straight onto the player with its rounded corners, the task list with Now Playing lit, the deck
  over the picture, the round transport buttons that glow blue under the pointer, and the status
  line with the clip and time. Both Mac OS 9 themes have QuickTime Player 4, closed as it opened:
  the metal case with its title strip, the framed LCD with the time and the position track, separate
  Play and Pause, and the volume thumbwheel whose ridges roll as it is dragged. Mac OS X 10.0 has
  QuickTime Player 5: the brushed-metal case with Aqua's three lights, the LCD with time and track,
  the version-5 volume slider, the five glass transport buttons, the TV button for the channels and
  the size grip. Snow Leopard, Mountain Lion and Mavericks have QuickTime Player X: the window is the picture with its corners
  rounded, the dark title bar over its top and the floating controller over its bottom with
  volume, rewind, play, fast forward, the share button for the channels and full screen, the
  elapsed time, the timeline and the time left (or "Live Broadcast"); both fade away when the
  pointer leaves or rests while the stream plays. Tiger has QuickTime Player 7 on its smooth grey
  metal: the timeline with its playhead and the time, the volume slider, the three glossy transport
  buttons and the size grip. A stream's context menu switches one window between the
  two without the sound or the picture starting again, and a theme change re-dresses an open
  window. Space plays and pauses, the arrows wind and set the volume, Escape leaves full screen.
  The TV tube and its downloadable bezels are gone: the TV entry in the menu, the Start menu's and
  the deskbar's streams open the theme player instead. Themes without a player keep the normal window.
- **New theme: Apple Rhapsody DR2.** The 1998 developer release of the Mac OS Apple built from
  NeXT: Mac OS 8's Platinum windows over NeXT's Workspace Manager desktop, on its violet pattern
  (#666699 and #6666AA, tiled). At the top right your start-up disk, any other disks, your home
  folder and Applications; MailViewer, TextEdit and Preferences round the middle; the Trash in the
  corner, with white italic name plates and DR2's grey plate behind a selected icon. Applications
  opens the catalogue of every app on your Mac, subfolders included, two copies of one app told
  apart, six columns wide; the application menu at the right end of the menu bar lists the running
  programs alphabetically, calls the Finder Workspace Manager, and has DR2's Hide Active App Name
  and Show Processes. While the desktop has the focus, DR2's own menu bar lies over the Mac's:
  the coloured apple, File, Edit, View, Tools, Window, Services and Help for the Workspace, and the
  front program at the right end; any other program keeps its own Mac menus. No Dock, as in DR2.
  Icons cut from DR2's own screens.
- **New theme: Windows "Longhorn" 4051.** The preview Microsoft gave developers in October 2003,
  in its Slate look: graphite title bars that change brightness across their width with small
  red-closed buttons, a graphite taskbar and tray, the dark Start button with just the Windows
  flag from the build's own pictures, and the Start menu with a graphite header, the amber rule and a cream
  right column, highlighting in Slate's amber, its All Programs list too, standing right on the taskbar with Log Off and Turn Off Computer at its bottom right. Internet and E-mail at its top are your default browser and mail program; the
  right column opens Documents, Photos and Videos, Music, Computer, Contacts, Games, Control
  Panel, Printers and the other places on your Mac. The Sidebar runs the whole right edge from top to bottom, as wide and laid out as in build 4074 at 1024 × 768 and scaled with your screen's height,
  with a search field, a slide show of a folder you choose, Quick Launch with the programs pinned to the taskbar (which then leaves its own out), the tray and the clock
  at its foot, each tile dragged up or down to a new place or moved and removed from the options behind its triangle, and the taskbar stops beside it; closed, the clock and tray are back on the
  taskbar. RetroMac's own windows (Explorer, Notepad, Calculator, the TV window and the others)
  wear Slate's caption and buttons too. It opens the first time and remembers whether you closed it. The build stamp sits in the corner, as a
  picture only. Icons from the 4051 client; the golden field and Bliss (4051) as wallpapers.

- **Atari TOS 4.04 made final.** The GEM desktop is drawn at twice the Falcon's size, so APPS,
  TRASH and two app names side by side read from a normal seat, in the Atari ST's own 8 × 8
  and 8 × 16 fonts (from EmuTOS) with names in upper and lower case, broken at words over two
  lines. The desktop is the Falcon's: SYSTEM and APPS down the left, TRASH in the corner, the
  apps you pin down the right, with a More icon when the screen runs out of room. APPS opens
  as the big `D:\*.*` window with 40-point gadgets, finds apps in nested vendor folders, adds
  others with File › Locate Application (an app on a disk that is away stays listed, marked
  unreachable), names two copies of an app by where they lie, and shows a small diamond before
  every running app, ◆ black on the white label and white on the inverted one; a double-click
  on a running app brings it straight forward. The View menu has the Falcon's full order: Sort by Name, Date, Size, Type
  or No sort, Size to Fit and Set Color & Style for the desktop's colour and pattern. The icons
  are a new set of 34 originals and adaptations with their selected pictures; your own icon
  for an app comes first. The Desk menu lists the running programs under a rule, the last
  used first; one click brings it forward. Any window active in front, a Finder window or one
  of RetroMac's own included, puts the Mac's menu bar back in place of GEM's. With Title bars
  on, every window wears GEM's bar: close box, title, MultiTOS's iconify box and the full box,
  and a window minimises up into the Desk menu. Settings › Themes › Desktop resolution offers
  "TOS original" and "50%", which draws the desktop, its windows and bars at half the size.

### Fixed

- **Windows 95 to 2000 in one scale, as on the screen of the time.** Taskbar, Start menu and
  desktop now use one Windows pixel per point, so the taskbar's text is no longer bigger than the
  menu's and the desktop's. The bar is 28 high, measured off Windows 98 and the Me screenshots
  (Bevel95's measurements): Start is 54 by 22 with a 16-pixel flag, an etched line and a grip
  follow it and the Quick Launch band, its icons are 16 in touching 23-pixel buttons, a task
  button has a 16-pixel icon, and the clock's well and the tray icons sit in the same 22-pixel
  row. Taskbar and Start menu write in MS Sans Serif at 11 pixels, unsmoothed with whole-pixel
  letter widths (Tahoma in 2000), the Start menu's rows are 32 high with the label 6 after the
  icon, and the desktop's icons are 32 in a 75-pixel grid with their names in the same font.
  The text sits on its baseline, so Ä, Ö, Ü and É keep their dots and accents, and the button of
  the window in front shows Windows' light checkerboard inside its pressed edge. Windows 95, 98,
  Me and NT 4.0 have a Taskbar size of their own in place of the icon slider: Original (28
  points, Windows' pixels one to one), Standard (35, the new default) and Large (42). The Start
  menu and, while the sizes are linked, the desktop grow with it, so all three keep one size of
  text; each of these themes opens at Standard until another step is picked for it, even
  where an older version had stored a size of its own. Windows 2000 keeps its Start menu and
  desktop at their size when its taskbar is made bigger. Windows 95, NT 4.0, 98, Me and
  2000 draw their Start menu's icons 24 across in their 32-pixel rows, with air above and below, as the
  original did; they were a third too big. The taskbar's and the menus' text is drawn smooth at
  every size, Original and Large as well, instead of enlarged pixel by pixel. Windows 98's Start
  menu banner is solid navy with the logo's bright blue field behind "Windows", fading into
  the navy at its "s", and "98" in silver on the navy, as in the original, instead of a
  navy-to-light-blue gradient up the whole strip. Windows XP's Log Off and Turn Off Computer
  sit together at the right end of the Start menu's footer, as in the original, instead of
  each in the middle of one half, with their icons 24 across as there. When the windows no longer fit at their
  narrowest, a » button at the right end of the window buttons lists the rest in the classic
  menu style, with a check at the window in front; it is pressed while the list is open, shows
  the checkerboard when the window in front is in it, and works with the keyboard.
  Windows 95, which had no Quick Launch, starts its task buttons right after Start, without a
  line. Documents in the Start menu of 95, NT 4.0, 98, Me and 2000
  shows the folder with a page in it instead of a folder with three pages.
- **OS/2 Warp: the drive gauge has a place of its own.** It sits after the Warp button, before
  the object tray, as in Warp 4, and the window buttons start after the tray; it used to float
  in the middle of the bar with the window buttons running on underneath it.
- **SGI IRIX: the Icon Catalog no longer leaves a dead window behind.** Reopened from the
  Toolchest, it stayed on the screen as an invisible spot that took clicks after the next theme
  change. The desktop sits on the main display, the one with the menu bar. Mail, Web, Console and
  the new Dumpster on the shelf have IRIX 6.5's own pictures (Mail had the calendar, Web and
  Console shared one), and CPU on the shelf has a picture instead of nothing.
- **Windows icons where they were wrong or missing.** The program folders under All Programs in
  XP, Longhorn 4051, Vista and 7 have their folder again (they showed none), and the All Programs
  icon on the XP and 7 desktops is that program folder instead of My Documents. Windows NT 4.0's
  My Computer, Network Neighborhood, Inbox and Internet Explorer are the ones NT 4.0 shipped (My
  Computer and Network Neighborhood in their 16 colours, drawn pixel for pixel). In
  Windows 95 Programs is the program group and My Documents a plain folder. Longhorn's Contacts,
  Games and Set Program Access and Defaults have their own 4051 pictures. Control Panel in the
  Settings menu of 95, 98, Me, 2000 and NT 4.0 shows the Control Panel, not the CPU monitor.
  Windows 3.1's Minesweeper lets the desktop show around the mine, CPU has an icon, and Clock is
  in Accessories once.

- **Four streams play again.** Baywatch, XITE 80s Flashback, XITE 90s Throwback and RetroTV had
  stopped answering and now come from working addresses (RetroTV is TVS Nostalgia now). A list
  you arranged yourself keeps its order, names and presets; only the four addresses change. Three
  channels join the list: 90s Throwback, That's 80s and Garfield and Friends.
- **Windows 95 and NT 4.0 have 95's own Explorer.** Every Explorer window is "Exploring - C:\"
  as 95 drew it: its toolbar (the folder list, Up One Level, Map and Disconnect Network Drive, Cut,
  Copy, Paste, Undo, Delete, Properties and the four views, each with a 16-pixel glyph as 95 drew
  them and the current view pressed in) over two
  panes under raised headings, All Folders with its dotted tree and + and - boxes, and Contents of
  the folder beside it; no address bar or web view (those came with Internet Explorer 4). Folders
  wear 95's own yellow-and-grey folder, the selected one open in the tree, and My Computer 95's
  computer, on the desktop too (95 and 98 had theirs swapped). The View
  menu has Small Icons, on 98 too.
- **The Details headings run to the window's edge.** In the Explorer's Details view the column
  headings stood off from their columns and stopped after Modified; they line up now, with an empty
  heading filling the rest of the row as Windows drew it.
- **An open Explorer takes the new theme.** Switching from one Windows theme to another (98 to
  XP, say) left an open Explorer window in the old look until it was opened again.
- **The floppy drive takes its time.** Copying to or from the disk runs at a 1.44 MB drive's pace,
  about 30 KB a second written and 45 KB read, so a full disk takes the better part of a minute,
  with the head's sound running and the progress bar going until it is done. Cancel stops it, and
  a write to the disk is put back whole; should that fail, RetroMac says so and puts it back before
  the next write. Opening a folder on the disk takes a moment too, and an empty drive first
  searches under the hourglass (GEM's busy bee) with the head's sound before the system says
  there is no disk.
- **Print is the printer's main button.** It sits at the bottom right beside the other buttons,
  in green (Stop in red while it prints), and Return presses it; the window opens a little larger.
- **The room above the dock is yours again.** The dock keeps empty space above its bar for the
  magnified icons, and that space took every click: a window behind it could not be clicked,
  resized from its bottom edge or scrolled there. Now only the bar and its icons answer the
  mouse, and the whole dock only while it magnifies. On Snow Leopard's and Mountain Lion's 3D
  shelf that is the shelf as drawn, so the gaps between icons above it and its slanted ends belong
  to the window behind; and the dock looks for the pointer quickly only while it moves nearby.
- **Rhapsody's desktop menu is the Workspace Manager's.** A click on the desktop, with either
  button, posts the Workspace Manager's application menu where the pointer is (Hide, Hide Others,
  Show All, the running applications, Hide Active App Name, Show Processes), and a second click
  puts it away. In the Themes menu Rhapsody wears the Apple logo like Apple's other systems.
- **⌃Esc opens the main menu on Amiga and Rhapsody too.** On Amiga Workbench 4.1 it opens the
  screen bar's Workbench menu, on Rhapsody DR2 the Apple menu under the bar's own apple, where it
  only beeped before.
- **Every print job comes out.** Jobs sent to RetroMac Dot Matrix while another prints wait their
  turn (the window shows how many) instead of cutting it off, several PDFs opened at once print one
  after another, and each job stays in the Mac's print queue until its last page is out; cancelling
  it there stops it, and data that is no document is refused there with an error. A PDF that can't
  be read, or a page that can't be struck when saving, now says so instead of leaving pages out;
  a poster-sized page is scaled onto the widest paper rather than taking gigabytes, and a page saved
  as PNG is always the one shown. The last twenty documents stay under Earlier in the printer
  window, each with the time it came, so a job the next one replaced can still be saved or printed
  again and two jobs of the same name are told apart.
- **The Apple docks magnify only over the dock.** Moving along a window that sits right beside a
  resting dock no longer makes it zoom: the magnification starts on the visible bar or an icon and,
  once running, follows the grown icons, but not the empty corners past the ends. Pushing the
  pointer against the bottom edge holds a running magnification and starts none.
- **The floppy drive sounds like one.** Four recordings of real drives: the disk locking in when
  it is inserted, the head reading when the disk is opened or a copy starts (once per copy, never
  twice at a time), the button eject on the PCs and the Atari, and the motor pushing the disk out
  on System 6 and 7.1, which a disk inserted there keeps even when a theme change ejects it.
  Copying off the disk reads it too; a running access fades out before the eject. An empty
  drive, Retry and a refused copy stay silent; credits are in About.
- **A floppy copy is all or nothing.** A copy cancelled or failed half-way puts the disk back as it
  was, copies onto one disk run one after another so each can be put back alone, and a disk that
  can't be kept aside for that is not written to; a duplicate in its own folder needs room of its own, two quick drops can no longer both take
  the same free space, and Windows 3.1's copies are checked once, by the names they really get. A
  disk put in while one is written to goes in once the copy is done, a disk being written to can't
  be deleted from the box, and a new disk that can't be made says why and keeps its label.
- **A theme .zip unpacks in the background**, so one with a long boot film no longer stalls the
  menus; and saving the diagnostics report says so when the file could not be written.
- **Nothing already there is lost on the way to its replacement.** Passing on a floppy as a ZIP over
  an older export, and importing a shader again, write the new file beside the old and swap only
  once it is whole; picking the installed shader itself (also through a hard link) leaves it alone, and one file
  that fails no longer stops the others. The Print dialog's PDF menu
  entry replaces only RetroMac's own link and leaves anything else of that name as it is. The
  licence key moves into the Keychain only once the Keychain has really taken it, a slow licence
  check for a key since replaced no longer touches the new one, and a server error or a busy
  server no longer counts as a refused licence.

- **The stream player on the taskbar and in the Dock.** On the Windows desktops the player has its
  button on the taskbar while it is open, like Notepad, and minimising puts it there; on the Mac
  desktops with a Dock a minimised player waits there as a tile, and a click brings it back.
- **Explorer:** files and folders drag from one Explorer window to another, moved on the same drive
  and copied to another (Option copies), as in Windows; renaming takes the typing again and also
  starts with a second click on the name of the selected item; in My Computer A: is renamed as its
  disk's label, and the Mac's drives keep their names.
- **Windows 95's My Computer** on the desktop shows a computer again instead of Network Neighborhood's
  pair of computers.
- **The RetroMac menu's icons on macOS 27.** Themes, Crash Now, RetroHub, the printer and the other
  entries showed no icon, because macOS 27 no longer draws a menu item's picture; it now stands in
  the entry's title.
- **Your own shaders** no longer show a padlock in the menu, and the unlock text no longer lists them:
  they always worked without a licence and stay free.
- **Rhapsody DR2:** ⌘O and ⌘W in the Workspace menus, shown as in DR2; Workspace menus tear off;
  Applications gains a column view and the shelf (View menu); desktop rows sit 80 pt apart; no Read Me
  icon on the desktop; a click on the desktop brings the Workspace menus back even with Finder windows
  open.
- **Rhapsody DR2, the rest of Lastenheft 18:** applications dragged onto the free desktop are pinned
  where they land (on every themed desktop); files dropped on the Trash go to the Mac's Trash; a
  shortcut whose program is gone says so at the icon and offers to remove it; long names are
  shortened in the middle, whole in the tooltip; the menu bar keeps clear of the notch and shortens
  the program's name first; Applications answers the arrows, typing, Return and Esc; the DR2 CD's
  picture shows only while a disc is in.
- **Theme players:** holding Rewind or Forward scans, a click still steps ten seconds; QuickTime X's
  controller can be dragged round the film; QuickTime 4 and 5 centre a narrow film in the metal; the
  Windows 95 Media Player shows its menu shortcuts and its Start and End Selection marks work with
  Previous and Next Mark; Windows Media 7's playlist and shuffle spheres open the channels or pick one
  at random.
- **Atari TOS 4.04 on further screens:** File › Open, Show Info and Remove Desktop Icon act on the
  icons selected there, one selection spans all screens, and programs dropped from the Finder or APPS
  onto another screen's desk are pinned there, their place kept per display.
- **Atari TOS 4.04: GEM's menu bar stays** when another program is in front: Desk, then that
  program's own menus in GEM's font where the real titles are; a click opens the real menu, its title
  inverted while open. Without Accessibility or on a full-screen Space the Mac's bar takes over.
- **Atari TOS 4.04** is listed with Unix and Amiga; the group is now called Unix, Amiga & Atari.
- **Rhapsody DR2's apple** opens DR2's own Apple menu: About Workspace Manager with DR2's panel
  (release 5.1, your Mac's processor, memory and disk), Clock, Grab, MailViewer, Preferences,
  Preview, PrintManager, Stickies, Terminal and TextEdit, Recent Applications and Recent Documents,
  and the developer tools (FileMerge, Interface Builder and Project Builder open Xcode); with Option
  held it opens the Mac's Apple menu, for Restart, Shut Down and Force Quit. A click on the desktop
  makes the Workspace Manager the program at the right end of the bar, its menu offering Hide
  Workspace Manager with it ticked among the running programs.
- **Rhapsody DR2's menu bar stays** when another program is in front and shows that program's own
  menus in Rhapsody's grey, each opening the program's real menu beneath its title, drawn in navy
  while it is open.
- **Longhorn's Read Me** is tighter: build 4051's story and name, how its Start menu and Sidebar work
  in RetroMac, and two things worth knowing.
- **Longhorn's Explorer** wears Slate instead of XP's blue: the graphite title bar and frame, the plum
  band of 4051's Explorer behind the menus, toolbar and address, a white task pane with dark grey
  links and the cream selection, measured off a 4051 screenshot.
- **Longhorn's Sidebar clock** has the light blue second hand of the later builds instead of a red one.
- **Longhorn's Start button flag** is sharp: the 13-pixel flag of 4051's button, which was blown up
  three times into a blur, is drawn at screen resolution in its measured colours, lighter on hover
  and darker pressed.
- **Winding a stream in the theme player** is smooth: dragging the track runs one seek at a time to
  the newest place, landing on a nearby keyframe, the time and the thumb show where it is going
  instead of jumping back, and clicks on Rewind or Forward add up.
- **Streams stuttered in the theme player**, not in the normal window: the player was drawn anew four
  times a second on the thread that also draws the picture, QuickTime 5 for over 100 ms a time. It
  is drawn again only when what it shows changes, the time once a second, and the parts that never
  change are kept: QuickTime 5's glass, Windows Media 7's and 8's bodies.
- **Windows jumped back up** after being dragged down a little in the Mac OS X themes: keeping them
  clear of the Dock counted the room above it kept for magnified icons, so a window dropped well
  above the shelf was pushed up. Now only the shelf itself counts.
- **Mac OS X 10.0: Word, Excel and PowerPoint** wear their Office 2001 icons.
- **The TV icon on the Windows desktops** (95 to 7) opens an Explorer window like Programs does, each
  channel a file in it; a double-click plays it in the theme's player.
- **Windows XP's taskbar** is 36 points tall like Longhorn's, with 24-point icons; at 44 points its
  green Start button stood out far larger than Longhorn's, Vista's and 7's.
- **Windows Sidebar after standby.** The Sidebar of Vista and Longhorn could be gone after the Mac woke up; it now loads itself again and comes back in place.

## 3.1.1

### Fixes

- **OS X Mavericks shows the apps of its time with their own icons.** iPhoto, iMovie, GarageBand,
  Pages, Numbers, Keynote, iBooks and Reminders now wear the icons they had in 2013, where some
  showed an older version's picture: Pages no longer the ink pot, Keynote no longer the wooden
  lectern, iMovie no longer the gold star. GarageBand 10 and iPhoto are recognised by name too.

## 3.1

### New

- **New theme: KDE 1.0.** The K Desktop Environment of July 1998, from KDE's own sources: the
  panel along the bottom with the K menu, the window list, launchers that open the nearest Mac
  app, logout and lock, the four desktops One to Four with the four backgrounds KDE shipped, and
  the clock; the taskbar along the top with a button per window (a click brings it forward, the
  middle button iconifies, the right one opens the window menu); Qt's grey menus; KDE 1.0's
  original icons, with pictures in its style for today's apps; and kwm's shaded blue title bars
  on RetroMac's own windows. The K menu sorts your apps into KDE's groups, "All Applications"
  lists every one and "Run Command..." starts one by its name. The Mac menu bar hides while
  the theme is on, so the taskbar holds the top edge as it did on a KDE screen.

- **New theme: Atari TOS 4.04.** The colour GEM desktop of the Falcon030 (1993): the white menu
  bar with Desk, File, View and Options whose menus open as the pointer reaches them, the light
  blue desktop with the startup disk as drive C, TRASH in the bottom left corner and the original
  icons from the Falcon's Language Disk, each with its selected picture. APPS, a drive added by
  RetroMac, opens a GEM window with every Mac app, as icons or as text, sorted by name or type,
  with scroll arrows, sliders and a size box. Install Application puts an app on the desktop
  without copying it; what you drop on TRASH goes to the Mac's own trash. While a Mac app is in
  front, its own menus are back. The desktop comes furnished as a Falcon owner's did: FLOPPY DISK
  A (which, a Mac having no floppy drive, answers that it is not responding), GAMES with the
  joystick opening RetroMac's games, and down the right edge TextEdit with the pencil, Preview
  with the drawing hand, Documents, Utilities with the pliers and the README.

- **New theme: OS X Mavericks.** 10.9 of 2013, built on the Mountain Lion theme: the Mavericks
  wave as the desktop, an empty desktop as after a fresh install, the glass dock with its
  reflections, the thin dark divider that leans with the shelf, today's date on the Calendar
  icon even while Calendar is closed, the new Maps and iBooks icons of 10.9, iTunes 11's deep
  blue icon, the lighter 10.9 title bar with its regular-weight title on RetroMac's own windows
  and widgets, 10.8's Apple menu, About This Mac, pointers and crash screen, Mission Control as
  the switcher, and a Read Me with the story of the first free OS X.

- **Today's date on the Calendar icon in Tiger, Snow Leopard and Mountain Lion.** As in the
  originals: Snow Leopard and Mountain Lion show it at all times, as every Mac OS X since 10.5
  did; Tiger only while Calendar is running and JUL 17 otherwise, as iCal did up to 10.4.

- **Tiger's dock badges in Mail's look.** Before 10.5 the Dock drew no badges; apps painted the
  red dot into their own icons the way Mail did, so Tiger now shows that brighter dot instead of
  the deeper red pill the Dock itself drew from Leopard to Mavericks.

- **Option-click the green button for full screen.** Under the Mac themes the green button zooms
  the window, as it did before Lion; with Option held it now puts the app into macOS full screen.

### Fixed

- **KDE 1.0 gets kwm's title bars.**
  - Running programs wear kwm's bar, as KDE 1.0's screenshots show it: the window's icon and the
    pin on the left, the band shaded from dark blue into black with the title in white for the
    window in front, grey behind, iconify, maximise and close on the right, inside the 4 pt grey
    frame, its buttons etched in grey. The pin is only drawn, since macOS lets no app keep
    another's window on top. Iconify flies the window into its button on the taskbar.
  - The Read Me has the same bar, with a working close button.
  - The pager in the top right corner, as in KDE 1.1: the four desktops' backgrounds, the windows
    on the current one as they stand, the current desktop framed in yellow; a click switches.
  - A right-click on the bare desktop posts kfm's menu (help, execute command, display
    properties, refresh, arrange icons, lock screen, logout) instead of a Mac menu. Display
    properties holds the backgrounds: the theme's four, ticked, and Browse... for your own.
  - KDE is listed under Unix & Amiga.
  - The taskbar along the top is as tall as the Mac menu bar, so the bar macOS slides in over it
    covers it exactly. While it is in, the taskbar steps down beneath it, so its buttons stay in
    reach; it goes back up once the pointer has left it.

- **Menus of CDE, Photon and KDE keep up with the pointer.** A cascade opened as soon as its row
  was armed, but every armed row repainted a window the size of the screen, so the cascades
  showed late; now only the menus repaint.

- **No more files lost to copying.**
  - Dropping a folder on a Dock stack of one of its own subfolders (~/Documents on
    ~/Documents/Inbox) copied it into its own copy, level after level, until the path grew too
    long, silently and with the app frozen. Drops now go through the file windows' copy, which
    refuses that, asks before replacing, reports errors and can be undone.
  - "Use My Own Files…" in the game library, adding a ROM and the Johnny Castaway originals no
    longer erase a file picked from the very folder it would be copied to.
  - "Delete" on a game card moves the files to the Trash instead of erasing them, so a retail
    Quake or DOOM the card was pointed at can be brought back.
  - Extracting Warcraft again keeps the working data until the new extraction has succeeded.

- **Safer downloads.**
  - An app or emulator that RetroMac expects from a known developer is refused when the download
    comes unsigned, instead of offering "Install Anyway": its identity can only be checked on a
    signed app, so a swapped download would otherwise have passed. Retrolux, Retron Commander and
    Macsplorer, which ship unsigned, still install after asking.
  - Downloads stay on HTTPS, also after a redirect, treat a server error as a failure instead of
    saving the error page, and give up on a stalled connection instead of leaving the installer
    busy until RetroMac restarts.
  - Websites browsed in 98.js's Internet Explorer can no longer open RetroMac's native Save and
    Print dialogs; only the 98.js programs themselves reach them.

- **Your own Mac settings survive.**
  - A menu bar you set to hide in macOS stays hidden: switching from a theme that hides it, turning
    the theme off, quitting, Retro Mode, the menu-bar shortcut and Rescue Desktop put it back as you
    had it instead of always showing it.
  - After a crash or Force Quit, the recovered Dock keeps your own auto-hide delay (an instant
    Dock with a delay of 0, say) instead of macOS's half second.

- **The old Apple logo leaves with the menu bar in full screen.** The rainbow or Aqua Apple the
  Mac themes put over the menu bar stayed on a full-screen app after its menu bar slid away; it
  now goes with the bar and comes back when the pointer brings the bar down.
  RetroMac's round launcher button stays off full-screen apps too.

- **Windows 2000 has its own logo.** The theme picker and the Read Me showed the Windows Me
  badge; Windows 2000 now has its flag on the blue-grey of its desktop, with "2000".

## 3.0.8

### New

- **New theme: Windows 2000 Professional.** The plain blue-grey desktop (#3A6EA5) with My
  Documents, My Computer, My Network Places, the Recycle Bin and Internet Explorer, the grey
  #D4D0C8 taskbar, and 2000's own Start menu: Windows Update, Programs, Documents, Settings,
  Search (files, the Internet, people), Help, Run… and Shut Down…, under the black and blue
  "Windows 2000 Professional" banner. Folders open in the Explorer.

- **The Windows themes have their Explorer.** Windows 95 to 7 open folders, My Computer and My
  Documents in a Windows Explorer of their own: the Mac's disks as C:, D:…, Large Icons, List and
  Details, an address bar that takes Windows paths, Windows 98's folder panel or XP's task pane,
  cut, copy and paste (with the Finder too), drag and drop, rename in place, the Recycle Bin and
  Undo. Windows 95 to 2000 show Windows 2000's own icons (folders, drives, CD-ROM, network drive,
  Control Panel, text, sound, video, picture and web files) in 8 pt Tahoma with Windows 98's own
  toolbar (grey, coloured under the pointer), XP to 7 show XP's icons and XP's toolbar (Back,
  Forward, Up, Views), the title bar is the one the theme draws on every other window (the
  theme's colours, height and buttons, XP's caption buttons), and the Programs icon on the desktop
  opens Program Files in it. The Finder's places in the Start menu and on Quick Launch are
  Windows Explorer there (C:\ on 95 to Me and NT, My Documents from 2000 on), and every Explorer
  window has its button on the taskbar: its minimise button puts it there, a click brings it back.
  Notepad, Calculator and XP's Task Manager get theirs too (their minimise used to close them),
  and Calculator gets the minimise box it lacked, with calc.exe's greyed maximise.

- **Start ▸ Run… is the Run dialog.** It opens what you type: notepad, calc, cmd, control,
  taskmgr or explorer, a web address, a path, or any app by name, and it remembers the last ten.

- **File windows that never lose a file, with Undo.** Tiger's Finder, the Amiga drawers and the
  Explorer copy without writing over anything, put a replaced item in the Trash, ask before
  replacing, show the progress of long copies, and ⌘Z takes any of it back, the Trash included.
  Tiger's Finder learns ⌘C, ⌘V and ⌥⌘V.

- **Notepad writes in its own font again.** Windows 95 to 2000 in a Fixedsys-like VGA face
  (PxPlus IBM VGA 8x16), XP to 7 in Lucida Console where installed, not Courier New.

- **Notepad keeps your files as they were.** It saves with the file's own line endings,
  byte-order mark and encoding, refuses binary and very large files with a message, never
  half-writes a file, and under the Windows themes opens and saves through Windows dialogs.

  The file operations, the Run dialog's search and the text files are adapted from retro98 by
  matheushchaves (MIT).

### Fixed

- **Widgets move again.** The Clock, CPU Monitor, Programs, Notepad, Calculator, Defrag, Task
  Manager, Run and Explorer windows (and the TV windows, Tic-Tac-Toe and the About boxes) follow
  the pointer by their title bar again, in every theme.

- **Desktop icons no longer land on each other.** An icon moved on a wider display was pushed to
  this screen's edge and could sit on another one (Tiger's Applications on Macintosh HD); it now
  goes back to its own place, or the next free one.

- **The BeOS Deskbar sits on the screen's edge.** It was placed while the Mac's Dock was still
  being put away and stayed 90 points above the bottom; it now follows the work area.

## 3.0.7

### New

- **Amiga Workbench 4.1, the AmigaOne of 2008.** The theme now follows AmigaOS 4.1 as it stood
  after a fresh install. Its windows get AmigaOS's own title bars, blue in front and silver
  behind, with the closer on the left and depth, zoom and iconify on the right; the depth gadget
  sends the front window behind all the windows it covers. The Workbench screen bar runs along the
  top with the free memory; its screen-depth gadget puts the other programs away to show the
  Workbench, and brings them back.
  Hold the right mouse button for the Workbench, Window, Icons and Tools menus. The AmiDock sits at
  the bottom right with each name under its icon; the Mac's apps take their 2008 Amiga
  counterparts where there was one (Safari as IBrowse, Mail as YAM, Music as PlayCD, QuickTime as
  DvPlayer, Terminal as Shell), the rest Workbench-style pictures. The volumes are on the left: System, Work
  and a private RAM Disk. Drawers open in windows of their own, showing only objects with an icon
  (or all files), with Snapshot and AmigaOS 4 `.info` pictures. With Boot Phases on Firmware, the
  AmigaOne's U-Boot comes first, with today's date, then the AmigaOS 4.1 boot screen. The Tools
  menu holds WBPattern (the wallpapers, among them djnick's Amiga Abstract and Andreas Argirakis's
  Pairing Joysticks from amiga-look.org), New shortcut and the Clock, Calculator, Notepad and CPU
  Monitor in Workbench windows; the mouse pointers are levellord's AmigaOS 4 set (CC BY-SA 4.0).
  The AmiDock carries three Dockies: an analog clock, a CPU load graph in Ranger's manner and
  WinBar, the list of open windows, minimised ones included. The AmiDock starts as a fresh
  install had it (NotePad, Shell, MultiView, UnArc and Help), with the Extras, Internet and
  Players sub-docks opening in a column above their tile; running programs get no tile of their
  own, and an iconified window becomes an icon on the Workbench. The dockbar at the dock's end
  holds its menu; other apps' windows wear the blue frame only in front; and the Workbench menu
  can switch the screen title to the machine in one line, as the Final Edition shows it. Every
  picture is redrawn for RetroMac, including a reconstruction of the 2008 backdrop, and the type
  is DejaVu Sans, as on OS 4.1.

### Fixed

- **A Windows theme saved under a new name keeps its taskbar.** The tray and the Windows 95 Start
  menu were chosen by the theme's English name, so a copy saved as “My 95” lost them; they now
  follow the theme's window style and Start-menu setting.

- **XP's Start menu goes where it says.** My Music opens your Music folder instead of the TV
  streams, Search opens RetroMac's search field instead of just bringing the Finder forward, and
  Help and Support opens Microsoft's Windows help, as in Windows 7, instead of Reddit.

- **XP Task Manager logs off only your own session.** With more than one user listed, Logoff
  worked on any selected row and then logged off this Mac's user, whoever was selected. It now
  works only on your own (Active) row.

- **Amiga drawers keep same-named objects apart.** An app “Demo.app” shows as “Demo”, and beside a
  drawer “Demo” the two shared one place, so Open and Delete could take the other one. Each
  object now goes by its own file; Delete takes its `.info` icon along, names what it will put in
  the Trash and says so when the Trash refuses.

- **Saving and importing themes never deletes another theme.** Save as a new theme removed any
  bundle already carrying the chosen name before copying, so saving the active theme again under
  its own name deleted it for good, and an import whose file name matched a different theme
  replaced that theme. Both now take a free name (“Cool 2”) and only move the new theme in once
  it is complete; saving changes to a theme swaps its pictures only once all of them are copied;
  a catalogue download is checked before it is installed, and a failed save now says why.

- **Show Desktop brings the apps back.** The Windows 98 Show Desktop tile hid every app but often
  could not show them again: macOS reports the hide as refused while doing it, so the second click
  found nothing to restore.

- **The Mac comes back after a crash.** When RetroMac ended without tidying up (a crash, Force
  Quit), the real Dock, the menu bar and the desktop icons stayed hidden, and the theme's wallpaper,
  accent, cursors and Terminal profile stayed on, until RetroMac was started again. A small
  watchdog now puts them back the moment RetroMac ends; it stays out of the way while another copy
  of RetroMac (release or dev) has the Dock hidden.

## 3.0.6

### New

- **New theme: Mac OS X 10.4 Tiger.** Aqua Blue, the frosted dock without 10.0's pinstripes
  (white at about 42 %, black triangles under running apps), the blue Aqua Apple, and brushed metal
  across the title bars where Cheetah has pinstripes, with the title embossed in white. Ten of
  Tiger's desktop pictures: Aqua Blue and Aqua Graphite, Lotus, Leaf Curl, the tiger's fur, the
  Classic, Jaguar and Panther Aqua Blues, Clown Fish and Stones. Dashboard sits on the desktop,
  Exposé answers the window switcher, the Aqua pointers and the red dock badges come along. The
  menu bar is 10.4's plain white one.
- **Tiger's Finder.** The desktop's Macintosh HD and Applications open a Finder of RetroMac's
  own: brushed metal, Back and Forward, icon, list and column views (⌘1, ⌘2, ⌘3), the action
  menu, the sidebar of places, "9 items, 70.32 GB available" along the bottom. It works on the
  real files: a double-click opens a file in its app, Return renames, ⌘D duplicates, ⇧⌘N makes
  a folder, ⌘⌫ moves to the Mac's Trash (nothing is deleted outright), ⌘↑ goes up, ⌘↓ opens,
  folders fold open in the list. Its search field asks Spotlight.
- **Tiger's Spotlight.** The blue magnifier in the menu bar drops the menu: the Top Hit, then
  Applications, Documents, Folders, Images and the rest, at most five each, from the Mac's own
  index. The arrows move, Return opens, Escape closes; Show All opens the results in the Finder.
  A search typed over never shows the results of the letters before. ⌘Space stays the Mac's.
- **Tiger's details, against 10.4 screenshots.** About This Mac is 10.4's own: the small window
  with the smooth grey bar and faint pinstripes, the silver apple, "Mac OS X", Processor and
  Memory, 2005's copyright line. The Apple menu is 10.4's (About This Mac, Software Update…,
  Mac OS X Software…, Force Quit with the front app's name, Restart…, Shut Down…, Log Out with
  your name) in the white menu. The desktop's Clock, CPU, Notepad, Calculator and TV wear brushed
  metal, the TV window too. The dock's edge and divider are dark, a groove between two light
  lines, as on 10.4. Spotlight takes the rightmost place macOS gives an app. The Finder's
  toolbar has Tiger's glossy buttons (pale blue for the chosen view, grey arrows when there is
  nowhere to go), all three lights work, the sidebar selection is 10.4's blue, folders are
  paled to its light blue and the icon grid is roomier. The sidebar carries 10.4's own pictures
  (Network's globe, the disk, Desktop, the house, Applications, Documents, Movies, Music,
  Pictures) in 10.4's taller rows, Network first. The TV folder's toolbar is metal too.
- **The desktop companion comes back from the flyout.** After Hide Assistant, the flyout's new
  Desktop Companion switch brings back the last one that was on (Clippy where "Match the theme"
  has no one), no trip to Settings.
- **Tips go by themselves.** A Mac or RetroMac tip leaves after eight seconds, or at a click on it.
- **SETI@home's new icon** in the Windows themes, one picture shared by all five.
- **Minimising lands in the theme's dock again under Mac OS X, Tiger, Snow Leopard and Mountain Lion.** The Mac's own
  minimise aims at the hidden Mac Dock, whose icons sit elsewhere, and the window flew past the
  theme's dock to the left. A window minimised with the theme's yellow light or ⌘M now shrinks
  into its app's icon in the theme's dock, as Halloween's does.
- **Exposé's F11.** A third Exposé shortcut (Settings ▸ Shortcuts, ⌃F11): every app out of the
  way and the desktop bare; again brings them back.
- **Tiger's start-up chime.** On *Firmware → OS Boot → Desktop* Tiger strikes the Mac's
  F-sharp-major chord before the grey Apple, once. Synthesised, not a recording.
- **Built-in themes share their files.** Tiger's app icons are Cheetah's (the same 10.4 set), its
  boot film is Snow Leopard's and six of its desktop pictures live in Cheetah and Snow Leopard:
  links inside the app, not copies. Aqua Blue, shared with Cheetah, is now 2880 pixels wide
  instead of 1920. A duplicated theme gets real copies, and an imported theme still cannot reach
  outside its own folder.

- **Desktop companion** (Settings ▸ Desktop). One choice for the sheep and the Office
  assistants: Clippy and The Genius come with RetroMac; F1, Genie, Links, Merlin, Peedy, Rocky
  and Rover download when picked. *Match the theme* puts Clippy on the Windows themes and Rover
  on XP. The assistants also work without a theme. No AI: click one for the last ten texts you
  copied (in memory only, password fields stay out), a note with to-dos and the rest of today;
  it says when a meeting starts in ten minutes (with *Join* for its video link), when a
  reminder is due (*Done*, *Later*), when a download has finished, a disk is plugged in, the
  battery is low, the disk nearly full or the last Time Machine backup a week old. Tips are
  yours to pick: Mac tips for the app in front, RetroMac tips (with *Show me*), and, if you
  like, the start of English Wikipedia's article of the day with *Read more* — the only thing
  it fetches from the internet. It slips out from under the flyout button and back in when
  hidden; drag it anywhere, double-click to see its animations one by one, right-click for
  Animate!, another assistant or Hide. After five quiet minutes it falls asleep (Clippy curls
  up on his paper, Peedy yawns and nods off) and wakes at the next click or message. VoiceOver
  reads what it says; with Reduce Motion it stands still.

- **Themes by age.** The menu bar's Themes menu and the flyout list each family youngest era
  first (Mountain Lion down to System 6, Windows 7 down to 3.1). The 100 % Apple and Windows
  themes wear the Apple or the Windows logo instead of 💯; Off moves to the bottom of the menu.
- **Quick Access in tabs.** The flyout's eight slots become three rows of eight: Apple, Windows
  and Various, each its own. The slots you had go to their family's tab first, the rest of each
  family fills up behind them. "Edit Quick Access" sits beside RetroMac at the top; the Quick
  Access caption is gone.

- **Moving windows** (Settings ▸ Themes, under the title bars): *As the era did*, *Outline* or
  *Whole window*. With *Outline* only a frame moves and the window follows when you let go;
  dragged by its own title bar, the bars and borders step aside until it stops, so nothing
  trails behind it.

### Fixes

- **An imported theme whose `icons` folder is a link stays inside its own folder.** The lookup
  followed the link before drawing the fence, so the fence moved with it.
- **A macOS update can no longer stop RetroMac from starting.** The private WindowServer
  functions behind the window borders and title bars are now linked weakly: if one is gone,
  both features stay off (and say so in the log) instead of the app refusing to launch.
- **Windows moved down for their title bar always go back.** The way back is kept on disk, kept
  while a window is minimised, and used at the next start after a crash, even if the bars are
  off by then.
- **The patch over the real traffic lights takes its colour from that window alone**, not from
  whatever lay over it, and no longer blinks off each time it is retaken.
- **Smoother with many windows.** Moves arriving in bursts are handled once per window, the
  borders and title bars share one window list, an app that does not answer holds up only its
  own windows, and the buttons and the room-making move no longer wait on the main thread.
- **VoiceOver keeps its place in Settings ▸ Sounds.** The tab was rebuilt every two seconds,
  whether anything had changed or not, and VoiceOver lost the setting it was on. It now changes
  only when something it shows does.
- **VoiceOver reads the Sounds sliders' values**, not their position: "Starts at" said 31 % for
  35 % CPU load, "Run-on" a percentage for seconds. Each slider says its own value and unit.
- **The Sounds tab's switches are the ones of every other tab**, and the fan chart is one
  element with a steady name and the current values as its value.

## 3.0.5

### New

- **Boot Phases.** The two boot-screen switches are now one slider with three stops
  (Settings ▸ Dock ▸ Behaviour and the Setup Assistant): *Desktop* switches a theme on
  straight away, *OS Boot → Desktop* plays its boot as before, *Firmware → OS Boot → Desktop*
  starts with the machine's firmware. Each theme can keep its own choice. A new install starts
  on Desktop; an existing one keeps what it had (boot screens on → OS Boot). VoiceOver and
  Reduce Motion go straight to the desktop.
- **A BIOS you can enter.** The Windows themes start with their PC's firmware: AMIBIOS of 1992
  for Windows 3.1, Award Modular BIOS v4.51PG for 95, 98 and Me, Phoenix - AwardBIOS v6.00PG for
  XP, Vista and 7. The POST counts this Mac's real memory and names its real processor and
  model, the Energy Star mark included. DEL (or the delete key) opens the CMOS setup: every page
  can be walked with the arrow keys and changed with PgUp/PgDn or +/-, F10 saves. Two settings
  do something: *Quick Power On Self Test* shortens the POST, *Boot Up Floppy Seek* makes the
  floppy drive seek (with the drive sounds on). The rest are kept as set, as CMOS kept them.
  The key that enters the setup can be chosen (Settings ▸ Dock ▸ Behaviour): DEL, which a Mac's
  delete key (⌫) also is, or F1, F2 or F10, and the POST names the one chosen.

- **New theme: Windows NT 4.0**, the Workstation edition (Build 1381, 1996, the shell before IE4's Desktop
  Update). 95's chrome and taskbar without Quick Launch; the desktop of a fresh install (My
  Computer, Network Neighborhood, Inbox, Internet Explorer, Recycle Bin, My Briefcase); the Start
  menu with NT's banner and program groups, whose Administrative Tools open the Mac's own (Disk
  Administrator is Disk Utility, Event Viewer the Console, Performance Monitor the Activity
  Monitor). On *Firmware* it boots through an Award BIOS, the OS Loader V4.0 menu, NTDETECT, the
  blue kernel screen with this Mac's processors and memory, then NT's start-up screen on teal and
  the desktop: no log-on box, nothing asks for a password. The wallpaper centres NT's start-up artwork on teal #058182.
- **All Programs in the Windows Start menus.** A new folder at the top of Programs lists every
  app on the Mac, sorted into Communication, Design, Games, Multimedia, Office, Online and
  System Tools by the app's own App Store category (and a list of well-known apps that have
  none, like the browsers); the rest follows below the folders. Everything else in the menu
  stays where it was.
- **Windows NT 4.0's program groups are filled.** Accessories holds Calculator, Clock, Imaging,
  Notepad, Paint and WordPad, with Games (Minesweeper, Solitaire) and Multimedia (CD Player,
  Media Player, Sound Recorder, Volume Control); Administrative Tools adds Command Prompt and
  User Manager; Startup lists what the Mac opens at login.

### Fixes

- **Folders inside the Start menu's flyouts open.** A folder in a flyout (All Programs ▸ Office,
  Accessories ▸ Games) showed its arrow and did nothing; it now opens its own flyout beside it,
  on hover, on a click or with the arrow keys.
- **No desktop through the corners under a theme's title bar.** A window opened before the
  bars went on keeps macOS's rounded corners until its app restarts, and under the square bar
  the desktop showed through them. A band in the window's own colour now sits behind the top
  of every barred window: the window hides it, except in those corners.
- **A click on a taskbar button brings its window to the front again.** The window came up
  inside its app but stayed behind the front one: the window server's front-process call
  RetroMac used reports success on macOS 27.3 and changes nothing. The app is now brought to
  the front through Accessibility as well.
- **Settings ▸ Dock: the theme dropdown picks, "Show theme now" switches.** Picking a theme no
  longer switches the Mac to it on the spot; the settings below it show the picked theme, and
  "Show theme now" (formerly "Show dock now", which with a theme on did nothing visible) turns
  it on. The button greys out while the picked theme is the one running.
- **Mac OS 9.2 Classic's desktop icons are as large as Mac OS 9 (authentic)'s**: 32 points
  instead of the dock's 28.
- **The menu-bar strip in the Mac themes' wallpaper reaches every display.** Coming from a theme
  that hides the menu bar (the Windows ones), a display without a notch kept the plain
  wallpaper: macOS still reported no menu bar there when the picture was painted. RetroMac now
  reads the bar from the window server and paints again once the bar is back.
- **Mountain Lion keeps Applications in the dock again**, as a grid stack next to Downloads.
- **Snow Leopard's and Mountain Lion's traffic lights sit a point higher**, level with the title;
  on the real buttons' centres the gel orbs looked as if they hung low.
- **Windows 95 shows the MS-DOS Prompt icon of Windows 98**, as Windows NT 4.0 now does.
- **A boot screen left over from a quick theme switch no longer touches the next one.** The
  first switch's video deadline could stop the second one's video and run its switch.
- **A theme's boot video stays inside the theme**, like every other file it names.

## 3.0.4

### New

- **SETI@home Classic, simulated.** The 1999–2005 client as a window and as a screensaver
  (Settings ▸ Themes ▸ Screensaver ▸ SETI@home, and the saver picker): a work unit is
  "received", analysed pass after pass — baseline smoothing, FFTs at changing resolution and
  drift, the search for Gaussians, pulses and triplets — and "sent back", and the counters climb
  as the client's did. Windows 95 to XP get the Windows client 3.08 (in the Start menu), System
  7.1 and Mac OS 9 the Macintosh client 2.01 with its green telescope in the menu bar, Mac OS X
  10.0 a reconstruction of the Mac OS X client with its first start (Preferences, then Login).
  The window, the background and the saver share one work unit, saved between launches; it runs
  only while shown, or also in the background if you choose, and never while the Mac sleeps.
  Now and then a strong peak turns up and is examined, as a Gaussian, pulse or triplet when that
  is what the client was searching for; it never claims anything was found, and can be switched
  off or set rarer or more often. Historical and demonstration speed (a unit in about four
  minutes). The main view is measured off two contemporary screenshots; the logo, menus and
  dialogs are reconstructions, listed in `docs/SETI.md`. The graphs stay up through every step
  of the analysis, and the screensaver fills the screen. Nothing is analysed and nothing goes
  over the network.
- **SETI@home on the Windows desktops.** Windows 95, 98, Me and XP have a SETI@home icon on the
  desktop and in the Start menu's Programs, and the window wears it in its title bar.
- **A screensaver ends on purpose.** A small nudge of the mouse no longer ends it, and the click
  that does stays on the screensaver instead of landing on the window underneath.

- **Stacks show everything.** A dock folder's stack no longer stops at 40 entries: the grid
  scrolls, and a folder in it opens inside the stack, with a back arrow at the top left. The arrow
  keys move through it, Return opens, Esc closes.
- **Fan, Grid and List.** A folder's right-click has 10.6's Sort by (Name, Date Added, Date
  Modified, Date Created, Kind), Display as (Folder or Stack) and View content as (Fan, Grid, List,
  Automatic). Automatic fans out while everything fits above the dock and shows the grid beyond
  that, as Snow Leopard did. The fan is there on Snow Leopard and Mountain Lion with the dock at
  the bottom.
- **Exposé, as in 10.6.** Space shows the highlighted window at full size, the arrow keys move
  between windows and Return brings one forward. Held on a dock icon, Exposé lists the app's
  minimised windows in a row of their own along the bottom (needs Accessibility). On close the
  windows fly back to where they are.
- **Launchpad keeps your order.** Drag an icon to move it, the others make room; hold it at the
  left or right edge to take it to the next page. The order stays, and apps installed later join
  at the end. Apps in a folder of Applications, such as Utilities, are in the grid now too, and
  the arrow keys move through it, Return opens.

- **About This Mac of Mac OS X 10.0 and About This Computer of Mac OS 9.** Their Apple menus open
  the windows of their day, filled with this Mac: the blue X over "Mac OS X" with version, build,
  memory and processor; the Mac OS face over "Mac OS 9" with version, memory, virtual memory, the
  largest unused block, and the open apps with a bar for the memory each holds. Laid out off
  10.0.4 and 9.0; the logos are redrawn, not copied.
- **Location in the Apple menu** lists the Mac's own network locations with the one in use
  ticked, and picking another switches to it (Mac OS X 10.0 and Snow Leopard).

### Changed

- **Mac OS X 10.0 keeps to 2001.** Dashboard, which came with Tiger, is off its desktop, and the
  later wallpapers say which version they are from: Jaguar (10.2), Panther (10.3), Tiger (10.4).
  Sherlock on its desktop opens RetroSherlock once that is installed, and the web search until
  then.
- **Widget windows only show the buttons they have.** Minimise and zoom did nothing on RetroMac's
  own widget windows but were drawn in colour. In Aqua they are grey now, on Snow Leopard and
  Mountain Lion grey without a glyph, and Platinum and NeXTSTEP leave them out, as those
  systems did for a window that could not use them.

### Fixes

- **Downloads and Applications left the Windows taskbars.** Pinned by a theme with stacks (Snow
  Leopard, Mountain Lion), they are taken out again in a theme without them. RetroMac and RetroMac
  Dev share one dock list but remembered separately which folders they had pinned, so the other
  one's Downloads and Applications stayed in the quick launch and the Start menu. The mark now
  sits on the item itself, and either app's note counts.

- **Snow Leopard's desktop says Exposé**, with its accent.
- **Location no longer claims "Automatic"** on every Mac; the tick sat there whatever was set.
- **Files dropped into a framed window went nowhere.** The frame RetroMac draws round every
  window (Windows, NeXTSTEP, CDE, Photon, Mac OS X themes) was a window as large as the one it
  framed, transparent inside, and drag-and-drop took it as the target: moving or copying by drag
  into a Finder window did nothing, with no error. The frame's window is now only the ring
  (reported by a user on Windows 95/98 and NeXTSTEP).
- **The floating button keeps clear of the theme's dock.** Placed bottom right by default, it sat
  on NeXTSTEP's recycler and over the Windows taskbar; it now steps aside of the dock or taskbar
  until you drag it somewhere yourself.
- **Automation showed as off although it was on.** Settings asked macOS while System Events was
  not running, and macOS then answers "no such app" whatever the permission. RetroMac starts
  System Events quietly first (reported on a Mac mini M4).
- **RetroMac could crash when switching themes.** The dock closed its watch on the Trash twice;
  the second close could hit a file another part of RetroMac had just opened, and reading it
  then ended the app ("Bad file descriptor", reported from the menu bar's theme switch).
- **Time Machine restores work again with Classic Finder on.** Its themes also set the Mac's
  sidebar corner radius (`NSSplitViewItemGlassMinimumCornerRadius`) for every app, and with it a
  restore showed as done but put nothing back. RetroMac no longer sets it and puts back the
  user's own value on the next theme switch or launch (reported on macOS 27.2 with Windows 98).
- **Window frames and title bars no longer flash in Photos.** RetroMac took any element an app
  removes for a closed window; Photos removes its player's views when a video is selected, and
  the frame and bar of its window went and came back. A window now counts as gone only when the
  WindowServer no longer has it (reported with Windows 9x and Mac OS 8 Copland).
- **A click on the desktop brings the Finder to the front**, as on the Mac. RetroMac's desktop
  icon layer took the click.
- **The log keeps a crash's last lines at its end.** Error output started writing at the top of
  the log file and overwrote its first lines.
- **One launcher at a time.** With RetroMac in the Dock, its Dock icon and the floating button
  each opened their own launcher, and both could be on screen at once. Opening one now closes
  the other.

## 3.0.3

### New

- **Snow Leopard's Apple menu.** The Apple in the menu bar opens the menu of Mac OS X 10.6, row for
  row, instead of today's system menu: About This Mac, Software Update, Mac OS X Software, System
  Preferences, Dock, Location, Recent Items, Force Quit with the name of the front app, Sleep,
  Restart, Shut Down and Log Out with your full name. Force Quit opens the Force Quit window and
  ends nothing on its own.

### Fixes

- **Switching apps from the dock.** A click on a running app's tile did nothing while another app
  was in front: since macOS 14 an app in the background may no longer bring another to the front.
  The window server does it now, and it needs no permission.

- **VoiceOver and the menu-bar menu.** Since 3.0 VoiceOver saw RetroMac's icon as a plain button,
  the menu never opened and the focus fell to the Apple menu or the desktop. While VoiceOver runs
  the menu hangs on the icon again, as it did before 3.0.

- **Dock magnification cut the icons off.** Turned on while the dock was up, the icons grew but the
  dock's window kept its old height, and they ended at its top edge.

- **Mountain Lion's folders in the dock.** Applications is a folder again rather than a pile of the
  apps last installed, and a folder in the Downloads pile is a folder of its time, not today's flat
  blue one.

## 3.0.2

### New

- **Sounds.** A new place in Settings for a Mac that makes no sound of its own: keys that click
  (subtle, clicky or a typewriter, with the bell on Return), a hard drive that spins up, seeks
  when the disk is really busy and parks when you turn it off (six drives from a 1986 stepper to
  a 15K server, synthesized by Platter's DriveSynth), and a fan that rises with the CPU load and
  runs on after it. One master switch and volume, everything off until you turn it on. It
  pauses while a microphone records, the screen is shared, the Mac is muted or asleep, and
  follows the output device. The drive counts disk activity and nothing else; the keyboard
  learns only which kind of key went down, never what was typed, and needs Accessibility.

- **Start menu search in Windows 7 and Vista.** Type while the Start menu is open and the search
  box takes it, as on the real thing: the left pane shows the installed programs that match,
  a sum worked out (`12*3`, Return copies the answer) and a web address to open (`github.com`).
  Return opens the first match, the box's × clears it. The keys are held only while the menu is
  open and read through your keyboard layout. After Startish.

- **Start with a tap of Left ⌘.** As the Windows key did: press and let go of the left Command
  key on its own and the Start menu opens; Command shortcuts work as before. Off by default,
  under Settings ▸ Themes ▸ Dock on themes with a Start button.

- **Right-click on a taskbar button.** Windows 95 to XP show the window's system menu (Restore,
  Minimize, Maximize, Close); Windows 7 the foot of its jump list: the program, pin or unpin it,
  close the window.

- **NeXTSTEP title bars and miniwindows.** With the theme's title bars on, every window under the
  NeXTSTEP theme wears the NeXT bar: black on the key window, grey on the others, the miniaturize
  button at the left end and close at the right. A miniaturized window leaves a miniwindow on the
  workspace, as NeXTSTEP did: a tile with the app's icon under a black strip with the window's
  title, along the bottom of the screen from the Dock leftwards; double-click it to put the window
  back.

- **Square corners everywhere at once.** A theme with its own title bars makes windows square,
  but an app only takes that on when it starts. Picking such a theme now offers to restart the
  open apps: they are listed to leave some out, each is asked to quit the normal way (so it can
  ask about unsaved work), and opened again. With "Don't ask again". Not asked at launch, nor when
  the corners stay as they were.

- **Aero Snap, Shake and Peek in Windows 7.** Drag a window by its title bar to the left or right
  edge and it fills that half of the screen, to the top and it fills the screen, with Windows 7's
  glass preview while you hold it there; drag it away and it has its old size back.
  Ctrl+Option+arrows do the same from the keyboard. Shake a window and every other app hides;
  shake it again and they return. The taskbar has its Show Desktop strip at the right end again:
  rest the pointer on it and the windows turn to glass outlines over the desktop, click it and the
  desktop shows. Each has its switch under Settings ▸ Themes ▸ Windows 7 extras; Snap and Shake
  need Accessibility.

- **Windows stay clear of the dock.** As on the real systems, a window that comes to rest under
  the retro dock or taskbar moves out from under it, or gets shorter when it does not fit. It
  looks once a window has settled, never during a drag, and gives up on a window that keeps going
  back, so it never fights you or an app. On by default; Settings ▸ Themes ▸ Dock.

- **The Command Prompt in Terminal.** Under the Windows themes Terminal's prompt reads
  `C:\Users\you>` instead of `you@Mac ~ %`. zsh still runs your own startup files, unchanged; RetroMac
  only sets the prompt after them and edits nothing in your home folder. Only when your login shell
  is zsh; after macOS 7 Ultimate SP1's cmd-zsh.

- **Device chime.** Under Windows XP, Vista and 7 a chime sounds when a USB device is plugged in or
  pulled out (one per device, none for the devices that drop and return when the Mac wakes). Only
  while RetroMac's sounds are on and macOS's "Play user interface sound effects" is too; Settings ▸
  Sounds ▸ Interface sounds.

- **Desktop Games in RetroHub ▸ Apps.** The Gemtree stress reducer of 2000, ported to the Mac by
  ucodia: it takes a picture of your screen and lets you wreck it with a hammer, chain-saw,
  machine gun, flame-thrower, termites and more, then wash it clean. Once installed it sits on
  the Windows 95, 98, Me and XP desktops as stress.exe, the name it had.

### Fixes

- **Switching apps from the taskbar.** A click on another app's button brought its window up only
  inside that app, behind the one in front: since macOS 14 an app in the background may no longer
  bring another to the front. The window server does it now, for the window switcher too.

- **Mac OS 8 and 9: inactive title bars are flat**, without pinstripes and boxes, as the real ones
  were, and a click there only brings the window forward; RetroMac's own windows too.

## 3.0.1

### New

- **New theme: Mac OS 8 (Copland).** The Mac OS that never shipped, as Apple's June 1996
  developer release D11E4 showed it: the purple grid desktop, lavender folders, Platinum windows
  and menus in their first form, drives top right and the Trash bottom right, no dock and no
  Control Strip. Its pattern, icons and nine more desktop patterns are D11E4's own, decoded from
  the resource forks of its files.
  Its title bars wear D11E4's own close, zoom and collapse boxes (the system's 'pixs'
  pictures, with their pressed state), and an inactive window loses its stripes and boxes as it
  did there; a click on one only brings it forward.
  It starts with D11E4's own start-up, the Mac OS face built square by square, has an
  Applications folder on the desktop in its look, and a window minimised with ⌘M zooms away
  the Mac OS 8 way instead of shrinking towards a hidden Dock. RetroMac's own windows
  (Applications, Calculator, Notepad, Clock, CPU) wear D11E4's boxes, scroll arrows and the
  lavender thumb, one arrow at each end, flat when inactive.

- **RetroHub.** The Game & Apps Library is now RetroHub, with a third tab: Themes, for themes
  that are not built in. The list comes from the RetroMac repository, so a new theme needs no
  app update; each download is checked against the list's SHA-256 and installed like a theme
  opened from the Finder. RetroHub and Themes have their own pixel icons in the menu.

- **Badges on dock icons, where the system had them.** Mail's unread count and every other
  app's number show on the retro dock in the themes whose system drew them, the way it drew
  them: Mac OS X 10.0 only on Mail (Mail painted its own red circle; other apps could not until
  10.5), Snow Leopard and Mountain Lion on every app as the glossy red pill, Windows 7 as an
  overlay on the taskbar button's icon. No other theme shows any. The numbers come from the
  Mac's own Dock through Accessibility; Settings ▸ Themes ▸ Badges on icons turns them off.
  From a user's request.

- **Six more in RetroHub ▸ Apps.** ICQuel (a late-90s instant messenger), Retrolux (photo library and editing in the style of the
  Snow Leopard years' pro photo software), Retron Commander (a Norton Commander for the Mac),
  Macsplorer (the Windows 2000 Explorer as a file browser),
  ARose (the Amiga's BlitzBlank screen saver, revived with its authors' blessing) and Johnny
  Castaway (Sierra's 1992 screen saver, on Open Scrantic's reimplementation of its engine).
  Johnny Castaway needs your own copy of the three original files, asked for and checked the
  first time; once installed he is in Program Manager's Games group on Windows 3.x and on the
  desktop of Windows 95, 98 and Me.

- **Dragging a window the way its era did.** Mac OS 6 to 9, Windows 3.x, Windows 95 and CDE
  drag an outline and move the window once, on release; the others move the bar and the patch
  over the real traffic lights with the window, without the lag that let the lights show.

- **Two new monitors, two truer ones.** Orange Plasma is the gas-plasma screen of the laptops
  around 1990 (IBM P70, #ff6a1a on near-black), White Phosphor the DEC VT100's cool P4 white.
  Amber Monitor now has the Hercules monitor's P3 amber, and Game Boy SameBoy's measured DMG
  shades and the slow STN panel, so with Phosphor Glow on a moving picture smears both ways like
  the real one. All of them turn the picture into its own brightness, so text stays sharp enough
  to work in. Colours from BURNIN's sources.

- **Windows XP in high resolution.** 30 of the XP theme's icons, from My Computer and the
  Recycle Bin to the Start menu's Run, Search and Turn Off, are now the hand-redrawn versions of
  marchmountain's Windows XP High Resolution Icon Pack (CC0): sharp on a Retina screen instead
  of soft at 32 to 64 pixels.

- **RetroHub's apps in the Setup Assistant.** A new Apps page lists every app RetroHub offers,
  with its picture and an Install button, after the Games page. The lone Reframe row on the
  System page went into it. In the menu, RetroHub now sits on the first level and opens on Apps;
  Display moved into More.

### Fixes

- **RetroHub and Themes show their icons in the menu-bar menu.** Their pixel icons were drawn
  by a handler and came out blank in the menu; they are bitmaps now.

- **Theme menus under the shader.** The Apple menu and menu bar menus of the Mac OS themes, CDE's
  menus and the Control Strip's volume slider opened above the shader, unfiltered, in the middle
  of a filtered screen. They now lie just under it, like the Start menu.

- **Phosphor Glow fades like the real tube.** On the monochrome presets the afterglow now
  follows the monitor's own phosphor, with RCA's measured times: Amber Monitor's P3 is down to
  a tenth in 13 ms, Terminal Green's P1 in 24.5 ms, and Green Phosphor's P39, the IBM MDA's,
  in 150 ms before its long 1/t tail, the famous MDA smear. 100 % is the real tube. On colour
  presets it stays an effect: a colour tube's phosphor is dark within a millisecond. The glow
  also no longer leaves a faint residue that never fades. Data via BURNIN (GPL-3).

- **The MS-DOS Prompt is grey again.** The Windows themes' Terminal profile was green on black;
  the real prompt was light grey on black.

- **The taskbar without Accessibility.** A program whose last window was closed no longer keeps
  its button, and clicking a program's button opens it again the way the Dock does, so its
  window comes back. From a tester.

- **The disk image opens as a proper install window.** RetroMac on the left, Applications on the
  right, an arrow between, on Platinum grey: drag it across. Before, the window took whatever
  view the Finder was set to.

- **Badges survive a theme switch.** Turning a theme on or switching between Snow Leopard and
  Mountain Lion restarted the Mac's Dock, which forgets every badge, and Mail sends its count
  again only when it changes. Global tweaks like scroll bars no longer restart the Dock, and
  after a restart the badges RetroMac had seen stay until the Dock has them again.
- **Desktop Glass is gone again.** It was an experiment and should not have shipped in 3.0.
- **Windows 3.x: the icons of running programs can be dragged** anywhere on the desktop, as in
  Windows 3.1, and stay where they were put (per app). A click without moving still brings the
  program forward; the icons lie under the Program Manager, as Win 3.1's lay under its windows.
- **Themes can be deleted.** Settings ▸ Themes ▸ Delete… moves your own or an imported theme
  to the Trash, after asking; the built-in themes stay. If it was the selected theme, Maik's
  Favourite takes its place.
- **A .retromactheme opens in RetroMac.** A double-click in the Finder installs the theme,
  selects it and shows it in Settings ▸ Themes; macOS used to say RetroMac cannot open files in
  that format. "Add custom…" accepts a theme or a .zip with one (the panel only took folders,
  so a theme could not be chosen), and a failed import says why. A folder that only has the
  extension is refused instead of being installed as a broken theme.

## 3.0

### New

- **New theme: Halloween.** A dark, grimy glass dock — smears, drips, dust — with a smouldering
  fire round it: a charred edge with embers glowing up and dying down, a flickering red heat, small
  flames, sparks and smoke rising from the top (still under Reduce Motion). The dock
  arches up over a magnified icon like a band laid over it and stays clear of the Live Wallpaper; the
  jack-o'-lantern in place of the Apple, dark mode with an orange accent, and a Halloween night
  for the wallpaper (three to choose from, changed with a right-click on the desktop), a kitchen knife
  for the pointer, and with the title bars on, three glowing fireballs in place of the traffic lights, where Macintosh HD and your Desktop
  folder stand. The pumpkin is also a menu-bar Apple style of its own. With Match appearance
  on, macOS tints every app icon in the accent colour (the Tinted icon style of macOS 26 and
  later), and your own icon style comes back when the theme goes off.
- **See what a theme changes before you turn it on.** The theme's page in Settings ▸ Themes lists
  every change it makes to macOS with your switches as they are — Dock, menu bar, wallpaper,
  appearance and accent, pointer, Terminal profile, window corners and each Classic Finder
  setting — as yours → the theme's.
- **Restore my settings.** RetroMac now remembers each macOS setting as it was before it first
  changed it, and Settings ▸ General puts exactly those back: your Finder view, your Dock, your
  menu bar — not the factory defaults, which "Restore macOS defaults" still offers.
- **A theme on chosen Spaces only.** Themes ▸ On This Space in the menu, or Settings ▸ General
  ▸ Spaces: the theme stays on those Spaces and slides away with them, and the others are plain
  macOS, with the Mac's Dock, menu bar, cursor and own wallpaper, and the shader paused.
- **New theme: QNX 6.2.1 — Photon.** The realtime OS's desktop from its 2003 CD, measured off
  the original: the shelf down the right with groups you fold open and shut, a live system
  monitor, the CD player and World View; the taskbar with Launch, one entry per window and the
  clock; Photon's blue title bars. Every launcher opens a real Mac app or setting, the Launch menu
  sorts your apps into Photon's categories (add any app to any of them), a right-click on the
  desktop brings up the same menu, World View opens Mission Control, and the clock, calculator,
  Notepad and CPU monitor wear Photon's blue title bar.
- **New theme: Solaris 8 — CDE.** The Common Desktop Environment as Solaris 8 shipped it in
  2000, measured off the original: the Front Panel at the bottom with a live clock, today's date
  on the calendar and a cpu/disk meter; an arrow over every control opens its subpanel, and an
  app dropped on "Install Icon" stays there. The mauve dtwm title bars, the tiled Solaris sun on
  the purple desktop. Every control opens a real Mac app or setting; the four workspaces open
  Mission Control, and Exit turns the theme off. A right-click on the desktop brings up the
  Workspace Menu, the box at the left of a title bar its window menu (a double-click closes the
  window), and a minimised window lies on the desktop as an icon until you restore it. The
  Application Manager shows your apps in Solaris-style groups (Desktop_Apps, Desktop_Tools …)
  and all of them in one more, in a window built like CDE's File Manager. The clock, calculator,
  Notepad and CPU monitor wear dtwm's mauve frame. Crashes come the Solaris way: a BAD TRAP
  panic on the black-on-white Sun console, a watchdog reset that leaves OpenBoot at its ok
  prompt, and after a restart fsck asking for the root password.
- **Historic icons for modern apps.** A theme can take an icon package: a folder of PNGs with an
  icons.json saying which app each is for, whether it is the era's own icon or a modern app
  drawn in its style, and at which sizes. RetroMac checks every file on import, keeps an app's
  working icon when its new one is broken, and shows the package in the dock and on the theme's
  panels at once. Settings ▸ Dock ▸ Historic icons shows what is in, in use, missing and broken.
- **Window switcher.** ⌃⌥Tab (Shift the other way) does what the theme's era did: Solaris moves
  the focus to the next window at each press, Snow Leopard opens Exposé, Mountain Lion Mission
  Control. Eras that had no switcher get none. Change the keys, or leave it off for a theme, in
  Settings ▸ Shortcuts.
- **Rescue Desktop.** One action takes the theme, the shader and every desktop effect away and
  brings back windows you cannot reach: rolled-up ones, ones parked off screen, ones left on a
  display that is no longer there. Your settings stay, and a report says what was done, skipped
  or did not work. ⌃⌥⌘R (change it in Settings ▸ Shortcuts), the flyout, or "Rescue Desktop"
  in the menu-bar menu. If RetroMac quits mid-rescue, the next start turns nothing on and
  finishes it; `--rescue-desktop` on the command line does the same on request.
- **New theme: Windows Vista.** Aero glass windows on a black glass taskbar with the round
  Start orb, Start Search and the orange power button, the time on one line, the Welcome
  screen at start, eight Vista wallpapers from Aurora to the Ultimate orb, and Vista's own
  icons from Luximoz's Windows Vista icon pack.
- **The Vista Sidebar.** A column on the right edge with a clock, a calendar and a CPU meter
  whose two dials show your Mac's processor and memory load. The **+** at its top shows or
  hides each gadget. "Close Sidebar" (right-click, or the **+**) puts it away; "Windows Sidebar"
  in the Start menu brings it back.
- **Windows XP Task Manager, all five pages.** Applications lists the running programs (End
  Task, Switch To, New Task); Processes shows each process with its user, CPU and memory, sorts
  by any column and ends a process after XP's warning; Networking draws a graph per adapter with
  its link speed; Users lists who is logged in. "Task Manager" is in the XP Start menu now too.

- **Game & Apps Library.** The Game Library has a second tab, Apps: retro-looking Mac apps that
  are real apps — Reframe, RetroFind, RetroContacts, RetroReminder, RetroCal, RetroNotes, Classic
  Mac Finder and QuickTune install with one press, from their makers, checked for signature,
  notarisation and bundle ID; Mojave Paint opens in the Mac App Store. Each card shows the app's
  own screenshot. Installed, an app is taken off the theme title bars once (it draws its own),
  also when it came from somewhere else and is first started.

- **Betas on request.** About ▸ Software Updates ▸ "Include beta versions" brings test builds
  through the regular updater; off, a Mac stays on the released versions.

### Adapted on purpose

- **Solaris 8 — CDE.** The four workspaces are one button that opens Mission Control, and EXIT
  ends the theme, not your session. The window menu offers what macOS lets RetroMac do with
  another app's window (Restore, Minimize, Maximize, Close); Move, Size, Lower and the workspace
  entries are there but greyed out. Lucida Grande stands in for Sun's bitmap fonts. The clock,
  calculator, Notepad and CPU monitor keep their own layout inside dtwm's frame.
- **QNX 6.2.1 — Photon.** World View opens Mission Control instead of nine workspaces. The
  shelf has no Dialer (there is no modem), its CD Player opens the Music app, and it scrolls when
  a screen is too short, where the original cut it off. The desktop is the plain colour of the
  reference screenshots, which left out the default picture. "End Photon session" ends the theme.
- **Window switcher.** ⌃⌥Tab rather than Alt+Tab, so Command-Tab and every app's own shortcuts
  stay as they are. Minimised windows are not in Solaris's focus cycle; macOS cannot give an
  icon the focus.
- Every adaptation of the two new themes is listed with its reason in docs/reference.

### Known limits

- **The Windows switchers are not in yet.** Alt+Tab for Windows 95 to XP and Flip and Flip 3D
  for Vista and 7 come once their reference screenshots are in; until then ⌃⌥Tab does nothing
  in those themes. QNX gets no Alt+Tab until it is shown for 6.2.1.
- **No historic icon packages ship with 3.0.** The import, the checks and the status view are
  there; the pictures come as packages of their own.
- **Not yet in the new themes:** Solaris's dtlogin screen and X11 cursors, and QNX's boot
  screen, crashes and cursors. None of them is in the reference screenshots.
- **Window features need Accessibility.** The title bars, the window menu, minimised-window
  icons, the taskbar entries and the switcher work with it; without it the taskbars show apps
  instead of windows, as before. The title bars are still experimental.
- **On a Space without the theme**, the appearance, accent colour, Finder and Terminal changes,
  square window corners and hidden desktop icons stay as the theme set them: they are one setting for the whole Mac,
  and switching them costs seconds. The main display's Space decides for every display.
- **A Space you never go back to keeps the theme's wallpaper.** macOS changes the desktop
  picture only on the Space on screen, so after a theme goes off each other Space gets yours back
  the next time you switch to it.

### Fixes

- **VoiceOver, from the blind tester's fourth round.** Under VoiceOver the More entries stand in
  the menu-bar menu itself (in the submenu an arrow key read one entry and closed the menu). The
  "menu-bar icon not shown" warning no longer comes up under VoiceOver, whose Screen Curtain made
  the icon look hidden. In Settings the sidebar comes first, then the page; each page's parts are
  a pop-up with its own name (Themes section, Shader section, Camera section) instead of radio
  buttons called "Section"; the status line is one "Overlay on/off" without an unlabelled image;
  and "Show dock now" says what it did.
- **No more "control Finder" prompt every half minute, from a beta tester.** The trash icon asks
  Finder whether the Trash is full; macOS's question about that came back with every poll until it
  was answered. Now it is asked once per launch, and a "Don't Allow" leaves Finder alone.
- **Spaces, from a beta tester.** The Setup Assistant asks whether the theme goes on every Space or
  only the one you are on. Each Space's own wallpaper is read from macOS's wallpaper store before
  the theme sets one, so a Space RetroMac finds already wearing a theme picture gets its own back
  instead of macOS's default. Quitting RetroMac while other Spaces still show the theme's wallpaper
  says so first (they get theirs back only when shown while RetroMac runs).
- **Windows minimise down into the dock again with a second display beside the main one.** A
  MacBook next to a monitor, sitting a little lower, counted as a display below it; the hidden Mac
  Dock went to the left edge, and every minimised window flew off to the left.
- **A tidier flyout and menu.** The flyout keeps the everyday switches; Only on this Space, Dock only
  and TV Tube left it (Spaces and TV Tube stay in the menu-bar menu). The menu-bar menu has a
  More submenu for Dock Only, the Game Library, the Setup Assistant and Rescue Desktop.
- **Started from the disk image or Downloads, RetroMac offers to move itself to Applications**
  (an older copy goes to the Trash, and the new one takes over). Run from the mounted DMG it had
  no menu-bar icon its user could find, and vanished from Finder's search once the DMG was gone.
- **Settings ▸ Shader ▸ On & Off says which themes keep the shader off.** Switching the shader off
  while a theme is on is remembered for that theme and outranks "Turn the shader on when RetroMac
  launches" — which then looked broken. Listed under the switch now, with Turn On Again.
- **Keep my wallpaper.** Settings ▸ Desktop ▸ Wallpaper, per theme: the theme leaves your
  desktop picture alone, so a live-wallpaper app or macOS's own dynamic one stays. Without it,
  almost any setting, a display or a Space change put the theme's picture back over yours.
- **RetroMac can always be reached.** When macOS does not show its menu-bar icon (a full menu
  bar, the notch, or switched off under System Settings ▸ Menu Bar), RetroMac says so a few
  seconds after launch and offers a Dock icon; and opening RetroMac again from Applications
  opens Settings, also while a theme's dock and desktop are on screen. It used to look as if it had not started at all.
- **Dashboard dims every display again with the theme on chosen Spaces.** RetroMac moved its
  windows to the main display's Space, the second display's dimming too, which then sat as a
  dark patch in the main display's corner while the main display stayed bright.
- **The second display keeps its own picture with the theme on chosen Spaces.** With separate
  Spaces per display, the theme's picture went onto the second display's Space as well (it
  followed the main display), and that Space then got macOS's default back, not its own.
- **Quitting and Rescue Desktop put your wallpaper back for sure.** It was set while the Mac's
  Dock restarted (and, on quitting, just before RetroMac exited) and was lost; the screen kept
  the theme's picture. Now the Dock and the Finder come back first, and the picture after.
- **Quitting puts the Mac back as Rescue Desktop does.** Windows the title bars moved down or
  rolled up go back where they were, and the menu bar, the desktop icons and the Mac's Dock come
  back from their backups, not only the wallpaper, the look and the Dock.
- **The Control Strip and the dock sit in place after a theme switch.** Placed while the Mac's
  Dock was still on its way out, the System 7.1 and Mac OS 9 strip stayed a Dock's height up
  (and a dock off-centre) until the theme was chosen again.
- **Mountain Lion's dock is closer to the original.** Silver-grey glass measured off the real
  shelf, rounded at the back corners too, mirroring the icons more; the running lights are
  blue-white glows on the lit front edge; Mountain Lion's own Trash, empty and full; and
  Launchpad straight after Finder, with its rocket the size of Safari's compass, opening the
  Launchpad's own screen — without hopping, as Launchpad never did.
- **Green Lite, and no blank screen without Screen Recording.** A green phosphor terminal joins
  Amber Lite and B&W Lite, all three through macOS's colour filters, so no permission. And when a
  full shader is switched on without Screen Recording, its Lite version shows meanwhile instead
  of nothing, until the permission is granted (an idea from mac-crt).
- **Two new screensavers, and the Windows ones native.** 3D Maze (the brick maze with its rats and
  the smiley) and 3D Text (your words or the time, in chrome, marble or wood) join the list, and
  3D Pipes, 3D FlowerBox and Starfield Simulation now run natively instead of in a browser engine
  — lighter on the battery, at most 30 fps on battery. All five are retro-screensavers by Adrian
  Herskind (MIT), as RetroMac's own screensaver and as .saver modules for System Settings.
- **Mountain Lion's Apple menu and About This Mac.** The black Apple opens 10.8's menu row for
  row (About This Mac, Software Update, App Store, System Preferences, Dock, Recent Items, Force
  Quit, Sleep, Restart, Shut Down, Log Out with your name), drawn white with the blue highlight.
  About This Mac is 10.8's window — its grey title bar, its buttons, the silver apple — with this
  Mac's own version, processor, memory and startup disk.
- **Mountain Lion magnifies** like Snow Leopard, switched under Settings ▸ Dock ▸ Magnification on
  hover or the Apple menu's Dock submenu, and has the Downloads stack: the newest files piled up
  on the dock icon as large as the icons beside it, changing as downloads arrive, and the grid of
  them on a click with Open in Finder as its last tile. No Applications folder, as in 10.8.
- **Launchpad, Mountain Lion's.** A click on its tile fades the desktop picture in blurred over
  the whole screen, with a search field at the top (Return opens the first match), your apps as
  large icons eight across and five down, page dots under them (click them, swipe, scroll or use
  the arrow keys), the dock still on top. Escape, a click beside the icons or the tile again
  closes it, and the app you were in comes back.
- **VoiceOver, from the blind tester's third round.** Switching themes no longer leaves the
  arrows, Return and Esc held for the whole Mac — with a drawn menu or the Start menu open at the
  switch they stayed RetroMac's, and VoiceOver's own menu bar and menus stopped answering until
  RetroMac was force-quit. The shader shortcut says "Shader on" or "Shader off". The Control
  Strip's scroll arrows say which modules came into view. Shader, Live Wallpaper, Virtual Camera,
  Retro Viewport and TV Tube in the menu read as switches with their state, and the Shader /
  Live Wallpaper choice as radio buttons (an unnamed image before). ⌘W and Esc reach
  Settings and the readme while another of RetroMac's windows holds the keyboard, and the
  Settings footer reads "Overlay on, auto fps" instead of an unnamed image. ⌘W and Esc now
  really close Settings: its SwiftUI view used both keys up before the menu saw them (Close
  Window worked from the menu, never from the keys).
  The menu-bar icon opens its menu again after VoiceOver closed it (a press through
  accessibility brings no event, and was taken for the click that had just closed it). In More,
  Dock Only and Rescue Desktop come last: VoiceOver with Quick Nav opened More on Dock Only and
  set it off, which restarted the Finder.
  TV Tube says which channel is on when it opens and at every Up or Down, and how to work it
  the first time.
  Found with RetroMac's accessibility tree on System 7.1: the "empty system dialogue" VoiceOver
  kept landing in was the window of the menu bar's Apple — now the Apple menu button where the
  theme has one, and no window at all where it does not; the Application menu and Balloon Help
  in the menu bar have names. After a boot screen the app that was in front gets the keyboard
  back — RetroMac stayed in front with no window to type into, and the keys went nowhere.
  While VoiceOver runs, a theme leaves the menu bar shown, so RetroMac's own item stays in reach.
  The menu says which theme is on after a launch that turned it on (it said "Off").
  Settings' sections are one "Section" pop-up to VoiceOver, saying which one is open; as radio
  buttons VoiceOver always entered on the first.
- **"Turn the shader on when RetroMac launches" works with "Activate theme on launch".** The
  theme coming on at launch marked the shader as running without starting it, so the launch
  switch skipped it and every shader switch read on while the screen was plain; under VoiceOver
  the theme's own preset was skipped too.
- **VoiceOver, from a blind tester's second round.** The Control Strip, the docks, the Start
  menus and the panels keep each control as the same element between VoiceOver's questions;
  built anew each time, VoiceOver stopped after the second one (the Control Strip's Scroll
  left) and read the tree again and again. At first launch the onboarding hints are readable
  with Next, Skip and GitHub buttons instead of an empty dialog, and RetroMac no longer asks
  for Automation by itself (it asks on Grant, or when a theme hides the menu bar), so macOS's
  prompt is not buried. Boot screens are skipped while VoiceOver runs: a full-screen picture
  that took the focus for five seconds. Removing an app from a list puts VoiceOver on the
  next one, and the Settings tabs are no longer read with "Settings" in front.
- **The menu-bar icon opens and closes its menu reliably.** The menu is popped up by the icon
  instead of hanging on it, and the click that closes it is recognised as that same click — not
  by a quarter-second window, which also swallowed a quick deliberate reopen. Mountain Lion's
  dock sits on the bottom edge of the screen, as 10.8's did.
- **Mountain Lion's dock is Mountain Lion's.** It was a flat rounded bar with dark dots. Now it is the
  10.8 shelf: frosted glass running back in perspective, a darker front face under a lit edge,
  reflections that end on the glass, and running apps shown as small glowing lights set into the
  front edge. On the side of the screen it is smoked glass.
- **Windows themes: minimising is quick and looks like Windows.** Only the title bar flies into
  the taskbar button, in a fifth of a second, as Windows animated it; the whole window used to
  squash into the button over twice as long. Windows XP has Claude and ChatGPT icons (the
  Windows 7 art).
- **Windows themes: a minimised window flies into its taskbar button.** It used to shrink
  towards wherever the hidden Mac Dock kept that app, a different place for every app. Now the
  title bar's minimise box, ⌘M and a click on the active window's taskbar button all send the
  window into its own button. A window that has no button yet minimises the Mac's way.
- **Rescue Desktop reaches every Space.** With the theme on chosen Spaces, the other Spaces kept
  RetroMac's wallpaper after a rescue or after turning the theme off, because nothing handed
  them back when you switched to them. They get your own picture back on the first visit again.
- **Claude, Chrome and ChatGPT wear the theme's icon** in Mac OS 9.2 Classic and Mountain Lion
  (the Mac OS 9 and Snow Leopard art), and Chrome in Windows XP. ChatGPT now reports itself as
  `com.openai.codex`; every theme that dresses `com.openai.chat` dresses it too.
- **Boot screens fill the screen.** A 16:9 boot screen on a 16:10 display (a MacBook) had black
  bars above and below; it now fills the display and loses a few percent of plain background at
  its sides. Mac OS 9.2 Classic's clip had black bars inside the video itself, now cut away.
  Windows 95 and Windows Me boot in 16:9: their 4:3 pictures are widened, not enlarged — the
  sky and the white continue at the sides and the progress bar runs the full width.
- **Folders in the Snow Leopard dock reflect too.** A reflection used to start at the edge of the
  picture file; a folder stands on transparent rows (about an eighth of its height), so the fade
  had nearly run out before the folder showed. It now starts at the picture's visible bottom.
- **Futurama's web-app windows close again.** Their close button was drawn but no click
  reached it; every window style now hands its buttons to the same tracker.
- **Scanline and glass-reflection overlays draw again.** Settings ▸ Shader offered Light,
  Medium, Heavy and Subtle, Strong under names the overlay code did not know, so every choice
  drew nothing. The two shortcut rows "Cycle effect preset" and "Bump intensity" are gone:
  they recorded a key but nothing ever listened for it.
- **The wallpaper follows every Space.** A theme's picture used to land only on the Space you
  were on, and turning the theme off gave only that Space its picture back; the others kept the
  theme's for good. Now each Space shows the theme's picture once you switch to it, and gets its
  own picture back the same way, the one it had, not one picture for the whole screen.
- **The Rescue Desktop report shows RetroMac's icon**, so it is not taken for a message from
  macOS, and has **Don't show this again** for a rescue that simply worked; one that fails or
  needs a permission is still shown. Settings ▸ Shortcuts ▸ Rescue Desktop turns it back on.
- **Dock reflections follow the icon.** In Snow Leopard a magnified icon kept the small
  reflection of its resting size, off to one side, and every reflection faded the wrong way: faint
  under the icon, strongest at the screen edge, where it was cut off. Now the reflection grows
  with the icon, is brightest right under it and fades out on the shelf. A full Trash reflects
  as full.
- **Amiga Workbench and SGI IRIX hide the Mac's menu bar**, as the Windows themes do. Their
  own bars sit at the top of the screen (Workbench's title bar with its clock, IRIX's Toolchest
  and Shelf), and the menu bar covered them.
- **Settings are easier to find.** Themes comes first in the sidebar, General before Shortcuts.
  The Shader settings are four tabs instead of a Section menu: Presets & Effects, Screen & Apps,
  Performance, On & Off. **Retro Mode is called Favourite** now, which is what it is: your
  favourite look in one click.
- **The Setup Assistant is shorter** (580 instead of 700 points), and its theme list is grouped
  by Apple, Windows, Unix & Amiga and Other, folded until opened. The menu's Themes submenu
  now files Solaris, QNX and NeXTSTEP under Unix & Amiga instead of Other.
- **Theme switches no longer restart the Dock and Finder for nothing.** The theme's Finder and
  window tweaks were written again, and both restarted, on every wallpaper pass (several per
  theme switch, and on every display change), even when nothing had changed. Now only a real
  change restarts them.
- **VoiceOver no longer lists RetroMac's drawing as windows.** The shader, the title bars and
  their lights over every app window and the window animations showed up as untitled, empty
  windows in VoiceOver's Window Chooser. They are left out now; the dock, desktop, panels,
  widgets and settings stay in.
- **VoiceOver can use the themes.** The theme windows have names (Dock, Desktop, Front Panel,
  Shelf, Taskbar, Deskbar, Control Strip …), and what they hold are buttons and menu items with
  their names that VoiceOver can press: dock items (running apps by their name, no longer their
  bundle id, in the tooltip too), desktop icons, the Start button, Start menus, clock and tray,
  taskbar window buttons, the CDE Front Panel and its subpanels, the Photon shelf and taskbar,
  the BeOS Deskbar, the NeXT dock, the Control Strip, the IRIX Toolchest and the theme menus.
  Dragging (moving icons and windows, resizing the Control Strip) and the Mac OS 9 volume slider
  have no VoiceOver form yet.
- **The themes by keyboard.** ⌃Esc opens the theme's main menu (Start, the Apple menu, the Be
  menu, the Workspace Menu, Launch, the NeXT menu, the Toolchest; Program Manager on Windows
  3.1). In every menu RetroMac draws, the arrow keys move the highlight, → and Return open a
  submenu, ← closes it, Return chooses and Esc closes, however the menu was opened. ⌃⇧Esc moves
  into the dock or taskbar: ← → go from item to item under a focus ring, Return opens, Esc
  leaves, and ⌃⇧Esc again goes on to the next bar. VoiceOver says the highlighted entry. Both
  shortcuts are in Settings ▸ Shortcuts ▸ Keyboard access; one that is already yours is not
  taken.
- **Automation can be granted.** The released app could never send Apple Events (an entitlement
  was missing under the hardened runtime), so macOS never asked, RetroMac never appeared under
  Automation, and Grant only opened an empty pane. Grant now brings up macOS's own prompt;
  System Settings opens only after an earlier refusal.
- **⌘W and Esc close RetroMac's windows** (Settings, readmes, Setup, What's New, the Game
  Library), and ⌘C/⌘V work in all of them.
- **More for VoiceOver:** the Settings sidebar and the Shader tabs are a group of tabs, the
  effect scope is three radio buttons, the drawn panels (Control Strip, Front Panel, Deskbar …)
  no longer read "content is empty", RetroMac's own decoration no longer announces "new window",
  the Applications window and the dock's stacks are named with their items as buttons,
  decorative pictures are left out and icon-only buttons have names. Every switch reads as a
  switch ("switch, on"), no longer as a "toggle button". The title-bar list shows
  Pac-Man by name.
- **The dock magnifies when the pointer comes down from the menu bar**, not only after another
  app's window was clicked: while RetroMac was the active app the dock heard the pointer enter
  and leave but none of the moves in between.
- **A second click on RetroMac's menu-bar icon closes its menu** instead of opening it again
  at once.
- **On a Space without the theme the Mac's Dock is there after launch** too; the theme hid it
  again right after the Space had shown it.
- **No more log file on the Desktop.** The retro dock wrote every show and hide to
  `retromac_dock.log` on your Desktop. Those lines now go to About ▸ Diagnostics, and only with
  the new **Debug logging** switch there, which is off unless you turn it on.
- **BeOS gets title bars**: the yellow tab, only as wide as the window's title, with the close
  box on the left and the zoom box on the right; grey on windows behind; a double-click hides
  the window. Part of the experimental title bars.
- **The BeOS readme has a real BeOS window**: the yellow tab sits on the frame with the close
  box and the zoom box, and beside it the desktop shows through.
- **Pac-Man could not start.** A build machine without SDL2_ttf and SDL2_mixer (Homebrew
  dropped them when it moved SDL2 onto SDL3) left an empty game in the app, 2.8.8 included, and
  a click on Pac-Man did nothing. A release build now stops instead, and an app without the game
  hides it rather than offering it.
- **No theme title bar over Reframe or Pac-Man**, which draw their own retro window: each goes
  on the title-bar exclusion list once (Reframe when it is installed). Take it off there to
  change that.
- **The Start button stays pressed while its menu is open**, as on every Windows from 95 to 7.
- **WindowShade never loses a window.** A rolled-up window keeps its way back until it is
  really back: an app that does not answer leaves it rolled up, to be unrolled again, and on a
  theme switch or at quit it stays on record for the next start if it would not move. A theme
  switch right after rolling up can no longer send the window away again, and the recovery
  after a crash no longer waits seconds on a hung app.
- **Fix: a wallpaper that could not be set was taken as set**, so the next pass skipped it.
- **Fix: the Mac OS X pill rolls windows up on a laptop screen again.** macOS keeps a window's
  last 52 points on a single display; the strip left at the edge is one point wide, and that
  no longer counts as "still in view" and sends the window straight back.
- **Fix: desktop icons no longer sit under the dock.** Its window reaches higher than the bar
  (room for magnified icons and names) and swallowed the clicks on any icon down there, the
  Screen Saver under Mac OS X among them. Icons now keep above it and move on to the next
  column when a screen is too short, as the Finder did.
- **Mission Control and Exposé no longer show the title bars** as little windows of their own.
- **Choosing a printer in the Control Strip no longer pauses the strip.**
- **Rescue Desktop brings the menu bar back** when a theme or the menu-bar shortcut hid it, and
  says so if macOS would not let it.
- **The shader is off behind the lock screen and while the displays sleep.** "Stop overlay on
  sleep or lock" now covers both; after unlocking or waking it comes back as the effect it was
  (Live Wallpaper stays Live Wallpaper), if set to resume.

## 2.8.8

- **Mac OS X, closer to 10.0.** Measured pixel for pixel from Mac OS X 10.0.4 screenshots:
  - **The title bar is Aqua's own now:** white pinstripes with a grey edge, rounded top
    corners, a grey line under the bar, and the title centred in Lucida Grande. It replaces
    the traffic lights that were drawn over the real ones. Widget windows, the Applications
    window and the Read Me wear the same bar.
  - **The traffic lights are the glossy 10.0 gems:** a black rim on top, a white gloss, the
    colour glowing up from the bottom, and a soft shadow under each. Inactive windows show
    them grey.
  - **The pill on the right rolls a window up into its title bar, like a garage door, and
    back down.** The rolled-up bar can be dragged; the window unrolls wherever the bar is
    then. A double-click on the bar minimises, as 10.0's did.
  - **The dock's divider is a single solid line**, as 10.0 drew it, not dashes.
  - **The Dock is 10.0's:** one divider only — running apps that are not kept in the Dock
    line up after the others, as they did before Mojave — a flat black triangle under each
    running app, close under its icon, and bigger icons with less room round them.
  - **The Dock sits on the bottom edge of the screen**, as 10.0's did: rounded on top only,
    a translucent white with a bright top edge instead of the darker blue.
  - **Snow Leopard and Mountain Lion: one divider too.** Running apps that are not kept in
    the Dock follow the others, as they did before Mojave.
  - **The Dock is square-cornered, and its pinstripes show**: 10.0's four-point pattern,
    a brighter and a darker row, where there was a faint even texture.
  - **10.0's Apple menu:** About This Mac, Get Mac OS X Software…, System Preferences…,
    Dock (magnification, hiding, Dock Preferences…), Location, Recent Items, Force Quit…,
    Sleep, Restart, Shut Down, Log Out… ⇧⌘Q — drawn as 10.0 drew menus: pinstripes, blank
    space between the groups, the chosen row in striped Aqua blue. Restart, Shut Down and Log
    Out ask first, through the system's own dialogs.
  - **Icons bounce while their application starts**, as the Mac OS X Dock's did (Snow Leopard
    and Mountain Lion too).
  - **The Mac OS X icons, from 10.4's own set:** Mail, Safari, System Preferences, iTunes
    (for Music), iPhoto (for Photos), Preview, TextEdit, QuickTime, Address Book, Calculator,
    Dashboard, Sherlock and the utilities (Activity Monitor, Console, Disk Utility, Grab for
    Screenshot, System Profiler for System Information, Keychain Access and more) — 42 in all,
    Keynote, Numbers, Pages, GarageBand and the utilities newly mapped.
  - **Terminal, iChat (for Messages) and iCal wear their Mac OS X icons; the TV folder its
    own QuickTime folder; Applications on the desktop the Aqua folder.** The TV folder had
    shared its spot with Dashboard; it has one of its own now, top of the second column.
  - **The divider sits in the middle of its gap**, which is as wide as 10.0's (it was a
    point off centre, and close up against the icons).
  - **Fix: desktop icons moved on a bigger screen vanished on a smaller one.** A saved spot
    beyond the screen's edge is pulled back onto it.
  - **The dividers move with the icons.** Magnifying used to close the gaps between the
    groups and slide the icons over dividers left where they were; the gaps stay now and
    the dividers go along.
  - **Macintosh HD wears 10.0's drive icon**, the grey drive seen from above.
  - **Crisper, livelier icons.** The theme's icons were soft and pale next to 10.0's own;
    they are sharpened and their colour brought up.
  - **Applications is a folder again** — 10.0's pale blue folder with the pencil-and-ruler
    "A" on its front — **and opens as a 10.0 Finder window:** the folder's icon before the
    title, the toolbar with Back, View, Computer, Home, Favorites and Applications under the
    bar, 32-pixel icons on white. View switches between icons and list; the pill hides and
    shows the toolbar, as it did in 10.0.
  - **Clock, CPU Monitor, Notepad and the Read Me** have the same 10.0 bar as the
    Applications window, all three gems included.
  - **The menu-bar apple is 10.0's vivid glossy blue:** a pale highlight on top, royal blue
    through the middle, a brighter glow at the bottom. The Mountain Lion and Snow Leopard
    themes use the same apple.

- **Fix: the green light did not take a window out of full screen** under the themed title
  bars. The title bar macOS slides down over a full-screen window is a small window of its
  own, and RetroMac laid its bar, lights and border over it. A display showing a full-screen
  app gets no retro chrome now, and a themed green light on a full-screen window leaves full
  screen, as the real one does.
- **Fix: the dock stayed magnified when the pointer left it downward onto a display below
  the main one.** Leaving downward keeps the magnification only while the pointer is still
  on the dock's screen — the edge it was meant for — and a pointer that goes on from under a
  floating dock is followed until it comes back or has gone.
- **Fix: the dock no longer draws over full-screen apps**, in every theme. It checked
  whether its own window was on the active Space — but a window that joins every Space
  always is, so a full-screen app never hid it. The WindowServer is asked now what kind of
  Space the dock's display is showing.
- **Windows Task Manager (Windows XP).** Ctrl+Option+Delete — the Mac's Ctrl+Alt+Del
  — or "Task Manager" in the taskbar's menu opens XP's Task Manager 5.1. Its Performance
  page is live: the green LED meters and scrolling history graphs for CPU and page file,
  Totals, Physical Memory, Commit Charge and Kernel Memory, the status bar; View sets the
  update speed, one graph per CPU and the red kernel times. The other tabs follow; Windows 7
  gets it with Task Manager 6.1's own look.
- **WindowShade, made safe.** A rolled-up window no longer loses its way back when it is on
  another Space and some other window closes, or when the theme switches to a title-bar style
  without a collapse box (every rolled-up window comes down first). It is parked where none of
  it shows on any display — with a display below or beside the main one it showed there —
  and if an app will not let it go there, the roll-up is undone. The bar no longer jumps to
  the corner with the parked window, and after a crash or a Force Quit of RetroMac the next
  launch puts rolled-up windows back.
- **Fix: a row dragged out of Settings' dock list and back in could not be dropped.**
- **Fix: Mac OS X's boot screen went blue, grey, blue.** Its first third was 10.0 shutting
  down (the blue screen with a spinner, from a restart), squeezed with the rest into five
  seconds. It is the boot now: the grey screen with the Apple and the spinner, then the
  "Mac OS X" panel with its progress bar.
- **The rendered-wallpaper cache is kept small.** Every screen size, menu-bar height and bar
  colour left a 1–4 MB picture in Application Support for good; they are tidied now — unused
  for two weeks, or over 60 MB the longest unused — and never one that may be on screen.
- **Mac OS X: the Dock's names as 10.0 wrote them** — white bold letters with a black
  outline, straight on the desktop, not on a dark plate, with air between the name and the
  icon. (The dock had room above for the magnified icons but not for the name, which was
  pushed down onto the icon — under Snow Leopard too.)
- **Mac OS 9 (authentic): Claude, ChatGPT, Chrome and Firefox in Mac OS 9 icons**, with the
  hard edge of a 1-bit mask.
- **Aqua icons for today's apps:** Claude, ChatGPT, Chrome, Firefox and Teams under Mac OS X,
  in glossy Aqua; Firefox and Teams under Snow Leopard too.
- **Icons that were there but never shown:** Keynote, Pages and Numbers under Snow Leopard
  and Mountain Lion (today's versions have new bundle ids; Mountain Lion gets a Numbers icon),
  Chrome and Firefox under Windows 95, 98 and Me (as Internet Explorer), Outlook and Xcode
  under Mac OS X.

- **Rearrange the dock.** Drag a pinned icon along the dock and it moves to where it is let
  go; an app or folder dragged in from the Finder lands where it is dropped instead of at the
  end of the row. In Settings, the grip on "Apps in the dock" is real — drag a row up or down
  — and the dots open a menu (Move to Top, Move Up, Move Down, Remove from Dock) instead of
  removing the item on the first click. A pinned icon now opens on release rather than on
  press, the way the Mac's Dock does, so a drag is not taken for a click.
- **A folder in the dock takes its own icon.** The icon chosen for a folder in Settings was
  ignored; it shows now. Any folder called Downloads — one on an external disk, say — wears
  the theme's Downloads icon.
- **"Quit RetroMac" from the dock's menu asks first.**
- **Fix: one theme everywhere.** A theme picked in Settings did not tell the rest of the app:
  Quick Access, the status menu, the theme's shader, the menu-bar apple and the window borders
  went on as the theme before (and the Apple menu, looking its pictures up in the wrong theme,
  showed stand-ins). They follow every switch now.
- **WindowShade.** Under the Mac OS 8/9 title bars the collapse box and a double-click roll a
  window up to its bar and down again, as Mac OS 8 and 9 did: the window is parked out of
  sight (not minimised, no Dock entry) and its bar stays where it was — it can be dragged, and
  the window unrolls wherever the bar is then. Themes off or RetroMac quitting put every
  rolled-up window back. Under System 7.1 a double-click rolls the window up too, as System 7.5's WindowShade
  control panel did. Elsewhere a double-click does what each era's did: nothing under System
  6, maximise under Windows, minimise under the Mac OS X and Snow Leopard lights.
- **System 7.1 gets its own Apple menu** — About This Macintosh, Alarm Clock, Applications
  (the alias every System 7 user kept there, to start programs), Calculator, Chooser, Control
  Panels, Key Caps, Note Pad, Scrapbook — instead of Mac OS 9's
  (`menuBar.appleMenuStyle`), and its strip is chosen by `dock.controlStripStyle` rather
  than by its palette.
- **Fix: the Control Strip follows a switch between two strip themes.** From System 7.1 to Mac
  OS 9 (or back) the old strip — its modules, its look — stayed until RetroMac restarted.
- **Fix: dock rearranging lands where it is let go.** An icon dragged to the right went one
  place too far, and folders beside the trash were placed by the apps' positions; the drop
  point is now counted from the icons actually on screen, within the icon's own group, and a
  folder dropped in from the Finder lands where it falls too. The Settings list reorders in
  memory while dragging and saves once on the drop; letting go outside it changes nothing,
  and a drag that does not carry the row (text from elsewhere, a drag cut short) moves nothing.
- **Fix: dragging a window by its bar.** A short first drag, over before the window's
  Accessibility element had arrived, was lost; a position still being set for one window
  could land on the next one dragged.
- **Fix: disks on the desktop follow mount and unmount** instead of waiting for the next
  theme switch.
- **Fix: a second RetroMac running** (the dev build beside the release) no longer has its
  square window corners reset by the other one starting up.
- **Fix: no dock left behind.** A switch could build the dock twice and lose track of the
  first; it stayed on screen until RetroMac quit and showed as soon as a theme without a dock
  (Mac OS 9 (authentic), System 7.1) took over. Every dock window goes when the dock is
  rebuilt or put away, and an open stack or preview with it.

## 2.8.7

- **A folder in the dock from Settings.** Themes ▸ Apps in the dock ▸ "Add app or folder…"
  takes a folder too — a Downloads folder on an external disk, say — and puts it in the dock
  as a stack. Dragging a folder onto the dock did this already; the button only took apps.

- **Fix: nothing piles up over a long session.** A review for memory that grows with ordinary
  use found four slow build-ups, none of them large on its own: the title bars kept what they
  had learnt about every window that never had a bar (a screen-sized one, say) after it was
  closed — now every window-keyed cache is checked against the WindowServer every 30 s; the
  Accessibility observer RetroMac adds for each app, with its run-loop source, stayed after
  the app quit; widget and TV windows left two key-window observers behind each time they
  were opened; and a stack's Quick Look previews were kept for the whole session, one per
  file and version — now at most 600 of them, 64 MB, released under memory pressure.

- **New theme: System 7.1 (authentic).** System 7.1 as a colour Mac showed it, at the
  Monitors control panel's "256": every icon RetroMac draws under the theme — the desktop, the
  Apple menu and its submenus, the Application menu, the Applications window, the Control
  Strip — is resampled to the pixels it is shown at and snapped to the Mac's standard 8-bit
  colour table (the 6 × 6 × 6 cube and the red, green, blue and grey ramps), with the hard
  edge of a 1-bit mask; the menu bar wears the rainbow apple (a manifest says
  `menuBar.palette: "mac256"`). The resolution and the desktop are the ones you have: the
  desktop pattern tiles across whatever the screen is, and windows keep their places.
  The **Control Strip** is System 7.5's on a colour Mac, pixel for pixel: every piece is the
  original's own art, taken from a screenshot of the real strip and snapped to the 256-colour
  table — the close box, the scroll arrows (sunk in and grey with nothing to scroll to, raised
  and black when there is), the tab with its grip, and the five modules it carried: AppleTalk
  Switch, File Sharing (crossed out in red while it is off), Monitor Bit Depth, Monitor
  Resolution and Sound Volume, whose waves follow the volume. A theme picks its own set with
  `dock.stripModules`. Sizes and behaviour are Mac OS 9 (authentic)'s: the tab rolls it out
  and in and sets how much shows, Option-drag rearranges the modules or moves the strip.
  The **desktop** has Macintosh HD at the top right, the Trash at the bottom right whatever
  the screen's size (a negative `gridY` counts from the bottom now), the Applications folder,
  and one icon per mounted volume under the hard disk (`type: "volumes"`); a selected name
  inverts rather than taking the accent colour. The **menu bar** has System 7.1's icon-only
  Application menu (`menuBar.applicationMenuIconOnly`), the Balloon Help `?` balloon
  (`menuBar.balloonHelp`) and the Apple menu of the day, with Mac OS 9 (authentic)'s pictures
  in the 256 colours. Windows use their own `system7` chrome, measured pixel for pixel
  from System 7.1 running in an emulator: a 19 px title bar with six #777777 stripes on
  #EEEEEE between a #CCCCFF light edge and a #9999CC shadow, the close box left and the zoom
  box right sunk into it in #333366 and #AAAAAA, the 1 px black frame with its 1 px shadow, and
  scroll bars with #9999CC arrows in raised #DDDDDD boxes, a dotted track and the fixed 16 px
  scroll box with its lavender grip; an inactive window's bar is white with a grey title. The
  title bars over real windows, the widget windows, the TV window (its picture in colour
  now), the Applications window and the theme's Read Me all wear it. The
  menus open at once: the Apple menu's submenus (the Applications folder, Control Panels,
  Favorites and the three recent lists) are read when they open rather than when the menu is
  built, every picture is converted once and kept, and the conversion works on the raw bytes
  through a 32 768-entry lookup table. Battery reads slowly, volume and network on their
  events.

- **Starfield Simulation.** The Windows 2000 screen saver, for every theme: white squares
  streaming out of the centre of a black screen, drawn as the original drew them (the far
  plane, the star sizes, the 20 ticks a second, the speed ramp and the integer arithmetic
  follow Ilya Kalimulin's disassembly of `ssstars.scr`, MIT — LEGAL.md). In the screensaver
  picker of every theme, and as a real macOS `.saver` module with the others.

- **The Apple cover stays off without Accessibility.** The retro Apple in the menu bar is
  placed by asking the menu bar where the Apple is, which takes the Accessibility permission;
  without it the cover could only guess and sat beside the real Apple or half over the first
  menu. Now it is not shown at all, and the Apple-logo picker under Desktop is greyed with the
  reason. In the same spirit the Shader Presets menu greys every full shader (and Surprise)
  while Screen Recording is missing and says why, leaving the Lite presets, and everything
  in the wallpaper scope, which never captures the screen.

- **Settings ▸ General ▸ "macOS defaults".** The emergency exit: turns the theme and the
  shader off and puts the system back whether or not RetroMac remembers changing it — the
  cursors from the factory capture, every Finder, window-corner and animation default a
  theme may write (deleted, so macOS uses its own), the Dock (shown, bottom, Genie), the menu
  bar, the desktop icons, the wallpaper, the appearance and the Terminal profile. Confirmed
  first, since it also resets those defaults where the user had set them.

- **A leftover square-corner setting is cleaned up.** The title bars' corner value
  (`NSConvolutionOverride1` = 0.5, the smallest the key takes) could outlive RetroMac: a
  session killed outright never restored it, and a second RetroMac running beside it (a
  development build next to the release) snapshotted that 0.5 as the user's "original" and
  put it back on every restore — every app then opened with square corners, theme or no
  theme. Nobody sets 0.5 by hand, so at launch an untracked 0.5 is deleted (and the Finder
  refreshed), and a 0.5 found while snapshotting is recorded as "unset".

- **The Apple cover takes the first click.** A theme's own Apple menu did not open while
  another app was in front: the cover was a plain window, so the first click only activated
  RetroMac and was swallowed, and a cover made before the theme came up ignored the mouse
  until a later refresh. It is a non-activating panel now that accepts the first click, and
  whether it takes clicks is settled the moment the theme changes.

- **Fix: a click on a background window's themed title bar brings that window forward at
  once.** The window is raised first and its app activated after — through Accessibility, since
  macOS 14 lets an app in the background activate another only that way — so it is the clicked
  window that comes to the front and not whichever of the app's windows was frontmost, and none
  of it runs on the main thread any more (a browser slow to answer Accessibility put up the
  spinning cursor). Dragging a window by its bar starts afresh from that window on every press
  and sets the position in the background, coalesced: a mouse-up that never arrived no longer
  leaves a stale starting point that threw the next drag — of this window or another — off.
- **Fix: desktop names that wrap to two lines get a plate that fits.** The plate and the
  selection were sized from font metrics, which a pixel font understates: "Time Machine" got
  a plate the label's full width, "Macintosh HD" one line of plate and a second line cut in
  half. They are measured by the label's own cell now, as it wraps, and the label is as tall
  as its two lines.

- **Fix: the themed dock gives way to the macOS Dock when auto-hide is switched off.** RetroMac
  keeps the real Dock out of sight by setting it to hide with an endless delay; switching
  "Automatically hide and show the Dock" off in System Settings (or ⌥⌘D) brought it back over
  the Snow Leopard or Mountain Lion dock, which then only showed while auto-hide was on. RetroMac
  now notices within two seconds, takes the choice for the themed dock (it stays put), hands it
  to macOS when it lets the real Dock go, and hides the real Dock again.
- **Fix: the status menu names the theme you chose in Settings.** "Themes ▸ …" kept the
  previous theme until something else rebuilt the menu.

## 2.8.6

- **New theme: Mac OS 9 (authentic).** The desktop as it was, next to "Mac OS 9.2 Classic",
  which stays as it is. No dock: programs open from the Finder, and the **Application
  menu** at the right end of the menu bar (the front app's icon; Hide, Hide Others, Show All,
  the running apps with a tick at the front one) switches between them. The **Control Strip**
  along the bottom-left edge holds the system, not programs: AppleTalk turned network
  connection, File Sharing, colour depth, monitor resolution (with the real modes, and a
  15-second "keep or revert" after a switch, as the Monitors control panel had), sound volume,
  the battery on a portable, video mirroring with a second display. The tab at the screen edge
  collapses the strip and drags it up and down; the size box at the other end sets how much
  shows; the arrows scroll the rest. Position, width and collapse are remembered. The desktop
  holds Macintosh HD, Applications and the Trash. The Apple cover opens the **Apple menu** of
  the day — About This Computer, Applications, Apple System Profiler, Calculator, Chooser,
  Control Panels, Favorites, Network Browser, Recent Applications, Recent Documents, Recent
  Servers, Sherlock 2, Stickies — each pointed at what macOS has now, the recent lists read
  from the Finder's own. The Application menu shows the theme's icon for apps it knows and
  the app's name beside it, as Mac OS 8.5 onwards did; an app picked there comes to the
  front with every one of its windows, and one whose windows are all minimised gets its
  first back. A window minimised under this theme — the bar's box or ⌘M — does not shrink
  into the corner where the hidden Dock is: its picture, bar and all, zooms away to the top
  of the desktop and is gone, the zoom rectangles of the day; a still of what lies under it
  hides the real minimise meanwhile. The Platinum title bar over real
  windows is drawn line for line like the widget windows' bar, in every state, and stands a
  point out on each side, on the hairline macOS draws round every window, so its frame is
  flush with the window as seen (with the window border on, the border covers that line and
  the bar is exactly the window's width); the theme readme's bar is Platinum too. The menus themselves — the Apple menu, the Application menu,
  the Control Strip modules' — are drawn by RetroMac in Platinum (#DADADA, Charcoal, the blue
  highlight, fly-out submenus that scroll with arrows when they outgrow the screen), with the
  theme's own pictures on the first level; this macOS shows no images in an NSMenu at all. The
  strip goes under the Live Wallpaper Plus shader like the dock does, at twice its 1× size,
  on the bottom edge. A module with one thing to do (network, sharing, the battery: open its
  settings) does it on the click; only a choice gets a menu. The sound module stands up the
  slider of its day: press, drag, let go — Platinum track, seven ticks, the round-shouldered
  knob — not the Windows tray's popup. Four more modules from the original strip: Keychain
  (lock every keychain; open Passwords), Media Bay (the removable volumes, each with Eject),
  Printer Selector (the default printer, the others to pick) and SoundSource (output and input
  device); Video Mirroring is always on the strip and says when it lacks a second display.
  Option- or Control-drag rearranges a module or moves the whole strip to either edge and up
  and down it, as the original did; the order is remembered. A second click on a module closes
  its open menu. The strip is 36 pt tall, one and a half times its 1× size — in step with the
  desktop icons' labels and the menus — and Settings ▸ Dock ▸ Control Strip has Small (24 pt)
  and Large (48 pt) as well; its tab
  rolls it out and in over a third of a second, the modules sliding from behind the tab, as
  the strip of the Classic theme does.
  The modules end in the small black triangle the originals had, the scroll arrows are the
  hollow Platinum arrows, and the keychain, colour-depth, printer and speaker modules wear
  the era's pictures (`icons/strip-<module>.png`; a module without one draws its own). The
  menu-bar band on the wallpaper is flat #DDDDDD. The Platinum menus and the Application
  menu are set in ChiKareGo2 (Giles Booth, CC BY), Chicago 12 as a bitmap face; the desktop
  icons are labelled in Pixel Operator (Jayvee Enaguas, CC0) on a `#CFCFE1` plate, through the
  new `desktopLabel` manifest key, with air between icon and plate. Both faces ship in
  Resources/Fonts with their licences. The Platinum menus scroll with the trackpad or wheel,
  not only by their arrows, and a second click on the Apple cover closes the Apple menu.
  Theme authors: `dockStyle: "controlStripModules"`, `menuBar.applicationMenu` and
  `menuBar.appleMenu` in docs/THEMES.md. Settings ▸ Themes was cut off 9 pt at both
  sides under this theme (a row with two segmented controls and a button outgrew the pane
  and the whole view with it); the size picker has its own row now.

- **Experiment: title bars in theme style.** Under Themes ▸ System integration, next to the
  window borders, when Mac OS 9 or Windows XP is selected: a Platinum or Luna title bar over
  every real window. It is RetroMac's own panel above the window, not a change to the app, and
  its controls drive the real window through Accessibility: close, minimise (the WindowShade
  box minimises), zoom the way the era did (to the screen and back, stopping at the taskbar;
  never native full screen), and dragging where the traffic lights used to be. Everywhere else
  the bar lets the mouse through, so the native drag and double-click keep working. The bar
  that belongs to the front window draws active, the others draw inactive. The windows are
  square while it is on: macOS is asked to stop rounding them (the same corner setting the
  "Classic Finder" tweaks use, at its smallest value, snapshotted and put back), which every
  app picks up when it is next opened. Apps can be left alone ("Leave these apps alone", from the
  running apps or any app). A closed window takes its bar with it at once, and a dragged
  window's bar keeps up. Known limits: a toolbar that shares the title bar (Safari, Finder)
  loses its top edge under the strip, and a window the size of the screen gets no bar.

- **The Aqua dock's magnification stopped reading from disk.** The name label above the
  magnified icon looked the app's name up on every mouse move — the app bundle's localized
  Info.plist for a pinned app, two LaunchServices round trips for a running one — which was a
  quarter of the main thread's time while the pointer crossed the dock. Names are kept now.
  The title-bar overlay no longer re-orders its panels every three seconds either, only when
  the z-order actually changed.

- **The dock stutters no more while the title bars or lights are on.** The overlay watched the
  pointer through a global mouse monitor, to hand its panels the mouse when it reached a
  control. With such a monitor installed, the WindowServer delivered the dock's own mouse
  moves in bursts (thirty a second with gaps of up to 700 ms instead of a steady stream) from
  the first change of front application on, which is what made the magnification judder.
  The overlay now asks where the pointer is 25 times a second instead, which the dock does
  not notice. The dock's own auto-hide watched the pointer the same way and juddered the same
  way once it was revealed; it polls now too. Measured with the dock's new cadence log
  (`RETROMAC_DOCK_STATS=1`).

- **The "Classic window corners" hint no longer traps the boot screen.** With the title bars
  on, the one-time hint ran as a modal alert in the middle of the switch: it sat under the
  boot cover where nobody could see it, and its modal run loop starved the timer that takes
  the cover down, so the Windows Me and Mac OS 9 boot animations looped until the unseen OK
  was found. The hint now waits until the switch has settled and the boot screen is gone, and
  only appears if the corners are still wanted by then (a launch turns the bars on, off and on
  again while it recovers, and used to fire it prematurely).

- **The lights leave with the window when its own minimise button is pressed.** Three
  things kept them on the shrinking picture: the WindowServer's minimise event arrives once
  the genie has finished (measured: nothing earlier is sent, for any window); the press
  itself blocked RetroMac's main thread until the app's animation was over, so the panel's
  disappearance was never committed in time; and a click in the 40 ms before the hover poll
  made the panel hot went to the real light underneath, minimising natively with our lights
  still on top. Now every panel takes the mouse from the start (the poll is gone; the view's
  own tracking area does the hover), a close or minimise through the overlay hides the panel
  at once and presses the real button off the main thread, and the window is left alone for
  a second so no fresh measurement puts the lights back mid-genie; the window border goes
  with them. Cmd-M and the Dock still have only the late event: there the lights and the
  frame stay for the genie's half second.

- **Title bars, third audit, and the lights leave the window corners alone.** The lights
  styles no longer write the global corner default (they asked for 5 pt, Snow Leopard's
  rounding): it is a value every app reads at launch and it puts a mask on the app's windows,
  under which Webex showed every participant grey while its own camera preview ran. The bars
  keep it (square corners are their point) and the Settings row says what that can do to a
  video app started meanwhile. Accessibility reads (the lights' positions, titles) run on a
  queue of their own now, so an app that does not answer costs its timeout there and not in
  the dock's magnification; the user's own actions stay where they were. A title fetched
  through Accessibility is asked for again when its window comes forward (the earlier attempt
  listened to an event that names no window). A theme change within one style (95 → 98 → Me,
  a Plus! scheme) redraws the bars at once. Two windows resized within half a second are both
  re-measured. A late photograph cannot land on a bar rebuilt by a theme switch. A live resize
  updates that one border instead of the whole list. Aero's glass follows the bar's rounded
  corners and the frame's sides stop under them. A window moved or shortened to make room for
  its bar goes back when the bars go off, unless the user has moved it since.

- **Title bars, second audit.** A dictionary of bundle identifiers was written from the
  window-list thread and pruned on the main thread at once (a crash waiting for an app to quit
  mid-sync); it is main-thread only now. A window without buttons was measured again every
  second because dropping its overlay also dropped its retry schedule; the schedule survives
  (1, 2, 4 … 30 s). A bar takes the mouse from the moment it appears, so a window opening under
  a resting pointer no longer lets the first click through to whatever lies behind; the lights
  panel is routed right after it appears or moves. The patch over the real lights only shows
  the newest photograph, and when a capture fails it stays out of the way (the real lights
  remain usable) instead of catching clicks while showing nothing. An excluded app's window
  border no longer frames an empty strip above it. The patch is re-ordered only when the
  order changed, a live resize re-syncs the borders once per turn, and a bar buried under its
  own window (Chrome's new tab) is detected without re-ordering everything every second. A
  window pushed down to make room for its bar is shortened when it would end under the
  taskbar, and never touched while a mouse button is down. Titles read through Accessibility
  are asked for again when the window comes forward; the lights are re-measured once a resize
  has settled. A zoom the app refused leaves no restore state behind. The permission going away
  stops the feature instead of leaving dead buttons. And the Luna and Aero bars round their top
  corners now that they sit above the window.

- **Chrome's tabs no longer bury the lights.** Opening a tab raises Chrome's window over the
  Aqua lights without the WindowServer reporting a reorder, and the overlay's own check for a
  changed z-order looked only at other apps' windows, so nothing put them back until the
  window moved. The check now covers RetroMac's own panels too; the lights return within a second.

- **The menu-bar Apple logo stopped blinking.** Every screen-parameter change (a full-screen
  window covering the menu bar, a boot screen, a crash) and every theme switch tore the logo's
  windows down and made new ones, several times per switch; it now keeps its windows and only
  moves them, and a burst of update requests is answered once.

- **A crash on a theme that keeps the menu bar no longer ends before it begins.** Covering the
  visible menu bar with the crash's full-screen windows made AppKit report changed screen
  parameters a moment later, which the crash took for a display being unplugged and aborted
  on: on Mac OS 9 (and any theme with the menu bar showing) the bomb never appeared. Screen
  changes in the first seconds are now ignored, as focus changes already were.

- **The boot screen can always be clicked away, and a stuck switch cannot lock the Mac.**
  The click used to run the waiting theme switch first and take the cover down after, so a
  click sat through the whole switch — and a switch that blocked (an Apple event to a Finder
  the theme's own tweaks were relaunching can wait two minutes) left a full-screen key window
  over everything, with no Escape. Now the cover comes down first; a watchdog on another thread
  removes it through the WindowServer if the main thread stops answering under it for four
  seconds; and every Apple event RetroMac sends gives up after four seconds instead of two
  minutes.

- **Traffic lights keep up with a dragged window.** The lights were re-measured through
  Accessibility for a window's first seconds, and an app being dragged answers slowly — nine
  round trips at up to half a second each was the pause before the orbs caught up. They are
  measured once now, against the corner Accessibility reports in the same breath.

- **Windows 95, 98 and Me: the caption is the size of the theme's own windows** (22 pt, 20×18
  buttons), not the 18 pt of a 96-dpi screen next to them.

- **Under the Mac OS X and Snow Leopard lights the windows round their corners the era's way**
  (about 5 pt), through the same corner setting the bars use to square them, for every app
  opened after the switch.

- **The title bar sits above the window now, not on it, for every Windows and Mac theme.**
  System 6 (racing stripes, close and zoom boxes), Mac OS 9 (Platinum), Windows 3.1 (the
  system-menu box, ▼ and ▲), Windows 95, 98 and Me (the caption in the theme's own colour
  scheme, three bevel buttons), Windows XP (Luna) and Windows 7 (real Aero glass, the desktop
  blurred behind the bar). Mac OS X, Mountain Lion and Snow Leopard keep the lights-only mode.
  The bar is added on top of the real window, outside it: the real title bar and
  its toolbar stay whole and clickable (Finder, Notes, Safari, Mail included), the bar is the
  window's own to drag and double-click, and the frame goes round both. What is left of the
  real bar is its three lights, and they disappear under a patch that wears the bar's own
  colour, photographed off the screen beside them, so light, dark and inactive all match. A
  window with no room above it is moved down by the bar's height; a zoomed window leaves the
  bar its room.
  The frame is 3 pt on Windows XP instead of 4, has no edge of its own above a Windows bar
  (the caption is the top of the frame, as it was), and paints nothing into the corners: the
  windows are square, and the few that were open before stay rounded until they are reopened.

- **Title bars, hardened after review.** Every Accessibility request this process makes now
  gives up after half a second instead of six, so a hung app no longer hangs RetroMac (checked
  with a frozen TextEdit: RetroMac answered in 50 ms). Where a window keeps its lights lower
  (Finder, Notes, Safari) the strip grows to cover them. The bar needs the
  Accessibility permission and says so in Settings; a click on a window that is not in front
  brings it there first; the dead zone over the real lights is measured per window; a long
  Platinum title is shortened in the middle instead of running over the boxes; a maximised
  Luna window shows Restore, an inactive one pales its buttons; zoom remembers what the app
  actually allowed, so a window with a size limit restores too; windows the size of their own
  screen are told apart on a second monitor; titles are cached and app icons too. And it
  stays off the main thread's back: the window list is fetched in the background, the
  overlays are re-ordered on the WindowServer's events instead of every pass, and the
  safety-net poll runs once a second — 1.8 ms of main-thread work per second instead of 15,
  which is what stuttered the Snow Leopard dock's magnification.

- **Experiment: traffic lights in theme style.** The same switch on Mac OS X and Snow Leopard
  covers only the three lights: Snow Leopard's glossy orbs from the theme's own artwork, or
  Aqua gems for Mac OS X, at the exact spots the real lights sit in each window, with the ×,
  − and + on hover. Nothing else about the title bar changes, so toolbars keep their top edge.

## 2.8.5

- **Paint, Solitaire, Minesweeper, Internet Explorer and 3D Pinball open again.** The site
  that hosted these 98.js programs (bored-win98.pisaucer.com) went off the air in September;
  its DNS name is gone, and the earlier github.io address still redirects into that void. The
  five Windows themes now load them from 98.js.org, the upstream project's own site, and a
  theme or desktop layout saved with an old address is rewritten on open. The native
  Save/Print bridge is trusted for the new host only.

- **"Do not turn off your computer."** Two boot failures more: Windows XP installing update 3
  of 7 at shutdown, with the green Luna bar, and Windows 7 configuring updates at the next start,
  counting to 35% and staying there, and half the time giving up ("Failure configuring Windows
  updates. Reverting changes."). Like every boot failure they run on their own clock and end in
  the boot screen; Esc still ends everything.

- **The taskbar works without the Accessibility permission.** Until now the Windows taskbars
  showed no task buttons at all without it, and the app put up the system permission dialog
  at every start. Now they show one button per running program instead of one per window,
  clicking the active one hides the program the way minimising did, and a small caution sign at
  the left of the buttons says why and asks for the permission with one click. The system
  dialog at launch is gone; the Setup Assistant and Settings ▸ General still offer it.

- **`minAppVersion` in theme.json.** A theme can say which RetroMac it needs; an older build
  skips it with a line in the log rather than loading half of it. Compared numerically, so 2.10
  is newer than 2.9.

- **Documentation.** `docs/THEMES.md` describes the theme bundle, every manifest key, the
  desktop icon types and how to test a theme. `LEGAL.md` says what in the app was written for
  it, what is other people's free software, and what is the original artwork of the companies
  whose desktops it recreates, and whom to write to about any of it. The README shows the app
  instead of describing it: a hero, a tour, a gallery, and the download link at the top.

## 2.8.4

- **A smaller download.** The release binary is stripped (its symbols go to a dSYM next to
  the bundle), the Warcraft maps that came unpacked are gzipped like the rest, and the three
  Windows 7 wallpapers and Mac OS 9's poppy are re-encoded at a sane JPEG quality. About 15 MB
  less in the app, no visible change.
- **Settings, tidied.** One home per setting: the per-theme shader switch and preset are under
  Shader ▸ When only; wallpaper, desktop-icon size and the menu bar (tint and the Apple logo)
  under Desktop only; "hide the menu bar / desktop icons while the shader is on" under Shader ▸
  Where, next to the scope they belong to; the Setup Assistant under General only; permissions
  under General only, with Health Check left to what this Mac can do. The thirty-row "Behavior"
  card on Themes is four cards that say what they hold — Behaviour, Dock, the theme's extras,
  System integration. Screensaver, Games and Health Check use the same cards as every other tab
  instead of a system form. The hints that ran to six or eight lines are one line again. A
  wide control — a three-way segmented picker, a slider with its value, a text field with a
  button — now sits under its label instead of drawing over the hint, which is how the Live
  Wallpaper scope picker came to be unreadable. Switching "Show theme widgets" or a Windows
  tray messenger applies at once instead of at the next theme change. Three hundred lines of
  unreachable settings code are gone. `docs/SETTINGS.md` describes the window and its rules.

- **Windows 95 and 98: the seventeen pattern wallpapers.** Black Thatch, Blue Rivets, Bubbles,
  Carved Stone, Circles, Forest, Gold Weave, Houndstooth, Metal Links, Pinstripe, Red Blocks,
  Sandstone, Stitches, Straw Mat, Tiles, Triangles and Waves, under Change Wallpaper, each
  tiled edge to edge the way the originals were rather than stretched. A wallpaper option can
  now be tiled on its own, next to a photograph that is not.
- **Windows 95 has its hourglass.** Its own cursor set: the Retrosmart arrows with the real
  Windows 95 wait cursor.
- **Snow Leopard and Mountain Lion swap the pointer**, using the Mac OS X set; the Aqua arrow
  did not change between 10.0 and 10.8.
- **Mountain Lion has a boot screen**, the same as Snow Leopard's.
- **New icons:** Reminders on Snow Leopard; Word, Excel and PowerPoint on Mac OS X.

- **Windows 95 and Windows Me swap the pointer too.** Both kept the macOS cursor; they now use
  the same black-arrow set Windows 3.1 uses, which is what those desktops looked like. Windows 98
  is unchanged: the system pointer by default, the Plus! sets with their schemes.

- **Lite shaders cover every screen.** The Lite presets drew one window across the union of
  all displays. With an external 1x monitor as the main display next to the 2x built-in, AppKit
  handed that window to the built-in's scale and a band of the external screen was left without
  the effect. There is now one Lite window per screen, in that screen's own scale, rebuilt when
  a display is plugged in or out — the same shape the full shaders and the wallpaper shader have
  always had.

- **Retro Crashes: more of the period.** Twenty-six new scenes, in three kinds.

  *More failures.* "The instruction at 0x… referenced memory at 0x…" for XP and 7; the System
  Shutdown dialog of the summer of 2003, counting down from 59 with no button, which restarts the
  machine when it reaches zero; Dr. Watson; "It's now safe to turn off your computer", in
  orange; the floppy that was not there ("A:\ is not accessible", Retry, the drive hunting,
  Retry again); the scratched CD ("Data error (cyclic redundancy check)"); and on the Mac, "This
  disk is unreadable by this Computer", where Initialize is the mistake and the initialising
  fails. XP's Stop error now has a sequel: a little while after the machine comes back, it asks
  whether Microsoft may hear about it.

  *The Iomega Zip.* The Windows 95, 98, Me and XP desktops have a Zip drive on them now. Open
  it and the drive starts clicking: the click of death, synthesised like the hard disk, a
  run-out and a knock every half second. Windows reports the only thing it knows ("D:\ is not
  accessible", or on XP "The disk in drive D is not formatted"), and Retry makes it click again.
  It never happens on its own — only when you open the drive — and it is the one crash that is
  not in the random draw.

  *The machine not coming back.* After "Restart", sometimes the boot fails first: "Non-System
  disk or disk error", "NTLDR is missing", "BOOTMGR is missing", "S.M.A.R.T. Status BAD", the
  full-screen ScanDisk that Windows 9x ran after every unclean shutdown (with the bar that stalls
  somewhere in the middle), CHKDSK with its ten seconds to skip, the Sad Mac, the blinking
  question-mark folder, the prohibitory sign. Any key moves the boot along; so does waiting. A
  switch turns them off.

  *Moments.* Not a crash: the beach ball, the wristwatch, the hourglass, Windows 7's busy ring,
  CGA snow, the palette going for a beat, the picture losing sync and rolling before it locks
  with a click, the monitor's relay switching modes. A few seconds, no build-up, no error, and
  they pass. On their own clock — about three times as often as the failures at the same
  setting, with no daily limit — and their own switch.

  A text-mode screen now fills the display — 16:9 edge to edge by default, or 4:3 at full
  height from a new picker under Picture — instead of sitting in a black frame at whole-pixel
  size. A blue screen was the whole screen.

  "Crash Now" — the flyout button, the menu entry, "Surprise me" — now walks through the
  era: every failure, boot failure and moment once, in a shuffled order, then a fresh shuffle,
  never the same one twice in a row. Pressing it to see them all shows them all. The crashes
  that happen by themselves keep their weighted draw, and a boot failure on its own still only
  follows a restart.

  Every scene is in the settings list with its own Show button and its own toggle. Text screens
  gained a blinking cursor, progress bars and countdowns; dialogs gained a clock and a button
  that goes on to the next stage instead of closing. The watchdog now sizes itself to the scene
  it is watching rather than to a flat minute, so the countdown can run its course. Program and
  file names on the new screens are RetroMac's own where they can be, so nobody learns anything
  false about their machine.

  Without Screen Recording there is no still to freeze, and the windowed errors used to land
  on a black screen. They now land on the live desktop: not frozen, but yours. Text screens and
  the blackout before the boot screen stay black, as they were.

  Two fixes on the way: an interrupted Explorer restart now brings the desktop icons back, and
  the liveness check no longer ends an Explorer restart after two seconds for having no window —
  it has no window on purpose.

- **Live Wallpaper can now cover the whole desktop, not just the picture.** A new switch under
  Settings > Desktop runs the selected shader over the desktop picture, RetroMac's own desktop
  icons, the retro dock and an open start menu in ONE pass, so the scanlines run through all of
  them instead of restarting in each. Application windows are never touched. Getting one pass to
  span them meant putting the dock and the start menu into the band below the application windows
  while the mode runs, which is the visible cost: the retro taskbar is not on top while this is
  on. The effect also runs at the display's frame rate rather than the usual 30, because it now
  carries the dock's own magnification, and five frames of a 0.18 second animation looked exactly
  as stepped as that sounds.

- **The status menu lost four things it did not need.** "Apply to Full Screen" is gone, since that
  is what the effect does unless told otherwise, and "Apply to Window" is a switch instead of a
  second line with a tick on it. Window borders moved to Settings > Themes, "About This Theme"
  left the menu and stays on its desktop icon, and the floating launcher button became an icon in
  the menu's header next to Retro Mode, where it reads as a way back into RetroMac rather than as
  an afterthought under the setup assistant.

- **Mac OS 6 and 9 crash alerts: the text lines up, and every alert has an icon.** The fault line
  carried eight hard-coded spaces to indent it, which is an arbitrary width in a proportional face
  and left it standing out of line with the sentences above and below. All lines now share the one
  left margin the renderer already had, with a blank line where the original put a gap. And the
  "application has unexpectedly quit" alerts drew no icon at all while the layout still reserved
  the space for one, so they looked like the artwork had failed to load; they take the caution
  triangle now, drawn rather than bundled, in one bit for System 6 and in Platinum for Mac OS 9.

- **Windows 95/98/Me: the calculator's top strip was narrower than the rest of the window.** The
  title and menu bars were inset three pixels a side while the body beneath them spans the full
  window and paints over the frame, so the top sat four pixels narrower than everything under it.
  All three now share one width.

- **Windows Me folder and TV windows lose the navigation toolbar and the address bar**, and the
  web-view panel down the left gets the real banner artwork instead of the gradient standing in
  for it. What makes a Me window read as Me is that panel, not the buttons above it. The File and
  Window menu bar takes the theme's own face colour; it was the one grey surface the scheme
  recolouring had missed.

- **Office icons for Windows Me and XP.** Word, Excel, PowerPoint and Outlook in their 2000-03
  artwork, at each theme's own icon size. Outlook had no mapping in any theme before.

- **Windows 98 quick launch:** the Explorer and MS-DOS icons corrected in the same way Windows Me
  got them, and the messenger tile is ICQ.

- **Retro Crashes is on the Get More page.** It was gated behind the licence, wired to the unlock
  screen and listed as a paid feature everywhere except the one page the Setup Assistant shows to
  ask for the purchase. A test now checks that every paid feature is named there, and that the
  page sells nothing that is not actually gated.

- **The TV channel list gets a clean-out and six new channels.** Vevo's four streams had gone
  dead at their old addresses; they come back on working ones as VEVO 90s, VEVO 80s and VEVO 2K,
  joined by XITE 90s Throwback and XITE 80s Flashback in the slots the dead 90s and 80s channels
  held. Vevo Retro Rock has no successor and is gone. New alongside them: Totally Turtles, RetroTV
  and The Addams Family.

  Existing channel lists are updated too, not just fresh installs. The swap matches on the stream
  URL rather than the name, so it keeps each channel where it was along with the CRT preset chosen
  for it, leaves a channel alone if you had already pointed it somewhere else, and never brings
  back one you removed.

- **The muted tray speaker is visible again.** Muting drew the same grey speaker at 40% opacity,
  which works for a colourful icon and fails completely for this one: the speaker is mid-grey and
  so is the taskbar under it, so "muted" read as a half-erased icon rather than as a state. It now
  stays at full strength and takes a red prohibition sign over it — red being the one colour a
  Windows taskbar does not otherwise use, which is why it still reads at fourteen points. And the
  volume slider now tells the taskbar when it changes something: it never did, so muting from the
  popup left the tray showing the old state until an unrelated redraw came along.

- **The Windows 95/98/Me tray has one rhythm again.** The three spaces in it came from three
  unrelated expressions and worked out to 5, 3 and 11 points, so the speaker was glued to the icon
  beside it while the clock sat in a hole. All three now come out of a single number, derived so
  they cannot drift apart again. Windows XP and Windows 7 are untouched: XP carries the
  hidden-icons chevron and a differently proportioned speaker, and Windows 7 draws its own glyphs.

- **Pick the messenger in the tray: MSN or ICQ.** The icon file was called `icq.png` in every
  Windows theme while three of them held the MSN logo, which is why the code said ICQ and the
  taskbar said MSN. They are named for what they are now, and Windows 95, 98 and Me carry both, so
  Settings ▸ Dock offers the choice. MSN stays the default because that is what the tray has shown
  until now. Worth knowing while choosing: ICQ arrived in 1996 and MSN Messenger in 1999, so on a
  Windows 95 desktop the flower is the more period one of the two.

- **"Chaotic" crashes now actually happen.** The setting named for demos was the one that could
  not fire during a demo. Every tick asked whether the user was at the machine but between
  actions, which it read as idle time between three seconds and two minutes — and somebody who
  picks the demo setting then sits and watches stops touching the machine, sails past two minutes,
  and from that moment fails the test forever. Ten minutes of silence after launch sat on top of
  it. Chaotic now keeps only the lower bound, so a crash still never lands mid-keystroke, and its
  warm-up is thirty seconds; the other levels are unchanged, because for those the point is to
  catch you during a working day. The setting also says its cadence now, roughly every 25 minutes,
  instead of only "for demos" — twenty-five minutes of nothing was often correct and there was no
  way to tell. And the scheduler writes down what each tick decided, so "it is armed and nothing
  happens" is answerable: until now the two steps that swallowed the tick left no trace while the
  tab read "Armed".

- **The Mac menu bar matches the era again, without being asked.** macOS gives no way to recolour
  the menu bar, but it is translucent over the desktop picture, so RetroMac paints a strip of
  menu-bar height into the top of the wallpaper it renders anyway — System 6's white bar under its
  hard black rule, Platinum's flat grey, Aqua's pinstripes, the 10.6 gradient. That has been in the
  app for a while as a switch that was off unless you found it, which meant the first thing your eye
  landed on was the wrong menu bar. It is on by default now for the five Mac themes, still a switch
  under Desktop ▸ Wallpaper, and an explicit "off" is remembered. Windows themes are untouched: they
  either hide the bar or draw their own, and a grey band across the top of their wallpaper would be
  a defect rather than a tint.

- **The shareware episodes are in the Game Library.** Doom, Heretic, Duke Nukem 3D, Quake and
  Quake II each shipped a free episode that its publisher wrote a licence for: Duke's says in
  capitals that individuals are encouraged to give copies away. Those episodes now have a button
  on the card, beside what the game needs and what was found on your Mac. Four of the five were
  already in RetroMac — they are what happens today when you start one of those games with no data
  at all, which used to arrive as a surprise in the middle of launching. None of them overwrites a
  full game that is already there.

- **Quake II's demo download works again.** It pointed at an Internet Archive item that has since
  been taken down, so it had been failing silently. It now comes from id Software's own file
  archive: the original 1998 installer, unchanged, whose pak0.pak is byte-for-byte the one in the
  official demo. Doom's shareware episode is new; it is the one game here that never had a
  download at all.

- **The Game Library brings its own copy no more.** RetroMac downloads two games and only two:
  Freedoom, which is free software, and Shadow Warrior's shareware episode, which its publisher
  released for free distribution. The other eight are commercial games, and not one of the Archive
  items holding them states a licence, so RetroMac stops handing them out. Those cards still do
  the useful half of the job: they install the engine, name the exact file the engine wants, and
  look through your Steam libraries for the copy you already own — one press adopts it.
  Otherwise, point the card at your own files as before.

- **Cancelling a download now cancels it.** A cancelled multi-file title used to carry on
  downloading in the background with its card stuck on "downloading" forever, and a cancelled
  transfer could deliver its bytes into the NEXT title's folder under the next title's name — a
  half-finished Heretic replacing a working DOOM2.WAD. Both are fixed.

- **"Forget" no longer meant "delete".** Game data in a folder whose name merely began with
  "RetroMac", such as `RetroMac Backup`, was mistaken for RetroMac's own and would have been
  erased recursively by a sheet that promised only to forget the path.

- **Retro Crashes: fixes.** The sleep observer was removed from the wrong notification centre and
  piled up one per simulated crash. On a theme with no boot screen — Mountain Lion is one — the
  restored desktop after a simulated reboot flashed for two frames instead of holding its beat.
  And the list of apps that hold a crash back now looks at conferencing apps while they are merely
  running, not only while they are in front: OBS streams from the background, and sharing a screen
  in Zoom or Teams puts the shared window in front, never Zoom. Several explanations in the
  Crashes tab claimed more than the code checked and now say what they mean.

- **Credits say what is true.** Artwork borrowed for the themes was credited "for personal,
  non-commercial use", which is not what RetroMac is. Those passages now say what they actually
  are: unofficial fan tributes, with no ownership claimed and no affiliation with the rights
  holders.

- **Defrag has the drive to go with it.** The spindle spins up when you press Start and coasts
  down when the job stops, the head clatters across the platter on every cluster it moves, and a
  short tick lands as each one is written — all of it tied to what the window is showing rather
  than looped underneath it. A seek's texture follows how far the head just travelled, so a
  freshly fragmented disk stutters and a nearly sorted one only ticks, and the whole thing calms
  down as the progress bar fills. Pause leaves the platter turning and stops the seeking, because
  that is what a paused job sounded like. Nothing is sampled: it is three synthesised ingredients,
  so no recording of somebody else's drive ships under an unclear licence. There is a Sound button
  in the toolbar, and it remembers what you chose.

- **Retro Crashes.** Simulated system failures in period: the Windows 9x blue screen ("An error
  has occurred", the fatal exception, Windows protection error), the illegal-operation dialog, and
  the NT Stop screen with its memory dump for Windows XP and 7. A crash freezes the desktop —
  by laying a photograph of it over itself, so nothing is actually frozen — shows the error, and
  offers the recovery the machine of the day offered. Choose Ctrl+Alt+Delete and the screen goes
  black and the theme's boot screen plays.

  Nothing ever really crashes: no application is quit, no document closed, no restart issued, and
  no system setting is changed. That last part is the recovery story rather than a detail — since
  nothing global is touched, force-quitting RetroMac is itself a complete repair. Esc always ends
  it, switching to another app ends it, and it ends by itself after a minute.

  The Macintosh side is there too: the System 6 bomb with its always-dead Resume button, Mac OS 9's
  bus error with the advice to restart holding Shift, Mac OS X 10.0's text-console panic, and the
  grey "You need to restart your computer" curtain in its four languages for Snow Leopard and
  Mountain Lion.

  In Authentic mode a crash is a scene rather than a picture. For five or six seconds the pointer
  falls behind and then sticks, the picture starts tearing, and a hard disk spins up and begins to
  hunt — then the error arrives. Choose Restart and the screen goes black, the theme's boot screen
  plays, and the desktop comes back exactly as it was, because it was never touched.

  The drive is synthesised, not sampled: a spindle spinning up, the actuator seeking, and then the
  slow regular click of a head that has hit the stop and is retrying. Nobody's recording is
  shipped, and the sound can follow the length of the scene instead of being a fixed clip.

  The graphics glitches are the ones these machines really produced. Redraw trails — a window
  smeared across a desktop that has stopped repainting — only appear where they were possible:
  drawing straight into the frame buffer, so every Windows up to XP and both classic Mac systems,
  but not Windows 7 with its Desktop Window Manager and not Mac OS X, which composited from the
  start. Where the desktop ran in 256 colours the palette goes wrong; where it ran in millions, a
  colour channel arrives displaced instead.

  Each era has several failures rather than one, and picks between them: the 9x blue screens, the
  "System is busy" screen, and the invalid page fault blamed on whichever of EXPLORER, RUNDLL32,
  MSGSRV32 or IEXPLORE was unlucky; XP's "has encountered a problem" with Send Error Report, and
  Windows 7's "has stopped working"; the Macintosh bomb naming its fault the way each system
  version did, from "Bus Error" to "error type 11", and the plainer "application has unexpectedly
  quit" that did not take the machine with it; and on Mac OS X the panic plus the same news in
  Aqua. Every screen also fills its own blanks — addresses, stop codes and module names differ
  each time.

  The Windows dialogs are laid out the way the originals were, down to the buttons stacked in a
  column on the right and the register dump that unfolds behind "Details". Closing one does not
  always let you off: a program that had just performed an illegal operation often took the
  machine with it a moment later, so sometimes it does. There are two antivirus finds as well —
  Norton on the 9x machines, Symantec's notification window on XP — which are not crashes at all:
  nothing restarts, because nothing broke.

  No two crashes in a row look alike. The picker avoids the last scenario and the last shape of
  failure, so a blue screen is followed by a dialog or by the shell dying rather than by another
  blue screen — half the Windows 9x catalogue is a blue screen with different words on it, which
  is how a correct random pick can still feel like the same crash every time. The warning varies
  too: sometimes the pointer falls behind, sometimes the picture comes apart, sometimes both in
  turn, and sometimes the failure simply arrives.

  Dialogs keep the mouse pointer. Blue screens still take it away, because the machine was not
  answering, but a dialog you are meant to click needs something to aim with.

  One of them is not a screen at all: Explorer stops responding, the taskbar and the desktop icons
  disappear for a few seconds, and then the shell comes back. That was the most common Windows
  failure of the era by a distance, and it needs no overlay — RetroMac simply takes its own
  taskbar away and puts it back.

  A red "simulated crash" sits in the corner, and can be switched off for a video.

  Off by default. Set how often it may happen, from once a week to a demo mode, or leave it on
  manual. It stays quiet while the virtual camera is running, while something is being recorded,
  in front of Keynote, Zoom or Teams, and in the first ten minutes after launch. Part of the
  licence.

  The Windows 9x screen is drawn in the real 720x400 VGA text mode with the real VGA font
  (Px437 IBM VGA by VileR, CC BY-SA 4.0, credited in About), scaled up whole-number so the pixels
  stay square.

## 2.8.3

- **Putting your system cursors back is reliable now.** Restoring used to delete its own backup,
  so the next themed cursor re-captured whatever was on screen; after one imperfect restore the
  theme's cursors became the stored "originals" and the real ones were gone. The backup is kept
  for good now, capture refuses to run while a theme is applied, and restore tears the old state
  down before putting the originals back. It also restores per cursor identifier rather than per
  logical slot, which matters more than it sounds: five of the twelve slots have variants whose
  artwork genuinely differs, and the spinner alone is a 24x24 image of 24 frames under one name
  and a 28x40 image of 15 frames under another.
- **"Apply to Full Screen" is in the menu bar.** Only "Apply to Window..." had an entry, so once
  you had put the effect on a single window there was no visible way back. Both entries now sit
  together and the active one is ticked.
- Under the hood: the dock works out its row once instead of in four separate places that had to
  be kept in step by hand. That is what let the trash escape the bar in 2.8, and it had quietly
  caused two more mismatches nobody had noticed.

## 2.8.2

- **The trash sat outside the dock** on Snow Leopard and Mac OS X, and only snapped into place
  while the pointer was over the dock. The bar's width is worked out by listing every tile it will
  hold, and that list had no entry for the Dashboard icon, which was added to the dock later. The
  bar came out exactly one tile too narrow, so the last item — the trash — was drawn beside it;
  hovering hid the symptom because magnification reflows the row inside the bar. Mountain Lion was
  a tile short too, but has no trash, so nothing showed.

## 2.8.1

- **Exposé no longer hides RetroMac's own windows.** The window list skipped anything owned by
  RetroMac itself, which on a theme desktop is a large share of what you see: Television, the CPU
  monitor, Notepad, Calculator and App Folder windows are all ours. With only those open, Exposé
  reported "No windows" over a screen full of them. Nothing unwanted comes in as a result — the
  dock, Dashboard, the Exposé sheet, the pet, menus and desktop icons all sit above the window
  layer Exposé reads and were already excluded.
- With a second display attached, the screen that happened to hold no windows announced "No
  windows" while the other was showing them all. That message now means nothing anywhere.

## 2.8

- **Snow Leopard has its own chrome**: 10.6 no longer borrows Cheetah's early-Aqua look. Three
  themes used to share one chrome key, so a 2009 desktop wore a 2001 window. The title bar is
  measured off the original — unified grey, flat traffic lights, the separator along the bottom —
  and it comes with blue gel scrollers, period-correct icons for Chrome, iWork, Claude and
  ChatGPT, and the striped Macintosh HD.
- **Dashboard is back**: the widget layer macOS dropped in Catalina, rebuilt. Ctrl+F12 brings up
  Clock, Calculator, Weather (Open-Meteo, no key, no account), Calendar, Stickies, a Google search
  pill and a CPU monitor. Add and remove them from the bar, drag them where you like, and they
  stay put.
- **Exposé**: every window on the desktop, shrunk so none overlap, each card travelling from where
  its window actually sits. Ctrl+F9 for all of them, Ctrl+F10 for the front app — or hold a dock
  icon, the way 10.6 changed that gesture to work.
- **Stacks, drawn the way 10.6 drew them**: Applications and Downloads open as a grid with real
  Quick Look previews, sitting next to the Trash where they belong, and hanging from the callout
  nose that points back at the dock icon.
- **Disk Defragmenter**: the Windows 95 and 98 themes get the defrag widget, with its authentic
  icon, a working scrollbar and a period-correct pace.
- **Desktop extras**: the real Flurry screensaver for the Mac OS X themes, five more Snow Leopard
  wallpapers (Rocks, Earth, Aurora Blue, Zebra, Stones), and an optional tint for the menu bar so
  a modern translucent one stops fighting the theme.
- **Phosphor persistence**: afterglow across frames, applied to the signal ahead of the mask, in
  every Metal renderer.
- **Settings have a Shader tab**: what was "Advanced" is now Shader, and it leads the sidebar.
  The effect's settings used to be spread over three tabs and five sections; they are in one place
  now — Preset, Look, Where, Per-App, Performance and When. Hotkeys and system setup moved to tabs
  of their own.
- **Fixes**: the shader's per-theme on/off is no longer overruled at launch, and switching it off
  no longer discards which preset the theme was assigned; the Quality picker stops resetting a
  frame rate you chose, and 120 fps is offered only on panels that reach it; a failed theme import
  can no longer lose the theme it was replacing; Hover! is genuinely offline (its last two remote
  references are gone); the shader and the dock pin their display by UUID rather than by display
  id, so they stay put across a reconnect; widgets stop rendering a cached copy of themselves
  after an update; every readme window can be dragged; file paths coming from the App Folder web
  view are validated; every boot screen shows for the same five seconds; and beta disk images are
  named after their version, so a beta can never again be shipped as the release.

## 2.7

- **Windows 95 theme**: the one that started it all. Solid navy title bars, the silver
  `#C0C0C0` chrome, the clouds wallpaper, an authentic boot screen, and Win95 shell icons
  throughout. The Start menu is period-correct: large icons in a narrow first level, small
  ones in the wider submenus, and no Windows Update or Log Off (Windows 95 had neither).
- **Fun Stuff (D:)**: the CD-ROM is back on the desktop. Open it and browse `FUNSTUFF` into
  `HOVER`, `VIDEOS` and `PICTURES` — music videos play in a bare title-bar window, and
  `Clouds.exe` / `WINBMP.EXE` set your wallpaper the way a 1995 CD-ROM would.
- **Hover! plays again**: the Microsoft HTML5 remake, self-hosted and fully offline in its
  classic pixel-graphics mode. No Wine, no emulator, no internet.
- **Authentic Win95/98 details**: scrollbars with a single arrow at each end, raised bevels
  and a dithered track; the status bar below its own scrollbar row; the program icon back in
  the title bar; and no running-app dots under quick-launch icons on 98/Me/XP, where the
  taskbar already shows running programs.
- **Readmes overhauled**: every theme's "About This Theme" is closable again, fills its
  window edge-to-edge, sizes itself so it needs no scrolling, and shows its hero artwork.
  Futurama finally has one too.
- **Start into your theme**: a new opt-in setting activates your last theme right at launch
  instead of the clean desktop.
- **Fixes**: Windows 95 title bars no longer showed the Windows 98 gradient (which also
  repaired every Windows 98 Plus! colour scheme), file lists are white instead of grey,
  desktop icon labels stop colliding, boot videos are no longer cropped at the bottom,
  `sheep.exe` works on Windows 95, and the Classic Teal wallpaper is the canonical `#008080`.

## 2.6

- **Windows Me theme**: Millennium Edition joins the family — the Me Start-menu banner in its
  brush-script logo, a 4K-remastered wallpaper, an authentic boot splash, and Me shell icons
  (oval Recycle Bin, Media Player). "Windows Update" sits atop the Start menu, and it gets the
  full special-theme treatment (systray, taskbar auto-hide, desktop pet).
- **Windows 7 Aero, refined**: the Start menu now has its glass frame and the account picture that
  peeks above the top edge; the taskbar is real translucent Aero glass; and the notification area
  is authentic — a flat tray with an up-chevron, network + volume icons that open the matching
  macOS settings, and a two-line time/date clock.
- **100% themes**: the marker on the fully-realised themes is now a 100% badge shown after the
  theme name (Futurama counts too).
- **Flyout upgrades**: drag Quick Access tiles to reorder them in Edit mode, double-click the
  floating button to toggle your last theme, and the menu-bar Apple-logo cycle now includes the
  Futurama teal apple.
- **New shaders**: NLO VHS SP — a real single-pass NTSC comb-demodulation with authentic dot crawl
  and cross-colour — and CRT EasyMode, a clean, sharp mask-and-scanline CRT.
- **Windows 98 / Me icon fixes**: Safari maps to the IE icon, and running Chrome/Firefox show their
  real icons again instead of IE.
- **Fix**: a pasted licence key is no longer white-on-white in the Activate field.

## 2.5

- **Futurama theme**: a Planet Express take on the desktop. The dock is the show's riveted metal
  girder: a pressure-gauge control panel on the left, a recessed glass shelf your icons rest on,
  and a grille end cap on the right. It comes with a teal Bender-and-friends icon set, the Planet
  Express wallpaper, a teal Apple logo, and bold cel-shaded window outlines.
- **Restore system cursor**: a new button in Cursor settings puts the normal macOS pointer straight
  back if a themed cursor ever gets stuck. RetroMac also recovers the cursor reliably on the next
  launch now, even if it was force-quit while a themed cursor was active.
- **Fix (all custom docks)**: minimizing or restoring a window, or changing your pinned apps, now
  resizes the dock immediately instead of leaving it the wrong size until you moused over it.

## 2.4

- **NeXTSTEP theme**: the full NeXT desktop, rebuilt natively. A vertical Workspace menu top-left,
  a right-edge dock of grey tiles with a live clock/calendar and the Recycler, black title bars with
  the miniaturize box left and close box right, the four-grey chiseled bevel throughout, and the
  MegaPixel grey-violet wallpaper. Running apps float free on the workspace as draggable icons that
  snap to a grid, and the NeXT cursor replaces the pointer.
- **File Viewer**: the NeXT Workspace file browser, with the shelf of category drawers, a
  current-location path strip, the icon grid of your installed apps and TV streams, and the
  authentic left-side scroller (arrows grouped at the bottom, dimpled knob). It opens on its own
  when the theme starts, as it always did on NeXTSTEP.
- **Change any dock or app icon**: right-click a tile and pick from 120 authentic NeXT "Fleet"
  icons or your own image. A "fill the whole tile" option decides whether the pick covers the
  cell edge-to-edge or sits inset on the silver tile.
- **TV in themed windows**: the Classic Themed Window for TV streams now wears the NeXT window
  chrome too (it already matched BeOS, Mac OS 9, Windows XP and System 6).
- **Stable theme identity (under the hood)**: themes now carry a stable id, so renaming or
  duplicating a theme keeps its wallpaper, dock position, preset and other per-theme settings, and
  two themes can share a name without clashing. Existing settings migrate automatically on first run.
- **Fixes**: bringing a running app back to the front from its NeXT icon now works reliably; the
  System Tweaks boolean restore and the wallpaper restore both round-trip correctly.

## 2.3

- **Windows 7 Aero theme**: the Superbar taskbar with the Start orb, translucent glass window
  titles, and the Aero wallpaper.
- **Windows 98 Plus! themes**: pick a scheme under Settings ▸ Dock ▸ Scheme (Dangerous Creatures,
  Leonardo da Vinci, More Windows). Each recolours the whole Windows 98 look (title bars, windows,
  start menu) and swaps the wallpaper, desktop icons and mouse cursors.
- **Mac OS System 9**: pixel-accurate Platinum title bars, proxy icons, a Finder info bar,
  WindowShade collapse, authentic desktop/proxy icons, an expanded icon set, imported classic
  wallpapers, colour Nyanochrome and Tic-Tac-Toe widgets, and a cleaner inactive-window state.
- **Dockable Control Strip**: the System 9 Control Strip now snaps flush to the left or right
  screen edge (Settings ▸ Dock), mirrors correctly, and gains scroll chevrons when it overflows,
  just like the historical original.
- **Window borders**: per-window themed borders are steadier when windows change focus or space,
  and clear more promptly on minimize.
- **Calculator widget** for the Windows 98 and XP themes, plus an authentic Windows 98 screensaver
  icon and a working Edit/View/Help menu bar on the Windows calculator.
- **Warcraft I + II**: a theme-matched title bar drawn by the engine, so the game sits in a normal
  window on the themed desktop with the dock beside it (hidden only in fullscreen).
- **Setup Assistant**: a Games step to point RetroMac at your Doom, Quake, Duke Nukem and Warcraft
  files (and add desktop shortcuts), and a final step to pick the theme to start with. The
  "shader on theme change" default is now off.
- **Security**: imported themes can no longer run system tweaks or reach files outside their
  bundle; system tweaks are only dropped from the restore snapshot once they are actually reverted,
  so a transient failure can no longer strand a changed setting; a refunded or revoked licence is
  now detected on revalidation.
- **Fixes**: the real macOS Dock is restored when RetroMac's dock is turned off; Mac OS X Cheetah
  title-bar hover no longer flickers; assorted polish.

## 2.2

- **One-time manual update**: 2.2 changes how updates are delivered (a new signing key), so
  existing copies cannot install it automatically. Download 2.2 once and drag it into
  Applications; automatic updates resume from 2.3 on.
- **Authentic Mac System 6**: a true 1-bit black and white theme.
- **Warcraft I + II**: play them natively on the bundled Stratagus engine with your own game data.
- **Mac OS X boot animation** for the Mac OS X and Snow Leopard themes.
- Clearer Pro unlocks and assorted polish.

## 2.0

- **Themed mouse cursors**: each theme can replace the whole system cursor (classic Mac pointer
  with ticking wristwatch / rotating spinner, Mac OS X Aqua with the spinning beach ball,
  Windows XP, retro Windows 3.1). Toggle under Settings ▸ Dock ▸ "Match cursor"; your own cursor
  is captured and restored exactly when the theme goes off.
- **Windows XP cursor sizes**: Normal, Large or XL while the XP theme is active.
- **BeOS unified**: "BeOS" and "BeOS Classic" are one theme now, with a switch between the corner
  Deskbar and a regular dock.
- **Per-theme icon sizes**: dock and desktop icon-size sliders are remembered per theme.
- **Setup Assistant**: opt in (on by default) to matching the macOS colour scheme and the cursor.
- Fixes: menu-bar Apple logo resets when a theme or the app turns off, opaque System 6 Control
  Strip with a new boot splash, plus TV-Tube and Duke Nukem / GZDoom launch fixes.

For the 1.9.2 through 1.9.7 and 2.1 releases, see the
[GitHub Releases](https://github.com/klotzbrocken/RetroMac/releases).

## 1.9.1.1

- **iPhone as a camera source** — pick your iPhone (Continuity Camera) or any webcam in
  Settings ▸ Camera & Streaming; the list updates live as devices connect, and the CRT
  shader runs on the feed.
- **"Dock only" really means dock only** — switching a theme with Dock only on no longer
  touches the wallpaper, desktop icons, widgets or boot splash, and won't start a
  full-screen shader.
- **Multi-monitor Lite shaders** — the lightweight (Lite) presets now appear on the
  selected display, not just the main one.
- **TV windows** no longer borrow the last used theme's menu bar / chrome when no theme
  is active.
- **Tidier quick-access flyout** — the shader toggle and preset dropdown stay correct
  after switching presets; active theme highlighted correctly; Settings/Quit are icons;
  floating launcher on by default.
- **Dock fixes** — clicking a Dock tile reliably brings a running app's window to the
  front; correct flyout & Dock-Mode icons across themes; desktop-icon visibility respects
  other apps.

> Supersedes 1.9.1, which was retracted before wide distribution.

## 1.9.0

- **Dock Mode & quick launcher** — optionally show RetroMac in the Dock; click its icon
  for a slim launcher to switch themes and toggle the shader or virtual camera.
- **Authentic Windows taskbar** — Windows 98 and XP show one elongated taskbar button per
  open window; click to minimize or restore.
- **Shaders on all displays** — the CRT shader now works on secondary monitors.
- **New "Retro Crisis" GDV-NTSC shaders** (Composite & RGB) and softer, more authentic
  phosphor masks.
- Setup Assistant, redesigned Settings, custom Metal shader import, and reliability fixes.

## 1.8.x and earlier

See the [GitHub Releases](https://github.com/klotzbrocken/RetroMac/releases) page for
release notes and downloads.
