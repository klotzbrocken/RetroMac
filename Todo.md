# RetroMac · Offene Punkte

Stand 4. Dezember 2026. Alles bis 22f86abc ist auf `main` gepusht. Für 3.2 gibt es noch keinen Tag, kein Release und keinen Appcast-Eintrag der Finalversion.

## 3.2 (Release um den 10. Dezember)

Intern heißt die Version nur 3.2. Einen Namen bekommt sie nur in der externen Kommunikation (Maik, 3. Dezember 2026).

„Make the look complete“ ist für 3.2 geparkt (Maik, 2. Dezember 2026), das Christmas-Theme und Caps Lock ebenso (Maik, 3. Dezember 2026), siehe „Nach 3.2“.

- [x] **Neue Shader**: Water Damage, Broken LCD, CRT Damage, CRT Mattias, CRT Beam Simulator (ab 100 Hz), alle Premium
- [x] **Atari TOS 4.04**: Abnahme der überarbeiteten Fassung (Lastenheft 19), von Maik abgenommen am 3. Dezember 2026.
- [x] **Beta 1** (3. Dezember 2026, Build 3.2) und **Beta 2** (4. Dezember 2026, Build 3.2.1) im Beta-Kanal
- [ ] **Release**:
  - Version 3.2 mit Build 3.2.2 (Sparkle vergleicht die Build-Nummer, Beta 2 hat 3.2.1; von Maik so bestätigt am 4. Dezember 2026)
  - What's-New-Text
  - Tag, GitHub-Release, Appcast (nur auf Maiks „push“)

## Japanisch (Anfrage maca1398, 30.11.)

- [x] Grundlage: `L()`, `Resources/Localization/<lang>.lproj/Localizable.strings`, Sprachwahl in Einstellungen › Allgemein
- [x] Übrige Einstellungs-Tabs übersetzen (Themes, Shader, Desktop, Sounds, Favourite, Kamera, Spiele, Crashes, Shortcuts, Health, About)
- [x] Menüleisten-Menü, Setup-Assistent, What's New, Meldungen (NSAlert) in AppKit-Code
- [x] Neue Texte bis 4. Dezember 2026 nachgezogen (Diskette, Nadeldrucker, Taskleistengröße); Abgleich Code gegen Tabelle ohne Lücken in Einstellungen, Menüs und Meldungen
- [x] **Entscheidung**: Danksagungen und Lizenzhinweise im About-Fenster (rund 50 Texte) sind Englisch. Bleiben Englisch (Maik, 5.12.2026).
- [ ] Japanische Texte von maca1398 gegenlesen lassen (1.572 Einträge, maschinell übersetzt)
- [ ] Offen gebliebene Begriffe: „Control Strip“ als コントロールバー? „Active/Inactive“ einheitlich 有効/無効?
- [ ] Theme-Beschreibungen aus theme.json und README-Fenster der Themes sind noch Englisch
- [ ] Layout mit japanischem Text prüfen (Zeilenlängen, abgeschnittene Knöpfe)

## Stream-Player (Lastenheft Stream-Player)

Alle sechs Player hat Maik am 3. Dezember 2026 abgenommen (Punkte 15 und 16 unten). Die bekannten Abweichungen stehen unter „Nach 3.2“.

- [ ] **Entscheidung**: Die kleinen Symbole in WMP 6.4, 7 und 8 sind als Pixelfolgen aus den Referenzaufnahmen übernommen. Für die Aufnahmen ist keine Auslieferungslizenz belegt. Soll das selbst gezeichnet werden?
  - WMP 6.4: Symbole
  - WMP 7: Titelsymbol, Kugeln, Lautsprecher, Regler, Spultasten, Vollbild
  - WMP 8: Fensterknöpfe

## Rhapsody DR2 (Lastenheft 18)

- [x] Shelf und Spaltenansicht im Applications-Fenster
- [ ] DR2-Zeiger (Pfeil, Texteingabe, Ziehen, Warten) mit Hotspots: keine Vorlage im Asset-Ordner, nur der Pfeil in apps.png ohne Hotspot
- [x] Abgerissenes Menü
- [ ] Startphase (erst mit belegter x86-Aufnahme)
- [x] Tastenkürzel ⌘O / ⌘W in der Workspace-Menüleiste verdrahten und anzeigen
- [x] Klick auf den freien Schreibtisch bei offenen Finder-Fenstern holt die Workspace-Leiste nicht zurück
- [ ] Vorschaubild im Theme-Wähler ist noch die 16:10-Vorlage, kein echter Screenshot
- [x] Automatisches „Read Me“-Symbol in der rechten Spalte (gab es in DR2 nicht)
- [ ] Etiketten in Helvetica Oblique, Originalschrift nicht belegt
- [x] Zeilenabstand 80 pt (DR2: 75), zweizeilige Namen mit 13-pt-Zeilen

