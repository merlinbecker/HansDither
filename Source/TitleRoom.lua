-- TitleRoom.lua — Startscreen (Splash).
--
-- Zeigt einen festen Dither-Verlauf als Hintergrund (Spec 002 US2, Nachtrag
-- 2026-11-29: nicht mehr das zuletzt bearbeitete Bild) plus Titel-/
-- Versionszeilen und wartet auf A. Der Raum ist eine Einbahnstraße:
-- Es geht nur vorwärts zum SelectionRoom, nie zurück hierher.
import "CoreLibs/graphics"

local gfx = playdate.graphics
local SCREEN_WIDTH = 400
local SCREEN_HEIGHT = 240

TitleRoom = {}

-- Abhängigkeiten (via init() injiziert, siehe main.lua)
local switchRoomFunction
local nextRoom

-- Räume zeichnen nur bei Bedarf neu — das Display behält den letzten
-- Framebuffer, solange niemand zeichnet ("dirty flag"-Muster aller Räume).
local needsRedraw
local metadataRows

-- pdxinfo-Werte (Version, buildNumber, …) stellt das SDK als Tabelle
-- playdate.metadata bereit.
local function getMetadataRows()
    local meta = playdate.metadata or {}
    return {
        tostring(meta["description"] or "n/a"),
        "Build: " .. tostring(meta["buildNumber"] or "n/a"),
        "Version: " .. tostring(meta["version"] or "n/a")
    }
end

-- Hintergrund (Spec 002 Nachtrag 2026-11-29, FR-002 neu): ein festes
-- Dithering-Bild statt des zuletzt bearbeiteten Bildes — das wirkte als
-- Begruessung "komisch" (Nutzer-Feedback). Gezeichnet wird ein Dither-
-- Verlauf von Weiss nach Schwarz in DITHER_STEPS senkrechten Streifen, rein
-- mit SDK-Mitteln: gfx.setDitherPattern(alpha, ditherType) legt ein
-- Bayer-8x8-Muster ueber die folgenden fills (bei Zeichenfarbe Schwarz gilt:
-- alpha 0 = transparent, 1 = deckend). Kein Asset, kein ImageStore-Zugriff.
TitleRoom.DITHER_STEPS = 16

-- Alpha-Werte des Verlaufs (0 .. 1, links nach rechts), ausgelagert, damit
-- der Headless-Test die Monotonie pruefen kann.
function TitleRoom.ditherAlphas()
    local alphas = {}
    for i = 1, TitleRoom.DITHER_STEPS do
        alphas[i] = (i - 1) / (TitleRoom.DITHER_STEPS - 1)
    end
    return alphas
end

function TitleRoom:drawBackground()
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(0, 0, SCREEN_WIDTH, SCREEN_HEIGHT)
    gfx.setColor(gfx.kColorBlack)
    local stripeWidth = math.ceil(SCREEN_WIDTH / TitleRoom.DITHER_STEPS)
    for i, alpha in ipairs(TitleRoom.ditherAlphas()) do
        gfx.setDitherPattern(alpha, gfx.image.kDitherTypeBayer8x8)
        gfx.fillRect((i - 1) * stripeWidth, 0, stripeWidth, SCREEN_HEIGHT)
    end
    -- setColor hebt das Muster wieder auf (solide Farbe fuer die Panels)
    gfx.setColor(gfx.kColorBlack)
end

-- Weißer Balken mit schwarzem Text (die "Panels" des Startscreens)
local function drawPanelLine(text, x, y, w)
    local panelHeight = 20
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(x, y, w, panelHeight)
    gfx.setColor(gfx.kColorBlack)
    gfx.drawText(text, x + 6, y + 3)
end

-- switchRoom: Raumwechsel-Funktion aus main.lua
-- nextRoomReference: SelectionRoom (Ziel bei A-Druck)
function TitleRoom:init(switchRoom, nextRoomReference)
    switchRoomFunction = switchRoom
    nextRoom = nextRoomReference
    needsRedraw = true
    metadataRows = getMetadataRows()
end

function TitleRoom:update()
    if needsRedraw then
        TitleRoom:drawBackground()

        drawPanelLine("Hans Dither, 1 bit Pixel 'n Tile Editor", 88, 26, 224)
        drawPanelLine(metadataRows[1], 28, 66, 344)
        drawPanelLine(metadataRows[2], 28, 90, 344)
        drawPanelLine(metadataRows[3], 28, 114, 344)

        local footerY = SCREEN_HEIGHT - 24
        gfx.setColor(gfx.kColorWhite)
        gfx.fillRect(8, footerY, SCREEN_WIDTH - 16, 16)
        gfx.setColor(gfx.kColorBlack)
        gfx.drawText(metadataRows[3] .. " - still under development - Press A", 12, footerY + 3)
        needsRedraw = false
    end
end

-- Lifecycle: von switchRoom() bei jedem Betreten aufgerufen
function TitleRoom:entered()
    metadataRows = getMetadataRows()
    needsRedraw = true
    print("Entered TitleRoom")
end

-- Button-Callbacks für playdate.inputHandlers.push() (siehe main.lua switchRoom)
function TitleRoom:inputHandler()
    return {
        AButtonDown = function()
            if switchRoomFunction and nextRoom then
                switchRoomFunction(nextRoom)
            else
                print("Error: switchRoomFunction or nextRoom not set")
            end
        end
    }
end
