# Quickstart / Validierung: Spec 013

## Automatisch (CI)

- Push auf `feature/0.4` → GitHub Actions (`.github/workflows/ci.yml`): `lua5.4 tests/headless_tests.lua` endet mit „ALLE TESTS BESTANDEN“; `php backend/tests/run_tests.php` grün.
- Relevante Abschnitte: „Spec 013: …“ in `tests/headless_tests.lua`, „Spec 013: Sheet-Reihenfolge“ in `backend/tests/run_tests.php`.

## Lokal beim Nutzer (Gate 2)

```sh
pdc Source "Hans Dither.pdx"   # buildNumber wurde bereits um 1 erhöht
```

## Gerätetest-Checkliste

Vorbereitung: ein Bild mit mindestens ~40 verschiedenen Tiles, 2+ Frames und einer belegten oberen Ebene (z. B. ein Import aus dem Backend, dann ein paar Stellen auf Ebene 2 bemalen).

1. [ ] Tile View → B halten + Kurbel rückwärts → Frame-Verwaltung. B loslassen, wieder B halten + Kurbel rückwärts → **Tilemap-Ansicht** öffnet sich (nicht schon beim Nachlauf der ersten Geste).
2. [ ] Kopfzeile nennt die Tile-Anzahl; Tile 1 weiß, Tile 2 schwarz; jede Zelle trägt ihre Nummer, gut lesbar.
3. [ ] D-Pad und Kurbel bewegen den Cursor; das Raster scrollt bis zum letzten Tile.
4. [ ] A auf Tile 1 oder 2 → Hinweis „Tile 1 + 2 are fixed“, keine Markierung.
5. [ ] A auf ein Tile (z. B. Nummer 10) → doppelter Rahmen. Links → steht auf 9, das bisherige 9 auf 10. Runter → 8 Positionen weiter. Kurbel 30° → eine Position. Nicht vor Position 3 schiebbar.
6. [ ] A → Markierung weg. B + Kurbel vorwärts → Frame-Verwaltung, nochmal → Tile View: **das Bild sieht in allen Frames und Ebenen unverändert aus.**
7. [ ] Pipette (B kurz) auf eine Zelle mit dem verschobenen Tile → „Tile N picked“ mit der neuen Nummer; Kurbel-Picker zeigt dieselbe Nummer.
8. [ ] Pause-Taste → links bis zu 30 Tiles mit Nummer darunter, „Tiles: N“ und „Frames: M“; Nummern stimmen mit der Tilemap-Ansicht überein. Pause auch in Frame-Verwaltung und Tilemap-Ansicht prüfen.
9. [ ] Schütteln in der Tile View → „Undo Tile-Umordnung?“ → A → Tilemap-Ansicht zeigt wieder die alte Reihenfolge, Bild unverändert.
10. [ ] Erneut umordnen, „save + exit“, Bild neu öffnen → Tilemap-Ansicht zeigt dieselbe Reihenfolge und Nummern.
11. [ ] Ein Tile, das nur einmal im Bild vorkommt, im Zoom/Pixel View ändern → zurück → Tilemap-Ansicht: **gleiche Nummer**, neuer Inhalt; die Nummern dahinter unverändert. Ein Tile, das mehrfach vorkommt, an einer Stelle ändern → neues Tile am Ende, das alte bleibt.
12. [ ] Einmal drehen (Pixel View, volle Kurbelumdrehung) an einem Einzel-Tile, committen, schütteln → Undo Rotation → Nummer bleibt.
13. [ ] In der Tilemap-Ansicht das Systemmenü öffnen → keine „delete frame“/„duplicate frame“-Einträge.
14. [ ] In der Tilemap-Ansicht die App über das Menü beenden (Home) und neu öffnen → Umordnung ist gespeichert.
15. [ ] Umgeordnetes Bild hochladen (Kurbel vorwärts im Auswahlscreen) → auf hans-dither.de sieht das Bild gleich aus; auf einem zweiten Gerät/nach Löschen herunterladen → gleiche Reihenfolge.
16. [ ] Flüssigkeit: Verschieben bei einem 12-Frame-Bild ohne spürbare Verzögerung.
