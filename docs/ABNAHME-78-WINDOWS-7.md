# Abnahme Lastenheft 78: Windows 7 (Superbar, Fenstervorschau, Player)

Stand 16.12.2026. Geprüft mit Unit-Tests (`SevenTests`), gerenderten Bildern bei 1× und 2× und echten Aufnahmen ohne Anzeige. **Noch nicht am laufenden Schreibtisch gesehen.**

## Fälle

| Fall | Prio | Stand | Beleg | Offen |
|---|---|---|---|---|
| W01 | P1 | teilweise | Fünf Zustände bei 1366 pt gerendert, ein Pin, Knopf 36 pt. Aktives Fenster jetzt mit heller Innenkante wie in der Vorlage | 1440 × 900, am Gerät |
| W02 | P1 | teilweise | 400 ms bis zu den Karten, 500 ms bis zum Fenster, Wechsel und Verlassen lösen sofort auf. Bis zur Auswahl geht kein Befehl an ein Fenster | Zwei echte Explorer-Fenster am Gerät |
| W03 | P1 | bestanden (Test) | Zehn schnelle Wechsel, ein absichtlich spätes Bild wird verworfen. Das X schließt nur sein Fenster | |
| W04 | P1 | bestanden (Test) | 20 Neubelegungen: ein lokaler und ein globaler Beobachter. Nach dem Schließen keine Beobachter, kein Timer, keine Tasten | |
| W05 | P1 | bestanden (Test) | Angeklickte Gruppe bleibt beim Überfahren anderer Pins. Nach Rechtsklick nur die Sprungliste | |
| W06 | P1 | bestanden (Test) | Gleichnamiges Ersatzfenster bekommt keinen Befehl. Inzwischen aktives Ziel bleibt vorn | |
| W07 | P1 | teilweise | Peek aus und fehlendes Bild geprüft: keine leere Fläche, Karte wählt weiter | Rechte am Gerät einzeln entziehen |
| W08 | P1 | teilweise | Karte, Alt+Tab und Streifen lösen einander ab, Escape räumt auf | Themewechsel und Space am Gerät |
| W09 | P1 | teilweise | Zwei Bildschirme: je eigener Hintergrund, das Fenster nur auf seinem. Rund 150 ms je Ansicht | Fenster über beide Displays, Abziehen |
| W10 | P1 | teilweise | Pfeile, Eingabe, Escape. Nach dem Schließen rückt die Markierung zum Nachbarn | Echte Tastatur, VoiceOver |
| W11 | P2 | teilweise | Drei Tasten mit Ersatz-Player: Ton getrennt, keine Doppelauslösung, Karte bleibt offen | Radio Paradise, Live-Punkt, Fokus |
| W12 | P2 | teilweise | Höchstens eine Bildrunde, keine nach dem Schließen (Code) | 60 s offen gegen 60 s geschlossen messen |
| W13 | P2 | teilweise | Klick im Suchtext behält ihn, nur das X löscht. Die Sprungliste sagt „Recent“, weil die Daten aus dem Verlauf kommen | Herunterfahren und Pfeil am Gerät |
| W14 | P2 | teilweise | Neues Profil nur Papierkorb, vorhandene Daten bleiben | Erststart auf frischem Konto, Explorer maximiert |
| W15 | P2 | bestanden (Test) | Vista, 7, Vista: Superbar und Peek nur unter 7 | |
| W16 | P3 | nicht begonnen | | Druckfortschritt folgt getrennt |

## Entscheidungen

- **Ein Besitzer für Peek:** Streifen, Alt+Tab und Karten nutzen `AeroPeek`. Die Option „Aero Peek“ gilt jetzt für alle drei.
- **Ohne Bild keine Ansicht:** Fehlt die Bildschirmaufnahme oder das Fensterbild, erscheint nichts. Nur der Desktop geht auch ohne Freigabe.
- **Uhr und Prozessoranzeige** zählen zum Desktop und bleiben im Peek sichtbar. Alle anderen eigenen Fenster, auch TV, werden Konturen.
- **Das X lässt die Gruppe offen.** Sie wird neu gefüllt, sobald das Fenster wirklich weg ist. Das kann bis zu einer Sekunde dauern.
- **Escape** gehört RetroMac nur, solange eine Ansicht oder eine angeklickte Gruppe offen ist.
- **Player-Tasten** folgen dem Gestaltungswunsch WMP7 (Silber). Der Hauptplayer bleibt WMP12.
- **Nach Stopp** zeigt die Karte „Paused“. Die Sitzung unterscheidet beides nicht.
- **Codec und Bitrate** stehen nur da, wenn der Stream sie nennt.
- **Film in der Karte:** höchstens zehn Bilder je Sekunde, nur mit CRT-Shader aus der eigenen Ausgabe. Sonst ein Fensterbild je Sekunde.
- **Neuer Desktop:** Programme stehen unter „All Programs ▸ Accessories“, Spiele unter „All Programs ▸ Games“.
- **Drucker:** auf Wunsch von Maik (16.12.2026) unter Vista und 7 nicht mehr von selbst auf dem Desktop. „Complete the look ▸ Desktop“ bietet ihn an.

## Nicht geändert

- **Flip 3D:** Das Heft verlangt zuerst eine Messung am Gerät. Perspektive und Animation sind unverändert.
- **Explorer-Symbole:** Für Systemlaufwerk, Festplatte, optisches Laufwerk, Wechselmedien, Netzlaufwerke, Favoriten, Desktop, Downloads, Recent Places und Homegroup liegt in den Paketen kein 7er-Original. Der Stand steht in `Resources/Widgets/Explorer/icons/win7/README.txt`.
