# Visual fidelity passes

How a look is checked against the real system, after macOS 7 Ultimate SP1's fidelity pass
(github.com/kaganisildak/macOS-7-Ultimate-SP1, `docs/fidelity`).

## The gallery

```sh
Scripts/render-gallery.sh
```

draws every title bar style, front and behind, with the code RetroMac ships
(`TitleBarOverlayView`, no live window needed) into `build/fidelity/` and opens `gallery.html`.
`TitleBarGalleryTests` does the same drawing in every `swift test` run and fails when a style
draws nothing, so a broken bar shows up before anyone opens a window.

## References

Screenshots of the real system are a visual reference only: they stay outside the repository
(for example in `~/RetroMac-Referenz/`, outside the repository), are never shipped,
and no pixels are copied from them. Name the source of each one in the findings table.

Read reference colours by decoding the PNG into an sRGB bitmap. `NSBitmapImageRep.colorAt` with
`usingColorSpace(.sRGB)` shifts untagged images (#F0F0F0 reads as #F3F3F3); tag the image as sRGB
first, or read the bytes.

## Findings

One row per property that was compared. "Status" is changed, matches, or gap (with the reason).

| Theme | Component | Property | Before | After / target | Source | Status |
|---|---|---|---|---|---|---|
| Mac OS 8/9 (Platinum) | title bar, inactive | stripes and boxes | pinstripes and close, zoom and collapse boxes | flat #DADADA bar, grey title, no boxes; a click only brings the window forward (native bars and RetroMac's own windows) | Mac OS 8/9 Appearance Manager, inactive window | changed |
| Windows XP (Luna) | caption buttons in the gallery | — | none drawn | the buttons follow the real lights' positions, which an offscreen render has none of | — | gap (gallery only) |
| Windows XP (Luna) | Olive Green and Silver | caption, buttons, taskbar, tray, task buttons, Start menu, Explorer pane | blue only | gradients measured row by row in the HomeStead and Metallic bitmaps of `luna.msstyles`; no bitmap is shipped | `luna.msstyles`, XP SP3 | changed |
| Windows Vista, 7 | glass colours and Basic | frame, taskbar, Start menu | one fixed blue tint | the 8 and 16 ARGB values of Windows' own swatches, its alpha as the intensity; Basic measured in `aero.msstyles` | Vista RTM, 7 SP1 | changed |
| Windows Vista, 7 | other programs' title bars | glass | — | macOS lets a panel blur only what lies under it, and under these bars lies the program's own title bar: an opaque one shows as a light tinted bar, not the desktop. Title, buttons and colour stay legible on it | — | gap (macOS) |
| Windows Vista, 7 | other programs' windows | frame in glass | — | a glow in the glass colour, or under Basic its solid frame; no glass can be put around a foreign window | — | gap (macOS) |
| Gaming PC 1999 | desktop | icons, names, columns | — | 32 px icons in 110 × 78 cells and the 11 × 10 shortcut arrow measured in the theme's draft; names in Microsoft Sans Serif, drawn smooth | `desktop-entwurf.png`, 1024 × 768 | matches (offscreen render) |
| Gaming PC 1999 | Sandra | window, toolbar, modules, status bar | — | 640 px wide, 75 px cells, the 46 module icons pixel for pixel; names cut after two lines as in the original | Sandra 99, `referenz.png` | matches (offscreen render) |
| Gaming PC 1999 | desktop at 800 × 600 | columns | — | 21 icons need five columns of 80 pt there; the last two lie over the left of the Quake II sign | Lastenheft, chapter 6 | gap (screen too small) |
