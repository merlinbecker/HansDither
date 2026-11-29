/**
 * Hans Dither Backend - Tests fuer den Dithering-Kern (Spec 012)
 * Ausfuehren: node backend/tests/dither_test.js  (Exit-Code 1 bei Fehlschlag)
 */
'use strict';

const D = require('../assets/js/dither.js');

// --parity: nur JSON auf stdout (fuer backend/tests/run_tests.php, Spec 020)
const PARITY = process.argv.includes('--parity');
const log = PARITY ? () => {} : console.log;

let failures = 0;
function check(cond, msg) {
    log((cond ? '  OK   ' : '  FAIL ') + msg);
    if (!cond) { failures++; }
}

const W = 400;
const H = 240;

/* ---- Spec 020: Hilfen fuer Ausschnitt ausserhalb des Bildes ---- */

// Simuliert das Zeichnen im Browser (fillRect + drawImage) ohne Canvas:
// Fuellfarbe ueberall, im Bildbereich ein Verlauf mit Muster.
function composeRgba(place, fill, invert) {
    // Wie import.js: bei "invertieren" wird die Gegenfarbe vorgelegt
    const fv = (D.fillBit(fill) === 1) !== Boolean(invert) ? 255 : 0;
    const a = new Uint8ClampedArray(W * H * 4);
    for (let y = 0; y < H; y++) {
        for (let x = 0; x < W; x++) {
            const inside = y >= place.y0 && y < place.y1 && x >= place.x0 && x < place.x1;
            const v = inside ? ((x * 3 + y * 5) % 256 + ((x >> 4) & 1) * 40) % 256 : fv;
            const i = (y * W + x) * 4;
            a[i] = a[i + 1] = a[i + 2] = v;
            a[i + 3] = 255;
        }
    }
    return a;
}

function previewBits(c) {
    const place = D.placement(c.crop, c.nw, c.nh, W, H);
    const gray = D.toGray(composeRgba(place, c.fill, c.invert), W, H, c.brightness, c.contrast, c.invert);
    const bits = D.applyFill(D.dither(gray, W, H, c.method), W, H, place, D.fillBit(c.fill));
    return { place, bits };
}

const PARITY_CASES = [];
for (const fill of ['white', 'black']) {
    // Hochformat 600x1000 eingepasst: Rand links/rechts (x negativ, Breite > Bild)
    PARITY_CASES.push({ name: 'hochformat-einpassen-' + fill, fill, method: 'atkinson', nw: 600, nh: 1000,
        crop: D.fitCrop(600, 1000, 5 / 3, 'contain'), brightness: 0, contrast: 0, invert: false });
    // Panorama 3000x1000 eingepasst, Floyd-Steinberg, Helligkeit/Kontrast verstellt
    PARITY_CASES.push({ name: 'panorama-einpassen-' + fill, fill, method: 'floyd-steinberg', nw: 3000, nh: 1000,
        crop: D.fitCrop(3000, 1000, 5 / 3, 'contain'), brightness: -60, contrast: -50, invert: false });
    // Herausgezoomt und verschoben (Bild halb so gross, links oben), Bayer, invertiert
    PARITY_CASES.push({ name: 'verschoben-' + fill, fill, method: 'bayer8', nw: 800, nh: 600,
        crop: { x: -900, y: -150, width: 2000, height: 1200 }, brightness: 40, contrast: 30, invert: true });
}


function solidRgba(v) {
    const a = new Uint8ClampedArray(W * H * 4);
    for (let i = 0; i < W * H; i++) { a[i * 4] = a[i * 4 + 1] = a[i * 4 + 2] = v; a[i * 4 + 3] = 255; }
    return a;
}

function mean(bits) {
    let s = 0;
    for (const b of bits) { s += b; }
    return s / bits.length;
}

log('== Bayer-8x8-Matrix ==');
const sorted = D.BAYER8.slice().sort((a, b) => a - b);
check(sorted.every((v, i) => v === i), 'Bayer 8x8 ist eine Permutation von 0..63');

log('== Graustufen, Helligkeit, Kontrast, Invertieren ==');
check(D.toGray(solidRgba(200), W, H, 0, 0, false)[0] === 200, 'Grau 200 bleibt 200');
check(D.toGray(solidRgba(200), W, H, 0, 0, true)[0] === 55, 'invertiert: 255 - 200');
check(D.toGray(solidRgba(100), W, H, 50, 0, false)[0] > 100, 'Helligkeit erhoeht den Wert');
check(D.toGray(solidRgba(150), W, H, 0, 50, false)[0] > 150, 'Kontrast spreizt um 128');
const transparent = new Uint8ClampedArray(W * H * 4); // alles 0, alpha 0
check(D.toGray(transparent, W, H, 0, 0, false)[0] === 255, 'transparent -> weiss (wie Server)');