## Longhorn 4051

- [x] Explorer in Slate (Pflaume gemessen an einem Bilderordner-Screenshot)
- [ ] Uhr: roter Sekundenzeiger nach Maiks HD-Bild, in 4074 hellblau
- [ ] Leute-Kachel aus 4074 nicht übernommen
- [ ] Rand, Startmenü-Trennlinien und Tray-Farben ohne Referenzbild, nur rechnerisch korrigiert

## Atari TOS 4.04

- [ ] Bootsequenz (braucht eine identifizierte Falcon030/TOS-4.04-Aufzeichnung mit Hardwarekonfiguration)
- [ ] Wartebiene: EmuTOS hat statt der Biene eine Sanduhr, die jetzt auf GEMs Flächen steht. Die Biene bräuchte eine frei verwendbare Vorlage, kein ROM.

## Windows-Taskleiste und -Icons (Audits 29 und 30, 4. Dezember 2026)

- [x] Audit 29: Programmordner in XP, Longhorn, Vista und 7, die NT-4.0-Desktop-Icons (16 Farben), Longhorn-Startmenü, Control Panel im klassischen Menü, Documents mit schrägem Blatt
- [x] Windows 95 bis 2000 in einem Maßstab: Taskleiste, Startmenü und Desktop mit derselben 11-px-Schrift (MS Sans Serif, 2000 Tahoma), Maße nach Bevel95 und den Me-Screenshots
- [x] Audit 30: Umlaute und Akzente vollständig (Grundlinie), Startknopf 54 breit, Schachbrett im aktiven Taskknopf
- [x] Lastenheft Audit 30: „Taskbar size“ für 95, 98, Me und NT 4.0 (Original 28, Standard 35 als Vorgabe, Groß 42), Startmenü und Desktop wachsen mit (Maiks Entscheidung); Umschalten von Maik geprüft
- [x] Audit 30, neuer Stand: Windows 2000 skaliert Startmenü und Desktop nicht mehr mit (nur die vier Themes mit Größenstufen)
- [x] Fensterüberlauf (Maiks Entscheidung: in 3.2, »-Knopf mit Liste): Mindestbreite 40/50/60, Liste im klassischen Menüstil mit Häkchen, Schachbrett bei aktivem Fenster im Überlauf, Minimierziel; Tests mit dem Abnahmebeispiel 420 pt
- [ ] Abnahme Überlauf: Fenster 10 minimieren und aus der Liste zurückholen, Tastatur (Leertaste, Pfeile, Esc), sehr lange Liste scrollt
- [ ] Abnahme: Stufe Groß, 1×-Bildschirm, Desktop-Namen bei Standard einzeilig („My Computer“), Fettschrift bei Standard, offenes Startmenü beim Größenwechsel

## OS/2 Warp 4 (Lastenheft 32, 4. Dezember 2026)

- [x] Vor 3.2 (Maiks Entscheidung: nur P1): Laufwerksanzeige mit eigenem Platz vor dem Objekt-Tray, keine Überlappung mit den Fensterknöpfen
- [x] WarpCenter **nur unten** als eigene Leiste (`Sources/Desktop/Warp/WarpCenter.swift`), vermessene Bereiche, Window List statt Fensterknöpfen, Objekt-Trays mit Wechsler (Ziehen auf das Tray, Rechtsklick „Delete from Tray“), Objektmenü (OS/2 System mit Drives und System Setup, Programs, Templates, WebExplorer, Shredder)
- [x] 12 historische App-Icons und die vier 16-px-Neuzeichnungen ausgeliefert, Herkunft in icon-sources.json (Microsoft 365 ohne Zuordnung: Bundle-ID der Mac-App unbekannt)
- [x] Desktop-Objekte (OS/2 System, Programs, Templates, Shredder … auf dem Desktop), Warp-Icons für Clock/CPU/TV
- [x] PM-Fensterrahmen für Widgets und Titelleisten
- [ ] Alte OS/2-Zweige in DockView (Laufwerksanzeige, versenkter Startknopf) prüfen und löschen, falls kein anderes Theme sie nutzt
- [ ] Abnahme: zweite Menüebene per Tastatur, 1×-Bildschirm, Templates-Symbol fehlt noch

