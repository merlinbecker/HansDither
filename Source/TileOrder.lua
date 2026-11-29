-- TileOrder.lua
-- Spec 013 (contracts/tile-order.md): Tile-Nummerierung und Umordnen.
--
-- Die "Nummer" eines Tiles ist sein Rang in der kanonischen Reihe
-- {1, 2} ∪ {alle in frameLayers verwendeten Indizes}, aufsteigend nach dem
-- internen Imagetable-Index. Genau so arbeitet die Speicherbereinigung
-- (ImageStoreCodec.pruneUnusedTilesLayered: behaelt 1, 2 und alle
-- verwendeten Indizes in aufsteigender Reihenfolge) -> die angezeigte Nummer
-- IST der Index nach dem naechsten Speichern (research.md R1).
--
-- Umordnen = vollstaendiger Tausch zweier interner Indizes (swapRaw): Bild in
-- der Imagetable, jede Ebenen-Position jedes Frames, flacher Composite-Cache,
-- hashIndex. Eine Bijektion auf den Verweisen -> jede Zelle zeigt danach
-- dasselbe Bild (research.md R2). Kein SDK-Zugriff ausser imagetable:get/
-- setImage/getLength, headless testbar.

TileOrder = {}

-- Tauscht a <-> b in einem Array in place.
function TileOrder.swapInValues(arr, a, b)
    if type(arr) ~= "table" then return end
    for i = 1, #arr do
        local v = arr[i]
        if v == a then
            arr[i] = b
        elseif v == b then
            arr[i] = a
        end
    end
end

local function tileCountOf(imageData)
    local it = imageData and imageData.imagetable
    return it and it:getLength() or 0
end

-- TO-01: aufsteigende Liste {1, 2} ∪ verwendete Indizes (Werte ~= 0,
-- <= #imagetable). Mischbilder des Composite-Caches zaehlen nicht (sie leben
-- nur in imageData.frames, nicht in den Ebenen).
function TileOrder.canonicalList(imageData)
    local n = tileCountOf(imageData)
    local seen = { [1] = true, [2] = true }
    local list = { 1, 2 }
    local function add(v)
        if v and v >= 1 and v <= n and not seen[v] then
            seen[v] = true
            list[#list + 1] = v
        end
    end
    if imageData and imageData.frameLayers then
        for _, entry in ipairs(imageData.frameLayers) do
            for _, layer in ipairs(entry.layers or {}) do
                for _, v in ipairs(layer.positions or {}) do add(v) end
            end
        end
    elseif imageData and imageData.frames then
        for _, frame in ipairs(imageData.frames) do
            for _, v in ipairs(frame) do add(v) end
        end
    end
    table.sort(list)
    return list
end

-- TO-02: rawIndex -> Rang (1-basiert)
function TileOrder.numberMap(list)
    local map = {}
    for rank, raw in ipairs(list or {}) do map[raw] = rank end
    return map
end

-- TO-03: vollstaendiger Tausch der internen Indizes a und b. true = getauscht.
function TileOrder.swapRaw(imageData, a, b)
    if not imageData or not a or not b or a == b then return false end
    local it = imageData.imagetable
    local n = tileCountOf(imageData)
    if a < 1 or b < 1 or a > n or b > n then return false end

    -- SDK: imagetable:setImage(n, image) legt eine Referenz auf die Bilddaten
    -- ab; die vorher gelesenen Bildobjekte bleiben gueltig.
    local ia, ib = it:getImage(a), it:getImage(b)
    it:setImage(a, ib)
    it:setImage(b, ia)

    for _, entry in ipairs(imageData.frameLayers or {}) do
        for _, layer in ipairs(entry.layers or {}) do
            TileOrder.swapInValues(layer.positions, a, b)
        end
    end
    for _, frame in ipairs(imageData.frames or {}) do
        TileOrder.swapInValues(frame, a, b)
    end
    if imageData.hashIndex then
        for h, v in pairs(imageData.hashIndex) do
            -- Zuweisung an bestehende Schluessel ist waehrend pairs() erlaubt
            if v == a then
                imageData.hashIndex[h] = b
            elseif v == b then
                imageData.hashIndex[h] = a
            end
        end
    end
    return true
end

return TileOrder
