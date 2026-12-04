Windows 2000 Professional shell icons for the Explorer's Windows 95-2000 look, each at 32 px
(Large Icons, the folder panel) and 16 px (List, Details, the title bar).

Source: the Windows 2000 icon set Maik supplied (.ico files); each PNG is the .ico's own frame at
that size, at its highest colour depth, with the icon's mask as alpha. Nothing is resampled.
mydocs-32.png is the 48 px frame of Documents.ico cropped to its 32 px drawing, because the
.ico's 32 px frame draws the folder smaller than the shell showed it.

role         .ico
folder       Folder Closed          folderopen  Folder Open
drive        Harddrive              cd          Icon_36 (CD-ROM drive)
removable    Portable Drive         netdrive    Network drive connected
computer     My Computer            control     Control Panel
mydocs       Documents              desktop     Desktop
recycle      Dustbin                recyclefull Dustbin Full
network      Network (3)            programs    Programs
doc          Unknown filetype       text        Text file
exe          Default Application    image       Paint (2)
audio        Icon_2 (5)             video       Icon_2 (6)
web          Unknown (10)           font        Font
floppy       Floppy (2) (3½ drive)

tb98.png, tb98-gray.png: the Windows 98 shell toolbar bitmap (browseui), 20 px cells, grey at rest and
coloured under the pointer as 98, Me and 2000 drew it. Taken from 98.js (github.com/1j01/98,
images/browse-ui-icons*.png). Cells used: 0 Back, 1 Forward, 44 Up, 21 Cut, 22 Copy, 23 Paste,
24 Undo, 26 Delete, 31 Properties, 38 Views.

95/computer.svg: Windows 95's My Computer (48 x 48, "This PC 1995"), the SVG Maik supplied, unchanged.
95/folder-16.png, 95/folderopen-16.png: Windows 95's closed and open folder from shell32.dll (groups 4
and 5) as Bevel95 keeps them (github.com/madkmedia/Bevel95, GPL-3.0, art/src/folder.rs,
W95_CLOSED_FOLDER_16 and W95_OPEN_FOLDER_16), pixel for pixel.
95/folderopen-32.png: the open folder Maik supplied (Windows_Folder_1995_open.webp, 1000 px), read
back to its 32 x 27 pixels. 95/folder-32.png: the closed folder at 32 px, drawn for RetroMac in the
same colours after the 16 px one (Bevel95 has no 32 px folder). The Explorer shows these for
Windows 95 and NT 4.0 instead of the 2000 folder and computer.

95/tb95.png: Windows 95's Explorer toolbar glyphs, 16 px each: Up One Level, Map Network Drive,
Disconnect Net Drive, Cut, Copy, Paste, Undo, Delete, Properties, Large Icons, Small Icons, List,
Details. Cut, Copy, Paste and Undo are Bevel95's (github.com/madkmedia/Bevel95, GPL-3.0,
art/assets/mail/small-tools.rgb, cells 2, 3, 4 and 1); the others are drawn for RetroMac after the
95 Explorer screenshot Maik supplied (W95Fig2), whose own pixels are scaled and can't be cut out.
