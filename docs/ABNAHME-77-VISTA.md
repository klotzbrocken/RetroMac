# Abnahme Lastenheft 77: Windows Vista (Wayhorn)

Stand 16.12.2026. Geprüft mit Unit-Tests und gerenderten Bildern bei 1× und 2×. **Noch nicht am laufenden Schreibtisch gesehen.** „full“ im Manifest sagt darüber nichts aus.

## Fälle

| Fall | Stand | Beleg | Offen |
|---|---|---|---|
| A01 | teilweise | Alle sechs Befehle laufen über eine Zuordnung, mit Ersatzaktionen protokolliert. Abbrechen löst nichts aus | Öffnen der Liste, Tastatur und VoiceOver am Gerät |
| A02 | bestanden | Ohne Ruhezustand, Sperre oder Benutzerwechsel: grau mit Grund, kein Ersatzbefehl | |
| A03 | teilweise | Leiste 30, Kugel 40, Zellen 24, Knöpfe 26 × 158, Abstand 4, bei 1× und 2× gerendert | Bildserien 1366 × 768 und 1440 × 900 |
| A04 | bestanden | Zwei Fenster, zwei Knöpfe, Starter unverändert | |
| A05 | bestanden | 20 Fenster bei 1440, 1366 und 900 pt, nie über der Uhr, jedes Fenster erreichbar | |
| A06 | teilweise | 20 schnelle Wechsel ohne Bild unterwegs, Fensterende schließt das Bild | Echtes Fensterbild, minimiertes Fenster |
| A07 | teilweise | 25 Programme rollen in der Spalte, keine Sprunglisten, Klick im Suchtext behält ihn | Fokus mit echter Tastatur |
| A08 | teilweise | Gruppen, unbekannter Speicher, Verlauf, Ordnerbaum, Rückkehr nach Auswurf (Seite und Regel einzeln) | Auswurf eines echten Mediums |
| A09 | teilweise | Aktiv, inaktiv, maximiert, Basic gerendert. Frisch gleich Standardglas | Glas über echtem Hintergrund, Zurück ohne Versatz |
| A10 | bestanden | Vista, 7, Vista: Peek und Superbar nur unter 7 | |
| A11 | teilweise | Neues Profil nur Papierkorb, vorhandene Daten bleiben | Erststart auf frischem Konto |
| A12 | teilweise | `docs/fidelity/vista-77-ressourcen.csv` | Freigabe der Microsoft-Motive |
| A13 | teilweise | Höchstens eine Vorschau, keine verspätete. Überfahren der Kugel malt nur die Kugel neu | 60 s Leerlauf gegen den Ausgangsstand |
| A14 | bestanden | Faktoren 0,8, 1 und 1,5 je einmal angewandt | |

## Entscheidungen

- **Sperren und Benutzer wechseln** bleiben grau. macOS bietet Apps dafür keinen unterstützten Weg. Der Grund nennt Control-Command-Q.
- **Abmelden, Neustart, Herunterfahren** fragen vorher, Abbrechen liegt auf Return und Escape. macOS kann danach noch selbst fragen.
- **Platzmangel:** Zuerst klappen die persönlichen Starter ein, „Switch between windows“ und „Show Desktop“ erst, wenn kein Fensterknopf mehr passt. Danach schrumpfen die Knöpfe bis 64 pt, dann wird gruppiert, zuletzt kommt die Liste.
- **Gruppenknöpfe** haben keine Vorschau und kein Kontextmenü.
- **Senkrechte Leiste:** behält das bisherige Layout.
- **Schrift:** Segoe UI, falls installiert, sonst Helvetica Neue. Sie liegt in Breite und x-Höhe am nächsten.
- **Explorer:** „Searches“ fehlt, weil es kein Gegenstück gibt. „Recently Changed“ sucht die letzten 30 Tage per Spotlight. „Uninstall or change a program“ öffnet Programme, „System properties“ die Mac-Info.
- **Laufpunkt am Starter** entfällt: Vista kannte ihn nicht.
- **Neues Profil:** Notepad, Paint, TV und die übrigen stehen unter „All Programs ▸ Accessories“, die Spiele unter „Games“.

## Ressourcen

- Aus `37-Originalassets-Vista` (63 PNG) ist nichts neu übernommen: Die Freigabe ist ungeklärt.
- Neue Flächen und Tasten zeichnet der Code, in jeder Dichte.
- Die Vista-Motive im Theme lagen schon vorher in der App. Ihre Freigabe ist offen.
- Die 34-px-Pfeile gelten nicht als 2×-Fassung der 27-px-Pfeile und werden nicht benutzt.
- Aurora ist 1920 × 1200: bei 16:10 ganz, bei 16:9 oben und unten beschnitten (Rechnung).
