/**
 * Hans Dither Backend - Import-Seite (Spec 012, contracts/import-api.md I-01)
 *
 * Foto wählen → Cropper.js (5:3, verschieben/zoomen) → 400×240-Canvas →
 * HansDither (dither.js) → Live-Vorschau → PNG per fetch an POST /import.
 *
 * Spec 020: Der 5:3-Rahmen steht fest (viewMode 0), das Bild wird dahinter
 * verschoben und gezoomt und darf kleiner als der Rahmen werden (bis zur
 * Hälfte der Einpassen-Größe). Leere Fläche = Füllfarbe Weiß/Schwarz; nach
 * dem Dithern wird sie hart gesetzt (HansDither.applyFill), damit keine
 * Ränder oder Muster entstehen. Gesendet wird wie bisher die Vorschau selbst.
 */
(function () {
    'use strict';

    var W = 400;
    var H = 240;
    var ASPECT = 5 / 3;
    var BOX = 0.9;              // Rahmen: Anteil der Arbeitsfläche
    var MIN_ZOOM_FACTOR = 0.5;  // kleinstes Bild: halbe Einpassen-Größe

    var page = document.querySelector('.import-page');
    if (!page || typeof Cropper === 'undefined' || typeof HansDither === 'undefined') {
        return;
    }

    var fileInput = document.getElementById('import-file');
    var editor = document.getElementById('import-editor');
    var source = document.getElementById('import-source');
    var preview = document.getElementById('dither-preview');
    var method = document.getElementById('dither-method');
    var brightness = document.getElementById('dither-brightness');
    var contrast = document.getElementById('dither-contrast');
    var invert = document.getElementById('dither-invert');
    var tileCount = document.getElementById('tile-count');
    var nameInput = document.getElementById('import-name');
    var saveButton = document.getElementById('import-save');
    var errorBox = document.getElementById('import-error');
    var fitButtons = page.querySelectorAll('[data-fit]');
    var fillInputs = page.querySelectorAll('input[name="import-fill"]');

    var ctx = preview.getContext('2d');
    var work = document.createElement('canvas');
    work.width = W;
    work.height = H;
    var workCtx = work.getContext('2d');
    var cropper = null;
    var pending = false;
    var clamping = false;
    var fill = 'white';

    function showError(text) {
        errorBox.textContent = text;
        errorBox.hidden = !text;
    }

    function sanitize(name) {
        var s = name.toLowerCase().replace(/[^a-z0-9-]/g, '-').replace(/-+/g, '-').replace(/^-|-$/g, '');
        return s.slice(0, 48).replace(/-$/, '');
    }

    function naturalSize() {
        var img = cropper.getImageData();
        return {
            w: img.naturalWidth || source.naturalWidth,
            h: img.naturalHeight || source.naturalHeight
        };
    }

    /** Rahmen mittig, BOX der Arbeitsfläche, 5:3 */
    function centerCropBox() {
        var c = cropper.getContainerData();
        var w = Math.min(c.width * BOX, c.height * BOX * ASPECT);
        var h = w / ASPECT;
        cropper.setCropBoxData({ left: (c.width - w) / 2, top: (c.height - h) / 2, width: w, height: h });
    }

    /** Kleinste Zoomstufe (Canvasbreite / Bildbreite) */
    function minRatio() {
        var n = naturalSize();
        var box = cropper.getCropBoxData();
        return MIN_ZOOM_FACTOR * Math.min(box.width / n.w, box.height / n.h);
    }

    /** 'contain' = ganzes Bild im Rahmen, 'cover' = Rahmen voll; jeweils mittig */
    function fit(mode) {
        if (!cropper) { return; }
        var n = naturalSize();
        var box = cropper.getCropBoxData();
        var r = mode === 'contain'
            ? Math.min(box.width / n.w, box.height / n.h)
            : Math.max(box.width / n.w, box.height / n.h);
        var w = n.w * r;
        var h = n.h * r;
        cropper.setCanvasData({ left: box.left + (box.width - w) / 2, top: box.top + (box.height - h) / 2, width: w });
        scheduleRender();
    }

    function setFill(value) {
        fill = HansDither.normalizeFill(value);
        Array.prototype.forEach.call(fillInputs, function (el) { el.checked = el.value === fill; });
        scheduleRender();
    }

    function onZoom(event) {
        if (clamping || !cropper) { return; }
        var min = minRatio();
        var d = event.detail;
        if (d.ratio < min && d.ratio < d.oldRatio) {
            event.preventDefault();
            if (d.oldRatio > min * 1.0001) {
                // Schritt über die Grenze: genau auf der Grenze landen
                clamping = true;
                cropper.zoomTo(min, null, d.originalEvent);
                clamping = false;
            }
        }
    }

    function render() {
        pending = false;
        if (!cropper) { return; }
        var n = naturalSize();
        if (!n.w || !n.h) { return; }
        var place = HansDither.placement(cropper.getData(), n.w, n.h, W, H);
        var bit = HansDither.fillBit(fill);
        // Vorgelegte Farbe vor "invertieren", damit Mischpixel an der Kante passen
        workCtx.fillStyle = ((bit === 1) !== invert.checked) ? '#fff' : '#000';
        workCtx.fillRect(0, 0, W, H);
        workCtx.imageSmoothingEnabled = true;
        workCtx.imageSmoothingQuality = 'high';
        if (place.dw > 0 && place.dh > 0) {
            workCtx.drawImage(source, place.dx, place.dy, place.dw, place.dh);
        }
        var src = workCtx.getImageData(0, 0, W, H);
        var gray = HansDither.toGray(src.data, W, H,
            Number(brightness.value), Number(contrast.value), invert.checked);
        var bits = HansDither.applyFill(HansDither.dither(gray, W, H, method.value), W, H, place, bit);
        var out = ctx.createImageData(W, H);
        HansDither.bitsToRgba(bits, out.data);
        ctx.putImageData(out, 0, 0);
        tileCount.textContent = String(HansDither.countUniqueTiles(bits, W, H));
    }

    function scheduleRender() {
        if (!pending) {
            pending = true;
            window.requestAnimationFrame(render);
        }
    }

    fileInput.addEventListener('change', function () {
        showError('');
        var file = fileInput.files && fileInput.files[0];
        if (!file) { return; }
        if (!/^image\//.test(file.type)) {
            showError('Bitte eine Bilddatei wählen.');
            return;
        }
        if (!nameInput.value) {
            nameInput.value = sanitize(file.name.replace(/\.[^.]+$/, ''));
        }
        var reader = new FileReader();
        reader.onload = function () {
            if (cropper) { cropper.destroy(); cropper = null; }
            source.onload = function () {
                editor.hidden = false;
                cropper = new Cropper(source, {
                    aspectRatio: ASPECT,
                    viewMode: 0,             // Rahmen darf größer als das Bild sein (Spec 020)
                    dragMode: 'move',
                    cropBoxMovable: false,   // Rahmen steht fest, das Bild bewegt sich
                    cropBoxResizable: false,
                    toggleDragModeOnDblclick: false,
                    autoCropArea: BOX,
                    checkOrientation: false, // Browser wenden EXIF selbst an (research.md R6)
                    responsive: true,
                    restore: true,
                    ready: function () {
                        centerCropBox();
                        fit('cover');
                    },
                    crop: scheduleRender,
                    zoom: onZoom
                });
            };
            source.src = reader.result; // data:-URL (CSP img-src 'self' data:)
        };
        reader.readAsDataURL(file);
    });

    Array.prototype.forEach.call(fitButtons, function (btn) {
        btn.addEventListener('click', function () {
            if (!cropper) { return; }
            var mode = btn.getAttribute('data-fit');
            if (mode === 'reset') {
                centerCropBox();
                setFill('white');
                fit('cover');
            } else {
                fit(mode === 'contain' ? 'contain' : 'cover');
            }
        });
    });

    Array.prototype.forEach.call(fillInputs, function (el) {
        el.addEventListener('change', function () {
            if (el.checked) { setFill(el.value); }
        });
    });

    [method, brightness, contrast, invert].forEach(function (el) {
        el.addEventListener('input', scheduleRender);
        el.addEventListener('change', scheduleRender);
    });

    saveButton.addEventListener('click', function () {
        showError('');
        var name = sanitize(nameInput.value || '');
        if (!name) {
            showError('Bitte einen Namen eingeben (a–z, 0–9, „-“).');
            return;
        }
        if (!cropper) {
            showError('Bitte zuerst ein Bild wählen.');
            return;
        }
        render();
        saveButton.disabled = true;
        preview.toBlob(function (blob) {
            var form = new FormData();
            form.append('uid', page.dataset.uid);
            form.append('token', page.dataset.token);
            form.append('name', name);
            form.append('image', blob, name + '.png');
            fetch('/import', { method: 'POST', body: form, credentials: 'same-origin' })
                .then(function (res) {
                    return res.json().catch(function () { return {}; }).then(function (body) {
                        return { ok: res.ok, status: res.status, body: body };
                    });
                })
                .then(function (r) {
                    if (r.ok) {
                        window.location.href = page.dataset.imagesUrl + '&import=ok';
                        return;
                    }
                    showError((r.body && r.body.error) || ('Speichern fehlgeschlagen (HTTP ' + r.status + ').'));
                    saveButton.disabled = false;
                })
                .catch(function () {
                    showError('Netzwerkfehler – bitte erneut versuchen.');
                    saveButton.disabled = false;
                });
        }, 'image/png');
    });
}());
