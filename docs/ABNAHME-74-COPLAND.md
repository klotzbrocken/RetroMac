# Abnahme Lastenheft 74 · Copland D11E4

Protokoll zu Abschnitt 6 von 74, geführt von Claude am 16. Dezember 2026. Das Lastenheft bleibt unverändert.

**Stand: umgesetzt, noch nicht freigegeben.** Geprüft sind Code, Tests und gerenderte Einzelbilder. Die App lief dabei nicht unter Copland auf dem Bildschirm. Freigabe erst nach den offenen Live-Fällen.

**Umgebung:** macOS 27.3, ein eingebautes Retina-Display. 969 Tests, 11 übersprungen, keine Fehler, davon 16 in `CoplandTests`. Bilder bei 1× und 2× ohne CRT, verglichen mit den Sollbildern 02, 03, 04 und 06.

| ID | Stand | Beleg | Offen |
|---|---|---|---|
| A01 | teilweise | Ein Fenster je Ziel, Ordnerweg statt Finder (Unit) | Doppelklick am Desktop, Datei in der richtigen App, Show in Finder |
| A02 | teilweise | Drei Werte, vier auf fünf, eine Rechenbasis, passende Einheit (Unit, Bild) | Kleines Testvolume |
| A03 | teilweise | Schreibschutz, verweigert, entfernt und leer unterschieden, Meldung mit Try Again und Show in Finder (Unit, Bild) | Echtes Auswerfen |
| A04 | teilweise | Abdunklung, weiß auf Schwarz, voller Papierkorb bleibt voll (Unit, Bild) | Klickfolge am Desktop |
| A05 | teilweise | Entwurf, einmal anlegen, Escape, belegter Name (Unit, Seite) | Live im Testordner |
| A06 | teilweise | Druckbilder, Abbruch bei Fokusverlust (Unit) | Halten, hinausziehen, loslassen mit echter Maus |
| A07 | teilweise | 19 px, an beiden Enden bündig, leer ohne Bedarf, Mac OS 9 unverändert (Seite) | Ziehen mit echter Maus |
| A08 | teilweise | Eigene Liste ohne Sherlock 2, Find… im File-Menü (Unit) | Maus, Tastatur, App-Wechsel, Hilfe |
| A09 | offen | Geometrie im Code | Einklappen, verschieben, öffnen |
| A10 | offen | | Fremdfenster, ⌘M, Doppelklick |
| A11 | teilweise | Zoom bleibt am Display des Fensters (Unit) | Zweites Display, abziehen |
| A12 | teilweise | Zehn Muster, übernommen nur mit OK, Return und Escape im Hinweis (Unit, Bild) | Fokuswechsel vor einem Ordner |
| A13 | teilweise | 1× und 2×, zweizeiliger und umlauthaltiger Name, sechs unterscheidbare Menübilder (Bild) | Kachelwechsel, CRT, 1440 × 900, 1920 × 1080 |
| A14 | teilweise | 1.000 Einträge, verspätete Liste verworfen, Lesen außerhalb des Hauptthreads (Unit, Code) | Wiederholtes Öffnen und Schließen in der App |
| A15 | offen | Mac OS 9 behält seine Schiebermaße (Seite) | Die ganze Themenfolge |
| A16 | offen | Kürzung steht in CREDITS.txt | Mit und ohne Boot |

## Entscheidungen

- **Menüleiste:** Der ältere Farbwert (#E2E2E2) ist an die gezeichnete Leiste (#DDDDDD) angeglichen. Die Sollbilder 01, 02, 03 und 06 zeigen #DDDDDD.
- **Namen mit Umlauten:** Die Bitmapschrift kann nur ASCII. Solche Namen stehen am Desktop ganz in Geneva 9 von macOS.
- **Ersatzbilder:** Sechs Menübilder und die Hand im Hinweis sind eigene Zeichnungen, siehe CREDITS.txt.
- **Notizblock:** Er sichert laufend selbst. „Don't Save, Cancel, Save“ gibt es deshalb nur beim angefangenen neuen Ordner.
- **Schriftlizenz:** Für FindersKeepers ist die Herkunft belegt (system.css), die eigene Lizenz der Schrift nicht.
- **P3** ist nicht begonnen.
