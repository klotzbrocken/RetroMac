# Abnahme · Lastenheft 81, Titelleisten und Fensterbewegung

Stand 22.12.2026. Umgesetzt: P1-01, P1-02, P2-01 bis P2-04, F02 und F04 (Commits a4e18392 bis a96686b4). Alles ist offscreen und mit Tests geprüft, aber noch nicht live gesehen.

Für die Zähler RetroMac Dev mit `RETROMAC_TITLEBAR_STATS=1` starten. Die Zahlen erscheinen alle 10 s im Log.

## Live-Fälle

| Fall | Ablauf | Erwartet |
|---|---|---|
| T01 · P1-01 | Unter Mac OS 9 oder XP auf Schließen, Minimieren und Zoom einer gezeichneten Leiste klicken, einmal gedrückt halten und außerhalb loslassen. Danach doppelt auf die Leiste klicken. Dann ein Fenster ganz nach oben schieben. | Jeder Befehl genau einmal. Das Fenster rückt sofort unter die Menüleiste, nicht erst nach dem nächsten Ziehen. |
| T02 · P1-01 | Auf der Abdeckung über den echten Ampeln (Aqua, Snow Leopard) klicken und 2 pt bewegen, dann 3 pt. | Unter 3 pt kein Ziehen, ab 3 pt zieht das Fenster. |
| T03 · P1-01 | Mitten im Ziehen das Theme wechseln oder das Fenster schließen lassen. | Später bewegt sich nichts mehr. |
| T05 · P1-02 | Ein Fenster, dessen Ampeln nicht mehr gemessen werden können (App hängt oder Ampeln weg), direkt danach an den Ampeln anklicken. | Der Klick erreicht die echte Taste. Keine unsichtbare Fläche. |
| T08 · P2-01 | Safari oder TextEdit: drei schnelle Tab- oder Dokumentwechsel im selben Fenster. | Der letzte Titel steht nach höchstens einem Viertel einer Sekunde. Kein kurzer App-Name dazwischen. |
| T09/T10 · P2-02 | Eigener Finder unter Tiger und unter Snow Leopard: Pille zweimal klicken, mit der Maus über die drei Ampeln und die Lücken fahren. Eingeklappt einen Ordner öffnen. | Werkzeugleiste und Seitenleiste gehen weg und kommen wieder. Die Oberkante bleibt stehen. Alle drei Zeichen erscheinen gemeinsam. Der Ordner öffnet in einem eigenen Fenster ohne Werkzeugleiste. |
| T11 · P2-03 | TV unter Tiger und Snow Leopard, normal und mit QuickTime 7 bzw. X, mit Video und mit Radio: Gelb, zurückholen, Grün zweimal. | Gelb minimiert in Dock oder Taskleiste, derselbe Stream läuft weiter. Grün passt die Größe an den Inhalt an, zweimal Grün stellt den alten Rahmen her. Vollbild weiter über Doppelklick und die eigene Taste von QuickTime X. XP Aqua unverändert. |
| T12 · P2-04 | Zwei eigene Fenster (z. B. Rechner und Notizblock) unter NeXTSTEP, System 6, System 7, Mac OS 9, XP und Windows 7 abwechselnd aktivieren, dann in eine andere App wechseln. | Nur das vordere Fenster sieht aktiv aus. Die klassischen Macs zeigen hinten keine Streifen und keine Boxen. |
| F02 | Ein Fenster 10 s lang ziehen und in der Größe ändern, Zähler ansehen. | Während der Bewegung kein `sample` und kein `corner.sample`, danach je eins. |
| F04 | Zehn Fenster öffnen, Zähler `sample`/`sync` ansehen. | Messung schneller als bisher. Gezählt werden nur die Aufnahmen, nicht die Accessibility-Abfragen. |

## Live-Ergebnisse 22.12.2026

Maik hat unter Snow Leopard, Tiger und Mac OS 9 getestet, ich unter Snow Leopard und Mac OS 9 mit Zählern und TextEdit.

