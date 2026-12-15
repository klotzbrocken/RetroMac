# Abnahme Lastenheft 72b · Paper

Freigabeprotokoll zu Abschnitt 5 von 72b, geführt von Claude. Das Lastenheft selbst bleibt unverändert.

**Umgebung:** macOS 27.3, Apple Silicon, ein eingebautes Retina-Display (2×, Display-ID 1), RetroMac Dev (Debug-Build), Bildschirmaufnahme erteilt, Lizenz vorhanden, Theme Mac OS X Tiger. Ausgangsfilter: aus, Typ 16, Graustufe 1,0, Farbton 5,1e-315, Tönung 0,1 (der Farbton stammt aus dem alten Float-Fehler und wurde nie angefasst).

**Durchführung:** Gesteuert ohne Klicks über den Debug-Schalter `RETROMAC_PAPER_QA=1` (verteilte Benachrichtigung `com.retromac.dev.paperQA`). Der Systemfilter wurde nach jedem Schritt über MediaAccessibility zurückgelesen, die Oberfläche mit `retromac-capture` aufgenommen. Bildschirmfotos erfassen den Systemfilter nicht, deshalb gilt für die Entsättigung der Rücklesewert. Nach jedem Lauf wurde der Ausgangszustand kontrolliert und wiederhergestellt.

**Builds:** 2fe300a6 (Paper), c8f7250e (Testschalter), 4f766632 (Korrekturen nach der Prüfung in 72b), dazu der Testschalter für Menü und Settings. Zweiter Durchgang am 15.12. nachmittags mit den beiden Korrekturen unten, Theme Cheetah: 950 Tests, 10 übersprungen, keine Fehler. PaperTests: 13 von 13.

## Korrekturen aus Abschnitt 3

| Prio | Befund | Korrektur | Nachweis |
|---|---|---|---|
| P1 | Autostart prüft nur Lite und Wallpaper | Paper gilt beim Start als aufnahmefrei | A02 live |
| P1 | Wechsel Paper → voller Shader ohne Renderer | applyPreset startet den vollen Renderer, wenn keiner läuft | A04 live |
| P1 | Leerer Displaytreffer nutzt alle Displays | Paper liest die gespeicherte UUID, pausiert bei fehlendem Ziel, behält die Wahl und zeigt sie in Settings, im Display-Menü und im Menüwert | D03 live (simulierte UUID) |
| P1 | Rücklesewert und Lesefehler | Sollwertprüfung nach dem Schreiben, Aussetzen nach fremder Änderung bis zur Nutzeraktion, Rückweg bleibt bei Lesefehlern, beschädigter Eintrag ohne Schreiben | F04 live, F06, F07, F09 Unit |
| P1 | Ein gemeinsames `suspended` | Getrennte Gründe (Schlaf, Bildschirmschlaf, Sperre, Sitzung) | L01 live (simulierte Ereignisse) |
| P2 | Bereichshinweis nur bei startPaper | Hinweis vor der ersten globalen Entsättigung auf jedem Weg | Code; nicht mit frischen Einstellungen wiederholt |
| P2 | Vorschau nach isDrawing | Vorschau nach tatsächlicher Abdeckung des Settings-Bildschirms | Code; ein Display |
| P2 | Wiederholte Filterschreibvorgänge | Gleiches Ziel schreibt nichts | Unit, P01 |
| P2 | Desktop-Bereich bei Paper | Nur Whole screen und Wallpaper only; Wallpaper ohne Lizenz schaltet keine Entsättigung ein | Code |

### Im zweiten Durchgang gefunden

| Befund | Korrektur | Nachweis |
|---|---|---|
| Der allgemeine Schlafweg der App (`handleSleep`) schaltete Paper bei Schlaf und Sperre ganz ab. „Resume overlay after wake“ ist ab Werk aus, also blieb Paper danach aus, und ein laufender Originalvergleich ging verloren. Die Simulation des ersten Durchgangs lief nur über Papers eigene Pause und hat das nicht gezeigt. | Paper bleibt von diesem Weg ausgenommen und pausiert selbst. On & Off sagt das, wenn Paper gewählt ist. | L01, L03 live über den App-Weg |
| Folgten zwei eigene Filteränderungen im Abstand von rund 0,1 s aufeinander, stellte macOS selten Teile des älteren Stands wieder her. Folge: Filter an, obwohl Paper aus war, oder ein falscher Ausgangswert. | Jede eigene Änderung wird nach 1 s noch einmal gelesen und bei Bedarf wiederholt. Bis dahin gilt der gemerkte Ausgangswert. Der Wachprozess prüft nach einem Beenden in dieser Sekunde. | Zweimal live beobachtet. Danach 480 und 125 schnelle Wechsel ohne Fehler, der Fall trat dabei aber nicht mehr auf. Das Nachstellen im Unit-Test belegt die Korrektur. |

