# Abnahme Lastenheft 76 · Mavericks

Protokoll zu Abschnitt 7 von 76, geführt von Claude am 16. Dezember 2026. Das Lastenheft bleibt unverändert.

**Stand: P1 umgesetzt, noch nicht freigegeben. P2 nicht begonnen.** Geprüft sind Code, Tests und gerenderte Einzelbilder. Die App lief dabei nicht unter Mavericks auf dem Bildschirm. Nach der Lieferfolge im Lastenheft kommen Stapel und Mehrschirmbetrieb erst nach der Abnahme von P1.

**Umgebung:** macOS 27.3. 978 Tests, 12 übersprungen, keine Fehler, davon 9 in `MavericksTests`. Bilder bei 1× und 2×, verglichen mit `02-Dock.png` (10.9.0, 13A603) und `04-Finder-Aqua.png`.

| Fall | Funktional | Historisch | Beleg | Offen |
|---|---|---|---|---|
| M1 | bestanden | teilweise | 30 Dateien, fünf verschiedene je Taste und Dichte, Kontaktbogen | Hover, gedrückt, inaktiv und gesperrt ohne Originalbild |
| M2 | teilweise | offen | Zustandstabelle, Gruppe, Abbruch, genau eine Aktion (Unit), fünf Widget-Seiten (Seite) | Echte Maus in Player, Widget und Web-App |
| M3 | offen | offen | Gesperrte Tasten werden gelesen und bei jedem Klick neu gefragt (Code) | Alles live |
| M4 | teilweise | teilweise | Eine Marke je laufender App, keine ohne, Maße am Regal (Unit, Bild) | 1,8×, volles Dock, mehrfach geöffnete App |
| M5 | teilweise | teilweise | Spiegelung 0,315 und auf das Glas begrenzt (Unit, Bild) | Zeiger an der Unterkante, seitliches Dock |
| M6 | teilweise | offen | Ende bei Startfehler und beim Beenden vor dem Startende (Code) | Alles live. Kein Originalfilm, 620 ms und 26 pt bleiben |
| M9 | bestanden | entfällt | Fehlende 2×-Datei, geänderte Datei, fremder Build, defekte Liste (Unit) | |
| M12 | teilweise | entfällt | Web-App-Fenster pixelgleich nach drei Wechselrunden, Maße der Nachbarthemen unverändert (Unit) | Dunkel, Kalender, Badges, Menüs, persönliche Pins |
| M7, M8, M10, M13 | offen | offen | P2 | |
| M11 | offen | offen | P3 | |

## Gemessen und übernommen

- **Regal:** 3 pt Vorderseite, 1 pt weiße Kante, Schräge 0,60 (gemessen 0,585).
- **Laufmarke:** weißer Kern 12 × 3 pt, blauer Schein, Mitte 6 pt über dem Boden. Unter 28 pt Kachelgröße 8 pt Kern. Die kleine Form ist abgeleitet.
- **Trenner:** war vorhanden, folgt jetzt der neuen Schräge.
- **Ampeln:** Farbverläufe aus dem Finder-Fenster. Die Vorlage ist verkleinert (etwa 0,71), die Werte sind deshalb Näherungen.
- **Kleine Leiste:** Mitten bei 14, 34 und 54, Eckradius 4. Die 32-pt-Köpfe bleiben bei 15 pt.

## Entscheidungen

- **Keine Originalgrafik.** Alle 30 Tasten sind eigene Zeichnungen aus `Scripts/mavericks-lights.py`. Prüfsumme, Dichte, Zustand, Index des ersetzten Bildes und Herkunft stehen in `Resources/Chrome/mavericks/set.json`.
- **Laufmarke und Trenner** zeichnet der Code in der Dichte des Displays, sechs Bilddateien entfallen.
- **Korn** im Fensterkopf ist nicht übernommen: Die Vorlage belegt es nicht eindeutig.
- **Vollbildtaste** oben rechts fehlt: Die eigenen Fenster haben kein Vollbild, fremden wird keines vorgetäuscht.
- **Gesperrte Tasten fremder Fenster:** Gemessen wird bei neuer Geometrie und beim Fokuswechsel. Dazwischen kann das Bild veraltet sein, der Klick nicht.
- **Glasfarbe** ist gegenüber dem Original etwas grauer. Das Einzelbild enthält keine Unschärfe des Hintergrunds, beurteilt wird es am Bildschirm.
