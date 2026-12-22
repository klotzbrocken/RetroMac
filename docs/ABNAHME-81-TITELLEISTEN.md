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

## Nicht geprüft

- T14 bis T20: passive Mitte, titellose Fenster, Pixel-Ampeln aus Heft 80, Rückweg, Vollbild/Stage Manager/Display abziehen, VoiceOver, globale Ecken. Diese Fälle gehören zur vertagten Runde.
- Messverfahren 6.2: Release-Builds A/B/C, 240-fps-Kamera, Instruments mit 50 Fenstern. Dafür braucht es Maik.
- F01 (gemeinsame Geometrie mit Laufnummer) und F03 (Rahmen bei Größenänderung nicht neu bauen, Fokuswechsel begrenzen) sind vertagt.

## Bewusst anders als im Heft

- P2-01: Die Titelmeldung läuft über die Fensterbeobachtung der Rahmen (`WindowBorderController`) statt über den `MinimizedWindowTracker`. Diese Beobachtung lebt, solange Titelleisten oder Rahmen laufen, auch ohne Dock-Beobachtung.
- P2-02: Auch unter Snow Leopard blendet die Pille die Seitenleiste mit aus, wie 10.5 und 10.6 es taten. Das Heft nennt das nur für Tiger.
- P2-02: Die Pille hat noch keinen Hinweis „Hide Toolbar“/„Show Toolbar“ beim Überfahren.
