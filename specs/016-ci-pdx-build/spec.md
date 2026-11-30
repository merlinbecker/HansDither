# Feature Specification: Playdate-Build in der CI (pdx als Download)

**Feature Branch**: `016-ci-pdx-build`

**Created**: 2026-11-29

**Status**: Draft

**Input**: User description: "Die Playdate-Kompilierung (pdc) soll als GitHub Action laufen und die .pdx als ZIP-Artefakt hochladen, damit der Nutzer lokal nichts mehr bauen muss. Ein Artefakt je Push und PR, bei Tags eventuell ein Release."

## Vorprüfung Lizenz und Technik (Stand 2026-11-29)

Die Spec setzt voraus, dass das Playdate SDK in der CI überhaupt genutzt werden darf. Geprüft und belegt:

| Punkt | Befund | Quelle |
|-------|--------|--------|
| Nutzung auf einem Build-Rechner | Abschnitt 1 erlaubt „Install and use the SDK in object form for the sole purpose of developing programs … designed to function on the Playdate“. Ein flüchtiger CI-Runner, der im Auftrag des Entwicklers dessen Spiel baut, ist Installation und Nutzung zu diesem Zweck. | https://play.date/dev/sdk-license |
| Weitergabe | Abschnitt 2: „You will not … Distribute or transfer the SDK to others“; Kurzfassung: „You can’t distribute our SDK“. Abschnitt 3: Programme dürfen frei verteilt werden, „as long as the SDK is not distributed as part of the Program“. Ausnahme: „distributable elements of the SDK“ im Spiel selbst (CoreLibs im .pdx). | https://play.date/dev/sdk-license |
| Automatisierter Download | Die Lizenz verbietet ihn nicht ausdrücklich. Panic verlinkt auf der Entwicklerseite selbst die stabile URL `https://download.panic.com/playdate_sdk/Linux/PlaydateSDK-latest.tar.gz` (302 auf eine versionierte Datei, aktuell `PlaydateSDK-3.1.2.tar.gz`, ca. 34 MB). | https://play.date/dev/ |
| pdc im Linux-SDK | `bin/pdc` liegt bei (x86_64). Benötigt nur `libpng16`, `zlib`, `libstdc++` (lokal per `ldd` geprüft); `setup.sh` (sudo, Desktop-Dateien) ist für pdc nicht nötig. `PLAYDATE_SDK_PATH` muss gesetzt sein. | Tarball 3.1.2, lokal geprüft |
| Marketplace-Action | `pd-rs/get-playdate-sdk` (Tag 0.5.0 = Commit `38c4f4c035ff34e9af069933ed99d4e8e8202b6b`, letzter Push 2025-09, 31 Sterne) lädt ebenfalls von download.panic.com, cached aber standardmäßig und installiert per Default eine ARM-GCC-Toolchain. Wird nicht genutzt (siehe Annahmen). | https://github.com/pd-rs/get-playdate-sdk |
| actions/cache | Das Repo ist öffentlich. GitHub: „Anyone with read access can create a pull request on a repository and access the contents of a cache.“ Ein SDK im Cache wäre damit für Dritte abrufbar, also Weitergabe. | https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching |
| Aufs Gerät | Sideload über play.date/account akzeptiert „.pdx game file (or zipped .pdx)“. | https://help.play.date/games/sideloading/ |

Ergebnis: rechtlich und technisch sauber machbar, wenn das SDK je Lauf direkt von Panic geladen, nicht gecacht, nicht committet und nicht hochgeladen wird.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Build eines Pushs herunterladen (Priority: P1)

Der Nutzer pusht einen Stand (oder ein Agent tut es). Kurz danach liegt im Actions-Lauf ein ZIP mit dem fertigen `Hans Dither.pdx`, das er über die Sideload-Seite direkt aufs Gerät schickt, ohne lokal ein SDK zu installieren.

**Why this priority**: Kern des Auftrags; ersetzt den lokalen Build-Schritt.

**Independent Test**: Push auf einen Branch, im Lauf das Artefakt laden, ZIP auf play.date/account/sideload hochladen, Spiel startet.

**Acceptance Scenarios**:

1. **Given** ein Push auf einen beliebigen Branch, **When** der Workflow durchläuft, **Then** gibt es genau ein Artefakt, das ein ZIP mit dem Ordner `Hans Dither.pdx/` enthält.
2. **Given** ein Fehler im Lua-Code, den pdc meldet, **When** der Workflow läuft, **Then** schlägt der Lauf rot fehl und es entsteht kein Artefakt.

---

### User Story 2 - Build eines Pull Requests prüfen (Priority: P2)

Zu einem PR aus dem eigenen Repo entsteht ebenfalls ein Artefakt, damit der Stand vor dem Merge auf dem Gerät getestet werden kann.

**Why this priority**: PRs werden meist von Agenten erstellt; Gerätetest vor dem Merge.

**Independent Test**: PR öffnen, Checks ansehen, Artefakt laden.

**Acceptance Scenarios**:

1. **Given** ein PR aus einem Branch dieses Repos, **When** der Workflow läuft, **Then** entsteht ein Artefakt.
2. **Given** ein PR aus einem Fork, **When** der Workflow ausgelöst wird, **Then** wird der Build-Job übersprungen (kein SDK-Download für fremden Code).

---

### User Story 3 - Release bei Versions-Tag (Priority: P3)

Pusht der Nutzer einen Tag `v*`, hängt der Workflow das ZIP an ein GitHub Release zu diesem Tag.

**Why this priority**: Komfort; Releases sind selten.

**Independent Test**: Tag `v0.0.0-test` auf einem Test-Commit pushen (nur durch den Nutzer), Release prüfen.

