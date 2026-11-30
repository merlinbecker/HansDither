a pixelart editor made in playdate's pulp

# Hans Dither

![Hans Dither Title](support/screenshots/title.gif)

## Hans-Dither: A Minimalist Pixel Editor for Playdate

Hans-Dither is a pixel editor designed to do just enough, and that’s the point.

**How to use:**
- Press **A** to place a pixel.
- Press **B** to remove it.
- Use the **crank** to select patterns.
- Rotate the Playdate 90 degrees to return to the menu.

That’s all you need to start pixeling. When you’re done, save your work with a screenshot.

This is Hans-Dither.

My first project using Pulp, Panic’s low-code editor for Playdate, was more than just fun. It’s something I’ll keep growing, one pixel at a time.

---

## Current version (0.4, Lua SDK)

Hans Dither has been rewritten with the Playdate Lua SDK (native PDI tilemaps,
16×16 tiles, layers, animation frames). Controls: see [STEUERUNG.md](STEUERUNG.md)
(German). Architecture: [docs/arc42/](docs/arc42/), diagrams as PlantUML (C4)
inside the Markdown, rendered and checked locally by the **Docs** workflow
(`Tools/plantuml/`, no Mermaid).

**Cloud sync with the crank** (selection screen): crank **forward** two turns
to upload the selected image to [hans-dither.de](https://www.hans-dither.de),
crank **backward** two turns to download images from there. On the website you
can also **import your own photo**: pick a 5:3 crop, choose a dithering method
(Floyd–Steinberg, Atkinson, Bayer, threshold) with live preview, save — then
download it on the Playdate and refine it.

Sync runs **in the background**: you can keep browsing or drawing while an
image uploads or downloads; a small line shows the progress, results appear as
a short hint. Once linked, the selection screen shows your **device ID**
(bottom right), checks the server on start and after every sync, lists
**server-only projects greyed out with a download arrow** (press A to fetch
them) and marks local images as *not uploaded*, *changed* or *newer on
server*. System menu → **sync code** shows the QR code, ID and PIN any time.

Sync is **faster** since build 46: the device keeps its server session in
memory (up to 25 minutes) instead of logging in before every transfer, sends
all requests of one transfer over a single keep-alive connection and switches
Wi-Fi on as soon as you enter the selection screen. Every request and every
transfer writes one `SYNC-HTTP` / `SYNC-TIMING` line to the console (no PIN,
token or full device ID), so timings can be shared.

Since build 47 server-only projects show up again even when the server answers
with chunked transfer encoding, no request can hang longer than 20 seconds, and
a failed background check shows a short hint (offline stays quiet). A **debug
view** with the sync state and the last 20 `SYNC-` lines opens with **A** on
the *sync code* screen (system menu); it never shows the PIN, token or full ID.

**Tilemap view** (editor → frame view → tilemap: hold B and crank backward
each time): all tiles of an image as a numbered grid. Mark a tile with **A**
and move it with the D-pad or crank; every frame and layer is renumbered so
the picture stays the same, and the order survives saving. The pause screen,
the tile picker and the pipette show the same tile numbers.

Third-party: [Cropper.js](https://github.com/fengyuanchen/cropperjs) 1.6.2 (MIT)
in `backend/assets/vendor/cropperjs-1.6.2/` (unchanged npm `dist/` files;
source, integrity and sha256 in `SOURCE.txt`, license in `LICENSE`).

## Build aus der CI laden

No local Playdate SDK needed: every push and every pull request builds the game
on GitHub Actions (workflow **Playdate build**, `.github/workflows/pdx-build.yml`).

1. Open the run under **Actions** (or **Checks** in a pull request) and download
   the artifact `HansDither-<commit>.pdx.zip` (GitHub login required, kept 30 days).
   CLI: `gh run download <run-id> -R merlinbecker/HansDither`
2. Upload the ZIP as-is at <https://play.date/account/sideload/>, then refresh
   the Game Library on the Playdate.
   Via USB instead: unzip, put the device into Data Disk mode and copy
   `Hans Dither.pdx` into `Games/`.
3. Version tags `v*` attach the same ZIP to the GitHub release of that tag.

The SDK is downloaded from Panic for each run and is never cached or published
(SDK license, see [ADR-061](docs/arc42/adr/ADR-061-pdx-Build-in-der-CI.md)).

## Download & More Info

[Hans Dither on itch.io](https://merlinbecker.itch.io/hans-dither)

## Devlog

For more about the background and motivation behind Hans-Dither, read the devlog entry: [No More Excuses: How the Playdate Led Me to Pixel Art and Pulp](support/devlogs/01-noMoreExcuses.md)


<div align="center">
	<img src="support/screenshots/Screen1.gif" alt="Screenshot 1" width="320"/>
	<img src="support/screenshots/Screen2.gif" alt="Screenshot 2" width="320"/>
	<img src="support/screenshots/Screen3.gif" alt="Screenshot 3" width="320"/>
	<img src="support/screenshots/Screen4.gif" alt="Screenshot 4" width="320"/>
	<img src="support/screenshots/Screen5.gif" alt="Screenshot 5" width="320"/>
</div>
