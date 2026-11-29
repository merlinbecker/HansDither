-- TilemapView.lua
-- Spec 013 — Tilemap-Ansicht: alle Tiles des Bildes als nummeriertes Raster,
-- umordnen mit derselben Bedienlogik wie die Frame-Verwaltung (Spec 010).
--
-- Betreten : FrameManagementView, B + Kurbel rueckwaerts (armiert).
-- Verlassen: B + Kurbel VORWAERTS — erst scharf, nachdem B seit dem Betreten
--            einmal losgelassen wurde (wie FrameManagementView, FR-022).
--
-- Steuerung (contracts/tilemap-view.md TV-03):
--   D-Pad            : Cursor (Links/Rechts in der Zeile, Hoch/Runter = Zeile)
--   Kurbel ohne B    : je 30 Grad Cursor +-1
--   A                : Tile markieren / Markierung aufheben (1 + 2 fest)
--   D-Pad/Kurbel bei markiert : Tile verschieben (Nachbar-Tausche), nie auf
--                      Position 1/2, nie hinter das letzte Tile
--
-- Die Nummer eines Tiles ist sein Rang in TileOrder.canonicalList (= Index
-- nach dem naechsten Speichern). Ein Schritt tauscht die internen Indizes der
-- beiden Nachbarn ueber EditorRoom:swapTiles (alle Frames/Ebenen umnummeriert,
-- Bild unveraendert, ein Undo-Eintrag je Markier-Vorgang).

import "CoreLibs/graphics"
import "CoreLibs/ui"
import "TileOrder"

local gfx = playdate.graphics

local NUM_COLS = 8
local CELL_W = 50
local CELL_H = 54
local TILE_SCALE = 2
local FIXED_TILES = 2           -- Tile 1 (weiss) + 2 (schwarz) sind fest
local EXIT_TICK_THRESHOLD = 4   -- wie FrameManagementView
local DEGREES_PER_STEP = 30     -- wie der Tile-Picker im EditorRoom
local HINT_MS = 1500

TilemapView = {}

local switchRoomFunction
local frameManagementView
local editorRoom

local imageData = nil
local list = {}                 -- kanonische Reihe (interne Indizes), Rang = Nummer
local cursor = 1
local marked = nil
local bReleasedSinceEnter = false
local crankTicksAccu = 0
local crankDegAccu = 0
local hint = nil
local hintUntilMs = 0
local gridview = nil
local needsRedraw = true

function TilemapView:init(switchRoom, frameManagementViewReference, editorRoomReference)
    switchRoomFunction = switchRoom
    frameManagementView = frameManagementViewReference
    editorRoom = editorRoomReference
    needsRedraw = true
end

function TilemapView:setImageData(data)
    imageData = data
    cursor = 1
    marked = nil
end