## SGI IRIX (Lastenheft 34, 4. Dezember 2026)

- [x] Vor 3.2: verwaistes Katalogfenster behoben, Desktop auf dem Hauptbildschirm, Mail/Web/Console/Dumpster mit IRIX-6.5-Icons (FTI-Renderings, Herkunft in icon-sources.json), CPU mit Bild
- [ ] Nach 3.2: dauerhafte Toolchest mit Selected und Find, Icon Catalog mit Seiten und installierten Apps, Desktop-Objekte (Laufwerk, Dumpster voll/leer), minimierte Fenster als Desktop-Icons, 4Dwm-Rahmen, Home-Icon im neuen Stil. Offen: was Selected, System und Help anbieten, womit Find Files sucht

## Feedback Version 3.2 (Maik, 3. Dezember 2026, beim Testen)

- [x] Diskettenbox: **Rename** tut nichts
- [x] Diskettenbox: „Pass on a copy…“ wird abgeschnitten
- [x] Diskettenbox: Insert und Eject gehören ins Fenster selbst, dann braucht es keine zwei Menüeinträge
- [x] Disketten-Funktionen ins Menü unter **More** und umbenennen in „3,5" Floppy Emulator“
- [x] Menü: Icons vor Themes, Crash Now, Retro Hub und Floppy Emulator
- [x] Explorer: Drag & Drop zwischen zwei Explorer-Fenstern
- [x] Explorer: Umbenennen geht nicht
- [x] Windows 95: Arbeitsplatz zeigt ein Netzwerk-Icon
- [x] Nadeldrucker-Fenster: Vollbild, Seite in Fensterbreite; Layout auf Maiks Wunsch wieder Standard statt Druckergehäuse
- [x] Nadeldrucker unter More im RetroMac-Menü
- [x] Nadeldrucker als echter Drucker „RetroMac Dot Matrix“ in jedem Druckdialog (IPP/AirPrint auf diesem Mac, ohne Installation)
- [x] Nadeldrucker: Knopf „Print on Paper…“, öffnet den macOS-Druckdialog mit dem fertigen Nadeldruck
- [x] Rhapsody DR2: **Apfel-Menü** authentisch nachbauen. Vorlage `~/Desktop/Bildschirmfoto 2026-12-03 um 02.55.52.png`: About Workspace Manager; Clock, Grab, MailViewer, Preferences, Preview, PrintManager, Stickies, Terminal, TextEdit; Recent Applications ▸, Recent Documents ▸; FileMerge, InterfaceBuilder, JavaBrowser, ProjectBuilder
- [x] Rhapsody DR2: **About-Fenster** des Workspace Manager. Vorlage `~/Downloads/rhapsodydr2 (4).png`: „Workspace Manager™“, Release 5.1 (v341.dev), PostScript Version 201.5, © 1988–1998 Apple, oben rechts Prozessor, Speicher, Platte, unten Apple-Logo und „Developed with Yellow Box“
- [x] Rhapsody DR2: **Klick auf den Schreibtisch macht den Workspace Manager aktiv**, das App-Menü rechts zeigt dann ihn. Vorlage `~/Downloads/rhapsodydr2.png`: Hide Workspace Manager ⌘H, Hide Others, Show All; laufende Programme mit Icons, Häkchen am aktiven; Hide Active App Name, Show Processes
- [x] Theme-Player Windows: minimierter Player als Task in der Taskleiste
- [x] Theme-Player Mac: minimierter Player im Dock

## Am Bildschirm zu prüfen

