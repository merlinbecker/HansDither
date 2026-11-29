/**
 * Hans Dither Backend - Dithering-Kern (Spec 012, research.md R5)
 *
 * Wandelt ein RGBA-Bild (400×240, aus dem Cropper-Canvas) in ein 1-Bit-Bild
 * für die Live-Vorschau der Import-Seite. Verbindlich zerlegt und gespeichert
 * wird serverseitig (includes/image_import.php); dieses Skript entscheidet
 * nur, WIE das Bild aussieht (WYSIWYG: das Ergebnis wird als PNG gesendet).
 *
 * Läuft ohne Abhängigkeiten im Browser (window.HansDither) und unter node
 * (module.exports) — getestet in backend/tests/dither_test.js.
 */
(function (root) {
    'use strict';

    var TILE = 16;

    var BAYER4 = [
        0, 8, 2, 10,
        12, 4, 14, 6,
        3, 11, 1, 9,
        15, 7, 13, 5
    ];

    function buildBayer8() {
        // Rekursiv aus Bayer 2×2: M(2n) = [4M, 4M+2; 4M+3, 4M+1]
        var m = [0, 2, 3, 1];
        var n = 2;
        while (n < 8) {
            var size = n * 2;
            var next = new Array(size * size);
            for (var y = 0; y < size; y++) {
                for (var x = 0; x < size; x++) {
                    var base = 4 * m[(y % n) * n + (x % n)];
                    var quadrant = (y < n ? 0 : 2) + (x < n ? 0 : 1);
                    next[y * size + x] = base + [0, 2, 3, 1][quadrant];
                }
            }
            m = next;
            n = size;
        }
        return m;
    }
    var BAYER8 = buildBayer8();

    /**
     * RGBA → Graustufen (Rec. 601) mit Helligkeit/Kontrast (-100..100).
     * @returns {Float32Array} Werte 0..255
     */
    function toGray(rgba, width, height, brightness, contrast, invert) {
        var n = width * height;
        var out = new Float32Array(n);
        var c = Math.max(-100, Math.min(100, contrast || 0)) * 1.28;
        var factor = (259 * (c + 255)) / (255 * (259 - c));
        var b = Math.max(-100, Math.min(100, brightness || 0)) * 1.28;
        for (var i = 0; i < n; i++) {
            var a = rgba[i * 4 + 3] / 255;
            // Transparenz auf Weiß legen (wie der Server)
            var r = rgba[i * 4] * a + 255 * (1 - a);
            var g = rgba[i * 4 + 1] * a + 255 * (1 - a);
            var bl = rgba[i * 4 + 2] * a + 255 * (1 - a);
            var v = 0.299 * r + 0.587 * g + 0.114 * bl;
            v = factor * (v - 128) + 128 + b;
            if (invert) { v = 255 - v; }
            out[i] = v < 0 ? 0 : (v > 255 ? 255 : v);
        }
        return out;
    }

    function diffuse(gray, width, height, kernel, divisor) {
        var buf = Float32Array.from(gray);
        var bits = new Uint8Array(width * height);
        for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
                var i = y * width + x;
                var old = buf[i];
                var white = old >= 128;
                bits[i] = white ? 1 : 0;
                var err = (old - (white ? 255 : 0)) / divisor;
                for (var k = 0; k < kernel.length; k++) {
                    var nx = x + kernel[k][0];
                    var ny = y + kernel[k][1];
                    if (nx >= 0 && nx < width && ny < height) {
                        buf[ny * width + nx] += err * kernel[k][2];
                    }
                }
            }
        }
        return bits;
    }

    function ordered(gray, width, height, matrix, size) {
        var bits = new Uint8Array(width * height);
        var cells = size * size;
        for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
                var t = (matrix[(y % size) * size + (x % size)] + 0.5) / cells * 255;
                bits[y * width + x] = gray[y * width + x] >= t ? 1 : 0;
            }
        }
        return bits;
    }

    /**
     * @param {Float32Array} gray 0..255
     * @param {string} method floyd-steinberg | atkinson | bayer4 | bayer8 | threshold
     * @returns {Uint8Array} 1 = weiß, 0 = schwarz
     */
    function dither(gray, width, height, method) {
        switch (method) {
            case 'floyd-steinberg':
                return diffuse(gray, width, height, [[1, 0, 7], [-1, 1, 3], [0, 1, 5], [1, 1, 1]], 16);
            case 'atkinson':
                return diffuse(gray, width, height,
                    [[1, 0, 1], [2, 0, 1], [-1, 1, 1], [0, 1, 1], [1, 1, 1], [0, 2, 1]], 8);
            case 'bayer4':
                return ordered(gray, width, height, BAYER4, 4);
            case 'bayer8':
                return ordered(gray, width, height, BAYER8, 8);
            case 'threshold':
                var bits = new Uint8Array(width * height);
                for (var i = 0; i < bits.length; i++) { bits[i] = gray[i] >= 128 ? 1 : 0; }
                return bits;
            default:
                throw new Error('Unbekanntes Dithering-Verfahren: ' + method);
        }
    }

    /**
     * Anzahl eindeutiger 16×16-Tiles inkl. der immer vorhandenen Basistiles
     * Weiß/Schwarz — entspricht tileCount des Servers (TileSlicer).
     */
    function countUniqueTiles(bits, width, height) {
        var seen = {};
        var white = new Array(TILE * TILE + 1).join('1');
        var black = new Array(TILE * TILE + 1).join('0');
        seen[white] = true;
        seen[black] = true;
        var count = 2;
        for (var ty = 0; ty + TILE <= height; ty += TILE) {
            for (var tx = 0; tx + TILE <= width; tx += TILE) {
                var key = '';
                for (var y = 0; y < TILE; y++) {
                    var row = (ty + y) * width + tx;
                    for (var x = 0; x < TILE; x++) { key += bits[row + x]; }
                }
                if (!seen[key]) { seen[key] = true; count++; }
            }
        }
        return count;
    }

    /** Schreibt 1-Bit-Werte als Schwarz/Weiß in ein RGBA-Array. */
    function bitsToRgba(bits, rgba) {
        for (var i = 0; i < bits.length; i++) {
            var v = bits[i] ? 255 : 0;
            rgba[i * 4] = v;
            rgba[i * 4 + 1] = v;
            rgba[i * 4 + 2] = v;
            rgba[i * 4 + 3] = 255;
        }
        return rgba;
    }

    /* ---- Spec 020: Ausschnitt größer als das Bild, Füllfläche ---- */

    /** Nur 'white' | 'black'; alles andere gilt als Weiß (Standard). */
    function normalizeFill(value) {
        return value === 'black' ? 'black' : 'white';
    }

    /** Füllfarbe → Bit im Ergebnis (1 = weiß, 0 = schwarz). */
    function fillBit(fill) {
        return normalizeFill(fill) === 'black' ? 0 : 1;
    }

    /**
     * Zentrierter Ausschnitt (Bildpixel) mit Seitenverhältnis aspect:
     * 'contain' = ganzes Bild im Rahmen (Ausschnitt ≥ Bild, x/y ≤ 0),
     * 'cover'   = Rahmen voll (Ausschnitt ≤ Bild).
     */
    function fitCrop(nw, nh, aspect, mode) {
        var wide = nw / nh > aspect;
        var width;
        var height;
        if ((mode === 'contain') === wide) {
            width = nw;
            height = nw / aspect;
        } else {
            height = nh;
            width = nh * aspect;
        }
        return { x: (nw - width) / 2, y: (nh - height) / 2, width: width, height: height };
    }

    function clampInt(v, max) {
        return v < 0 ? 0 : (v > max ? max : v);
    }

    /**
     * Lage des Bildes (nw×nh) im Ergebnis (W×H) für einen Ausschnitt in
     * Bildpixeln; x/y dürfen negativ, width/height größer als das Bild sein.
     * dx/dy/dw/dh: Ziel-Rechteck für drawImage (Gleitkomma).
     * [x0,x1)×[y0,y1): Pixel, deren Mitte im Bild liegt; der Rest ist Füllfläche.
     */
    function placement(crop, nw, nh, W, H) {
        var sx = W / crop.width;
        var sy = H / crop.height;
        var dx = -crop.x * sx;
        var dy = -crop.y * sy;
        var dw = nw * sx;
        var dh = nh * sy;
        var x0 = clampInt(Math.ceil(dx - 0.5), W);
        var x1 = clampInt(Math.ceil(dx + dw - 0.5), W);
        var y0 = clampInt(Math.ceil(dy - 0.5), H);
        var y1 = clampInt(Math.ceil(dy + dh - 0.5), H);
        if (x1 < x0) { x1 = x0; }
        if (y1 < y0) { y1 = y0; }
        return { dx: dx, dy: dy, dw: dw, dh: dh, x0: x0, x1: x1, y0: y0, y1: y1 };
    }

    /**
     * Setzt nach dem Dithern alle Pixel außerhalb des Bildbereichs hart auf
     * das Füllbit — unabhängig von Verfahren, Helligkeit, Kontrast, Invertieren.
     */
    function applyFill(bits, width, height, place, bit) {
        for (var y = 0; y < height; y++) {
            var inRow = y >= place.y0 && y < place.y1;
            for (var x = 0; x < width; x++) {
                if (!inRow || x < place.x0 || x >= place.x1) {
                    bits[y * width + x] = bit;
                }
            }
        }
        return bits;
    }

    var api = {
        METHODS: ['floyd-steinberg', 'atkinson', 'bayer4', 'bayer8', 'threshold'],
        FILLS: ['white', 'black'],
        BAYER8: BAYER8,
        toGray: toGray,
        dither: dither,
        countUniqueTiles: countUniqueTiles,
        bitsToRgba: bitsToRgba,
        normalizeFill: normalizeFill,
        fillBit: fillBit,
        fitCrop: fitCrop,
        placement: placement,
        applyFill: applyFill
    };

    if (typeof module !== 'undefined' && module.exports) {
        module.exports = api;
    } else {
        root.HansDither = api;
    }
}(typeof window !== 'undefined' ? window : this));
