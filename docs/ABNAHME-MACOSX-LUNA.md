# Abnahme Lastenheft 1.1 · Mac OS X · Luna

Protokoll zu Abschnitt 5, geführt von Claude am 19. Dezember 2026. Das Lastenheft bleibt unverändert.

**Stand: umgesetzt, noch nicht freigegeben.** Geprüft sind Code, Tests und gerenderte Einzelbilder bei 1× und 2×, verglichen mit `Icons/desktop.png`, `hold.png` und `system.png`. Das Theme lief noch nicht auf dem Bildschirm.

| Nr. | Prio | Stand | Beleg | Offen |
|---|---|---|---|---|
| 1 | P1 | teilweise | Cheetah, XP und zurück: Maße, Leiste und Widgets wechseln vollständig (Unit) | Die Folge live, nur eine Leiste und ein Dock |
| 2 | P1 | teilweise | Reihen und Kürzel des Systemmenüs, „System menu“ für VoiceOver (Unit, Bild) | Klick in die Ecke, Untermenüs, Escape, Fokuswechsel. Systemaktionen löst kein Test aus |
| 3 | P1 | offen | Tasten und Pille in allen Zuständen (Bild) | Zwei Fenster einer App, Miniatur, Zoom, Pille live |
| 4 | P1 | offen | Kontextmenü mit Fensterliste (Bild) | Mail halten, Beenden |
| 5 | P2 | teilweise | Dock ohne Überlappung, 1× und 2× (Unit, Bild) | Viele Apps, Vergrößerung live |
| 6 | P2 | teilweise | Langer Titel gekürzt, inaktives Fenster (Bild) | Kameraausschnitt, 16:9, 16:10, Menüs über hellen Bildern |
| 7 | P1 | teilweise | Macintosh HD, Programme, Benutzer, System, Library, persönlicher Ordner, Home und Computer haben je ein eigenes Bild (Unit) | Auf dem Schreibtisch ansehen |
| 8 | P2 | erfüllt im Bild | Elf Bedienelemente mit vier Zuständen in 1× und 2×, disabled hat Vorrang (Unit) | Drücken und Wegziehen mit echter Maus |

## Entscheidungen

- **Einordnung:** eigenes Theme unter „Other“, nicht in der Apple-Familie. Das folgt Maiks Ansage zu Windows XP · Aqua vom 19. Dezember 2026, abweichend vom Lastenheft.
- **Finder:** das vorhandene Finder-Fenster von RetroMac, mit Symbolen, Liste und Spalten und echten Inhalten.
- **Schlichter Ordner:** Er fehlte im Icon-Satz. Er ist aus dem Ordner hinter den gelieferten Icons gemacht.
- **Vorschaubild:** die Vorlage `desktop.png`, nicht vom Bildschirm aufgenommen. Es wird nach der Live-Abnahme ersetzt.
- **Rechte Dockseite:** Der Ordner öffnet „Dokumente“.

## Bekannte Abweichungen

- Die Leiste ist so hoch wie die des Macs, nicht immer 29 pt.
- Echte Menüs klappen dort auf, wo der Mac sie hat. Weil die Fahne breiter ist als der Apfel, stehen die ersten Titel etwas weiter rechts als ihr Menü.
- Vor der Uhr steht RetroMacs eigener Knopf.
- Die Spaltenansicht wählt in der Auswahlfarbe des Macs, nicht in #316AC5.
- Ein Dock an der Seite folgt der Vorlage nur ungefähr. Dort erscheint das Kontextmenü des Macs.
- Programme ohne eigenes Luna-Bild tragen ihr Bild aus Windows XP oder Mac OS X.
