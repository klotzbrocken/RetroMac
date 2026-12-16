# Abnahme Lastenheft 76 · Mavericks

Protokoll zu Abschnitt 7 von 76, geführt von Claude am 16. Dezember 2026. Das Lastenheft bleibt unverändert.

**Stand: P1 von Maik am 16. Dezember 2026 abgenommen. P2 umgesetzt, noch nicht freigegeben.** Geprüft sind Code, Tests und gerenderte Einzelbilder. Claude hat die App nicht unter Mavericks auf dem Bildschirm gesehen und hatte nur ein Display. Die Spalten zu P1 nennen, was Claude selbst geprüft hat.

**Umgebung:** macOS 27.3. 984 Tests, 12 übersprungen, keine Fehler, davon 15 in `MavericksTests`. Bilder bei 1× und 2×, verglichen mit `02-Dock.png` (10.9.0, 13A603) und `04-Finder-Aqua.png`.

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
| M7 | teilweise | teilweise | 0, 1, 3, 4 und 20 Bilder: vorn liegt, was die Sortierung zuerst nennt, auch nach dem Wechsel. Leer zeigt den Ordner. Platz im Raster bleibt (Unit) | Unterordner und Zurück mit echter Maus, Vergleich mit einem Originalstapel |
| M8 | teilweise | entfällt | 20 Abrufe bei 1× und 2× liefern dasselbe fertige Bild, nach zehnmal Entfernen und Hinzufügen ein Beobachter (Unit) | Zeitmessung im laufenden Dock |
| M10 | offen | offen | Regel für den Zug an der Unterkante, Titel eines zweiten Displays, gedimmte Leiste (Unit, Bild) | Alles an zwei echten Monitoren |
| M13 | teilweise | teilweise | 16:9 ganz, 16:10 nur seitlich und gleichmäßig beschnitten (Rechnung) | Bildschirmfotos in 1920 × 1080 und 2560 × 1600 |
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

## P2: Stapel (S01 bis S03)

- **Drei Objekte** bleiben es. Für vier fehlt ein klares Original.
- **Fertiges Kachelbild:** je Ordner eines für die Ruhe und eines für die volle Vergrößerung, in der Dichte des Displays. Neu gemalt wird nur bei anderer Sortierung, anderem Inhalt, neuer Vorschau, anderem Theme, anderer Größe oder Dichte.
- **Seitliches Dock:** Das Raster steht neben der Kachel, die Spitze zeigt auf sie. Das gilt nur für Mavericks, die Nachbarthemen bleiben wie sie waren.
- **Fehlender Ordner:** Ein Klick meldet es und bietet „Remove from Dock“ an. Das gilt in jedem Theme, vorher geschah nichts.
- **Schließen:** auch ein Klick in RetroMacs eigene Fenster schließt den Stapel. Das gilt ebenfalls überall.
- **Ressourcenpaket „Stapel“:** keine der 28 Originaldateien übernommen. Fläche, Spitze, Zurück-Taste (auch gedrückt) und Schließpfeil zeichnet der Code in jeder Dichte, „Open in Finder“ ist ein Systemsymbol.

## P2: Displays (B01)

- **Menüleisten:** Mit getrennten Spaces hat jedes Display eine. Auf den inaktiven sind Titel und Symbole auf 45 % abgeschwächt. Der Wert ist geschätzt, ein Originalbild fehlt.
- **Klick auf eine inaktive Leiste** geht an die Leiste des Mac darunter, die das Display aktiviert und das Menü öffnet. Grenze: Rechts liegen dort andere Symbole, der erste Klick kann ein anderes treffen.
- **Dock:** Im automatischen Modus wechselt es, wenn der Zeiger an der Unterkante des anderen Displays liegt und nach 0,3 s noch 60 pt weiter nach unten geschoben wird. Beide Werte sind gewählt, nicht gemessen. Ein Display unter der Kante verhindert den Wechsel.
- **Feste Monitorwahl** hat Vorrang. Sie griff bisher erst beim nächsten Neuaufbau des Docks und jetzt sofort, in allen Themen.
- **Abgezogenes Display:** Seine Leiste verschwindet, das Dock geht auf das Hauptdisplay.
- **Ohne getrennte Spaces** bleibt alles auf einem Display.

## P2: Wallpaper und Icons (B02)

- **Welle:** `wallpaper.jpg` (3840 × 2160) und `07-Welle-6K.jpg` (6016 × 3384) zeigen dasselbe Motiv im selben Ausschnitt. Auf 960 × 540 verkleinert weichen sie im Mittel um weniger als 1 von 255 ab. Beide tragen kein Farbprofil. Das vorhandene Bild bleibt.
- **Weitere Bilder (16.12.2026, Wunsch von Maik):** Galaxy und Lion gehörten zu 10.9 und kommen aus dem Mountain-Lion-Theme. Die übrigen 41 des Inventars liegen nicht vor.
- **Rechtsklick (16.12.2026, Befund von Maik):** Auf dem leeren Schreibtisch nahm niemand den Klick an, weil der Finder-Schreibtisch ausgeblendet ist. Jetzt liegt dort auf jedem Display die Ebene der anderen Mac-Themen, ohne Symbole.
- **Icons:** 68 von 85 Dateien sind mit Mountain Lion gleich. Gesichtet am Kontaktbogen, ohne Originaldatei daneben:

| Motiv | Datei | Ergebnis |
|---|---|---|
| Finder, Safari, Mail, Nachrichten, FaceTime, Kontakte, Notizen, App Store, Systemeinstellungen, Launchpad, Mission Control | wie Mountain Lion | bleibt, kein Widerspruch zu 10.9 erkannt |
| Kalender | wie Mountain Lion | bleibt, Datum kommt vom Programm |
| Papierkorb leer, voll | wie Mountain Lion | bleibt, Zustand kommt vom Programm |
| Karten, iBooks (`books`), Pages, Numbers, Keynote, Erinnerungen, iMovie, GarageBand | eigene Datei | bleibt |
| `music`, `photos`, `screenshot` | eigen, `screenshot` wie Mountain Lion | heutiges Programm trägt das Bild des damaligen (iTunes, iPhoto, Grab) |
| `1password`, `appcleaner`, `chatgpt`, `claude`, `cleanmymac`, `gemini`, `notion`, `obsidian`, `webex`, `whatsapp`, `zoom`, `things-3`, `spotify`, `chrome`, `firefox`, `excel`, `word`, `powerpoint`, `outlook`, `cyberduck`, `jdownloader`, `vlc` | teils eigen, teils wie Mountain Lion | Fremdprogramm, keine Aussage über 10.9 |
| `clock`, `retro-printer` | wie Mountain Lion | Deutung, kein 10.9-Programm |
| Übrige Systemprogramme und Ordner | wie Mountain Lion | gesichtet, bleibt |

- **Auflösung:** 81 der 85 Icons haben 128 Pixel. Auf Retina reicht das in Ruhe (104 Pixel), bei voller Vergrößerung (187 Pixel) werden sie hochgerechnet und weicher. Schärfere Originale liegen nicht vor.