log('== Verfahren erhalten die mittlere Helligkeit ==');
for (const method of D.METHODS) {
    const white = D.dither(D.toGray(solidRgba(255), W, H, 0, 0, false), W, H, method);
    const black = D.dither(D.toGray(solidRgba(0), W, H, 0, 0, false), W, H, method);
    check(mean(white) === 1 && mean(black) === 0, method + ': weiss bleibt weiss, schwarz bleibt schwarz');
    check(white.length === W * H && white.every(b => b === 0 || b === 1), method + ': nur 0/1, 400x240 Werte');
    if (method !== 'threshold') {
        const m = mean(D.dither(D.toGray(solidRgba(64), W, H, 0, 0, false), W, H, method));
        // Atkinson verteilt bewusst nur 6/8 des Fehlers -> dunklere Mitteltoene
        const tol = method === 'atkinson' ? 0.1 : 0.05;
        check(Math.abs(m - 64 / 255) < tol, method + ': 25 % Grau -> ca. 25 % weisse Pixel (' + m.toFixed(3) + ')');
    }
}
check(mean(D.dither(D.toGray(solidRgba(127), W, H, 0, 0, false), W, H, 'threshold')) === 0, 'Schwelle: 127 -> schwarz');
check(mean(D.dither(D.toGray(solidRgba(128), W, H, 0, 0, false), W, H, 'threshold')) === 1, 'Schwelle: 128 -> weiss (wie Server)');
let threw = false;
try { D.dither(new Float32Array(4), 2, 2, 'nope'); } catch (e) { threw = true; }
check(threw, 'unbekanntes Verfahren wirft');

log('== Eindeutige Tiles (wie TileSlicer auf dem Server) ==');
const allWhite = new Uint8Array(W * H).fill(1);
check(D.countUniqueTiles(allWhite, W, H) === 2, 'weisses Bild: 2 Tiles (Basistiles)');
const bayer = D.dither(D.toGray(solidRgba(128), W, H, 0, 0, false), W, H, 'bayer8');
check(D.countUniqueTiles(bayer, W, H) === 3, 'Bayer-Flaeche: alle Zellen gleich -> 3 Tiles');
const fs = D.dither(D.toGray(solidRgba(100), W, H, 0, 0, false), W, H, 'floyd-steinberg');
check(D.countUniqueTiles(fs, W, H) > 3, 'Floyd-Steinberg erzeugt mehr Tile-Vielfalt als Bayer');

log('== bitsToRgba ==');
const rgba = D.bitsToRgba(new Uint8Array([1, 0]), new Uint8ClampedArray(8));
check(rgba[0] === 255 && rgba[4] === 0 && rgba[3] === 255 && rgba[7] === 255, '1 -> weiss, 0 -> schwarz, deckend');

log('== Spec 020: Fuellfarbe ==');
check(D.normalizeFill('black') === 'black' && D.normalizeFill('white') === 'white', 'white/black bleiben');
check(['', 'red', null, undefined, '#000', 'BLACK'].every(v => D.normalizeFill(v) === 'white'), 'ungueltig -> white');
check(D.fillBit('white') === 1 && D.fillBit('black') === 0 && D.fillBit('x') === 1, 'Fuellbit: weiss 1, schwarz 0');

log('== Spec 020: fitCrop (contain/cover) ==');
const near = (a, b) => Math.abs(a - b) < 1e-9;
let fc = D.fitCrop(600, 1000, 5 / 3, 'contain');
check(near(fc.height, 1000) && near(fc.width, 1000 * 5 / 3) && near(fc.x, -(1000 * 5 / 3 - 600) / 2) && near(fc.y, 0),
    'Hochformat contain: ganze Hoehe, x negativ, Breite > Bild');
fc = D.fitCrop(600, 1000, 5 / 3, 'cover');
check(near(fc.width, 600) && near(fc.height, 360) && near(fc.x, 0) && near(fc.y, 320), 'Hochformat cover: ganze Breite, mittig');
fc = D.fitCrop(3000, 1000, 5 / 3, 'contain');
check(near(fc.width, 3000) && near(fc.height, 1800) && near(fc.y, -400), 'Panorama contain: Rand oben/unten');
fc = D.fitCrop(3000, 1000, 5 / 3, 'cover');
check(near(fc.height, 1000) && near(fc.width, 1000 * 5 / 3) && fc.x > 0, 'Panorama cover: ganze Hoehe');
const e1 = D.fitCrop(500, 300, 5 / 3, 'contain');
const e2 = D.fitCrop(500, 300, 5 / 3, 'cover');
check(near(e1.width, 500) && near(e1.height, 300) && near(e2.width, 500) && near(e1.x, 0) && near(e2.y, 0), 'exakt 5:3: contain = cover');