| Fall | Ergebnis | Folge |
|---|---|---|
| F02 | Ruhe: 11–12 Leisten, ein Abgleich pro Sekunde (1,4–1,8 ms), keine Aufnahme. 29 Bewegungen: Abgleich 2,5 ms, Ampeln danach richtig. | ok |
| F04 | Vierfach-Abfrage misst alle Fenster. Ein Vorschau-Fenster meldet keine Ampeln, auch nicht der alten Einzelabfrage. | ok |
| T09/T10 Pille | Snow Leopard ok. Tiger ok, aber „Ampel kurz zu sehen“. Ansicht bleibt beim Einklappen, wie 10.4 und 10.6. | Rückfrage offen |
| T11 Grün | Passt die Größe an, maximiert nicht. | ok |
| T11 Vollbild | Doppelklick: Vollbild mit gezeichneter Titelleiste, zweiter Doppelklick ohne Wirkung. | behoben: Im gezeichneten Rahmen füllt das Bild allein den Schirm wie beim Theme-Player, der Doppelklick sitzt auf dem Bild und wirkt auch im Vollbild |
| T11 Gelb | Gemeint war der TV-Ordner (Desktop-Symbol „TV“), nicht der Player: unter Snow Leopard rollte Gelb ihn ein, unter Tiger minimierte es nicht. Der Ordner meldete Gelb als WindowShade-Box von Mac OS 9. | behoben: unter Tiger und Snow Leopard minimiert Gelb den Ordner. Er ging zuerst ins verborgene macOS-Dock; jetzt bekommen Ordner und eigener Finder ein Feld im Dock, ein Klick darauf oder auf das Desktop-Symbol holt sie zurück (live offen) |
| T08 Safari | Messung am 23.12.2026 mit Safari vorne: Bei allen 41 Tab-Wechseln hebt Safari sein Fenster über unsere Abdeckung, sie liegt 12 bis 35 ms darunter. Schneller reagieren reicht nicht, auch das Beste sind rund 5 ms. | behoben, live offen: Die Abdeckung des vordersten Fensters steht eine Ebene höher, solange kein anderes Fenster über den Ampeln liegt |
| T11 Tiger | Kein TV-Ordner zu sehen: er lag an einer gespeicherten Position (1242/790) unter Maiks Fenstern. | Positionen von TV und Applications gelöscht (Sicherung im Scratchpad), beide stehen wieder in der Spalte |
| T08 Tab-Wechsel | Unter Tiger flackern kurz die echten Ampeln. Nachgestellt mit TextEdit-Tabs: macOS tauscht pro Tab das Fenster, die neue Leiste wartet auf Vermessung und Foto, nach einem Fehlfoto bis 5 s. | behoben: Ein Fenster derselben App im selben Rahmen innerhalb 1,5 s übernimmt Vermessung und Patch-Bild, ein übernommenes Bild bleibt bei einem Fehlfoto |
| T01 Mac OS 9 | Doppelklick rollt ein und aus. Eingerollt fehlte der untere Rand. | behoben: eingerollte Platinum-Leiste mit Rahmen und Kante unten |

## Nicht geprüft

- T14 bis T20: passive Mitte, titellose Fenster, Pixel-Ampeln aus Heft 80, Rückweg, Vollbild/Stage Manager/Display abziehen, VoiceOver, globale Ecken. Diese Fälle gehören zur vertagten Runde.
- Messverfahren 6.2: Release-Builds A/B/C, 240-fps-Kamera, Instruments mit 50 Fenstern. Dafür braucht es Maik.
- F01 (gemeinsame Geometrie mit Laufnummer) und F03 (Rahmen bei Größenänderung nicht neu bauen, Fokuswechsel begrenzen) sind vertagt.

## Bewusst anders als im Heft

- P2-01: Die Titelmeldung läuft über die Fensterbeobachtung der Rahmen (`WindowBorderController`) statt über den `MinimizedWindowTracker`. Diese Beobachtung lebt, solange Titelleisten oder Rahmen laufen, auch ohne Dock-Beobachtung.
- P2-02: Auch unter Snow Leopard blendet die Pille die Seitenleiste mit aus, wie 10.5 und 10.6 es taten. Das Heft nennt das nur für Tiger.
- P2-02: Die Pille hat noch keinen Hinweis „Hide Toolbar“/„Show Toolbar“ beim Überfahren.
