# Data Model: Spec 020 (nur Browser, nichts persistiert)

| Größe | Felder | Regeln |
|---|---|---|
| Ausschnitt (`crop`) | `x, y, width, height` in Bildpixeln (Cropper `getData()`) | `width, height > 0`; `x, y` beliebig (negativ = Rand links/oben); `x + width > naturalWidth` = Rand rechts |
| Platzierung | `dx, dy, dw, dh` (Bild im 400×240-Ergebnis, Gleitkomma), `x0, x1, y0, y1` (ganzzahlig, Bildbereich) | `dx = −x·400/width`, `dw = naturalWidth·400/width` (y analog mit 240/height); `x0 = clamp(ceil(dx−0.5))`, `x1 = clamp(ceil(dx+dw−0.5))`; `x0 ≤ x1` |
| Füllfarbe | `white` \| `black` → Bit 1 \| 0 | anderer Wert → `white` |
| Anpassung | `contain` \| `cover` | `fitCrop(nw, nh, 5/3, mode)` → zentrierter Ausschnitt |

Zustände der Ansicht: Start = `cover`; „Einpassen“ → `contain`; „Füllen“ → `cover`; „Zurücksetzen“ → `cover` + Füllfarbe `white`; Zoom/Verschieben frei, Untergrenze 0,5 × `contain`.