**Acceptance Scenarios**:

1. **Given** ein Tag `v0.5`, **When** der Workflow läuft, **Then** existiert ein Release `v0.5` mit dem ZIP als Anhang.
2. **Given** ein Release zum Tag existiert schon, **When** der Workflow erneut läuft, **Then** wird das ZIP ersetzt statt einen Fehler zu werfen.

### Edge Cases

- download.panic.com nicht erreichbar oder Prüfsumme falsch: Lauf schlägt mit klarer Meldung fehl, kein Artefakt.
- Panic entfernt die gepinnte Version: Lauf schlägt fehl; Abhilfe ist das Anheben von Version und Prüfsumme (dokumentiert).
- Mehrere Pushs kurz hintereinander auf denselben Branch: ältere Läufe werden abgebrochen.
- Tag-Push: Release-Job hat Schreibrechte, alle anderen Jobs nur Leserechte.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Bei jedem Push (Branches und Tags `v*`) und jedem PR aus diesem Repo MUSS der Playdate-Build aus `Source/` laufen, mit demselben Aufruf wie lokal (`pdc Source "Hans Dither.pdx"`).
- **FR-002**: Das Ergebnis MUSS als ZIP mit dem Ordner `Hans Dither.pdx/` als ein Artefakt je Lauf bereitstehen; die heruntergeladene Datei MUSS direkt das sideload-fähige ZIP sein (kein ZIP im ZIP).
- **FR-003**: Der Name des Artefakts MUSS den Commit erkennen lassen (Kurz-SHA).
- **FR-004**: Das SDK MUSS je Lauf von der offiziellen Panic-Quelle geladen werden, in einer gepinnten Version, deren Prüfsumme vor der Nutzung geprüft wird.
- **FR-005**: Das SDK DARF NICHT committet, gecacht oder als Artefakt/Release-Anhang veröffentlicht werden; das Artefakt enthält nur den .pdx-Ordner.
- **FR-006**: Bei Tags `v*` MUSS das ZIP an ein GitHub Release zum Tag angehängt werden; ein bestehender Anhang wird ersetzt. Der Workflow legt selbst keine Tags an.
- **FR-007**: Der Workflow DARF außer dem automatisch bereitgestellten Token keine Secrets nutzen; Schreibrechte nur im Release-Job.
- **FR-008**: PRs aus Forks DÜRFEN den Build-Job nicht ausführen.
- **FR-009**: `Source/` bleibt unverändert; an der bestehenden CI (`ci.yml`) ändert sich nur der Kopfkommentar, der bisher „kein pdc in der CI“ behauptet.
- **FR-010**: README und STEUERUNG.md MÜSSEN einen Abschnitt „Build aus der CI laden“ erhalten; arc42 bekommt ADR-061 und nachgezogene Kapitel 7/9/11.

### Key Entities

- **Build-Artefakt**: ZIP `HansDither-<kurz-sha>.pdx.zip` mit `Hans Dither.pdx/`; Aufbewahrung begrenzt.
- **SDK-Version**: gepinnte Versionsnummer plus SHA-256, an einer Stelle im Workflow gepflegt.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Nach einem Push steht das Artefakt in unter 5 Minuten bereit.
- **SC-002**: Das geladene ZIP lässt sich ohne Umpacken über die Sideload-Seite aufs Gerät bringen.
- **SC-003**: Der Nutzer braucht für einen Gerätetest kein lokales SDK mehr.
- **SC-004**: Kein Lauf veröffentlicht SDK-Dateien (Artefakt-Inhalt enthält nur den .pdx-Ordner).

## Assumptions

- Eigener Download-Schritt statt `pd-rs/get-playdate-sdk`: weniger Fremdcode, kein Cache, keine Toolchain, Prüfsumme möglich.
- Kein `actions/cache`: der Download (ca. 34 MB je Lauf) ist eine geringe, vom Hersteller selbst angebotene Last.
- Gepinnte SDK-Version 3.1.2 (aktuell, identisch mit „latest“ am 2026-11-29); Aktualisierung durch Ändern von Version und Prüfsumme.
- Aufbewahrung der Artefakte 30 Tage; Releases bleiben dauerhaft.
- `buildNumber` wird von der CI nicht verändert (Prinzip V gilt für Code-Änderungen; Source/ bleibt unberührt).
- Die CI ersetzt das lokale pdc-Gate nicht für Agenten ohne SDK, macht es aber für jeden Push sichtbar (löst T-B5 ab).
- Architektur-Nachweise liegen in diesem Repo unter `docs/arc42/` (nicht `docs/architecture/`).

## Architektur-Governance (iSAQB)

| Checkpoint | Status | Nachweis |
|------------|--------|----------|
| Architekturziele / Qualitätsziele | Betroffen | Wartbarkeit/Testbarkeit: pdc-Gate läuft automatisch; arc42 Kap. 11 (T-B5) |
| Kontext | Betroffen | Neue externe Abhängigkeit download.panic.com in der CI; arc42 Kap. 7 |
| Schnittstellen | N/A | Keine Laufzeit-Schnittstelle der App oder des Backends ändert sich |
| Laufzeitverhalten | N/A | App unverändert |
| Verteilung | Betroffen | Neuer Workflow, Artefakt/Release als Auslieferungsweg; arc42 Kap. 7 |
| Technische Schulden / Risiken | Betroffen | T-B5 erledigt; neues Risiko: SDK-URL/Lizenz ändert sich; arc42 Kap. 11 |
| ADR | Betroffen | ADR-061 |
| Sicherheit (secure architecture) | Betroffen | Minimale Rechte, gepinnte Actions per SHA, Prüfsumme, keine Fork-Builds, keine Secrets; ADR-061 |
