# Abnahme Lastenheft 83 · What if, die beiden BeOS-Themes

Geführt von Claude am 27. Dezember 2026. Das Lastenheft bleibt unverändert. Auf Maiks Wunsch nur **Windows XP · BeOS** und **Mac OS X · BeOS** mit den gelieferten Icons, dazu die Rubrik *What if*. Die vier anderen Varianten sind nicht gebaut.

**Stand: umgesetzt, noch nicht freigegeben.** Geprüft sind Code, Tests und gerenderte Einzelbilder bei 1× und 2×, verglichen mit `Be-PNG/Im-Einsatz.png`. Kein Theme lief bisher auf dem Bildschirm.

| Fall | Stand | Beleg | Offen |
|---|---|---|---|
| P1 01 Bestand | teilweise | Neuer Reiter füllt sich einmal, alte Reiter samt freien Plätzen bleiben (Unit). Vier statt acht Karten, weil vier Varianten fehlen | Update einer echten Installation |
| P1 02 Aktivierung | teilweise | Eigene ID, Host für Bedienung, Look fürs Zeichnen, Originale unberührt (Unit) | Menü, Einrichtung, Duplikat umbenennen |
| P1 04 Leisten (XP) | teilweise | 3 und 30 Fenster, Überlauf und Tray kollidieren nicht (Unit, Bild) | 28/35/42 pt, 20 echte Fenster |
| P1 07 XP | teilweise | Startmenü mit Tastatur, Task-Manager, Rückfrage (Unit, Bild) | Maus, Explorer-Pin mit zwei Fenstern |
| P1 08 X | teilweise | Menüleiste, Systemmenü, Finder in drei Ansichten, Dock (Unit, Bild) | Pille, Mail halten, zwei Miniaturen |
| P1 09 Gleiche Form | teilweise | XP maximiert, X minimiert, Trefferflächen überlappen nie, Lücke gehört nicht zum Fenster (Unit) | Klick durch die Lücke live |
| P1 10 Widgets | teilweise | Uhr, Rechner, Notizblock, CPU-Monitor in beiden Themes, richtige Tasten auf richtiger Seite (Seite, Bild) | Text und Zwischenstand beim Minimieren |
| P1 11 Automatik | offen | | Uhr-Option, *Dock only* |
| P1 12 Dateien | teilweise | Icon nach Endung, Groß/Klein egal, `Review.pptx`-Ordner bleibt Ordner, `.pptx.zip` bleibt Archiv (Unit) | Verschieben, Löschen, Undo |
| P1 13 Systemgrenzen | offen | | Rechte, Browser-Tabs, Vollbild, zweiter Monitor |
| P2 14 Bildprüfung | teilweise | Alle zugeordneten Icons vorhanden (Unit), 1× und 2× gesichtet | Voller Papierkorb live |
| P2 15 Bildschirme | offen | | |
| P2 16 Zusatzfunktionen | teilweise | Host bestimmt Absturz, Dock-Badges und Umschalter (Unit) | Startbild, Töne, Player, Drucker, Bildschirmschoner |
| P2 17 Zugänglichkeit | teilweise | Startmenü und Menüleiste nennen ihre Teile (Unit) | VoiceOver, Japanisch auf dem Schirm |
| P2 18 Dauerbetrieb | offen | | Messfolge aus Abschnitt 8 |

P1 03, 05 und 06 betreffen nur die nicht gebauten Varianten.

## Entscheidungen und Grenzen

- **Lücke neben der Lasche:** In RetroMacs eigenen Fenstern scheint durch, was dahinter liegt. Bei fremden Programmen liegt dort deren eigene Titelleiste, weil RetroMac deren Fenster nicht verkürzen kann. Klicks gehen an dieses Programm.
- **Explorer-Menü:** RetroMacs vorhandenes XP-Menü (File, Edit, View, Go, Help), nicht das der Entwurfstafel mit Favorites und Tools.
- **Unbekannter Host:** Das Theme zeichnet sich allein nach seinem `chrome.style`.
- **Vorschaubilder:** aus gerenderten Einzelbildern zusammengesetzt, nicht vom Bildschirm aufgenommen.
- **SETI@home:** XP zeigt den Windows-Client, Mac OS X den Mac-Client.
- **Keine Deskbar, kein Tracker, keine Replicants.**