-- Test-/Anzeige-Zugriff
function TilemapView:getState()
    return { cursor = cursor, marked = marked, count = #list, list = list, hint = hint }
end

-- ── Hilfen ──────────────────────────────────────────────────────────────────

local function gridPos(i)
    return math.ceil(i / NUM_COLS), ((i - 1) % NUM_COLS) + 1
end

local function syncGridSelection()
    if not gridview then return end
    local row, col = gridPos(cursor)
    gridview:setSelection(1, row, col)
    gridview:scrollToCell(1, row, col, false)
end

local function showHint(text)
    hint = text
    hintUntilMs = playdate.getCurrentTimeMilliseconds() + HINT_MS
    needsRedraw = true
end

local function endRun()
    if editorRoom and editorRoom.endTileReorderRun then
        editorRoom:endTileReorderRun()
    end
end

local function swapRaw(a, b)
    if editorRoom and editorRoom.swapTiles then
        return editorRoom:swapTiles(a, b)
    end
    return TileOrder.swapRaw(imageData, a, b)
end

-- ── Aktionen ────────────────────────────────────────────────────────────────

local function setCursor(target)
    if target < 1 or target > #list or target == cursor then return end
    cursor = target
    if marked then
        marked = nil
        endRun()
    end
    needsRedraw = true
    syncGridSelection()
end

local function moveCursor(dx, dy)
    local _, col = gridPos(cursor)
    if dx ~= 0 then
        local newCol = col + dx
        if newCol < 1 or newCol > NUM_COLS then return end
        setCursor(cursor + dx)
    elseif dy ~= 0 then
        setCursor(cursor + dy * NUM_COLS)
    end
end

-- Markiertes Tile um `steps` Positionen in Richtung `sign` verschieben, als
-- Folge von Nachbar-Tauschen; stoppt an Position FIXED_TILES + 1 und #list.
local function moveMarked(sign, steps)
    if not marked then return end
    local moved = false
    for _ = 1, steps do
        local t = marked + sign
        if t <= FIXED_TILES or t > #list then break end
        -- Die Liste der internen Indizes bleibt gleich; ihr INHALT wandert.
        if swapRaw(list[marked], list[t]) then
            marked = t
            cursor = t
            moved = true
        else
            break
        end
    end
    if moved then
        needsRedraw = true
        syncGridSelection()
    end
end

local function pressA()
    if marked then
        marked = nil
        endRun()
    elseif cursor <= FIXED_TILES then
        showHint("Tile 1 + 2 are fixed")
        return
    else
        marked = cursor
    end
    needsRedraw = true
end

local function returnToFrames()
    marked = nil
    endRun()
    if switchRoomFunction and frameManagementView then
        switchRoomFunction(frameManagementView)
    end
end

local function step(dir)
    if marked then
        moveMarked(dir, 1)
    else
        setCursor(math.max(1, math.min(#list, cursor + dir)))
    end
end

-- ── Rendering ───────────────────────────────────────────────────────────────

function TilemapView:drawCell(section, row, column, selected, x, y, w, h)
    local index = (row - 1) * NUM_COLS + column
    if index < 1 or index > #list then return end
    local raw = list[index]

    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(x, y, w, h)
    gfx.setColor(gfx.kColorBlack)

    local tileSize = 16 * TILE_SCALE
    local tx = x + (w - tileSize) // 2
    local ty = y + 3
    local img = imageData and imageData.imagetable and imageData.imagetable:getImage(raw)
    if img then img:drawScaled(tx, ty, TILE_SCALE) end
    gfx.drawRect(tx - 1, ty - 1, tileSize + 2, tileSize + 2)

    local label = tostring(index)
    local lw = gfx.getTextSize(label)
    gfx.drawText(label, x + (w - (lw or 0)) // 2, ty + tileSize + 1)

    if index == marked then
        gfx.drawRect(x + 2, y + 1, w - 4, h - 2)
        gfx.drawRect(x + 3, y + 2, w - 6, h - 4)   -- doppelter Rahmen = markiert
    end
    if index == cursor then
        gfx.drawRect(x, y, w, h)                    -- Auswahlring
    end
end

local function draw()
    gfx.clear(gfx.kColorWhite)
    gfx.setColor(gfx.kColorBlack)
    if hint then
        gfx.drawText(hint, 8, 2)
    else
        gfx.drawText(string.format("Tilemap %d  A mark  D-pad/crank move  B+crank back", #list), 8, 2)
    end
    if gridview then
        gridview:drawInRect(0, 20, 400, 220)
    end
end

-- ── Lifecycle ───────────────────────────────────────────────────────────────

function TilemapView:entered()
    list = imageData and TileOrder.canonicalList(imageData) or { 1, 2 }
    cursor = math.max(1, math.min(cursor, #list))
    marked = nil
    hint = nil
    bReleasedSinceEnter = false
    crankTicksAccu = 0
    crankDegAccu = 0
    needsRedraw = true

    gridview = playdate.ui.gridview.new(CELL_W, CELL_H)
    gridview:setNumberOfColumns(NUM_COLS)
    gridview:setNumberOfRows(math.max(1, math.ceil(#list / NUM_COLS)))
    gridview.changeRowOnColumnWrap = false
    gridview.drawCell = function(_, section, row, column, sel, x, y, w, h)
        TilemapView:drawCell(section, row, column, sel, x, y, w, h)
    end
    syncGridSelection()

    -- FR-013: keine Menueeintraege der Frame-Verwaltung hier aktiv lassen.
    playdate.getSystemMenu():removeAllMenuItems()

    print("Entered TilemapView (Room), tiles:", #list)
end

function TilemapView:update()
    -- ADR-047: beide zustandsbehafteten Kurbel-Zaehler jeden Frame lesen.
    local ticks = playdate.getCrankTicks(4) or 0
    local change = playdate.getCrankChange() or 0

    if hint and playdate.getCurrentTimeMilliseconds() > hintUntilMs then
        hint = nil
        needsRedraw = true
    end

    if playdate.buttonIsPressed(playdate.kButtonB) then
        crankDegAccu = 0
        crankTicksAccu = math.max(0, crankTicksAccu + ticks)
        if bReleasedSinceEnter and crankTicksAccu >= EXIT_TICK_THRESHOLD then
            crankTicksAccu = 0
            returnToFrames()
            return
        end
    else
        bReleasedSinceEnter = true
        crankTicksAccu = 0
        crankDegAccu = crankDegAccu + change
        while crankDegAccu >= DEGREES_PER_STEP do
            crankDegAccu = crankDegAccu - DEGREES_PER_STEP
            step(1)
        end
        while crankDegAccu <= -DEGREES_PER_STEP do
            crankDegAccu = crankDegAccu + DEGREES_PER_STEP
            step(-1)
        end
    end

    if needsRedraw then
        draw()
        needsRedraw = false
    end
end

function TilemapView:inputHandler()
    return {
        upButtonDown = function()
            if marked then moveMarked(-1, NUM_COLS) else moveCursor(0, -1) end
        end,
        downButtonDown = function()
            if marked then moveMarked(1, NUM_COLS) else moveCursor(0, 1) end
        end,
        leftButtonDown = function()
            if marked then moveMarked(-1, 1) else moveCursor(-1, 0) end
        end,
        rightButtonDown = function()
            if marked then moveMarked(1, 1) else moveCursor(1, 0) end
        end,
        AButtonDown = function() pressA() end,
    }
end

return TilemapView