log('== Spec 020: placement (Ausschnitt ausserhalb des Bildes) ==');
let pl = D.placement(D.fitCrop(600, 1000, 5 / 3, 'contain'), 600, 1000, W, H);
check(near(pl.dy, 0) && near(pl.dh, 240) && near(pl.dw, 144) && near(pl.dx, 128), 'Hochformat eingepasst: 144x240 mittig');
check(pl.x0 === 128 && pl.x1 === 272 && pl.y0 === 0 && pl.y1 === 240, 'Bildbereich x 128..272, ganze Hoehe');
pl = D.placement({ x: 0, y: 0, width: 500, height: 300 }, 500, 300, W, H);
check(pl.x0 === 0 && pl.x1 === W && pl.y0 === 0 && pl.y1 === H, 'Ausschnitt = Bild: keine Fuellflaeche');
pl = D.placement({ x: -10.3, y: 0, width: 100, height: 60 }, 50, 60, W, H);
// dx = 41.2 -> erstes Pixel mit Mitte im Bild 41 (41.5 >= 41.2); Ende 41.2+200 = 241.2 -> 241
check(pl.x0 === 41 && pl.x1 === 241, 'Pixelmitte entscheidet (Teilpixel an der Kante = Fuellflaeche bzw. Bild)');
pl = D.placement({ x: 5000, y: 0, width: 500, height: 300 }, 500, 300, W, H);
check(pl.x1 - pl.x0 === 0, 'Bild ganz herausgeschoben (nach links aus dem Rahmen): leerer Bildbereich');
pl = D.placement({ x: -2000, y: -2000, width: 500, height: 300 }, 500, 300, W, H);
check(pl.x0 === W && pl.x1 === W && pl.y0 === H && pl.y1 === H, 'Bild ganz herausgeschoben (nach rechts unten): leerer Bildbereich');
const allFill = D.applyFill(new Uint8Array(W * H), W, H, pl, 1);
check(mean(allFill) === 1, 'ganz ausserhalb: Vorschau komplett Fuellfarbe');

log('== Spec 020: Fuellflaeche bleibt rein (alle Verfahren, Regler, invertieren) ==');
const settings = [[0, 0, false], [-60, -50, false], [60, 50, false], [100, -100, true], [-100, 100, true]];
for (const method of D.METHODS) {
    for (const fill of D.FILLS) {
        let pure = true;
        let imageOk = true;
        for (const [b, k, inv] of settings) {
            const c = { fill, method, nw: 600, nh: 1000, crop: D.fitCrop(600, 1000, 5 / 3, 'contain'), brightness: b, contrast: k, invert: inv };
            const r = previewBits(c);
            const want = D.fillBit(fill);
            for (let y = 0; y < H; y++) {
                for (let x = 0; x < W; x++) {
                    const inside = x >= r.place.x0 && x < r.place.x1;
                    if (!inside && r.bits[y * W + x] !== want) { pure = false; }
                }
            }
            if (r.bits.length !== W * H) { imageOk = false; }
        }
        check(pure && imageOk, method + ' / ' + fill + ': Seitenflaechen rein, bei allen Reglerstellungen');
    }
}
// Ohne Maske waere die Flaeche bei verstellter Helligkeit gemustert (Grund fuer applyFill)
const plC = D.placement(D.fitCrop(600, 1000, 5 / 3, 'contain'), 600, 1000, W, H);
const raw = D.dither(D.toGray(composeRgba(plC, 'white', false), W, H, -60, 0, false), W, H, 'bayer8');
let rawMargin = 0;
for (let y = 0; y < H; y++) { for (let x = 0; x < 128; x++) { rawMargin += raw[y * W + x]; } }
check(rawMargin < H * 128, 'Gegenprobe: ohne applyFill wird Weiss bei Helligkeit -60 gemustert');
// Seitenflaechen ergeben nur Basistiles: Hochformat eingepasst, Rand 128 px = 8 Tiles je Seite
const side = previewBits(PARITY_CASES[0]);
let sideTiles = true;
for (let y = 0; y < H; y++) {
    for (let x = 0; x < 128; x++) {
        if (side.bits[y * W + x] !== 1 || side.bits[y * W + W - 1 - x] !== 1) { sideTiles = false; }
    }
}
check(sideTiles, 'Hochformat eingepasst, weiss: je 8 Tile-Spalten links/rechts rein weiss');

log('== Spec 020: Paritaetsfaelle (Ausgabe mit --parity) ==');
check(PARITY_CASES.length === 6, '6 Faelle (3 Lagen x weiss/schwarz)');
for (const c of PARITY_CASES) {
    const a = previewBits(c);
    const b = previewBits(c);
    check(a.bits.every((v, i) => v === b.bits[i]), c.name + ': deterministisch');
}

function parityJson() {
    const cases = PARITY_CASES.map(c => {
        const r = previewBits(c);
        const rows = [];
        for (let y = 0; y < H; y++) { rows.push(Array.from(r.bits.subarray(y * W, (y + 1) * W)).join('')); }
        return { name: c.name, fill: c.fill, method: c.method,
            x0: r.place.x0, x1: r.place.x1, y0: r.place.y0, y1: r.place.y1,
            rows, tileCount: D.countUniqueTiles(r.bits, W, H) };
    });
    return JSON.stringify({ width: W, height: H, cases });
}

if (PARITY) {
    // Kein process.exit: der Puffer zur Pipe soll vollstaendig geleert werden
    process.stdout.write(parityJson());
    process.exitCode = failures ? 1 : 0;
} else {
    log('');
    if (failures) {
        log(failures + ' TEST(S) FEHLGESCHLAGEN');
        process.exitCode = 1;
    } else {
        log('ALLE DITHER-TESTS BESTANDEN');
    }
}
