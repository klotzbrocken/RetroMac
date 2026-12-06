NeXTSTEP 3.3 theme: where the main pictures come from (Audit 42, P3)

The theme shows NeXTSTEP 3.3 (February 1995). Reference for layout and behaviour:
NeXTSTEP User's Guide (1994) and the NeXTSTEP 3.3 user interface documentation (1995).

File               Native size  Shows                          Reference                       Source
nx_workspace.png   64 x 64      Workspace Manager (dock top)   User's Guide, Application Dock  added in 724b1b6f (2.4), origin not recorded
nx_mail.png        64 x 64      Mail (docked, "..." when off)  User's Guide, Application Dock  added in 724b1b6f (2.4), origin not recorded
nx_edit.png        64 x 64      Edit (dock: Notepad)           User's Guide, Application Dock  added in 724b1b6f (2.4), origin not recorded
nx_librarian.png   64 x 64      Librarian (dock: Dictionary)   User's Guide, Application Dock  added in 724b1b6f (2.4), origin not recorded
nx_recycler.png    64 x 64      Recycler, empty                User's Guide pp. 92-93          added in 724b1b6f (2.4), origin not recorded
(drawn in code)    -            Recycler, full: the black ball NextDockView.drawBall            RetroMac's own drawing
recycler.png       59 x 58      desktop Trash mapping          -                               same picture as recycler_full.png
recycler_full.png  59 x 58      desktop Trash mapping (full)   -                               identical to recycler.png; NeXT shows no desktop Trash

fleet/             120 PNGs     "Change Icon..." choices       -                               added in 724b1b6f (2.4); their number says nothing
                                                                                               about retail origin. Picks are saved per tile in
                                                                                               UserDefaults and stay across theme changes.

apps/              15 PNGs,     Today's programs (Claude,         Lastenheft 44, "Standardprogramme" drawn for RetroMac (2026-12-06), not NeXT
                   64 x 64      ChatGPT, Chrome, Firefox,                                       artwork: the free motifs only, set inset on the
                                Microsoft 365, Word, Excel,                                     silver tile, in the File Viewer and on the desktop.
                                PowerPoint, Outlook, OneNote,                                   Microsoft 365 is mapped to com.microsoft.m365copilot,
                                Keynote, Pages, Numbers,                                        not checked against an installed copy.
                                Reminders, Messages)

Open: the origin of the nx_* and fleet pictures is not recorded in the repository. To be filled in
when it is known; until then none of them is claimed to be NeXT's retail artwork.