- [x] 1 · Windows 95: A: ohne Diskette meldet „not accessible“, Retry/Cancel
- [ ] 2 · Diskettenbox: Insert Disk…, neue Diskette beschriften, einlegen, Retry öffnet A:
- [x] 3 · Windows 95: Datei aus dem Finder auf A:, freier Platz sinkt; zu große Datei gibt Platzmeldung
- [x] 4 · Windows 95: Ordner auf A:, Eject, Diskette mit Dateien in der Box, Pass on a copy…
- [x] 5 · Atari TOS: Laufwerk A, Fenster mit Scrollbalken, Ordner, New Folder…
- [x] 6 · Windows 3.1: Datei-Manager mit Laufwerk A: und 8.3-Namen
- [x] 7 · System 6 / 7.1: Diskette auf dem Schreibtisch, Drop, „additional K“, Papierkorb wirft aus
- [x] 8 · Rhapsody: App auf den Schreibtisch ziehen, Datei in den Papierkorb, lange Namen, Notch, Tastatur im Applications-Fenster, CD-Bild
- [x] 9 · Nadeldrucker: Fenster, PDF wählen, Print mit Ton, Stop, Endlospapier, als PDF/PNG speichern
- [x] 10 · Nadeldrucker im Druckdialog: PDF ▸ Print as Dot Matrix (RetroMac) aus einer anderen App
- [x] 11 · Windows 3.1: Datei-Manager auf C: (Menübefehle, Ziehen verschiebt bzw. kopiert, Ansichten)
- [x] 12 · Atari TOS 4.04: Abnahme nach Lastenheft 19
- [x] 13 · Atari TOS 4.04: weitere Bildschirme, GEM-Menüleiste bei fremden Programmen
- [x] 14 · Rhapsody DR2: Schreibtisch, Applications, Workspace-Menüleiste mit Chicago an der Notch, Apfel, App-Menü
- [x] 15 · Theme-Player Windows: Media Player (95), WMP 6.4 (98), WMP 7 (Me), WMP 8 (XP)
- [x] 16 · Theme-Player Mac: QuickTime 4 (OS 9), 5 (10.0), 7 (Tiger), X (Snow Leopard bis Mavericks)
- [x] 17 · Streams unter My Music im Startmenü, TV-Symbol auf den Windows-Schreibtischen
- [x] 18 · Windows XP: Taskleiste 36 pt (Startknopf, Tray, Task-Buttons)
- [x] 19 · Longhorn: Slate in allen Widget-Fenstern, Sidebar nach dem Ruhezustand
- [ ] 20 · Japanisch: Sprache umschalten, Texte und Layout
- [x] 21 · Neue Shader: Water Damage, Broken LCD, CRT Damage, Broken CRT, CRT Mattias, CRT Beam Simulator
- [x] 22 · Kleinkram: Office-Icons in Mac OS X 10.0, Fenster springen nicht mehr hoch, eigene Shader ohne Schloss
- [x] 23 · Nadeldrucker als Drucker: zwei Aufträge aus TextEdit und Vorschau kurz nacheinander, beide kommen nacheinander heraus
- [x] 23b · Nadeldrucker: ein Auftrag, im Druckzentrum abgebrochen, kommt nicht heraus
- [x] 24 · Windows 95, fast volle Diskette: große Datei im selben Ordner duplizieren gibt die Platzmeldung
- [x] 25 · Laufwerksgeräusche nach Lastenheft 25: Windows 95 (leeres A: still, Einlegen, je ein Zugriff für Öffnen und Kopieren, Tastenauswurf), System 6/7.1 (Motorauswurf über Box und Papierkorb, leeres Laufwerk still), TOS zu großer Drop ohne Zugriff, Pegel auf Lautsprechern und Kopfhörern
- [x] 26 · Dock-Zoom (Nachaudit 27): unter Tiger und Snow Leopard ein Fenster bündig ans ruhende Dock, im Fenster knapp vor dem ersten Dock-Element markieren und scrollen ohne Zoom; über die Kante zoomt es, zurück ins Fenster endet es; links/rechts, Auto-Hide, zweiter Bildschirm unten
- [ ] 27 · Windows 95, 98, Me, NT 4.0: Taskbar size in allen drei Stufen, Startmenü und Desktop gehen mit, Umlaute in Fenstertiteln

## Audit 24 (3. Dezember 2026)