## Fälle

Status: bestanden · teilweise · offen · blockiert (fehlende Hardware).

| ID | Ist-Ergebnis und Beleg | Status |
|---|---|---|
| A01 | Matte vorausgewählt, Liste leer, keine Lizenz- oder Aufnahmeabfrage (Unit: lizenzfrei, kein Capture-Preset). Frischer Nutzer ohne Rechte nicht live. | teilweise |
| A02 | Startautomatik an, Matte als Standard, Neustart: „[Paper] Matte on 1 screen(s)“, kein Dialog, keine Aufnahme. | bestanden |
| A03 | Startautomatik aus, „off for this theme“ und Start mit `--rescue-desktop` bei eingeschalteter Automatik: Paper bleibt jeweils aus, kein Filter; manuelle Wahl geht danach (live). | bestanden |
| A04 | Paper → crt-readable → Paper → crt-readable → Matte: jeweils „[Capture] Started“, ein Renderer; Paper beendet ihn wieder. | bestanden |
| A05 | Ohne Aufnahmefreigabe nicht geprüft (die Dev-App hat die Freigabe). | offen |
| A06 | B&W Lite → Classic → Amber → Green → Matte → Aus: ein Besitzer, Matte gibt frei, am Ende Ausgangszustand. | bestanden |
| A07 | Gallery läuft, Theme Tiger → Snow Leopard → Tiger: Paper läuft durchgehend, Profil Gallery, Filter 0,35 unverändert. Settings dabei nicht offen. | bestanden |
| A08 | Gefunden und behoben: TV, Remote Play und neue App-Regeln übernahmen die Paper-ID als Shader; jetzt das erste eingebaute Preset (PaperLook.forOtherRenderer). Live: TV öffnet mit „crt-lite“ und beendet Paper, nach dem Schließen läuft Gallery wieder; Viewport öffnet mit seinem eigenen Preset (crt-royale-lite) und beendet Paper; Kamera beendet Paper und behält ihren Shader „vhs“, startete aber nicht (Kameraerweiterung in der Dev-App nicht installiert). Einzelfenster: Hinweis vor der Aufnahme (Code). | teilweise |
| A09 | Eigene Shader „E-Ink 03 Kaleido“ und „Water Damage - LCD Ingress“ vor und nach Paper: IDs unverändert, Dateien gleich (Prüfsumme), Filter vor jedem Aufnahmestart frei. Paper ist ein eigener Menüpunkt, die eigenen Shader bleiben unter Custom (Code). | bestanden |
| U01 | Settings öffnen über denselben Weg wie die Menübefehle (openShader), Seite und Reiter richtig (Bildschirmfoto). Menülinks nicht geklickt. | teilweise |
| U02 | Profile über Menüweg und Settings: ein Haken, gleicher Name, gleiche Werte (Menü-Aufnahme Gallery mit Haken). Launcher nicht. | teilweise |
| U03 | Je Profil Ton, Wärme und Korn geändert: 15 Werte getrennt gespeichert und nach Neustart unverändert (live). Entsättigung je Profil behalten; geänderter Wert überstand den Neustart im ersten Durchgang. Rückfall auf Vorgaben und Zurücksetzen nur Unit und Code. | teilweise |
| U04 | Code korrigiert; nur ein Display. | offen |
| U05 | 0, 50, 99, 100 und zurück auf 0 live, Rücklesewert 0,5, 0,99 und 1,0, bei 0 Ausgangszustand. Wärme bei 100 % gesperrt (Offscreen-Render). Farbfelder nicht am Bildschirm beurteilt. | teilweise |
| U06 | Hinweis auf diesem Mac bereits gezeigt; mit frischen Einstellungen nicht wiederholt. | offen |
| U07 | Original: Kopf „Overlay paused“, Filter frei; der Vergleich wird nicht gespeichert (Code). | teilweise |
| U08 | Settings bei 1× und 2× offscreen ohne Beschnitt. VoiceOver und Tastatur nicht; Deutsch gibt es in RetroMac nicht (Englisch, Japanisch). | offen |
| U09 | Shader Options: Intensität gesperrt, Vignette und Glow n/a bei Paper (Code). | teilweise |
| D01, D02, D04, E04 | Nur ein Display. | blockiert |
| D03 | Unbekannte UUID: Paper pausiert, keine Ausweitung, Wahl bleibt; Rückkehr setzt fort. Nicht mit echtem Abziehen. | teilweise |
| D05 | Wallpaper only: Oberfläche auf Ebene −2 hinter den Fenstern, kein Filter, auch nicht nach Verstellen der Entsättigung; Whole screen stellt beides wieder her (live). Aussehen nicht beurteilt. | bestanden |
| D06 | lcd-grid im Desktop-Bereich → Paper: Aufnahme beendet, kein Filter, Paper nur auf dem Hintergrund (live). | bestanden |
| D07 | Ohne Lizenz nicht live: keine Entsättigung (Code). | teilweise |
| D08 | Nicht geprüft: braucht Scrollen, Markieren und Ziehen. | offen |
| E01 | Doppelte Bundle-ID ignoriert (Unit). | teilweise |
| E02 | Classic, Ausnahmen Finder und TextEdit: Claude → Finder → TextEdit → Finder → Claude. 664 Ablesungen: über beide Ausnahmen durchgehend aus, genau eine Fortsetzung (live). | bestanden |
| E03 | Ausnahmen aus und an, Liste bleibt, Regel wirkt nur eingeschaltet (live). Nicht installierte App: „not installed“ (Code). | teilweise |
| E05 | Original während der Ausnahme bleibt nach ihrem Ende bestehen, Aus bleibt aus (live, ohne App-Wechsel danach). | bestanden |
| F01 | 0, 25, 50, 60, 90, 100 % zurückgelesen, 0 % gleich Ausgangszustand. | bestanden |
| F02 | Typ, Graustufe, Farbton und Tönung nach jedem Lauf unverändert. | bestanden |
| F03 | Eigener Filter gewinnt (Unit). | teilweise |
| F04 | Filter von außen aus: bleibt aus bei Regler, Original, App-Wechsel; erst Profilwahl übernimmt wieder. | bestanden |
| F05 bis F07 | Fehlende Funktionen, Schreiben ohne Wirkung, Lesefehler (Unit). | bestanden (Unit) |
| F08 | kill -9 bei 50 %: Wächter stellt binnen einer Sekunde her, Eintrag gelöscht. | bestanden |
| F09 | Fremde Änderung nach Absturz bleibt, beschädigter Eintrag ohne Schreiben (Unit). | bestanden (Unit) |
| L01 | Über den App-Weg und Papers eigene Gründe: während der Sperre Oberfläche und Filter aus, nach dem Entsperren wieder da, auch mit „Resume“ aus (simulierte Ereignisse). Echter Schlaf nach der Korrektur steht aus. | teilweise |
| L02 | Benutzerwechsel nicht live. | offen |
| L03 | Regler auf 80, sofort Original, Schlaf, Aufwachen: kein verspäteter Filterauftrag, Vergleich bleibt, erst sein Ende setzt 0,8 (live, simulierter Schlaf). | bestanden |
| L04 | Aus, Rescue bei laufendem Paper und normales Beenden mit Classic: keine Paper-Fenster, Filter im Ausgangszustand, auch 2 s später. Autostart nach Rescue-Start gesperrt (live). | bestanden |
| P01 | Je 5 min Leerlauf, 30 Proben zu 10 s mit top: ohne Paper 0,62 % CPU / Energie 0,84; Matte 0,62 % / 0,83; Classic 0,60 % / 0,81. Keine Schreibvorgänge in den Filtereinstellungen während der Läufe (Änderungszeit der Einstellungsdatei unverändert). GPU nicht getrennt gemessen. | bestanden |
| P02 | Gleiche Stärke schreibt nichts (Unit); 150 ms Ruhe beibehalten. | teilweise |
| P03 | Zweimal 50 Runden Profil, Wallpaper, Whole screen, Aus: 114 → 170 → 119 MB, keine Paper-Fenster oder -Flächen übrig, keine Lecks. Dabei wurde der Filterfehler oben gefunden. Beobachter nicht gezählt. | bestanden |
| P04, P05 | Nicht geprüft: Scrollen, Tippen und Lesbarkeit brauchen Maik. | offen |
| Statusmenü | Paper zwischen Shader Presets und Shader Options, Wert, Markierung „läuft“; Untermenü mit Haken, Show Original, App Exceptions…, Paper Settings… (2×). 1× nicht verfügbar. | teilweise |
| Anhang A | Paper.app 0.2 nicht gestartet: braucht Bedienung in ihrem eigenen Fenster. | offen |

## Für Maik am Gerät

Echter Schlaf und Sperre (L01, L02), zwei Monitore und ein 1×-Monitor (D01 bis D04, E04, U08), VoiceOver (U08), Start ohne Lizenz und ohne Aufnahmerechte (A01, A05, D07), Scrollen, Tippen und Lesbarkeit (D08, P04, P05), Bereichshinweis mit frischen Einstellungen (U06), Kamera mit Erweiterung (A08), Paper.app 0.2 (Anhang A).
