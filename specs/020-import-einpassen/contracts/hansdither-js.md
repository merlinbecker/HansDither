# Contract: neue Funktionen in `HansDither` (backend/assets/js/dither.js)

`POST /import` bleibt unverändert (contracts von Spec 012, I-02).

| Funktion | Ein | Aus |
|---|---|---|
| `normalizeFill(v)` | beliebig | `'white'` \| `'black'` (alles außer `'black'` → `'white'`) |
| `fillBit(fill)` | Füllfarbe | `1` (weiß) \| `0` (schwarz) |
| `fitCrop(nw, nh, aspect, mode)` | Bildmaße, Seitenverhältnis Rahmen, `'contain'`\|`'cover'` | `{x, y, width, height}` zentriert, `width/height = aspect` |
| `placement(crop, nw, nh, W, H)` | Ausschnitt, Bildmaße, Ausgabemaße | `{dx, dy, dw, dh, x0, x1, y0, y1}` (siehe data-model.md) |
| `applyFill(bits, W, H, place, bit)` | 1-Bit-Array, Platzierung, Füllbit | dasselbe Array; Pixel außerhalb `[x0,x1)×[y0,y1)` = `bit` |

`node backend/tests/dither_test.js --parity` schreibt nur JSON auf stdout:
`{"width":400,"height":240,"cases":[{"name","fill","method","x0","x1","y0","y1","rows":[240×"01…"],"tileCount"}]}`.