- [x] P1.1/P2.5/P2.6 Druckaufträge in einer Warteschlange, offen im Druckzentrum bis zur letzten Seite, Abbrechen wirkt, unlesbare Daten abgelehnt, Daten nach Übergabe freigegeben
- [x] P1.2 ZIP-Export ersetzt eine vorhandene Datei erst, wenn die neue ganz ist
- [x] P1.3 PDF-Menüeintrag fasst nur RetroMacs eigenen Link an
- [x] P1.4 Shader-Selbstimport behält die Datei, Ersetzen über temporäre Datei
- [x] P1.5 Lizenzschlüssel verlässt UserDefaults erst, wenn der Schlüsselbund ihn hat
- [x] P2.1–P2.4 Diskette: echte Kopienamen, Platzreservierung, Momentaufnahme bei Abbruch, Einlegen/Löschen während des Schreibens, eine Prüfung
- [x] P2.7–P2.9 Nadeldrucker: Vorschau und PNG gleich, Seitenfehler sichtbar, große Seiten auf 15 × 22 Zoll
- [x] Alte P2: späte Lizenzantwort, HTTP 5xx/429, Theme-ZIP im Hintergrund
- [x] P3: Fehler bei „New Disk“ und beim Diagnosebericht sichtbar

## Werkzeuge

- [ ] Das Screenshot-Skript (`theme-screenshots`) wartet auf den Finder im Vordergrund und läuft sonst ins Leere. Lässt sich das ohne Nutzereingriff lösen?

## Nach 3.2

- [ ] **„Make the look complete“**: Der Hub bietet passende Apps zum aktiven Theme an und installiert sie, auch im Setup-Wizard. Für 3.2 geparkt, Lastenheft fehlt noch.
- [ ] **Christmas-Theme**: Dock mit Schnee usw. Aus 3.2 genommen, Konzept bzw. Lastenheft fehlt noch.
- [ ] **Caps Lock schaltet Themes um**: Aus 3.2 genommen, Lastenheft fehlt noch.
- [ ] **Klassische Windows-Taskleiste** (Audit 30):
  - geprüfter Bitmap-Zeichensatz mit den echten Breiten von MS Sans Serif (normal und fett) statt der nachgebauten Schrift
  - Tray-Abstände wie im Original (1–3 px statt 6 pt)
  - Japanische Fenstertitel mit eigener Ersatzschrift auf derselben Grundlinie
- [ ] **Windows-Icons** (Audit 29): Office-Pins, Bildfläche beim Überfahren in Vista/7, NT-Verwaltungsprogramme, Pins in Windows 7, Network Neighborhood in 98, Me-Startmenü mit Search statt Find, Dokumentbild für Read Me und Recent Documents
- [ ] **Stream-Player, bekannte Abweichungen**:
  - [ ] Live-Stream pausieren und später fortsetzen: Springt er an den Live-Punkt? (hängt davon ab, was der Stream als spulbaren Bereich meldet)
  - [ ] QuickTime 4 und 5: Ein Film, der schmaler als die Bildfläche ist, wird schwarz eingefasst statt mittig ins Metall gesetzt. Dafür `contentAspectRatio` für Theme-Player-Fenster setzen.
  - [ ] **Windows 95**:
    - Menü ohne Tastenkürzel-Anzeige
    - Markierungstasten ausgegraut (im Original aktiv)
  - [ ] **WMP 7**:
    - Equalizer-, Playlist- und Shuffle-Kugeln tun nichts
    - Stummschalt-Kreuz ist ein eigener Entwurf
  - [ ] **WMP 8**:
    - Windows-Logo vereinfacht
    - Hover/Druck der Fensterknöpfe nur getönt
  - [ ] **QuickTime 4**:
    - Titel in Chicago statt Charcoal
    - Ziffern 2 und 4–9 nachempfunden
    - Breite des Metallrands bei großen Filmen nicht belegt
  - [ ] **QuickTime 5**:
    - Inaktive Ampel grau statt durchscheinend
    - Zeitziffern in Monaco
    - Spulen springt ±10 s, statt beim Halten zu spulen
  - [ ] Alle Player: Schrift Tahoma statt MS Sans Serif.
  - [ ] **QuickTime 7 (Tiger)**: ebenfalls ohne Referenz aus dem Gedächtnis; Maße, Metallton, Knöpfe, Dauer rechts?
  - [ ] **QuickTime X (Snow Leopard, Mountain Lion, Mavericks)**: ohne Referenzaufnahme aus dem Gedächtnis gebaut, nicht vermessen.
    - Maße, Farben, Glyphen von Controller und Titelleiste gegen ein laufendes QuickTime Player 10.0 prüfen
    - Ecken unten rund oder eckig?
    - Controller lässt sich nicht verschieben (im Original frei über dem Film)
    - Spulen springt ±10 s
