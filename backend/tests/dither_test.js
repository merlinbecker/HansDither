/**
 * Hans Dither Backend - Tests fuer den Dithering-Kern (Spec 012)
 * Ausfuehren: node backend/tests/dither_test.js  (Exit-Code 1 bei Fehlschlag)
 */
'use strict';

const D = require('../assets/js/dither.js');

let failures = 0;
function check(cond, msg) {
    console.log((cond ? '  OK   ' : '  FAIL ') + msg);
    if (!cond) { failures++; }
}

const W = 400;
const H = 240;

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

console.log('== Bayer-8x8-Matrix ==');
const sorted = D.BAYER8.slice().sort((a, b) => a - b);
check(sorted.every((v, i) => v === i), 'Bayer 8x8 ist eine Permutation von 0..63');

console.log('== Graustufen, Helligkeit, Kontrast, Invertieren ==');
check(D.toGray(solidRgba(200), W, H, 0, 0, false)[0] === 200, 'Grau 200 bleibt 200');
check(D.toGray(solidRgba(200), W, H, 0, 0, true)[0] === 55, 'invertiert: 255 - 200');
check(D.toGray(solidRgba(100), W, H, 50, 0, false)[0] > 100, 'Helligkeit erhoeht den Wert');
check(D.toGray(solidRgba(150), W, H, 0, 50, false)[0] > 150, 'Kontrast spreizt um 128');
const transparent = new Uint8ClampedArray(W * H * 4); // alles 0, alpha 0
check(D.toGray(transparent, W, H, 0, 0, false)[0] === 255, 'transparent -> weiss (wie Server)');

console.log('== Verfahren erhalten die mittlere Helligkeit ==');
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

console.log('== Eindeutige Tiles (wie TileSlicer auf dem Server) ==');
const allWhite = new Uint8Array(W * H).fill(1);
check(D.countUniqueTiles(allWhite, W, H) === 2, 'weisses Bild: 2 Tiles (Basistiles)');
const bayer = D.dither(D.toGray(solidRgba(128), W, H, 0, 0, false), W, H, 'bayer8');
check(D.countUniqueTiles(bayer, W, H) === 3, 'Bayer-Flaeche: alle Zellen gleich -> 3 Tiles');
const fs = D.dither(D.toGray(solidRgba(100), W, H, 0, 0, false), W, H, 'floyd-steinberg');
check(D.countUniqueTiles(fs, W, H) > 3, 'Floyd-Steinberg erzeugt mehr Tile-Vielfalt als Bayer');

console.log('== bitsToRgba ==');
const rgba = D.bitsToRgba(new Uint8Array([1, 0]), new Uint8ClampedArray(8));
check(rgba[0] === 255 && rgba[4] === 0 && rgba[3] === 255 && rgba[7] === 255, '1 -> weiss, 0 -> schwarz, deckend');

console.log('');
if (failures) {
    console.log(failures + ' TEST(S) FEHLGESCHLAGEN');
    process.exit(1);
}
console.log('ALLE DITHER-TESTS BESTANDEN');
