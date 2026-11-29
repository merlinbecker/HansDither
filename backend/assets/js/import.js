/**
 * Hans Dither Backend - Import-Seite (Spec 012, contracts/import-api.md I-01)
 *
 * Foto wählen → Cropper.js (5:3, verschieben/zoomen) → 400×240-Canvas →
 * HansDither (dither.js) → Live-Vorschau → PNG per fetch an POST /import.
 */
(function () {
    'use strict';

    var W = 400;
    var H = 240;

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

    var ctx = preview.getContext('2d');
    var cropper = null;
    var pending = false;

    function showError(text) {
        errorBox.textContent = text;
        errorBox.hidden = !text;
    }

    function sanitize(name) {
        var s = name.toLowerCase().replace(/[^a-z0-9-]/g, '-').replace(/-+/g, '-').replace(/^-|-$/g, '');
        return s.slice(0, 48).replace(/-$/, '');
    }

    function render() {
        pending = false;
        if (!cropper) { return; }
        var canvas = cropper.getCroppedCanvas({
            width: W,
            height: H,
            fillColor: '#fff',
            imageSmoothingEnabled: true,
            imageSmoothingQuality: 'high'
        });
        if (!canvas) { return; }
        var src = canvas.getContext('2d').getImageData(0, 0, W, H);
        var gray = HansDither.toGray(src.data, W, H,
            Number(brightness.value), Number(contrast.value), invert.checked);
        var bits = HansDither.dither(gray, W, H, method.value);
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
                    aspectRatio: 5 / 3,
                    viewMode: 1,
                    dragMode: 'move',
                    autoCropArea: 1,
                    checkOrientation: false, // Browser wenden EXIF selbst an (research.md R6)
                    responsive: true,
                    ready: scheduleRender,
                    crop: scheduleRender
                });
            };
            source.src = reader.result; // data:-URL (CSP img-src 'self' data:)
        };
        reader.readAsDataURL(file);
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
