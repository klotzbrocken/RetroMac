# 79 · Macintosh Glass · Stand 16. Dezember 2026

Grundlage: Konzept 79 (Monitorwirkung des Macintosh Classic bei nativer Auflösung). Noch nicht live gesehen. Auf Maiks Wort vom 16. Dezember 2026 startet System 6 mit Original Gray, Soft und Macintosh Glass B&W. Eigene Wahl von Hintergrund oder Effekt bleibt.

## Gebaut

| Punkt | Stand |
|---|---|
| Schreibtisch | `wallpaper-gray.png` (reines Schachbrett, 1 Bit) und `wallpaper-gray-soft.png` (Punkte zu 10 % Licht vermischt), gleiche mittlere Helligkeit in linearem Licht, beide 8 × 8 |
| Röhrenglas | Lite-Effekt `mac-glass-lite`: äußerste 4 % der kürzeren Seite, 2 % am Rand, 4 % in den Ecken, Schimmer 0,8 % oben links der Mitte, einmal gezeichnet, keine Aufnahme |
| Graustufen | `mac-glass-bw-lite`: dasselbe Glas mit dem vorhandenen macOS-Filter, der alle Displays und Apps erreicht |
| Weißabgleich | neutral, keine getönte Probe (Referenzmessung fehlt) |
| Einschalten | Bootbild von System 6 steigt einmal in 0,6 s von 20 % auf volle Helligkeit, nicht bei reduzierter Bewegung |
| Lichtsaum (C) | nur im Vergleichsbild, nicht in der App |

## Befunde

- Die bisherige Kachel `wallpaper-tile.png` ist nicht schwarzweiß: 38 Grautöne, mittleres Licht 0,35 statt 0,50.
- Kontrast im Vergleichsbild, A (Noir) gegen B in Grau: deaktivierter Text 2,5 zu 2,8, inaktiver Fenstertitel 1,6 zu 2,1, orange Statuszeile 2,0 zu 2,7.
- In Grau sind Orange und Grün kaum zu trennen (2,7 zu 2,6).
- C hebt das Licht an der Fensterkante um knapp 2 %, im Bild nicht zu erkennen.

## Offen

- Beurteilung auf dem echten Schirm bei 1x, 2x und skalierter Auflösung, Displaywechsel.
- `preview.jpg` des Themes zeigt noch die alte Kachel.
- 63 der 79 Symbole des Themes enthalten Grautöne oder weiche Kanten. Nicht angefasst.

Vergleichsbilder: `RETROMAC_SNAPSHOT_DIR=<Ordner> swift test --filter MacGlassTests`.
