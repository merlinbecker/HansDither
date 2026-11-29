-- headless_tests.lua — SDK-freie Tests für Hans Dither.
--
-- Ausführen (vom Repo-Root, benötigt nur einen normalen Lua-Interpreter):
--   lua tests/headless_tests.lua
--
-- Idee: Die echten Source-Dateien werden mit strikten Playdate-Mocks geladen.
-- Jeder Zugriff auf eine NICHT existierende SDK-Methode wirft sofort einen
-- Fehler — das fängt die Fehlerklasse "erfundene SDK-API" (setSelectedCell,
-- gfx.drawImage, keyboard.setCommitCallback, …), die auf dem Gerät erst zur
-- Laufzeit crasht.

local failures = {}
local function check(cond, msg)
    if cond then
        print("  OK   " .. msg)
    else
        table.insert(failures, msg)
        print("  FAIL " .. msg)
    end
end

local function section(title)
    print("\n== " .. title .. " ==")
end

-- ── Playdate-Mocks ────────────────────────────────────────────────────────────

-- pdc-"import" neutralisieren (im echten Build eine Compile-Direktive)
import = function() end

local function strictTable(name, methods)
    return setmetatable(methods, {
        __index = function(_, key)
            error(name .. "." .. tostring(key) .. " existiert nicht (erfundene SDK-API?)", 2)
        end
    })
end

-- Gridview-Mock mit der echten SDK-Oberfläche (Subset) inkl. Selektions-Zustand
local gridviewCalls = {}
local function newGridview(cellWidth, cellHeight)
    local gv = {
        _sel = { 1, 1, 1 },
        setNumberOfColumns = function(self, n) self._cols = n end,
        setNumberOfRows = function(self, n) self._rows = n end,
        setNumberOfSections = function(self, n) end,
        setNumberOfRowsInSection = function(self, section, n) self._rows = n end,
        setSelection = function(self, s, r, c)
            self._sel = { s, r, c }
            table.insert(gridviewCalls, { "setSelection", s, r, c })
        end,
        getSelection = function(self)
            return self._sel[1], self._sel[2], self._sel[3]
        end,
        selectNextRow = function(self)
            self._sel[2] = math.min(self._sel[2] + 1, self._rows or 99)
        end,
        selectPreviousRow = function(self)
            self._sel[2] = math.max(self._sel[2] - 1, 1)
        end,
        selectNextColumn = function(self)
            self._sel[3] = math.min(self._sel[3] + 1, self._cols or 99)
        end,
        selectPreviousColumn = function(self)
            self._sel[3] = math.max(self._sel[3] - 1, 1)
        end,
        scrollToCell = function(self, s, r, c, animated)
            table.insert(gridviewCalls, { "scrollToCell", s, r, c })
        end,
        drawInRect = function(self, x, y, w, h) end,
    }
    return setmetatable(gv, {
        __newindex = rawset,
        __index = function(_, key)
            if key == "drawCell" or key == "changeRowOnColumnWrap" then return nil end
            error("gridview:" .. tostring(key) .. " existiert nicht (erfundene SDK-API?)", 2)
        end
    })
end

local noop = function() end
-- Keyboard-Mock mit echtem Sichtbarkeits-Zustand: show() öffnet, hide()
-- schließt. So lässt sich testen, dass der Commit AUFGESCHOBEN wird,
-- solange das Keyboard noch sichtbar ist (Animations-Phase).
-- Die Callback-FELDER des echten SDK dürfen nil sein und sind daher
-- vom Strikt-Check ausgenommen.
local keyboardCallbackFields = {
    keyboardWillHideCallback = true,
    keyboardDidShowCallback = true,
    keyboardDidHideCallback = true,
    keyboardAnimatingCallback = true,
    textChangedCallback = true,
}
local keyboard
keyboard = setmetatable({
    _visible = false,
    show = function() keyboard._visible = true end,
    hide = function() keyboard._visible = false end,
    isVisible = function() return keyboard._visible end,
    text = "",
}, {
    __index = function(_, key)
        if keyboardCallbackFields[key] then return nil end
        error("playdate.keyboard." .. tostring(key) .. " existiert nicht (erfundene SDK-API?)", 2)
    end
})

-- Zeichen-Kontext: gfx.image.new liefert Bilder, die drawPixel/fillRect
-- aufzeichnen und per sample() abfragbar sind — so lässt sich das Ergebnis
-- eines Mal-Strichs oder eines erzeugten Tiles pruefen.
local drawContext = nil
local currentColor = "white"
local heldButtons = {}

-- Spec 006: alle fillRect-Aufrufe direkt auf den "Bildschirm" (ausserhalb
-- pushContext), von Tests lesbar/zuruecksetzbar (siehe fillRect-Mock unten)
mockScreenFillCalls = {}

local function newMockImage(w, h, bgcolor)
    return {
        width = w, height = h,
        pixels = {},
        -- Spec 010: "clear" (kColorClear) bleibt erhalten — ImageStoreCodec.hashTile
        -- unterscheidet seit Spec 010 drei Zustaende (schwarz/weiss/transparent).
        fill = (bgcolor == "black") and "black" or (bgcolor == "clear") and "clear" or "white",
        draw = noop,
        drawFaded = noop,
        -- Spec 006 US5: Tile-Vorschau-Zeichnungen in der Pause-Ansicht
        -- beobachtbar (mockDrawScaledCalls), fuer die 120-Tile-Truncation
        drawScaled = function(self, x, y, scale, yscale)
            table.insert(mockDrawScaledCalls, { x = x, y = y, scale = scale })
        end,
        -- Spec 006 US6 (revidiert): SelectionRoom maskiert das Schwenk-
        -- Thumbnail des selektierten Eintrags ueber setMaskImage()
        setMaskImage = noop,
        getSize = function(self) return self.width, self.height end,
        -- sample() liefert die je Pixel gespeicherte Farbe. Spec 010: der
        -- drawPixel-Mock legt weisse/transparente Pixel als "white"/"clear"
        -- ab, schwarze weiterhin als `true` (Alt-Tests pruefen `pixels[k] == true`
        -- direkt). Ungezeichnete Pixel fallen auf die Hintergrundfarbe zurueck.
        sample = function(self, x, y)
            local p = self.pixels[x .. "," .. y]
            if p == true then return "black" end
            if p ~= nil then return p end
            return self.fill
        end,
        -- image:copy() (SDK): bislang von keinem Test beruehrt (ZoomRoom.
        -- buildWorkingImage() nimmt den copy()-Pfad nur bei einem echten,
        -- nicht-nil originalImage). Perf-Nachtrag US1: die schwebende
        -- Verschiebe-Sitzung liefert jetzt ein echtes synthetisiertes Bild
        -- als originalImage (LayerModel.imageFromGrid), also braucht der
        -- Mock diese Methode ab jetzt.
        copy = function(self)
            local c = newMockImage(self.width, self.height, self.fill)
            for k, v in pairs(self.pixels) do c.pixels[k] = v end
            return c
        end,
    }
end

playdate = {
    -- getTextSize muss Zahlen liefern (Bauchbinde rechnet damit);
    -- alles andere darf ein No-op sein
    graphics = setmetatable({
        kColorBlack = "black", kColorWhite = "white", kColorClear = "clear",
        getTextSize = function() return 40, 16 end,
        -- Spec 006: alle drawText-Aufrufe beobachtbar (mockDrawTextCalls),
        -- fuer US5-Pause-Ansicht (Tiles/Frames-Text) und Bauchbinde-Assertions
        drawText = function(text, x, y) table.insert(mockDrawTextCalls, { text = text, x = x, y = y }) end,
        setColor = function(c) currentColor = c end,
        pushContext = function(img) drawContext = img end,
        popContext = function() drawContext = nil end,
        drawPixel = function(x, y)
            if drawContext and drawContext.pixels then
                -- Spec 010: Farbe je Pixel festhalten. Schwarz bleibt `true`
                -- (Alt-Tests: `pixels[k] == true`), weiss/transparent als
                -- "white"/"clear" — sonst laesst sich ein zu Weiss radierter
                -- oder transparent gemalter Pixel nicht vom Hintergrund
                -- unterscheiden (buildTileImage/shiftLayerContent lesen zurueck).
                drawContext.pixels[x .. "," .. y] = (currentColor == "black") and true or currentColor
            end
        end,
        fillRect = function(x, y, w, h)
            if drawContext then
                drawContext.fill = currentColor
                -- Review F6: kleine Fills (<= 4x4 px) pro Pixel festhalten. Das
                -- trifft ausschliesslich ZoomRoom.buildWorkingImage's 2x2-
                -- Subpixelbloecke; groessere Fills (drawCell 5x5/10x10,
                -- Vollbild) bleiben unberuehrt. So ist unterscheidbar, ob ein
                -- radierter Block zu weiss ODER zu transparent gefuellt wurde.
                if drawContext.pixels and w <= 4 and h <= 4 then
                    for px = x, x + w - 1 do
                        for py = y, y + h - 1 do
                            drawContext.pixels[px .. "," .. py] = (currentColor == "black") and true or currentColor
                        end
                    end
                end
            end
            -- Spec 006 R2: direkte Bildschirm-Fills (ausserhalb pushContext,
            -- z.B. ZoomRoom:drawGrid()) sind sonst nicht beobachtbar
            table.insert(mockScreenFillCalls, { x = x, y = y, w = w, h = h, color = currentColor })
        end,
        image = { new = newMockImage },
        imagetable = {
            new = function(count)
                return {
                    _imgs = {},
                    setImage = function(self, i, img) self._imgs[i] = img end,
                    getImage = function(self, i) return self._imgs[i] end,
                    getLength = function(self) return #self._imgs end,
                }
            end,
        },
        -- Spec 006: EditorRoom haelt sein Frame-Rendering ueber ein Tilemap-
        -- Objekt; fuer Logik-Tests genuegen No-op-Methoden ohne echte Grafik
        -- setTiles() zeichnet lastFrame in mockLastTilemap auf — der einzige
        -- von aussen beobachtbare Hinweis darauf, welcher Frame gerade aktiv
        -- ist (EditorRoom exponiert currentFrame sonst nicht öffentlich)
        tilemap = {
            new = function()
                local tm = {
                    lastFrame = nil,
                    setImageTable = noop,
                    setSize = noop,
                    setTiles = function(self, frame, cols) self.lastFrame = frame end,
                    setTileAtPosition = noop,
                    draw = noop,
                }
                mockLastTilemap = tm
                return tm
            end,
        },
        -- Spec 004: liefert asynchron ein Mock-Bild statt echter QR-Kodierung
        -- (Produktivcode nutzt generateQRCode, nicht generateQRCodeSync — die
        -- Sync-Variante ist im echten SDK v3.0.6 wegen eines Scoping-Bugs in
        -- CoreLibs/qrcode.lua defekt, siehe SyncService.lua-Kommentar). Der
        -- Mock ruft den Callback synchron auf; ein echter playdate.timer-Loop
        -- ist für die Tests nicht nötig. desiredEdgeDimension wird ignoriert.
        generateQRCode = function(stringToEncode, desiredEdgeDimension, callback)
            callback(newMockImage(desiredEdgeDimension or 100, desiredEdgeDimension or 100))
        end,
    }, { __index = function() return noop end }),
    ui = {
        gridview = { new = newGridview },
        -- Spec 004: SDK-Crank-Hinweis-Icon — Zeichnen ist ein No-op,
        -- Aufrufe werden für Testzwecke gezählt
        crankIndicator = setmetatable({ drawCount = 0 }, {
            __index = function(t, key)
                if key == "draw" then
                    return function(self) self.drawCount = self.drawCount + 1 end
                end
                if key == "getBounds" then
                    -- Feste Mock-Geometrie (Werte irrelevant für Tests, nur
                    -- damit SelectionRoom die Positionierung berechnen kann)
                    return function(self) return 300, 150, 90, 50 end
                end
                error("crankIndicator." .. tostring(key) .. " existiert nicht (erfundene SDK-API?)", 2)
            end
        }),
    },
    keyboard = keyboard,
    kButtonA = "A", kButtonB = "B",
    kButtonUp = "up", kButtonDown = "down",
    kButtonLeft = "left", kButtonRight = "right",
    buttonIsPressed = function(b) return heldButtons[b] == true end,
    -- Spec 004: Auto-Polling (SyncService:tick()) braucht eine vorwärts
    -- bewegbare Uhr — testbar über die Modulvariable mockTimeMs (siehe unten)
    getCurrentTimeMilliseconds = function() return mockTimeMs end,
    getSecondsSinceEpoch = function() return 1700000000 end,
    timer = {
        updateTimers = noop,
        -- Spec 006: SDK feuert den Callback laut Doku SOFORT einmal, dann
        -- verzoegert/wiederholend — fuer Tests genuegt der Sofort-Aufruf
        keyRepeatTimerWithDelay = function(delayAfterInitial, delayAfterSecond, callback, ...)
            if callback then callback(...) end
            return { remove = noop }
        end,
    },
    -- Spec 006/008: registrierte Menü-Labels + Callbacks beobachtbar
    -- (mockMenuItemLabels/mockMenuItemCallbacks), damit Tests pruefen koennen,
    -- welche Menüpunkte vorhanden/entfernt sind (z.B. "clear screen" statt
    -- "reset frame", AD-037) UND den Menüpunkt wie eine echte Auswahl ausloesen
    getSystemMenu = function()
        return strictTable("systemMenu", {
            removeAllMenuItems = function(self)
                mockMenuItemLabels = {}
                mockMenuItemCallbacks = {}
            end,
            -- self ist der erste Parameter (EditorRoom ruft ueber menu:addMenuItem(...) —
            -- Doppelpunkt-Syntax reicht das Menu-Objekt implizit als erstes Argument durch)
            addMenuItem = function(self, title, callback)
                table.insert(mockMenuItemLabels, title)
                mockMenuItemCallbacks[title] = callback
                return { title = title, _callback = callback }
            end,
            addCheckmarkMenuItem = function(self, title, checked, callback)
                table.insert(mockMenuItemLabels, title)
                mockMenuItemCallbacks[title] = callback
                return { title = title, _callback = callback }
            end,
        })
    end,
    -- Spec 006 R4: letztes an setMenuImage() uebergebenes Bild beobachtbar
    -- (mockLastMenuImage), fuer US5-Tests
    setMenuImage = function(image, xOffset) mockLastMenuImage = image end,
    -- Spec 004: Crank-Rotationsmessung — testbar über die Modulvariable
    -- crankChangeValue (siehe unten), wie im echten SDK zustandsbehaftet
    -- ("seit dem letzten Aufruf") aber hier einfach test-gesteuert
    getCrankChange = function() crankChangeReadCount = crankChangeReadCount + 1; return crankChangeValue end,
    isCrankDocked = function() return crankDockedValue end,
    -- Spec 006: absolute Tick-Grenzen fuer die UNVERAENDERTE B+Crank-Zoomkette
    -- (CR-01) — separat von crankChangeValue, testbar ueber crankTicksValue.
    -- Review F1/F2 (ADR-047): crank*ReadCount macht den "immer entleeren"-Drain
    -- pruefbar (das echte SDK zaehlt Ticks/Grad SEIT dem letzten Aufruf).
    getCrankTicks = function(ticksPerRevolution) crankTicksReadCount = crankTicksReadCount + 1; return crankTicksValue end,
    -- Spec 011: Beschleunigungssensor. Werte test-gesteuert ueber accelXYZ;
    -- accelRunning/accel*Count fuer Lebenszyklus-/Poll-Assertions.
    startAccelerometer = function() accelRunning = true; accelStartCount = accelStartCount + 1 end,
    stopAccelerometer = function() accelRunning = false; accelStopCount = accelStopCount + 1 end,
    readAccelerometer = function()
        accelReadCount = accelReadCount + 1
        return accelXYZ[1], accelXYZ[2], accelXYZ[3]
    end,
}

-- Von Tests gesetzt, um Crank-Rotation/-Dock-Zustand zu simulieren
-- (siehe playdate.getCrankChange/isCrankDocked oben)
crankChangeValue = 0
crankDockedValue = false
crankTicksValue = 0
-- Review F1/F2: Aufrufzaehler der beiden Crank-Lese-APIs (Drain-Nachweis)
crankChangeReadCount = 0
crankTicksReadCount = 0

-- Spec 011: von Tests gesetzt, um den Beschleunigungssensor zu simulieren
-- (siehe playdate.readAccelerometer/startAccelerometer oben)
accelXYZ = { 0, 0, 1 }
accelRunning = false
accelStartCount = 0
accelStopCount = 0
accelReadCount = 0

-- Spec 006: von getSystemMenu()/setMenuImage() befuellt (siehe oben), von
-- Tests gelesen
mockMenuItemLabels = {}
mockMenuItemCallbacks = {}
mockLastMenuImage = nil
mockLastTilemap = nil
mockDrawTextCalls = {}
mockDrawScaledCalls = {}

-- Von Tests vorwärts bewegt, um Auto-Polling-Intervalle/Timeouts zu simulieren
-- (siehe playdate.getCurrentTimeMilliseconds oben)
mockTimeMs = 0

-- Bare globale SDK-Konstante (kein playdate.*-Feld im echten SDK)
kTextAlignment = { left = "left", center = "center", right = "right" }

-- ── Spec 004: Netzwerk-Mock (playdate.network.http) ──────────────────────────
--
-- Simuliert eine HTTP-Verbindung mit vollständig test-gesteuerter,
-- callback-basierter Antwort (kein echtes I/O). Tests rufen
-- simulateHttpResponse() auf, um Status/Body für die zuletzt erzeugte
-- Verbindung "eintreffen" zu lassen, und treiben die Coroutine danach per
-- SyncService:tick() weiter.
local mockConnections = {}

local function newMockHttpConnection(server, port, usessl, reason)
    local conn
    conn = strictTable("httpConnection", {
        -- Zustandsfelder vorab belegen (nicht nil!) — strictTable wirft sonst
        -- schon beim ERSTEN Lesen eines Feldes, das noch nie geschrieben wurde
        -- (z. B. getError() vor jedem Fehlerfall), auch wenn "nil" der
        -- korrekte SDK-Rueckgabewert waere.
        status = false,
        bytesAvailable = 0,
        pendingBody = "",
        errorMsg = false,
        post = function(self, path, headers, data)
            self.lastMethod = "POST"
            self.lastPath = path
            self.lastHeaders = headers
            self.lastBody = data
            return true
        end,
        -- Spec 012: SDK http:get(path, [headers]) fuer die /sync-Endpunkte
        get = function(self, path, headers)
            self.lastMethod = "GET"
            self.lastPath = path
            self.lastHeaders = headers
            return true
        end,
        setHeadersReadCallback = function(self, fn) self.onHeaders = fn end,
        setRequestCallback = function(self, fn) self.onData = fn end,
        setRequestCompleteCallback = function(self, fn) self.onComplete = fn end,
        setConnectionClosedCallback = function(self, fn) self.onClosed = fn end,
        setConnectTimeout = noop,
        -- Spec 017: SDK http:setKeepAlive(flag) und http:getProgress()
        keepAlive = false,
        setKeepAlive = function(self, flag) self.keepAlive = flag end,
        getProgress = function(self) return 0, 0 end,
        -- Spec 018: SDK http:getResponseHeaders() (nil ohne Header)
        responseHeaders = false,
        getResponseHeaders = function(self) return self.responseHeaders or nil end,
        getResponseStatus = function(self) return self.status end,
        getBytesAvailable = function(self) return self.bytesAvailable or 0 end,
        read = function(self, n)
            local body = self.pendingBody
            self.pendingBody = nil
            self.bytesAvailable = 0
            return body
        end,
        getError = function(self) return self.errorMsg end,
        closeCount = 0,
        close = function(self) self.closeCount = self.closeCount + 1 end,
    })
    table.insert(mockConnections, conn)
    return conn
end

-- Spec 017: playdate.network.setEnabled(flag, callback) (WLAN vorwaermen);
-- der Callback wird nicht sofort gerufen, Tests loesen ihn gezielt aus.
mockWifiEnableCalls = {}   -- global: Limit lokaler Variablen im Haupt-Chunk
playdate.network = strictTable("network", {
    http = strictTable("http", {
        new = newMockHttpConnection,
    }),
    setEnabled = function(flag, callback)
        table.insert(mockWifiEnableCalls, { flag = flag, callback = callback })
    end,
})

-- Simuliert eine vollständige Server-Antwort auf der zuletzt erzeugten
-- Mock-Verbindung: Header gelesen -> Daten verfügbar -> Request komplett.
local function simulateHttpResponse(status, bodyString)
    local conn = mockConnections[#mockConnections]
    conn.status = status
    if conn.onHeaders then conn.onHeaders() end
    conn.pendingBody = bodyString or ""
    conn.bytesAvailable = #conn.pendingBody
    if conn.onData then conn.onData() end
    if conn.onComplete then conn.onComplete() end
end

-- ── Spec 004: Minimaler JSON-Mock (globales json, R21) ───────────────────────
--
-- NUR für Tests: einfacher Encoder/Decoder für flache Objekte
-- ({"key":"value"|zahl|true|false}), ausreichend für die /login-Antworten
-- dieser Testsuite. `json` ist laut SDK ein GLOBALER Name (kein Feld unter
-- playdate.*, kein CoreLibs-Import nötig — verifiziert gegen das offizielle
-- Beispiel Examples/Level 1-1/Source/levelLoader.lua: "json.decode(...)").
-- Produktivcode läuft unter demselben echten globalen json.
json = strictTable("json", {
    encode = function(tbl)
        local parts = {}
        for k, v in pairs(tbl) do
            local valueStr
            if type(v) == "string" then
                valueStr = string.format("%q", v)
            elseif type(v) == "boolean" then
                valueStr = tostring(v)
            else
                valueStr = tostring(v)
            end
            table.insert(parts, string.format('"%s":%s', k, valueStr))
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end,
    -- Spec 012: vollstaendiger (kleiner) JSON-Decoder statt des frueheren
    -- Flach-Parsers — die /sync-Liste und frames.json sind verschachtelt.
    -- null -> nil (wie das echte json.decode des SDK).
    decode = function(str)
        if type(str) ~= "string" or str == "" then return nil end
        local pos = 1
        local function ws() pos = str:find("[^ \t\r\n]", pos) or (#str + 1) end
        local parseValue
        local function parseString()
            local out = {}
            pos = pos + 1
            while true do
                local c = str:sub(pos, pos)
                if c == "" then error("json: unterminated string") end
                if c == '"' then pos = pos + 1; break end
                if c == "\\" then
                    local n = str:sub(pos + 1, pos + 1)
                    local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
                    if n == "u" then
                        out[#out + 1] = utf8.char(tonumber(str:sub(pos + 2, pos + 5), 16))
                        pos = pos + 6
                    else
                        out[#out + 1] = map[n] or n
                        pos = pos + 2
                    end
                else
                    out[#out + 1] = c
                    pos = pos + 1
                end
            end
            return table.concat(out)
        end
        parseValue = function()
            ws()
            local c = str:sub(pos, pos)
            if c == "{" then
                local obj = {}
                pos = pos + 1; ws()
                if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
                while true do
                    ws()
                    local key = parseString()
                    ws(); pos = pos + 1 -- ':'
                    obj[key] = parseValue()
                    ws()
                    local d = str:sub(pos, pos); pos = pos + 1
                    if d == "}" then return obj end
                end
            elseif c == "[" then
                local arr = {}
                pos = pos + 1; ws()
                if str:sub(pos, pos) == "]" then pos = pos + 1; return arr end
                while true do
                    arr[#arr + 1] = parseValue()
                    ws()
                    local d = str:sub(pos, pos); pos = pos + 1
                    if d == "]" then return arr end
                end
            elseif c == '"' then
                return parseString()
            elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
            elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
            elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
            else
                local num = str:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
                if not num or num == "" then error("json: unexpected '" .. c .. "' at " .. pos) end
                pos = pos + #num
                return tonumber(num)
            end
        end
        local ok, result = pcall(parseValue)
        if not ok then return nil end
        return result
    end,
})

-- ── Spec 004: Datastore-Mock (playdate.datastore) ────────────────────────────
--
-- Backing Store als einfache Lua-Tabelle, indiziert nach Dateipfad —
-- ausreichend, um sync/state-Persistenz-Roundtrips zu testen.
local datastoreFiles = {}
-- Spec 006: separates Backing Store fuer readImage() (ImageStoreCodec.newLoadOperation
-- Phase 2), von Tests mit newMockImage(...)-Objekten befuellt
local datastoreImages = {}
playdate.datastore = strictTable("datastore", {
    write = function(tbl, filename) datastoreFiles[filename] = tbl end,
    read = function(filename) return datastoreFiles[filename] end,
    delete = function(filename) datastoreFiles[filename] = nil end,
    readImage = function(filename)
        if datastoreImages[filename] then return datastoreImages[filename] end
        -- Spec 012: per playdate.file roh geschriebene PDI (Download) ist wie
        -- auf dem Geraet lesbar, sofern sie den PDI-Header traegt
        local raw = mockRawFiles and mockRawFiles[filename]
        if type(raw) == "string" and raw:sub(1, 12) == "Playdate IMG" then
            return newMockImage(48, 16, "white")
        end
        return nil
    end,
    -- Spec 009: Gegenstueck zu readImage, noetig um newSaveOperation() bis
    -- zum Ende durchzutreiben (Phase "Bilddaten" schreibt sheet.pdi)
    writeImage = function(img, filename) datastoreImages[filename] = img end,
})

-- ── Spec 004: Datei-Mock (playdate.file) für rohes Bild-Lesen (T017) ─────────
--
-- Separates Backing Store von playdate.datastore — dort werden Lua-Tabellen
-- gespeichert, hier rohe Byte-Strings (genau der Unterschied, den
-- SyncService:readFileBytes bewusst ausnutzt, siehe data-model.md).
-- mockRawFiles wird von Tests befüllt, um "vorhandene" sheet.pdi/frames.json
-- zu simulieren; ein fehlender Pfad simuliert eine nicht gespeicherte Datei.
mockRawFiles = {}
playdate.file = strictTable("file", {
    kFileRead = "r",
    kFileWrite = "w",
    getSize = function(path)
        local data = mockRawFiles[path]
        return data and #data or nil
    end,
    open = function(path, mode)
        -- Spec 012: Schreibmodus (Download legt sheet roh ab)
        if mode == "w" then
            if mockFileWriteFails then return nil end
            local chunks = {}
            return strictTable("fileHandle", {
                write = function(self, str) chunks[#chunks + 1] = str; return true end,
                close = function(self) mockRawFiles[path] = table.concat(chunks) end,
            })
        end
        local data = mockRawFiles[path]
        if not data then return nil end
        local pos = 1
        return strictTable("fileHandle", {
            read = function(self, n)
                local chunk = data:sub(pos, pos + n - 1)
                pos = pos + n
                return chunk
            end,
            close = noop,
        })
    end,
    -- Spec 009: ImageStoreCodec.newSaveOperation() legt den saves/<id>-Ordner
    -- an, bevor frames.json geschrieben wird — reicht als No-op, da die
    -- Mock-Backing-Stores (datastoreFiles/datastoreImages) keine echte
    -- Verzeichnisstruktur kennen
    mkdir = noop,
    -- Spec 012: rekursives Loeschen (Staging-Ordner des Downloads)
    delete = function(path, recursive)
        for k in pairs(mockRawFiles) do
            if k == path or k:sub(1, #path + 1) == path .. "/" then mockRawFiles[k] = nil end
        end
        for k in pairs(datastoreFiles) do
            if k == path or k:sub(1, #path + 1) == path .. "/" then datastoreFiles[k] = nil end
        end
        for k in pairs(datastoreImages) do
            if k == path or k:sub(1, #path + 1) == path .. "/" then datastoreImages[k] = nil end
        end
        return true
    end,
})
mockFileWriteFails = false

-- ── ImageStore-Mock: steuerbarer Bild-Bestand ────────────────────────────────

local storedImages = { { id = "bild1", name = "bild1", frameCount = 1, lastEdited = 0 } }
local createdNames = {}

ImageStore = strictTable("ImageStore", {
    listImages = function()
        local copy = {}
        for i, img in ipairs(storedImages) do copy[i] = img end
        return copy
    end,
    getPreviewImage = function() return nil end,
    createImage = function(name)
        table.insert(createdNames, name)
        local id = string.lower(name)
        table.insert(storedImages, { id = id, name = name, frameCount = 1, lastEdited = 1 })
        return id
    end,
    isIdTaken = function() return false end,
    sanitizeName = function(name) return string.lower(name or "") end,
    -- Spec 009: ImageStoreCodec.updateIndexAfterSave() (letzte Phase von
    -- newSaveOperation()) braucht beide Methoden, um den vollstaendigen
    -- Save-Coroutine-Durchlauf zu ermoeglichen
    getIndex = function() return { images = {} } end,
    writeIndex = noop,
})

-- Spec 010: Foundational-Module — muessen VOR ImageStoreCodec/EditorRoom/
-- ZoomRoom/PixelRoom geladen sein (import "..." ist im Headless-Harness ein
-- No-op, siehe oben; die Globals LayerModel/PixelTransparency entstehen nur
-- ueber diese dofile-Aufrufe).
dofile("Source/PixelTransparency.lua")
dofile("Source/LayerModel.lua")

-- Spec 011: eigenstaendige, SDK-freie Module — VOR EditorRoom/ZoomRoom/PixelRoom
dofile("Source/UndoHistory.lua")
dofile("Source/ShakeDetector.lua")
dofile("Source/UndoPrompt.lua")

dofile("Source/Bauchbinde.lua")     -- Namenszeile des SelectionRoom
dofile("Source/RoomOperation.lua")  -- Coroutine-Antrieb für SyncService (Spec 004)
dofile("Source/loadingBar.lua")     -- Fortschritts-Overlay für SyncService (Spec 004)
dofile("Source/SyncService.lua")
-- Spec 014: Hintergrund-Abgleich (startet beim Betreten des Auswahlscreens
-- eigene HTTP-Jobs) fuer alle Alt-Tests aus; die Spec-014-Tests schalten ihn
-- gezielt ein.
SyncService.AUTO_REFRESH = false
-- Spec 018: Abgleich wartet sonst bis zum WLAN-Callback, den die Alt-Tests
-- nie ausloesen; die Spec-018-Abschnitte setzen den Wert gezielt.
SyncService.WIFI_WAIT_MS = 0
-- Spec 017: Token-Cache und keep-alive fuer die Alt-Tests aus (sie spielen
-- jede Kette Request fuer Request mit eigener Verbindung durch, Verhalten
-- wie Spec 014); die Spec-017-Tests schalten beides gezielt ein.
SyncService.TOKEN_CACHE = false
SyncService.KEEP_ALIVE = false
-- Spec 006 US6: SelectionRoom laedt bei jeder Selektion (auch der ERSTEN, aus
-- entered()->setSelectedIndex(1)) per ImageStoreCodec.newLoadOperation() die
-- vollen Bilddaten nach — muss daher VOR SelectionRoom.lua verfuegbar sein
-- (dofile ist idempotent, die spaetere ImageStoreCodec-eigene Testsektion
-- dofile't dieselbe Datei zusätzlich erneut, das ist unschädlich)
dofile("Source/ImageStoreCodec.lua")
dofile("Source/SelectionRoom.lua")

-- EditorRoom-Mock + Raumwechsel-Protokoll
local switchedTo = nil
local editorImageId = nil
local editorMock = {
    setImage = function(self, id) editorImageId = id end,
}
SelectionRoom:init(function(room) switchedTo = room end, editorMock)

-- Liest die zuletzt gesetzte Selektion aus den Gridview-Aufrufen
local function lastSelectedIndex()
    for i = #gridviewCalls, 1, -1 do
        local c = gridviewCalls[i]
        if c[1] == "setSelection" then
            return (c[3] - 1) * 3 + c[4]  -- (row-1)*3+col
        end
    end
    return nil
end

-- ── SelectionRoom: Navigation ────────────────────────────────────────────────

section("SelectionRoom: Navigation klemmt an vorhandenen Einträgen")
SelectionRoom:entered()  -- 1 Bild + Neu-Eintrag = 2 Einträge
check(lastSelectedIndex() == 1, "Start-Selektion ist Eintrag 1")

SelectionRoom:handleRightButton()
check(lastSelectedIndex() == 2, "Rechts wählt Eintrag 2 (Neu-Eintrag)")

SelectionRoom:handleRightButton()
check(lastSelectedIndex() <= 2, "Rechts auf leerer Zelle 3 bleibt <= 2")

SelectionRoom:handleDownButton()
check(lastSelectedIndex() <= 2, "Runter ohne zweite Zeile bleibt <= 2")

SelectionRoom:handleLeftButton()
SelectionRoom:handleLeftButton()
SelectionRoom:handleUpButton()
check(lastSelectedIndex() >= 1, "Selektion faellt nie unter 1")

SelectionRoom:update()
check(true, "update() laeuft ohne Fehler durch")

-- ── SelectionRoom: A-Taste öffnet Editor bzw. Keyboard ───────────────────────

section("SelectionRoom: A auf Bild oeffnet den Editor")
SelectionRoom:setSelectedIndex(1)
SelectionRoom:handleAButton()
check(editorImageId == "bild1", "EditorRoom:setImage erhaelt die Bild-ID")
check(switchedTo == editorMock, "switchRoom wechselt zum EditorRoom")

section("SelectionRoom: A auf Neu-Eintrag -> Keyboard-Commit legt Bild an")
switchedTo, editorImageId = nil, nil
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(2)       -- Neu-Eintrag
SelectionRoom:handleAButton()            -- oeffnet Keyboard, setzt Callback
check(keyboard.isVisible(), "Keyboard ist nach A auf Neu-Eintrag sichtbar")
check(type(keyboard.keyboardWillHideCallback) == "function",
    "openKeyboard setzt keyboardWillHideCallback")

-- Nutzer drueckt OK: Callback feuert beim START der Zuklapp-Animation,
-- das Keyboard ist da noch sichtbar. Der Raumwechsel darf hier noch
-- NICHT passieren (Input-Handler-Stack gehoert noch dem Keyboard).
keyboard.text = "MeinBild"
local willHide = keyboard.keyboardWillHideCallback
willHide(true)
check(switchedTo == nil, "Commit waehrend Zuklapp-Animation ist aufgeschoben")
check(keyboard.keyboardWillHideCallback == nil, "Callback haengt sich nach Gebrauch selbst ab")

SelectionRoom:update()  -- Keyboard noch sichtbar -> weiter warten
check(switchedTo == nil, "update() wartet, solange Keyboard sichtbar ist")

keyboard._visible = false  -- Zuklapp-Animation fertig
SelectionRoom:update()
check(createdNames[#createdNames] == "MeinBild", "createImage mit getipptem Namen")
check(editorImageId == "meinbild", "neues Bild wird direkt im Editor geoeffnet")
check(switchedTo == editorMock, "Raumwechsel zum Editor erst nach Zuklappen")

section("SelectionRoom: Keyboard-Abbruch aendert nichts")
local imageCountBefore = #storedImages
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(#storedImages + 1)  -- Neu-Eintrag ist letzter
SelectionRoom:handleAButton()
keyboard.keyboardWillHideCallback(false)           -- Nutzer bricht ab (B)
keyboard._visible = false
SelectionRoom:update()
check(#storedImages == imageCountBefore, "kein Bild angelegt nach Abbruch")

-- ── SyncService: PIN-/UID-Generierung und Persistenz (Spec 004) ──────────────

section("SyncService: PIN-/UID-Generierung")
local pin1 = SyncService:generatePin()
check(#pin1 == 4 and pin1:match("^%d%d%d%d$") ~= nil, "generatePin liefert genau 4 Ziffern")

local uid1 = SyncService:generateUid()
check(uid1:match("^pd%-[0-9a-f][0-9a-f]*$") ~= nil, "generateUid liefert pd-<hex>-Format")
check(#uid1 == 19, "generateUid: 'pd-' + 16 Hex-Zeichen (19 Zeichen gesamt)")

section("SyncService: sync/state Persistenz")
SyncService:saveState({})
local firstUid = SyncService:getOrCreateUid()
check(datastoreFiles["sync/state"] ~= nil, "saveState schreibt unter dem Pfad sync/state")
check(datastoreFiles["sync/state"].uid == firstUid, "getOrCreateUid persistiert die UID im Datastore")
local secondUid = SyncService:getOrCreateUid()
check(secondUid == firstUid, "getOrCreateUid liefert bei zweitem Aufruf dieselbe UID (kein Neu-Generieren)")

-- ── SelectionRoom: Crank-Sync-Geste (Spec 004, FR-002) ───────────────────────

section("SelectionRoom: Crank-Akkumulator loest SyncService.startSync bei 720 Grad aus")
SyncService:dismissQrOverlay()
local syncStartCalls = {}
local realStartSync = SyncService.startSync
SyncService.startSync = function(self, imageId) table.insert(syncStartCalls, imageId) end

SelectionRoom:entered()
SelectionRoom:setSelectedIndex(1)  -- erstes Bild (kind == "image")
crankChangeValue = 400
SelectionRoom:update()
check(#syncStartCalls == 0, "400 Grad allein loesen noch nichts aus")

crankChangeValue = 400
SelectionRoom:update()
check(#syncStartCalls == 1, "800 Grad kumuliert (>=720) loesen genau einen Sync-Start aus")

crankChangeValue = 0
SelectionRoom:update()
check(#syncStartCalls == 1, "Akkumulator wurde nach Ausloesen zurueckgesetzt (kein Doppel-Trigger)")

section("SelectionRoom: Crank ohne Bildauswahl bleibt wirkungslos")
syncStartCalls = {}
-- Nach "Entered SelectionRoom" mit 3 Eintraegen (bild1, meinbild, Neu-Eintrag):
-- Index 3 ist der "Neu"-Eintrag (kind == "new")
SelectionRoom:setSelectedIndex(3)
crankChangeValue = 800
SelectionRoom:update()
check(#syncStartCalls == 0, "Crank-Geste auf dem Neu-Eintrag loest keinen Sync aus")

section("SelectionRoom: Bildwechsel setzt den Akkumulator zurueck")
syncStartCalls = {}
SelectionRoom:setSelectedIndex(1)  -- bild1
crankChangeValue = 400
SelectionRoom:update()  -- accum = 400
SelectionRoom:setSelectedIndex(2)  -- meinbild (anderes Bild) -> Reset
crankChangeValue = 400
SelectionRoom:update()  -- accum = 400 (nicht 800!), kein Trigger
check(#syncStartCalls == 0, "Wechsel zwischen zwei Bildern verhindert Trigger unterhalb der Schwelle")

crankChangeValue = 0
SyncService.startSync = realStartSync

section("SyncService: Crank-Hinweis verschwindet dauerhaft nach erster tatsaechlicher Kurbel-Nutzung")
SyncService:saveState({})
SyncService:dismissQrOverlay()
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(1)  -- Bild

crankChangeValue = 0
local drawCountBefore = playdate.ui.crankIndicator.drawCount
SelectionRoom:update()
check(playdate.ui.crankIndicator.drawCount > drawCountBefore, "Crank-Hinweis wird vor der ersten Nutzung gezeichnet")
check(not SyncService:hasUsedCrank(), "hasUsedCrank ist vor jeder Kurbel-Bewegung false")

crankChangeValue = 100  -- kleine Bewegung, weit unter der 720-Grad-Sync-Schwelle
SelectionRoom:update()
check(SyncService:hasUsedCrank(), "hasUsedCrank wird bereits durch eine kleine Bewegung true (nicht erst bei Schwelle)")

crankChangeValue = 0
local drawCountAfterUse = playdate.ui.crankIndicator.drawCount
SelectionRoom:update()
check(playdate.ui.crankIndicator.drawCount == drawCountAfterUse, "Crank-Hinweis wird nach der ersten Nutzung nicht mehr gezeichnet")

section("SyncService: hasUsedCrank bleibt nach App-Neustart erhalten (in sync/state persistiert)")
check(datastoreFiles["sync/state"].crankUsed == true, "crankUsed wird zusammen mit dem uebrigen Sync-Zustand persistiert")

crankChangeValue = 0

-- ── SyncService: Datei-Lesen und Multipart-Body (Spec 004, US2, T017/T018) ───

section("SyncService: readFileBytes liest rohe Bytes, nicht ueber datastore")
mockRawFiles["saves/testimg/sheet"] = "RAWSHEETDATA"
check(SyncService:readFileBytes("saves/testimg/sheet") == "RAWSHEETDATA", "readFileBytes liefert die rohen Bytes unveraendert")
check(SyncService:readFileBytes("saves/does-not-exist/sheet.pdi") == nil, "readFileBytes liefert nil fuer fehlende Datei")

section("SyncService: buildMultipartBody enthaelt alle erwarteten Teile")
local mpBody = SyncService:buildMultipartBody("BOUND123", "pd-uid1", "tok-1", "img-1", "RAWPDI", '{"a":1}')
check(mpBody:find('name="uid"', 1, true) ~= nil, "Body enthaelt uid-Feld")
check(mpBody:find("pd-uid1", 1, true) ~= nil, "Body enthaelt uid-Wert")
check(mpBody:find('name="token"', 1, true) ~= nil, "Body enthaelt token-Feld")
check(mpBody:find('name="image_id"', 1, true) ~= nil, "Body enthaelt image_id-Feld")
check(mpBody:find('filename="img-1.pdi"', 1, true) ~= nil, "Body enthaelt pdi-Dateiteil mit korrektem Dateinamen")
check(mpBody:find("RAWPDI", 1, true) ~= nil, "Body enthaelt die rohen PDI-Bytes")
check(mpBody:find('filename="img-1.json"', 1, true) ~= nil, "Body enthaelt json-Dateiteil mit korrektem Dateinamen")
check(mpBody:find("--BOUND123--", 1, true) ~= nil, "Body endet mit schliessendem Boundary")

-- ── SyncService: Pairing-Flow ueber die Mock-HTTP-Verbindung (Spec 004, US1) ──
--
-- research.md R13-Redesign: Es gibt keinen separaten, auf eine
-- Website-Bestaetigung wartenden Pairing-Schritt mehr. SyncService:startSync()
-- loest direkt Login -> bei Bedarf autonomes (Re-)Pair -> Login-Retry ->
-- Upload aus, alles in EINER RoomOperation-Kette. Das Ergebnis-Overlay
-- (QR+PIN) erscheint erst NACH erfolgreichem Upload, nicht mehr davor.

section("SyncService: Login 404 (unbekannte UID) pairt automatisch nach und laedt hoch (kein Website-Schritt noetig)")
SyncService:saveState({})
SyncService:dismissQrOverlay()
mockRawFiles["saves/bild1/sheet"] = "PDIRAWBYTES"
mockRawFiles["saves/bild1/frames.json"] = '{"frames":[]}'

SyncService:startSync("bild1")
SyncService:tick()  -- Login-Yield (Versuch 1, unbekannte UID)
simulateHttpResponse(404, "")
SyncService:tick()  -- 404 erkannt -> pair() gestartet, Yield
check(not SyncService:isShowingQrOverlay(), "Waehrend der Kette ist noch kein Ergebnis-Overlay sichtbar")
check(SyncService:isBusy(), "Die Pairing+Login+Upload-Kette laeuft weiter ohne Nutzerinteraktion")

local pairConn = mockConnections[#mockConnections]
check(pairConn.lastPath == "/pair", "Nach 404 wird automatisch /pair aufgerufen (autonomes Pairing)")
simulateHttpResponse(201, json.encode({ status = "success", uid = SyncService:getState().uid }))
SyncService:tick()  -- pair() fertig -> Login-Retry (Versuch 2), Yield
simulateHttpResponse(200, json.encode({
    status = "success", session_token = "tok-123", expires_at = "2026-01-01T00:00:00Z"
}))
SyncService:tick()  -- Login fertig -> Dateien lesen -> Multipart-POST /upload, Yield
simulateHttpResponse(201, json.encode({ status = "success", image_id = "srv-uuid-1" }))
SyncService:tick()  -- Upload abgeschlossen
check(not SyncService:isBusy(), "Kette ist nach erfolgreichem Upload beendet")
check(SyncService:getState().paired == true, "Erfolgreicher Upload markiert den Zustand als verknuepft")
check(SyncService:isShowingQrOverlay(), "Nach Upload zeigt SyncService das Ergebnis-Overlay (QR+PIN, FR-007a)")

local lastConn = mockConnections[#mockConnections]
check(lastConn.lastPath == "/upload", "Letzter Request ging an /upload")
check(lastConn.lastBody:find('name="image_id"', 1, true) ~= nil and lastConn.lastBody:find("bild1", 1, true) ~= nil,
    "Multipart-Body enthaelt die lokale Bild-ID")
check(lastConn.lastBody:find("PDIRAWBYTES", 1, true) ~= nil, "Multipart-Body enthaelt die rohen PDI-Bytes")

section("SyncService: bereits verknuepftes Geraet laedt mit einem einzigen Login hoch (kein /pair-Aufruf)")
SyncService:dismissQrOverlay()
mockRawFiles["saves/bild1/sheet"] = "PDIRAWBYTES"
mockRawFiles["saves/bild1/frames.json"] = '{"frames":[]}'

local connectionsBeforeUpload = #mockConnections
SyncService:startSync("bild1")
SyncService:tick()  -- Login-Yield
simulateHttpResponse(200, json.encode({
    status = "success", session_token = "tok-124", expires_at = "2026-01-01T00:00:00Z"
}))
SyncService:tick()  -- Login fertig -> Upload-POST, Yield
simulateHttpResponse(201, json.encode({ status = "success", image_id = "srv-uuid-1b" }))
SyncService:tick()
check(#mockConnections == connectionsBeforeUpload + 2, "Genau 2 Requests (Login + Upload), kein zusaetzlicher /pair-Aufruf")
check(not SyncService:isShowingQrOverlay() and SyncService:getTransientStatusMessage() == "Uploaded: bild1",
    "Spec 014: wiederholter Upload (schon verknuepft) zeigt nur den Hinweis 'Uploaded: bild1', kein Vollbild")

section("SyncService: Login 400 (PIN passt nicht, Altlast) heilt sich ueber autonomes Re-Pair selbst")
SyncService:dismissQrOverlay()
SyncService:startSync("bild1")
SyncService:tick()  -- Login-Yield (Versuch 1)
simulateHttpResponse(400, "")
SyncService:tick()  -- 400 erkannt -> pair() gestartet (Self-Heal, research.md R12), Yield
local rePairConn = mockConnections[#mockConnections]
check(rePairConn.lastPath == "/pair", "Nach 400 wird automatisch neu gepairt statt aufzugeben")
simulateHttpResponse(201, json.encode({ status = "success", uid = SyncService:getState().uid }))
SyncService:tick()  -- Re-Pair fertig -> Login-Retry, Yield
simulateHttpResponse(200, json.encode({
    status = "success", session_token = "tok-125", expires_at = "2026-01-01T00:00:00Z"
}))
SyncService:tick()  -- Login fertig -> Upload-POST, Yield
simulateHttpResponse(201, json.encode({ status = "success", image_id = "srv-uuid-1c" }))
SyncService:tick()
check(not SyncService:isShowingQrOverlay() and SyncService:getTransientStatusMessage() == "Uploaded: bild1",
    "Nach Self-Heal + erfolgreichem Upload: Hinweis statt Vollbild (Geraet war schon verknuepft, Spec 014)")

section("SyncService: Login 429 (gesperrt) versucht KEIN Re-Pair, zeigt sofort eine Fehlermeldung")
SyncService:dismissQrOverlay()
local connectionsBefore429 = #mockConnections
SyncService:startSync("bild1")
SyncService:tick()
simulateHttpResponse(429, "")
SyncService:tick()
check(#mockConnections == connectionsBefore429 + 1, "429 loest KEINEN automatischen /pair-Aufruf aus (Sperre wuerde nicht behoben)")
check(not SyncService:isShowingQrOverlay(), "429 -> kein Ergebnis-Overlay")
check(not SyncService:isBusy(), "Operation ist nach der Fehlermeldung beendet")
check(SyncService:getTransientStatusMessage() ~= nil, "429 -> Statusmeldung gesetzt (Sperre)")

section("SyncService: /pair liefert 409 (uid_taken) -> klare Fehlermeldung statt Endlosschleife")
SyncService:dismissQrOverlay()
SyncService:startSync("bild1")
SyncService:tick()
simulateHttpResponse(404, "")
SyncService:tick()  -- 404 -> pair() gestartet
simulateHttpResponse(409, "")
SyncService:tick()  -- pair() liefert 409 -> Kette bricht mit klarer Fehlermeldung ab, kein Login-Retry
check(not SyncService:isBusy(), "Operation endet nach 409, kein unendlicher Retry")
check(not SyncService:isShowingQrOverlay(), "409 -> kein Ergebnis-Overlay")
local conflictMsg = SyncService:getTransientStatusMessage()
check(conflictMsg ~= nil, "409 -> Statusmeldung gesetzt (Device-ID-Konflikt)")

section("SelectionRoom: B-Taste schliesst das Ergebnis-Overlay")
SyncService:dismissQrOverlay()
-- Spec 014: Vollbild nur beim ERSTEN Verknuepfen -> paired zuruecksetzen
SyncService:saveState({ uid = SyncService:getState().uid, pin = SyncService:getState().pin })
SyncService:startSync("bild1")
SyncService:tick()
simulateHttpResponse(200, json.encode({
    status = "success", session_token = "tok-126", expires_at = "2026-01-01T00:00:00Z"
}))
SyncService:tick()
simulateHttpResponse(201, json.encode({ status = "success", image_id = "srv-uuid-1d" }))
SyncService:tick()
check(SyncService:isShowingQrOverlay(), "Vorbedingung: Overlay ist sichtbar")
SelectionRoom:handleBButton()
check(not SyncService:isShowingQrOverlay(), "B schliesst das Overlay")

section("SyncService: Statusanzeige vor jeder Verknuepfung")
SyncService:saveState({})
check(SyncService:getStatusText() == "not linked yet", "getStatusText ohne Verknuepfung")

-- ── SyncService: Upload-Fehlerpfade (Spec 004, US2, T022) ────────────────────

section("SyncService: Upload mit abgelaufenem Token (401) macht genau einen Retry")
SyncService:dismissQrOverlay()
SyncService:saveState({ uid = SyncService:getState().uid or SyncService:generateUid(), pin = SyncService:getState().pin or SyncService:generatePin(), paired = true })
mockRawFiles["saves/bild1/sheet"] = "PDIRAWBYTES2"
mockRawFiles["saves/bild1/frames.json"] = '{"frames":[]}'

SyncService:startSync("bild1")  -- Login gelingt sofort (Versuch 1), kein Re-Pair noetig
SyncService:tick()  -- Login (Versuch 1) bis Yield
simulateHttpResponse(200, json.encode({ status = "success", session_token = "tok-a", expires_at = "2026-01-01T00:00:00Z" }))
SyncService:tick()  -- Login fertig -> Upload-POST (Versuch 1) bis Yield
simulateHttpResponse(401, "")
SyncService:tick()  -- 401 erkannt -> sofortiger Retry -> Login (Versuch 2) bis Yield
simulateHttpResponse(200, json.encode({ status = "success", session_token = "tok-b", expires_at = "2026-01-01T00:00:00Z" }))
SyncService:tick()  -- Login fertig -> Upload-POST (Versuch 2) bis Yield
simulateHttpResponse(201, json.encode({ status = "success", image_id = "srv-uuid-2" }))
SyncService:tick()  -- Upload (Versuch 2) erfolgreich
check(not SyncService:isBusy(), "Nach erfolgreichem Retry ist die Operation beendet")
check(not SyncService:isShowingQrOverlay() and SyncService:getTransientStatusMessage() == "Uploaded: bild1",
    "Erfolgreicher Retry: Hinweis 'Uploaded: bild1' (schon verknuepft, Spec 014: kein Vollbild)")

section("SyncService: Netzwerkfehler beim Upload setzt pendingUpload")
SyncService:dismissQrOverlay()
SyncService:saveState({ uid = SyncService:getState().uid, pin = SyncService:getState().pin, paired = true })
mockRawFiles["saves/bild2/sheet"] = "X"
mockRawFiles["saves/bild2/frames.json"] = "{}"

SyncService:startSync("bild2")
SyncService:tick()  -- Login-Yield
simulateHttpResponse(200, json.encode({ status = "success", session_token = "tok-c", expires_at = "2026-01-01T00:00:00Z" }))
SyncService:tick()  -- Upload-POST-Yield
local abortedConn = mockConnections[#mockConnections]
abortedConn.errorMsg = "connection lost"
if abortedConn.onClosed then abortedConn.onClosed() end
SyncService:tick()
check(SyncService:getState().pendingUpload ~= nil, "Netzwerkfehler setzt pendingUpload (research.md R8)")
check(SyncService:getState().pendingUpload.imageId == "bild2", "pendingUpload verweist auf das betroffene Bild")

section("SyncService: Upload-Limit erreicht (403) zeigt eindeutige Meldung statt generischem Fehler (Spec 007, R6)")
SyncService:dismissQrOverlay()
SyncService:saveState({ uid = SyncService:getState().uid, pin = SyncService:getState().pin, paired = true })
mockRawFiles["saves/bild3/sheet"] = "X"
mockRawFiles["saves/bild3/frames.json"] = "{}"

SyncService:startSync("bild3")
SyncService:tick()  -- Login-Yield
simulateHttpResponse(200, json.encode({ status = "success", session_token = "tok-d", expires_at = "2026-01-01T00:00:00Z" }))
SyncService:tick()  -- Upload-POST-Yield
simulateHttpResponse(403, "")
SyncService:tick()  -- 403 erkannt -> kein Retry, sofortige Statusanzeige
check(not SyncService:isBusy(), "403 beendet die Operation ohne Retry (anders als 401)")
check(SyncService:getTransientStatusMessage() == "Upload limit reached (12 images)",
    "403 zeigt eine von 'Upload failed' unterscheidbare Meldung, nicht den generischen else-Zweig")

-- ── ImageStoreCodec: reine Helfer (kein gfx noetig) ──────────────────────────

section("ImageStoreCodec: Sheet-Geometrie")
dofile("Source/ImageStoreCodec.lua")

local x, y = ImageStoreCodec.tileIndexToPosition(1)
check(x == 0 and y == 0, "Tile 1 liegt bei (0,0)")
x, y = ImageStoreCodec.tileIndexToPosition(26)
check(x == 0 and y == 16, "Tile 26 beginnt Zeile 2 (0,16)")
check(ImageStoreCodec.positionToTileIndex(0, 16, 25) == 26, "positionToTileIndex ist Umkehrfunktion")

local w, h = ImageStoreCodec.getSheetDimensions(2)
check(w == 32 and h == 16, "2 Tiles -> 32x16-Sheet")
w, h = ImageStoreCodec.getSheetDimensions(26)
check(w == 400 and h == 32, "26 Tiles -> 400x32-Sheet (2 Zeilen)")

local ft = ImageStoreCodec.createFramesTable("name", { {} }, 2)
check(ft.version == 1 and ft.tileCount == 2 and #ft.frames == 0,
    "createFramesTable verwirft Frames mit falscher Laenge")

section("ImageStoreCodec: Basistiles (1=Weiss, 2=Schwarz) immer garantiert")
-- Extremfall: gar kein Sheet, tileCount 0 — Malen muss trotzdem moeglich sein
local it = ImageStoreCodec.sliceSheetToImagetable(nil, 0)
local t1, t2 = it:getImage(1), it:getImage(2)
check(t1 ~= nil and t1:sample(0, 0) ~= "black", "Index 1 ist ein weisses Tile")
check(t2 ~= nil and t2:sample(0, 0) == "black", "Index 2 ist ein schwarzes Tile")

-- Sheet kleiner als tileCount: fehlende Tiles fallen auf Weiss zurueck
local tinySheet = newMockImage(16, 16, "white")
local it2 = ImageStoreCodec.sliceSheetToImagetable(tinySheet, 5)
check(it2:getImage(2) ~= nil and it2:getImage(2):sample(0, 0) == "black",
    "Basistile Schwarz auch bei zu kleinem Sheet")
check(it2:getImage(5) ~= nil, "Luecken werden mit Weiss-Tiles gefuellt")

section("ImageStoreCodec: Tile-Bereinigung beim Speichern (Spec 009, FR-001..004)")

-- Baut eine Mock-Imagetable mit n unterscheidbaren Tiles — jedes Tile
-- traegt einen eigenen "Fingerabdruck" (tag), damit sich nach dem Remap
-- pruefen laesst, ob wirklich derselbe Inhalt an der neuen Position liegt
-- (image:draw() ist in diesem Mock ein No-op, echte Pixelkopien sind daher
-- nicht beobachtbar — tag ist das mock-taugliche Aequivalent)
local function buildTaggedImagetable(n)
    local it = playdate.graphics.imagetable.new(n)
    for i = 1, n do
        local img = newMockImage(16, 16, "white")
        img.tag = i
        it:setImage(i, img)
    end
    return it
end

-- Fall 1: Ein in keinem Frame mehr referenziertes Tile (Index 4) wird
-- entfernt; verbleibende Positionen zeigen nach dem Remap weiterhin auf
-- denselben Inhalt (data-model.md Abschnitt 1, Beispieltabelle)
do
    local it = buildTaggedImagetable(5) -- 1=Weiss,2=Schwarz,3,4,5
    local frames = { { 1, 3, 5, 1 } } -- Tile 4 wird nirgends referenziert
    local newIt, newFrames, newCount = ImageStoreCodec.pruneUnusedTiles(it, frames, 5)
    check(newCount == 4, "Ungenutztes Tile entfernt -> 4 statt 5 verbleibende Tiles")
    check(newIt:getImage(1).tag == 1, "Index 1 (Weiss) bleibt an Position 1")
    check(newIt:getImage(2).tag == 2, "Index 2 (Schwarz) bleibt an Position 2")
    check(newIt:getImage(3).tag == 3, "Tile 3 bleibt an Position 3")
    check(newIt:getImage(4).tag == 5, "Tile 5 rueckt auf Position 4 (Index 4 entfaellt)")
    check(newFrames[1][2] == 3, "Frame-Position zeigt weiterhin auf Tile 3 (unveraenderter Index)")
    check(newFrames[1][3] == 4, "Frame-Position auf vormals Tile 5 zeigt jetzt auf den neuen Index 4")
end

-- Fall 2: Ein Bild, das ausschliesslich Weiss/Schwarz nutzt, behaelt
-- trotzdem genau 2 Tiles (Basistiles werden nie entfernt)
do
    local it = buildTaggedImagetable(2)
    local frames = { { 1, 1, 1, 2 } }
    local _, _, newCount = ImageStoreCodec.pruneUnusedTiles(it, frames, 2)
    check(newCount == 2, "Nur Basistiles genutzt -> bleibt bei 2 Tiles")
end

-- Fall 2b: Selbst wenn KEIN Frame jemals Schwarz referenziert, bleibt das
-- Schwarz-Basistile (Index 2) erhalten
do
    local it = buildTaggedImagetable(2)
    local frames = { { 1, 1, 1, 1 } }
    local newIt, _, newCount = ImageStoreCodec.pruneUnusedTiles(it, frames, 2)
    check(newCount == 2, "Basistile Schwarz bleibt erhalten, auch wenn nirgends referenziert")
    check(newIt:getImage(2) ~= nil, "Schwarz-Basistile (Index 2) weiterhin vorhanden")
end

-- Fall 3: Regressionstest gegen ImageStore.createImage()s Neubild-Muster
-- (1 Frame, alle 375 Positionen = Index 1, tileCount = 2) — die Invariante
-- tileCount >= 2 darf NICHT auf 1 kollabieren (research.md R2)
do
    local it = buildTaggedImagetable(2)
    local frameData = {}
    for i = 1, 375 do frameData[i] = 1 end
    local _, _, newCount = ImageStoreCodec.pruneUnusedTiles(it, { frameData }, 2)
    check(newCount == 2, "Neubild-Muster (nur Index 1 referenziert) liefert tileCount=2, nicht 1")
end

-- Fall 4: Integrations-Round-Trip ueber die echte newSaveOperation()-
-- Coroutine (nicht nur die reine Funktion) — verifiziert, dass Phase 1
-- ("Dedup") tatsaechlich in den nachfolgenden Phasen ankommt: die
-- geschriebene frames.json traegt den bereinigten tileCount und die
-- remappten Indizes. Echte Pixel-Rekonstruktion ueber Sheet-Compose ->
-- PDI-Schreiben -> Slicing ist mit diesem Mock nicht sinnvoll pruefbar
-- (image:draw() ist ueberall in dieser Datei ein No-op) — das betrifft
-- alle Tests dieser Datei, nicht nur diesen, daher wird hier bewusst auf
-- Metadaten-Ebene (tileCount + Frame-Indizes) geprueft.
do
    local it = buildTaggedImagetable(5)
    local frameData = {}
    for i = 1, 375 do frameData[i] = 1 end
    frameData[1] = 3 -- referenziert Tile 3
    frameData[2] = 5 -- referenziert Tile 5 (Tile 4 bleibt ungenutzt)
    local imageData = {
        id = "prune-roundtrip-test",
        name = "prune-roundtrip-test",
        imagetable = it,
        frames = { frameData },
        hashIndex = {},
    }

    local co = ImageStoreCodec.newSaveOperation(imageData)
    while coroutine.status(co) ~= "dead" do
        local ok, err = coroutine.resume(co)
        check(ok, "newSaveOperation() laeuft ohne Fehler durch: " .. tostring(err))
    end

    -- Spec 010: newSaveOperation() schreibt jetzt v1.1 (verschachtelte Ebenen).
    -- Ein flach uebergebenes imageData.frames wird je Frame zur Basisebene
    -- "Layer 1" gewrappt; die Positionen liegen in frames[f].layers[1].positions.
    local saved = datastoreFiles["saves/prune-roundtrip-test/frames"]
    check(saved ~= nil, "frames.json wurde geschrieben")
    check(saved and saved.version == "1.1", "frames.json traegt version 1.1 (Spec 010)")
    check(saved and saved.tileCount == 4, "gespeicherter tileCount spiegelt die Bereinigung wider (4 statt 5)")
    local baseLayer = saved and saved.frames[1] and saved.frames[1].layers[1]
    check(baseLayer ~= nil and #baseLayer.positions == 375,
        "Frame 1 hat genau eine Basisebene mit 375 Positionen")
    check(baseLayer and baseLayer.positions[1] == 3, "Position 1 zeigt weiterhin auf Tile 3 (unveraenderter Index)")
    check(baseLayer and baseLayer.positions[2] == 4, "Position 2 zeigt jetzt auf den neuen Index 4 (vormals Tile 5)")
    check(datastoreImages["saves/prune-roundtrip-test/sheet"] ~= nil, "sheet.pdi wurde geschrieben (Bilddaten-Phase erreicht)")
end

-- ── PixelRoom: Pencil-Strich (A toggelt Malen/Radieren) ─────────────────────

section("PixelRoom: A-Strich malt einen Wert statt zu invertieren")
dofile("Source/PixelRoom.lua")

local receivedTile = nil
local zoomMock = {
    setNewTile = function(self, t) receivedTile = t end,
    updateExistingTile = function(self, t) receivedTile = t end,
}
PixelRoom:init(noop, zoomMock)

-- weisses Ausgangs-Tile (sample liefert nie kColorBlack)
PixelRoom:setCurrentTile({ sample = function() return 0 end }, 1)
PixelRoom:entered()

local handler = PixelRoom:inputHandler()

-- Strich 1: A auf weissem Pixel (9,9) -> malt Schwarz; Bewegung mit
-- gehaltenem A malt (10,9) ebenfalls schwarz (kein Invertieren)
heldButtons[playdate.kButtonA] = true
handler.AButtonDown()
handler.rightButtonDown()
handler.rightButtonUp()
handler.AButtonUp()

-- Strich 2: A auf dem jetzt schwarzen Pixel (10,9) -> Radierer (Weiss)
handler.AButtonDown()
handler.AButtonUp()
heldButtons[playdate.kButtonA] = false

PixelRoom:commitForTerminate()
check(receivedTile ~= nil, "commit liefert ein Tile-Bild")
-- gridState[row][col] -> drawPixel(col-1, row-1); Start-Selektion ist (9,9)
check(receivedTile.pixels["8,8"] == true, "Pixel (9,9) ist schwarz gemalt")
check(receivedTile.pixels["9,8"] == nil, "Pixel (10,9) wurde vom 2. Strich radiert")

-- ── PixelRoom: Rotation per Crank-Volldrehung (Spec 008 US2, AD-036) ────────

section("PixelRoom: volle Kurbelumdrehung rotiert das Tile exakt um 90 Grad")

local rotatedReceivedTile = nil
local zoomMock2 = {
    setNewTile = function(self, t) rotatedReceivedTile = t end,
    updateExistingTile = function(self, t) rotatedReceivedTile = t end,
}
PixelRoom:init(noop, zoomMock2)

-- Asymmetrisches Testmuster: genau ein schwarzes Pixel oben links (0,0)
local cornerTile = newMockImage(16, 16, "white")
cornerTile.pixels["0,0"] = true
PixelRoom:setCurrentTile(cornerTile, 1)
PixelRoom:entered()

heldButtons[playdate.kButtonB] = false
crankChangeValue = 0
crankTicksValue = 0

-- Teildrehung (270 Grad) darf noch keine Rotation ausloesen (FR-007)
crankChangeValue = 270
PixelRoom:update()
crankChangeValue = 0
PixelRoom:commitForTerminate()
check(rotatedReceivedTile.pixels["0,0"] == true, "270 Grad (Teildrehung): Bild unveraendert (FR-007)")

-- Weitere 90 Grad (360 gesamt) -> genau eine 90-Grad-Drehung im Uhrzeigersinn
crankChangeValue = 90
PixelRoom:update()
crankChangeValue = 0
PixelRoom:commitForTerminate()
check(rotatedReceivedTile.pixels["15,0"] == true, "Volle Umdrehung vorwaerts: oben-links wandert nach oben-rechts (FR-005)")
check(rotatedReceivedTile.pixels["0,0"] == nil, "Urspruengliche Position ist nicht mehr schwarz")

-- Drei weitere volle Umdrehungen vorwaerts (insgesamt 4 seit Start) ergeben
-- wieder exakt das Ausgangsbild (Rundlauf ueber 360 Grad, SC-004)
for i = 1, 3 do
    crankChangeValue = 360
    PixelRoom:update()
    crankChangeValue = 0
end
PixelRoom:commitForTerminate()
check(rotatedReceivedTile.pixels["0,0"] == true, "Vier volle Umdrehungen vorwaerts: wieder exakt das Ausgangsbild (SC-004)")

-- Volle Rueckwaertsdrehung rotiert symmetrisch gegen den Uhrzeigersinn (FR-006)
crankChangeValue = -360
PixelRoom:update()
crankChangeValue = 0
PixelRoom:commitForTerminate()
check(rotatedReceivedTile.pixels["0,15"] == true, "Volle Rueckwaertsdrehung: oben-links wandert nach unten-links (FR-006)")

crankChangeValue = 0
crankTicksValue = 0

-- Regressionsschutz: B+Crank-Zoomkette bleibt unveraendert funktionsfaehig
-- (Contract PR-01 - pro update() genau eine Crank-Lese-API). Zusaetzlich
-- (Fifth Round): die echte B-Halten-Zoom-Out-Geste beginnt mit BButtonDown
-- und darf KEINEN Pixel ins Tile schreiben — frueher hinterliess sie beim
-- Loslassen einen "stray" Pixel (auf der Basisebene wurde der Eck-Pixel
-- sogar radiert).
local switchedTo = nil
PixelRoom:init(function(room) switchedTo = room end, zoomMock2)
PixelRoom:setCurrentTile(cornerTile, 1)  -- Basisebene, ein Eck-Pixel bei (0,0)
PixelRoom:entered()
local zoRegH = PixelRoom:inputHandler()
for b in pairs(heldButtons) do heldButtons[b] = nil end
for _ = 1, 16 do zoRegH.leftButtonDown(); zoRegH.leftButtonUp() end  -- Cursor -> Spalte 1
for _ = 1, 16 do zoRegH.upButtonDown(); zoRegH.upButtonUp() end      -- Cursor -> Zeile 1 (Pixel 0,0)
heldButtons[playdate.kButtonB] = true
zoRegH.BButtonDown()          -- die echte Geste startet mit dem B-Down
crankTicksValue = -4
PixelRoom:update()
zoRegH.BButtonUp()
check(switchedTo == zoomMock2, "B+Crank (-4 Ticks): Zoom-Out weiterhin ausgeloest (Contract PR-01 Regressionsschutz)")
check(rotatedReceivedTile.pixels["0,0"] == true,
    "B-Halten-Zoom-Out committet das Tile unveraendert (Eck-Pixel bleibt, kein Radieren)")
check(rotatedReceivedTile.pixels["0,1"] == nil and rotatedReceivedTile.pixels["1,0"] == nil,
    "B-Halten-Zoom-Out malt keinen stray Pixel am Cursor (Fifth Round)")
crankTicksValue = 0
heldButtons[playdate.kButtonB] = false

-- ── PixelRoom: Transparenz (Spec 010, US2) ─────────────────────────────────

-- Bewegt den PixelRoom-Cursor deterministisch nach oben-links (Zelle 1,1 ->
-- Pixel "0,0"); der Selektionszustand des gridView ueberlebt sonst aus
-- vorherigen Testabschnitten.
local function pixelCursorToOrigin(h)
    for _ = 1, 16 do h.leftButtonDown(); h.leftButtonUp() end
    for _ = 1, 16 do h.upButtonDown(); h.upButtonUp() end
end

section("PixelRoom: 'Nicht-Tinte'-Zustand ist ebenenabhaengig, nur A malt (Spec 010, US2, 6. Runde)")
local tpTile = nil
local tpZoom = { setNewTile = function(_, t) tpTile = t end, updateExistingTile = function(_, t) tpTile = t end }
local T = PixelTransparency.TRANSPARENT

-- OBERE Ebene: offState = TRANSPARENT. Ausgangszustand einer noch nicht
-- gemalten oberen Ebene ist transparent (Spec 010 US2/Fix); A durchlaeuft
-- den 3-Zustands-Zyklus Tinte -> weiss -> transparent -> Tinte; B malt NICHT.
PixelRoom:init(noop, tpZoom)
PixelRoom:setCurrentTile({ sample = function() return "clear" end }, 1, T)
PixelRoom:entered()
local tph = PixelRoom:inputHandler()
for b in pairs(heldButtons) do heldButtons[b] = nil end
crankChangeValue = 0; crankTicksValue = 0
pixelCursorToOrigin(tph)

tph.AButtonDown(); tph.AButtonUp()
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "black", "obere Ebene: A auf transparentem (leerem) Pixel -> Tinte")

-- B malt NICHT mehr (frueher FR-007): ein B-Tipp laesst das Pixel unveraendert.
tph.BButtonDown(); tph.BButtonUp()
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "black", "obere Ebene: B-Tipp auf Tinte ist folgenlos (B malt nicht)")

tph.AButtonDown(); tph.AButtonUp()
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "white", "obere Ebene: A auf Tinte -> weiss (3-Zustands-Zyklus, 6. Runde)")

tph.AButtonDown(); tph.AButtonUp()
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "clear", "obere Ebene: A auf weiss -> transparent")

tph.AButtonDown(); tph.AButtonUp()
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "black", "obere Ebene: A auf transparent -> wieder Tinte (Zyklus geschlossen)")

-- BASISEBENE: offState = EMPTY (Default). A toggelt Tinte <-> weiss (2 Zustaende,
-- keine Transparenz auf der Basisebene); B malt NICHT.
PixelRoom:setCurrentTile({ sample = function() return "white" end }, 1)  -- kein offStateCode -> EMPTY
PixelRoom:entered()
local bh = PixelRoom:inputHandler()
pixelCursorToOrigin(bh)
bh.AButtonDown(); bh.AButtonUp()   -- weiss -> Tinte
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "black", "Basisebene: A auf weiss -> Tinte")
bh.BButtonDown(); bh.BButtonUp()   -- B-Tipp: folgenlos
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "black", "Basisebene: B-Tipp auf Tinte ist folgenlos (B malt nicht)")
bh.AButtonDown(); bh.AButtonUp()   -- Tinte -> weiss
PixelRoom:commitForTerminate()
check(tpTile:sample(0, 0) == "white", "Basisebene: A auf Tinte -> radiert nach weiss")

section("PixelRoom: 3-Zustands-Strich + Ruecklesen aus dem Tile (Spec 010, US2, 6. Runde)")
local strokeTile = nil
local strokeZoom = { setNewTile = function(_, t) strokeTile = t end, updateExistingTile = function(_, t) strokeTile = t end }
PixelRoom:init(noop, strokeZoom)
PixelRoom:setCurrentTile({ sample = function() return "clear" end }, 1, T)   -- obere Ebene, transparenter Ausgangszustand
PixelRoom:entered()
local sh = PixelRoom:inputHandler()
for b in pairs(heldButtons) do heldButtons[b] = nil end
pixelCursorToOrigin(sh)

-- Erst Tinte ueber 3 Zellen malen.
heldButtons[playdate.kButtonA] = true
sh.AButtonDown()
sh.rightButtonDown(); sh.rightButtonUp()
sh.rightButtonDown(); sh.rightButtonUp()
sh.AButtonUp()
heldButtons[playdate.kButtonA] = false
PixelRoom:commitForTerminate()
check(strokeTile:sample(0, 0) == "black" and strokeTile:sample(1, 0) == "black"
    and strokeTile:sample(2, 0) == "black", "A gehalten + Bewegung malt einen Tinten-Strich")

pixelCursorToOrigin(sh)   -- Cursor zurueck auf (0,0) = Tinte -> Strichwert = naechster Zyklus-Wert (weiss)
heldButtons[playdate.kButtonA] = true
sh.AButtonDown()
sh.rightButtonDown(); sh.rightButtonUp()
sh.rightButtonDown(); sh.rightButtonUp()
sh.AButtonUp()
heldButtons[playdate.kButtonA] = false
PixelRoom:commitForTerminate()
check(strokeTile:sample(0, 0) == "white" and strokeTile:sample(1, 0) == "white"
    and strokeTile:sample(2, 0) == "white", "A gehalten auf Tinte + Bewegung malt den Strich weiss (3-Zustands-Zyklus)")

pixelCursorToOrigin(sh)   -- Cursor zurueck auf (0,0) = weiss -> Strichwert = transparent
heldButtons[playdate.kButtonA] = true
sh.AButtonDown()
sh.rightButtonDown(); sh.rightButtonUp()
sh.rightButtonDown(); sh.rightButtonUp()
sh.AButtonUp()
heldButtons[playdate.kButtonA] = false
PixelRoom:commitForTerminate()
check(strokeTile:sample(0, 0) == "clear" and strokeTile:sample(1, 0) == "clear"
    and strokeTile:sample(2, 0) == "clear", "A gehalten auf weiss + Bewegung malt den Strich transparent")

-- Ruecklesen: ein Tile mit transparentem Pixel laedt als TRANSPARENT-Zelle
local reload = newMockImage(16, 16, "white")
reload.pixels["3,3"] = "clear"
PixelRoom:setCurrentTile(reload, 1, T)
PixelRoom:commitForTerminate()
check(strokeTile:sample(3, 3) == "clear", "setCurrentTile liest kColorClear als transparente Zelle zurueck (Round-Trip)")

-- Dedup: opakes vs. transparentes Tile hashen unterschiedlich (spec.md:104)
local opaqueOnly = newMockImage(16, 16, "white"); opaqueOnly.pixels["0,0"] = true
local transpToo = newMockImage(16, 16, "white"); transpToo.pixels["0,0"] = true; transpToo.pixels["1,1"] = "clear"
check(ImageStoreCodec.hashTile(opaqueOnly) ~= ImageStoreCodec.hashTile(transpToo),
    "Tile mit zusaetzlichem transparentem Pixel dedupliziert getrennt")

-- ── ZoomRoom: Subpixel-Rendering unbearbeiteter Zellen (Spec 006 US1, R2) ────

section("ZoomRoom: unbearbeitete Zelle zeigt vier echte Subpixel-Werte")
dofile("Source/PencilCursor.lua")
dofile("Source/ZoomRoom.lua")

ZoomRoom:init(noop, {}, { applyTileEdits = noop })

-- Gemischtes 2x2-Quellmuster an der Cursor-Zelle (12,12 -> Slot (2,2),
-- lokale Zelle (4,4) -> Pixel (6,6)): schwarz/weiss diagonal
local mixedTile = newMockImage(16, 16, "white")
mixedTile.pixels["6,6"] = true
mixedTile.pixels["7,7"] = true

local ctxSlots = {}
for sr = 1, 3 do
    ctxSlots[sr] = {}
    for sc = 1, 3 do
        if sr == 2 and sc == 2 then
            ctxSlots[sr][sc] = { oob = false, originalImage = mixedTile }
        else
            ctxSlots[sr][sc] = { oob = true }
        end
    end
end
local ctxGridState = {}
for r = 1, 24 do
    ctxGridState[r] = {}
    for c = 1, 24 do
        ctxGridState[r][c] = false
    end
end

ZoomRoom:setFromEditorContext({ slots = ctxSlots, gridState = ctxGridState, showGrid = true, imageData = {} })

local function fillColorAt(x, y, w, h)
    local color = nil
    for _, f in ipairs(mockScreenFillCalls) do
        if f.x == x and f.y == y and f.w == w and f.h == h then color = f.color end
    end
    return color
end

mockScreenFillCalls = {}
ZoomRoom:update()  -- needsRedraw ist nach setFromEditorContext true -> drawGrid()

-- Bildschirmzelle (12,12): x = OFFSET_X(80) + 11*CELL_SIZE(10) = 190, y = 110
check(fillColorAt(190, 110, 5, 5) == "black", "Subpixel oben-links (Quellpixel 6,6) ist schwarz")
check(fillColorAt(195, 110, 5, 5) == "white", "Subpixel oben-rechts (Quellpixel 7,6) ist weiss")
check(fillColorAt(190, 115, 5, 5) == "white", "Subpixel unten-links (Quellpixel 6,7) ist weiss")
check(fillColorAt(195, 115, 5, 5) == "black", "Subpixel unten-rechts (Quellpixel 7,7) ist schwarz")

-- Nach einem simulierten Malstrich auf derselben Zelle wird sie einfarbig
-- (kein Rueckfall in die Quadranten-Darstellung, FR-008)
local zoomHandler = ZoomRoom:inputHandler()
zoomHandler.AButtonDown()
zoomHandler.AButtonUp()

mockScreenFillCalls = {}
ZoomRoom:update()

check(fillColorAt(190, 110, 5, 5) == nil, "Nach Bearbeitung: keine 5x5-Subpixel-Fills mehr an der Zelle")
check(fillColorAt(190, 110, 10, 10) ~= nil, "Nach Bearbeitung: Zelle ist ein einzelner 10x10-Block")

-- ── ZoomRoom: Hintergrund-Cache statt Vollbild-Neuzeichnung (Spec 008 US1, AD-035) ──

section("ZoomRoom: Redraw-Cache invalidiert sich nur bei Kontextwechsel, nicht bei Cursorbewegung")

local zoomHandler2 = ZoomRoom:inputHandler()

-- Sauberer Ausgangszustand: frischer Kontextwechsel setzt gridState komplett
-- zurueck (kein Uebertrag der Bearbeitung aus der vorherigen Testsektion)
-- und erzwingt einen vollen Cache-Rebuild.
ZoomRoom:setFromEditorContext({ slots = ctxSlots, gridState = ctxGridState, showGrid = true, imageData = {} })
mockScreenFillCalls = {}
ZoomRoom:update()

-- Reine Cursorbewegung ohne Malen darf KEINE einzige Zell-Neuzeichnung
-- ausloesen - der Cache wurde gerade eben frisch gebaut, nichts ist editiert.
mockScreenFillCalls = {}
zoomHandler2.rightButtonDown()
zoomHandler2.rightButtonUp()
ZoomRoom:update()
check(#mockScreenFillCalls == 0, "Reine Cursorbewegung ohne jede Bearbeitung loest keine einzige Zell-Neuzeichnung aus (FR-002/003)")

-- Ein Malstrich redrawt genau die eine betroffene Zelle (changedCells-Overlay,
-- FR-002) statt das gesamte 24x24-Raster neu zu berechnen.
mockScreenFillCalls = {}
zoomHandler2.AButtonDown()
zoomHandler2.AButtonUp()
ZoomRoom:update()
check(#mockScreenFillCalls == 1, "Malstrich loest genau EINEN Fill-Aufruf aus - nur die geaenderte Zelle, nicht das gesamte Raster (AD-035)")

-- Regressionstest fuer den gemeldeten Bug: ein WEITERER Redraw OHNE neues
-- Malen (z.B. reine Cursorbewegung) darf die bereits gemalte Zelle NICHT
-- wieder auf den (veralteten) Cache-Stand zurueckfallen lassen. Vorher wurde
-- changedCells faelschlich nach JEDEM Redraw geleert, obwohl der Cache selbst
-- die Aenderung nie erfahren hat - die Zelle verschwand beim naechsten
-- Redraw wieder, bis man den Zoom Room verliess und neu betrat.
mockScreenFillCalls = {}
zoomHandler2.leftButtonDown()
zoomHandler2.leftButtonUp()
ZoomRoom:update()
check(fillColorAt(200, 110, 10, 10) ~= nil, "Bereits gemalte Zelle bleibt auch bei einem SPAETEREN Redraw ohne neues Malen sichtbar (Bugfix Redraw-Cache)")
check(fillColorAt(200, 110, 5, 5) == nil, "...und faellt dabei nicht zurueck in die unbearbeitete Subpixel-Darstellung")

-- setNewTile() (Rueckkehr aus dem PixelRoom) MUSS den Cache invalidieren -
-- der naechste Redraw baut wieder das volle Raster (>100 statt 1 Fill-Aufruf).
mockScreenFillCalls = {}
ZoomRoom:setNewTile(newMockImage(16, 16, "white"))
ZoomRoom:update()
check(#mockScreenFillCalls > 100, "setNewTile() invalidiert den Hintergrund-Cache und erzwingt einen vollstaendigen Neuaufbau (Contract ZR-02)")

-- ── EditorRoom: Setup-Helfer (Spec 006 US2-US5) ──────────────────────────────

dofile("Source/TileOrder.lua")     -- Spec 013: vor EditorRoom (import ist hier ein No-op)
dofile("Source/EditorRoom.lua")

local editorSwitchedTo = nil
EditorRoom:init(function(room) editorSwitchedTo = room end, ZoomRoom, {})

section("EditorRoom: buildPauseMenuImage() liefert nil ohne geladenes Bild")
check(EditorRoom:buildPauseMenuImage() == nil, "Kein imageData geladen -> nil (Contract Abschnitt 4)")

local function makeFrame(fillIndex)
    local frame = {}
    for i = 1, 375 do frame[i] = fillIndex end
    return frame
end

-- Treibt setImage()+entered()+update()-Kette bis zum fertigen Laden synchron
-- durch: ImageStoreCodec.newLoadOperation hat 4 Yields + finalen Return, also
-- GENAU 5 RoomOperation:resume()-Aufrufe (= 5 EditorRoom:update()). Bewusst
-- KEIN "getImageData() ~= nil"-Abbruch: bei einem zweiten/dritten Laden in
-- derselben Testsuite ist imageData vom VORHERIGEN Bild bereits nicht-nil,
-- bevor der neue Ladevorgang ueberhaupt gestartet wurde — das wuerde die
-- Schleife sofort verlassen, ohne den neuen Ladevorgang je zu resumen.
local function loadEditorImageForTest(id, framesArray, tileCount, name)
    datastoreFiles["saves/" .. id .. "/frames"] = { frames = framesArray, tileCount = tileCount, name = name }
    datastoreImages["saves/" .. id .. "/sheet"] = newMockImage(16, 16, "white")
    EditorRoom:setImage(id)
    EditorRoom:entered()
    for _ = 1, 5 do
        EditorRoom:update()
    end
end

-- ── Steuerungs-Redesign (Spec 010): Frame-Wechsel via B + Links/Rechts ─────

section("EditorRoom: Frame-Wechsel via B + Links/Rechts, NICHT mehr per Crank (Spec 010)")
loadEditorImageForTest("crankTest", { makeFrame(1), makeFrame(2), makeFrame(3) }, 3, "crank-test")
check(EditorRoom:getImageData() ~= nil, "Vorbedingung: Bild mit 3 Frames geladen")
check(mockLastTilemap.lastFrame[1] == 1, "Vorbedingung: Frame 1 aktiv")

local crankNavH = EditorRoom:inputHandler()

-- Kurbel OHNE B wechselt keinen Frame mehr (jetzt Tile-Picker)
crankChangeValue = 720
EditorRoom:update()
crankChangeValue = 0
check(mockLastTilemap.lastFrame[1] == 1, "zwei Kurbelumdrehungen ohne B -> Frame unveraendert (kein Frame-Cyclen per Crank)")

heldButtons[playdate.kButtonB] = true
crankNavH.rightButtonDown(); crankNavH.rightButtonUp()
check(mockLastTilemap.lastFrame[1] == 2, "B + Rechts -> Frame 2")
crankNavH.rightButtonDown(); crankNavH.rightButtonUp()
check(mockLastTilemap.lastFrame[1] == 3, "B + Rechts nochmal -> Frame 3")
crankNavH.leftButtonDown(); crankNavH.leftButtonUp()
check(mockLastTilemap.lastFrame[1] == 2, "B + Links -> zurueck zu Frame 2")

-- B + Rechts am letzten Frame haengt einen neuen Frame an (einzige Anlage-Geste)
crankNavH.rightButtonDown(); crankNavH.rightButtonUp()   -- -> Frame 3
crankNavH.rightButtonDown(); crankNavH.rightButtonUp()   -- -> neuer Frame 4 (Kopie)
check(#EditorRoom:getImageData().frameLayers == 4, "B + Rechts am Ende legt einen neuen Frame an")
heldButtons[playdate.kButtonB] = false

-- Regressionsschutz (CR-01): B+Crank-Zoomkette bleibt unveraendert
heldButtons[playdate.kButtonB] = true
crankTicksValue = 4  -- ZOOM_TICK_THRESHOLD
editorSwitchedTo = nil
EditorRoom:update()
check(editorSwitchedTo == ZoomRoom, "B+Crank (4 Ticks): Zoomkette weiterhin ausgeloest (CR-01 Regressionsschutz)")
heldButtons[playdate.kButtonB] = false
crankTicksValue = 0

-- ── US3: Bauchbinde-Sichtbarkeit/-Seite (T009, research.md R3, CR-02/CR-03) ──

section("EditorRoom: Bauchbinde blendet nach 5s Inaktivitaet aus und weicht dem Cursor aus (Spec 006 US3, R3)")
mockTimeMs = 1000

local function bandFillEntry()
    for _, f in ipairs(mockScreenFillCalls) do
        if f.h == 22 then return f end
    end
    return nil
end

-- Reset VOR dem Laden: der letzte der 5 Lade-Updates zeichnet bereits die
-- (sichtbare) Bauchbinde, ein weiterer update()-Aufruf ohne Zustandsaenderung
-- wuerde wegen needsRedraw==false gar nicht mehr neu zeichnen.
mockScreenFillCalls = {}
loadEditorImageForTest("bauchbindeTest", { makeFrame(1) }, 2, "bb-test")
check(bandFillEntry() ~= nil, "Direkt nach dem Laden: Bauchbinde sichtbar")
check(bandFillEntry().x == 348, "Cursor links (Start x=1): Bauchbinde rechts (CR-03)")

mockTimeMs = mockTimeMs + 5001
mockScreenFillCalls = {}
EditorRoom:update()
check(bandFillEntry() == nil, "Nach 5s Inaktivitaet ohne jede Eingabe: Bauchbinde ausgeblendet (FR-001)")

local editorHandler = EditorRoom:inputHandler()
editorHandler.AButtonDown()
editorHandler.AButtonUp()
mockScreenFillCalls = {}
EditorRoom:update()
check(bandFillEntry() ~= nil, "Nach Eingabe (A-Druck): Bauchbinde sofort wieder sichtbar (FR-002)")

for _ = 1, 24 do
    editorHandler.rightButtonDown()
end
mockScreenFillCalls = {}
EditorRoom:update()
check(bandFillEntry().x == 4, "Cursor rechts (x=25): Bauchbinde links (CR-03, invers zur Cursorposition)")

-- Regressionstest (T029-Architektur-Review, CR-02): B-Druck ALLEIN (ohne
-- Crank-Bewegung, ohne Release) muss ebenfalls als Aktivitaet zaehlen —
-- sonst wuerde langes B-Halten ohne Kurbelbewegung die Bauchbinde faelschlich
-- ausblenden lassen, obwohl pipette() (B-Release) noch gar nicht gelaufen ist
mockTimeMs = mockTimeMs + 5001
mockScreenFillCalls = {}
EditorRoom:update()
check(bandFillEntry() == nil, "Vorbedingung: erneut 5s ohne Eingabe -> Bauchbinde wieder ausgeblendet")

editorHandler.BButtonDown()
mockScreenFillCalls = {}
EditorRoom:update()
check(bandFillEntry() ~= nil, "B-Druck ALLEIN (kein Release, keine Kurbel) zaehlt bereits als Aktivitaet (CR-02)")
editorHandler.BButtonUp()

-- ── Spec 010 Eighth Round: konsolidierte Overlay-Leiste (FR-028 / SC-008) ──

section("EditorRoom: Overlay-Leiste liegt dem Cursor abgewandt und verdeckt die Cursor-Zelle nie (Spec 010, FR-028/SC-008)")

local GRID_ROWS_T = 15
local function rectsIntersect(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w
       and a.y < b.y + b.h and b.y < a.y + a.h
end

check(EditorRoom.overlayAnchor(1, GRID_ROWS_T) == "bottom", "Cursor obere Haelfte (y=1) -> Leiste unten")
check(EditorRoom.overlayAnchor(7, GRID_ROWS_T) == "bottom", "Cursor y=7 (noch obere Haelfte) -> Leiste unten")
check(EditorRoom.overlayAnchor(8, GRID_ROWS_T) == "top", "Cursor untere Haelfte (y=8) -> Leiste oben")
check(EditorRoom.overlayAnchor(15, GRID_ROWS_T) == "top", "Cursor y=15 -> Leiste oben")

local overlayClearForAllRows = true
local overlayPairwiseDisjoint = true
for cy = 1, GRID_ROWS_T do
    local anchor = EditorRoom.overlayAnchor(cy, GRID_ROWS_T)
    local cell = EditorRoom.cursorCellRect(1, cy)
    for _, contentH in ipairs({ 22, 40, 52 }) do
        local region = EditorRoom.overlayRegionRect(anchor, contentH, 240)
        if rectsIntersect(region, cell) then overlayClearForAllRows = false end
    end
    -- Bei sichtbarem Picker: Filmstreifen (abgewandte Zone) + Statuszeile
    -- (Cursor-Zone) stehen auf GEGENUEBERLIEGENDEN Ankern -> nie ueberlappend.
    local pickerRegion = EditorRoom.overlayRegionRect(anchor, 52, 240)
    local statusAnchor = (anchor == "bottom") and "top" or "bottom"
    local statusRegion = EditorRoom.overlayRegionRect(statusAnchor, 22, 240)
    if rectsIntersect(pickerRegion, statusRegion) then overlayPairwiseDisjoint = false end
end
check(overlayClearForAllRows, "Fuer jede Cursorzeile 1..15 verdeckt die Overlay-Region die Cursor-Zelle nicht (SC-008)")
check(overlayPairwiseDisjoint, "Bei sichtbarem Picker ueberzeichnen sich Filmstreifen und Statuszeile nicht (SC-008)")

-- Rueckwaertskompatibilitaet: Bauchbinde:drawBottom(text, side, w, h) weiter aufrufbar
do
    local calls = {}
    local fakeGfx = setmetatable({
        getTextSize = function() return 40, 16 end,
        setColor = function() end,
        fillRect = function(x, y, w, h) calls[#calls + 1] = { x = x, y = y, w = w, h = h } end,
        drawRect = function() end,
        drawText = function() end,
        kColorWhite = 0, kColorBlack = 1,
    }, { __index = function() return function() end end })
    local bb = Bauchbinde.new(fakeGfx)
    bb:drawBottom("Frame 1/3", "left", 400, 240)
    check(#calls == 1 and calls[1].h == 22 and calls[1].x == 4,
        "Bauchbinde:drawBottom(4 Args) zeichnet weiter einen 22px-Einzeiler unten links")
    calls = {}
    bb:draw({ "Frame 1/3", "cannot undo - frame limit" }, "left", "top", 400, 240)
    check(#calls == 1 and calls[1].y == 4 and calls[1].h > 22,
        "Bauchbinde:draw() mit 2 Zeilen + vAnchor=top: eine gewachsene Leiste am oberen Rand")
end

-- ── US3 (Spec 008): "Clear Screen" ersetzt "Reset Frame" (T014, AD-037, EM-01..03) ──

section("EditorRoom: 'Clear Screen' leert den aktiven Frame vollstaendig; Menue zeigt 'clear screen' statt 'reset frame'")
loadEditorImageForTest("clearTest", { makeFrame(5), makeFrame(9) }, 10, "clear-test")

local hasClear, hasReset = false, false
for _, label in ipairs(mockMenuItemLabels) do
    if label == "clear screen" then hasClear = true end
    if label == "reset frame" then hasReset = true end
end
check(hasClear, "Systemmenue enthaelt 'clear screen' (EM-01)")
check(not hasReset, "Systemmenue enthaelt NICHT mehr 'reset frame' (AD-037, FR-011)")

-- Zu Frame 2 wechseln (Vorbedingung: gefuellt mit Tile-Index 9, nicht 1)
do
    local h = EditorRoom:inputHandler()
    heldButtons[playdate.kButtonB] = true
    h.rightButtonDown(); h.rightButtonUp()   -- Spec 010: B + Rechts statt Crank
    heldButtons[playdate.kButtonB] = false
end
check(mockLastTilemap.lastFrame[1] == 9, "Vorbedingung: Frame 2 aktiv, gefuellt mit Tile-Index 9")

mockMenuItemCallbacks["clear screen"]()
local frames = EditorRoom:getImageData().frames
local frame2AllWhite = true
for i = 1, #frames[2] do
    if frames[2][i] ~= 1 then frame2AllWhite = false end
end
check(frame2AllWhite, "'clear screen' setzt alle 375 Indizes des aktiven Frames auf Basis-Index 1 (Voll-Weiss, FR-012)")
check(mockLastTilemap.lastFrame[1] == 1, "Tilemap zeigt den geleerten Frame sofort an")

local frame1Untouched = true
for i = 1, #frames[1] do
    if frames[1][i] ~= 5 then frame1Untouched = false end
end
check(frame1Untouched, "Anderer Frame (Frame 1) bleibt unveraendert (FR-013)")

-- Idempotenz: erneutes 'clear screen' auf bereits leerem Frame aendert nichts
mockMenuItemCallbacks["clear screen"]()
local stillAllWhite = true
for i = 1, #frames[2] do
    if frames[2][i] ~= 1 then stillAllWhite = false end
end
check(stillAllWhite, "'clear screen' auf bereits leerem Frame ist idempotent (kein Fehler, keine Aenderung)")

-- ── US5: Kontext-/Pause-Ansicht (T017, research.md R4, CR-06/CR-07) ─────────

section("EditorRoom: Pause-Ansicht zaehlt tatsaechlich referenzierte Tiles, nicht imagetable:getLength() (Spec 006 US5)")

local mixedFrame = {}
for i = 1, 375 do mixedFrame[i] = (i % 5) + 1 end  -- referenziert Tile-Indizes 1..5
-- tileCount=10 -> imagetable haette 10 Slots; tatsaechlich referenziert werden nur 5 (CR-06)
loadEditorImageForTest("pauseSmall", { makeFrame(1), mixedFrame }, 10, "pause-small")

local function drawTextContains(expected)
    for _, c in ipairs(mockDrawTextCalls) do
        if c.text == expected then return true end
    end
    return false
end

mockDrawTextCalls = {}
mockDrawScaledCalls = {}
local pauseImg = EditorRoom:buildPauseMenuImage()
check(pauseImg ~= nil, "buildPauseMenuImage() liefert ein Bild bei geladenem imageData")
check(drawTextContains("Tiles: 5"), "Gesamtzahl basiert auf tatsaechlich referenzierten Indizes (5), nicht imagetable:getLength() (10, CR-06)")
check(drawTextContains("Frames: 2"), "Frame-Anzahl als Metainformation (FR-012)")
check(#mockDrawScaledCalls == 5, "5 Tile-Vorschauen gezeichnet (<=120, keine Truncation noetig)")

-- >120 unterschiedliche Tiles: Raster zeigt nur 120, Gesamtzahl bleibt korrekt
local bigFrame = {}
for i = 1, 375 do bigFrame[i] = ((i - 1) % 150) + 1 end  -- referenziert 1..150
loadEditorImageForTest("pauseBig", { bigFrame }, 150, "pause-big")

mockDrawTextCalls = {}
mockDrawScaledCalls = {}
EditorRoom:buildPauseMenuImage()
check(drawTextContains("Tiles: 150"), "Gesamtzahl bleibt trotz Truncation vollstaendig korrekt (FR-013)")
check(#mockDrawScaledCalls == 30, "Raster zeigt nur die ersten 30 Vorschauen (CR-07, Spec 013: 6x5 mit Nummern)")

-- ── EditorRoom: Ebenen-Verdrahtung (Spec 010, Phase 3) ─────────────────────
--
-- Nachweis, dass ALLE Editier-Pfade des EditorRoom auf die AKTIVE Ebene
-- wirken und der flache imageData.frames-Cache nach jeder Mutation neu
-- kompositiert wird (sonst gingen Mehr-Ebenen-Edits beim Speichern verloren,
-- weil newSaveOperation nur frameLayers liest).

local function pos375(fill, overrides)
    local p = {}
    for i = 1, 375 do p[i] = fill end
    for k, v in pairs(overrides or {}) do p[k] = v end
    return p
end

local function loadEditorV11(id, framesJson, tileCount)
    datastoreFiles["saves/" .. id .. "/frames"] =
        { version = "1.1", name = id, tileCount = tileCount, frames = framesJson }
    datastoreImages["saves/" .. id .. "/sheet"] = newMockImage(400, 240, "white")
    crankChangeValue = 0
    crankTicksValue = 0
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    EditorRoom:setImage(id)
    EditorRoom:entered()
    for _ = 1, 5 do EditorRoom:update() end
end

section("EditorRoom: Malen wirkt auf die aktive Ebene, Composite-Cache folgt (Spec 010, US3)")
loadEditorV11("edit2layer", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Character", positions = pos375(0), visible = true },
    } },
}, 3)
local data = EditorRoom:getImageData()
check(data ~= nil and #data.frameLayers[1].layers == 3, "Frame hat immer 3 Ebenen (geladen, obere leer ergaenzt)")
check(data.activeLayer == 1, "aktive Ebene startet bei 1")

-- Spec 010 (Fix 3, T053-Verdrahtung): der Mock-Sheet-Zuschnitt kann Tile-
-- Inhalte nicht wirklich kopieren (sheet:draw() ist im Test ein No-op) und
-- liefert daher fuer alle Sheet-Slices identische, komplett transparente
-- Tiles. Fuer einen realitaetsnahen Pixelvergleich (compositeCellTile
-- dedupliziert jetzt echt ueber den Bildinhalt) wird Tile 2 hier explizit
-- als unterscheidbares Schwarz-Tile hinterlegt — genau wie es im echten SDK
-- (mit einem echten Sheet-Inhalt) der Fall waere.
local blackTile2 = newMockImage(16, 16, "black")
data.imagetable:setImage(2, blackTile2)
data.hashIndex[ImageStoreCodec.hashTile(blackTile2)] = 2

data.activeLayer = 2
local eh = EditorRoom:inputHandler()
eh.AButtonDown(); eh.AButtonUp()                       -- malt Zelle 1 (Cursor 1,1)
check(data.frameLayers[1].layers[2].positions[1] == 2, "A-Strich landet auf Ebene 2 (Tile 2 / schwarz)")
check(data.frameLayers[1].layers[1].positions[1] == 1, "Ebene 1 (Basis) an Zelle 1 unveraendert")
check(data.frames[1][1] == 2, "Composite-Cache an Zelle 1 zeigt die oberste beitragende Ebene (2)")
check(mockLastTilemap.lastFrame[1] == 2, "Tilemap zeigt den kompositierten Wert")

eh.rightButtonDown()                                    -- Cursor -> Zelle 2
eh.AButtonDown(); eh.AButtonUp()
check(data.frameLayers[1].layers[2].positions[2] == 2, "zweite Zelle ebenfalls auf Ebene 2")
check(data.frameLayers[1].layers[1].positions[2] == 1, "Ebene 1 an Zelle 2 unveraendert")

-- Radierer auf oberer Ebene: A erneut auf der jetzt opaken Zelle 2 -> die
-- Ebene wird dort wieder "absent" (0), NICHT opak-weiss (Tile 1) — sonst
-- gaebe es keinen Rueckweg zu "durchsichtig" (Advisor-Fund).
eh.AButtonDown(); eh.AButtonUp()
check(data.frameLayers[1].layers[2].positions[2] == 0,
    "A erneut (Radierer) auf oberer Ebene -> Zelle wieder 'absent' (0), nicht opak-weiss")
check(data.frames[1][2] == 1, "Composite faellt an Zelle 2 auf die Basisebene (Tile 1) zurueck")
check(data.frameLayers[1].layers[1].positions[2] == 1, "Basisebene an Zelle 2 weiterhin unveraendert")

-- Bugfix (Debugging-Session 2026-09-01): "wenn man Layer 2 aktiviert, sollte
-- man Layer 1 noch durchsehen" -- buildZoomContext() muss fuer die aktuelle
-- Cursor-Zelle (hier Zelle 2, radiert/absent auf Ebene 2) einen Onion-Skin-
-- Hintergrund aus der Basisebene liefern, damit die Zoomkette Layer 1 durch
-- die transparente/absente Stelle von Layer 2 hindurch anzeigen kann.
local zctx = EditorRoom:currentZoomContext()
local centerSlot = zctx.slots[2][2]
check(centerSlot.frameIndexPos == 2, "Zentrum des Zoom-Kontexts entspricht der Cursor-Zelle (2)")
check(centerSlot.originalImage == nil, "Ebene 2 selbst liefert an Zelle 2 kein Bild (absent)")
check(centerSlot.backgroundImage ~= nil,
    "Onion-Skin-Hintergrund vorhanden -> Basisebene bleibt sichtbar, obwohl Ebene 2 an dieser Zelle leer ist")
check(centerSlot.backgroundImage == data.imagetable:getImage(1),
    "Hintergrund ist exakt das Basisebenen-Tile (Tile 1), pixelgenau via LayerModel.compositeBelow")

section("EditorRoom: Mehr-Ebenen-Edit ueberlebt Speichern + Laden (Spec 010, T031)")
data.id = "edit2layer-rt"
local rtco = ImageStoreCodec.newSaveOperation(data)
while coroutine.status(rtco) ~= "dead" do
    local okrt = coroutine.resume(rtco)
    check(okrt, "newSaveOperation(EditorRoom-imageData) laeuft durch")
end
local rtSaved = datastoreFiles["saves/edit2layer-rt/frames"]
check(rtSaved and #rtSaved.frames[1].layers == 2, "gespeichert: 2 Ebenen")
check(rtSaved and rtSaved.frames[1].layers[2].positions[1] == 2, "gespeichert: Ebene-2-Edit an Zelle 1")
check(rtSaved and rtSaved.frames[1].layers[1].positions[1] == 1, "gespeichert: Ebene 1 unveraendert")
local rtlco = ImageStoreCodec.newLoadOperation("edit2layer-rt")
local reloaded
while coroutine.status(rtlco) ~= "dead" do
    local okl, res = coroutine.resume(rtlco)
    if okl and res then reloaded = res end
end
check(reloaded and reloaded.frameLayers[1].layers[2].positions[1] == 2,
    "neu geladen: Ebene-2-Edit an Zelle 1 erhalten")
check(reloaded and reloaded.frameLayers[1].layers[2].positions[2] == 0,
    "neu geladen: radierte obere Zelle 2 bleibt 'absent' (0)")
check(reloaded and reloaded.frameLayers[1].layers[1].positions[1] == 1,
    "neu geladen: Ebene 1 unveraendert")

section("EditorRoom: Frame-Duplizierung kopiert alle Ebenen tief (Spec 010, tickForward)")
loadEditorV11("dup2layer", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Character", positions = pos375(0, { [10] = 2 }), visible = true },
    } },
}, 3)
local dup = EditorRoom:getImageData()
check(#dup.frameLayers == 1, "Vorbedingung: 1 Frame")
do
    local h = EditorRoom:inputHandler()
    heldButtons[playdate.kButtonB] = true
    h.rightButtonDown(); h.rightButtonUp()              -- Spec 010: B + Rechts am Ende -> neuer Frame 2 (Kopie)
    heldButtons[playdate.kButtonB] = false
end
check(#dup.frameLayers == 2, "B + Rechts am Ende -> Frame 2 angelegt")
check(#dup.frameLayers[2].layers == 3, "Frame 2 hat alle 3 Ebenen der tiefen Kopie")
check(dup.frameLayers[2].layers[2].positions[10] == 2, "Ebene-2-Inhalt in die Kopie uebernommen")
check(dup.frameLayers[2].layers[2].positions ~= dup.frameLayers[1].layers[2].positions,
    "tiefe Kopie: eigene positions-Tabelle je Frame")
dup.frameLayers[2].layers[2].positions[10] = 3
check(dup.frameLayers[1].layers[2].positions[10] == 2, "Aenderung an Frame 2 laesst Frame 1 unberuehrt")
check(#dup.frames == 2 and #dup.frames[2] == 375, "flacher Composite-Cache fuer Frame 2 ebenfalls angelegt")

section("EditorRoom: 'clear screen' leert nur die aktive Ebene (Spec 010)")
loadEditorV11("clear2layer", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Character", positions = pos375(0, { [5] = 2, [6] = 2 }), visible = true },
    } },
}, 3)
local clr = EditorRoom:getImageData()
clr.activeLayer = 2
check(mockMenuItemCallbacks["clear screen"] ~= nil, "'clear screen'-Menuepunkt vorhanden")
mockMenuItemCallbacks["clear screen"]()
check(clr.frameLayers[1].layers[2].positions[5] == 0 and clr.frameLayers[1].layers[2].positions[6] == 0,
    "aktive obere Ebene komplett auf 'absent' (0) geleert")
check(clr.frameLayers[1].layers[1].positions[1] == 1, "Basisebene (nicht aktiv) unveraendert")
clr.activeLayer = 1
mockMenuItemCallbacks["clear screen"]()
check(clr.frameLayers[1].layers[1].positions[1] == 1 and clr.frameLayers[1].layers[1].positions[375] == 1,
    "aktive Basisebene auf Voll-Weiss (1) geleert (Ein-Ebenen-Verhalten wie Spec 008)")

-- ── EditorRoom: Ebenen-/Frame-Wechsel per B + D-Pad (Spec 010, Steuerungs-Redesign) ──

local function threeLayerFrame(baseTile)
    return { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(baseTile or 1), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } }
end

-- B halten + eine D-Pad-Taste (Down+Up). Hoch/Runter = aktive Ebene +1 / -1,
-- Links/Rechts = Frame vor / zurueck (Spec 010 Steuerungs-Redesign).
local function bDpad(btnDown, btnUp)
    local h = EditorRoom:inputHandler()
    heldButtons[playdate.kButtonB] = true
    h[btnDown](); h[btnUp]()
    heldButtons[playdate.kButtonB] = false
end

section("EditorRoom: B + Hoch/Runter zyklt die aktive Ebene mit Wrap (Spec 010, FR-013/014/017)")
loadEditorV11("cyc3", { threeLayerFrame(1) }, 3)
local cyc = EditorRoom:getImageData()
check(cyc.activeLayer == 1 and EditorRoom:getActiveLayerInfo().count == 3, "Start: Ebene 1 von 3")
check(EditorRoom:getActiveLayerInfo().name == "Background", "Indikator nennt den Ebenennamen (FR-015)")

bDpad("upButtonDown", "upButtonUp")
check(cyc.activeLayer == 2, "B + Hoch -> Ebene 2 (vorwaerts)")
bDpad("upButtonDown", "upButtonUp")
check(cyc.activeLayer == 3, "B + Hoch nochmal -> Ebene 3")
bDpad("upButtonDown", "upButtonUp")
check(cyc.activeLayer == 1, "B + Hoch nochmal -> Wrap zurueck auf Ebene 1 (FR-017)")

bDpad("downButtonDown", "downButtonUp")
check(cyc.activeLayer == 3, "B + Runter -> rueckwaerts auf Ebene 3 (Wrap)")
bDpad("downButtonDown", "downButtonUp")
check(cyc.activeLayer == 2, "B + Runter nochmal -> Ebene 2 rueckwaerts")

section("EditorRoom: Kurbel OHNE B wechselt keinen Frame mehr (Spec 010, Steuerungs-Redesign)")
check(mockLastTilemap.lastFrame ~= nil, "Vorbedingung: Tilemap gesetzt")
local framesBefore = #cyc.frameLayers
crankChangeValue = 720; EditorRoom:update(); crankChangeValue = 0
check(#cyc.frameLayers == framesBefore, "zwei volle Kurbelumdrehungen ohne B -> kein neuer Frame")

section("EditorRoom: B + Links/Rechts wechselt Frames; aktiver Ebenenindex bleibt erhalten (Spec 010)")
bDpad("upButtonDown", "upButtonUp")            -- Ebene 2 -> 3
check(cyc.activeLayer == 3, "Vorbedingung: aktive Ebene 3")
bDpad("rightButtonDown", "rightButtonUp")      -- am letzten Frame -> neuer Frame 2 (tiefe Kopie)
check(#cyc.frameLayers == 2, "B + Rechts am Ende -> neuer Frame")
check(cyc.activeLayer == 3, "Frame-Wechsel laesst den aktiven Ebenenindex unveraendert (jeder Frame hat 3 Ebenen)")
check(EditorRoom:getActiveLayerInfo().count == 3, "Indikator zeigt weiterhin 3 Ebenen")
bDpad("leftButtonDown", "leftButtonUp")        -- zurueck zu Frame 1
check(#cyc.frameLayers == 2 and cyc.activeLayer == 3,
    "B + Links: zurueck zu Frame 1, kein neuer Frame, Ebenenindex 3 bleibt")

section("EditorRoom: jeder Frame wird beim Laden auf 3 Ebenen aufgefuellt (Spec 010, Third Round)")
loadEditorV11("wrap2", {
    threeLayerFrame(1),
    { frameIndex = 1, duration = 100, layers = {
        { layerIndex = 0, name = "Only", positions = pos375(1), visible = true },
    } },
}, 3)
local wr = EditorRoom:getImageData()
check(#wr.frameLayers[2].layers == 3, "Frame 2 wurde beim Laden auf 3 Ebenen aufgefuellt")
wr.activeLayer = 3                                       -- auf Frame 1 Ebene 3
bDpad("rightButtonDown", "rightButtonUp")                -- -> Frame 2
check(wr.activeLayer == 3, "aktiver Index 3 bleibt beim Frame-Wechsel erhalten (Frame 2 hat auch 3 Ebenen)")
check(EditorRoom:getActiveLayerInfo().count == 3, "Indikator zeigt weiterhin 3 Ebenen")
bDpad("leftButtonDown", "leftButtonUp")                  -- zurueck zu Frame 1
check(#wr.frameLayers == 2, "wieder bei Frame 1 (kein neuer Frame angelegt)")

-- ── EditorRoom: Tile-Picker (Crank ohne B) + Pipetten-Meldung (Spec 010) ───

section("EditorRoom: Crank ohne B waehlt reihum eine Kachel; Overlay zeigt 'Tile N' (Spec 010)")
loadEditorV11("picker", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [1] = 2, [2] = 3, [3] = 4 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 4)

local function lastPickerLabel()
    local found = nil
    for _, c in ipairs(mockDrawTextCalls) do
        if type(c.text) == "string" and c.text:match("^Tile %d") then found = c.text end
    end
    return found
end

-- Tenth Round (FR-025 revidiert, 2026-09-07): der Tile-Picker erscheint erst
-- nach einer VOLLEN Umdrehung. Danach waehlen 30-Grad-Schritte wie gehabt die
-- Kachel. Genutzt von den Picker-Abschnitten weiter unten.
local function openPickerWithFullTurn()
    crankChangeValue = 360; EditorRoom:update(); crankChangeValue = 0
end

-- Reines Ruetteln (Vor-/Zurueck) oeffnet den Picker NICHT: signierte Summe
-- hebt sich gegen 0 auf.
mockDrawTextCalls = {}
for _ = 1, 4 do
    crankChangeValue = 90;  EditorRoom:update()
    crankChangeValue = -90; EditorRoom:update()
end
crankChangeValue = 0; EditorRoom:update()
check(lastPickerLabel() == nil, "Ruetteln (+90/-90 x4, Summe 0) oeffnet den Tile-Picker nicht")

-- Teildrehung 270 Grad -> immer noch geschlossen ...
mockDrawTextCalls = {}
crankChangeValue = 270; EditorRoom:update(); crankChangeValue = 0
check(lastPickerLabel() == nil, "270 Grad (Teildrehung < 360) oeffnet den Tile-Picker nicht")

-- ... weitere 90 Grad (Summe 360) -> Picker offen, aber noch KEINE Kachel gewaehlt
mockDrawTextCalls = {}
crankChangeValue = 90; EditorRoom:update(); crankChangeValue = 0
check(lastPickerLabel() == "Tile 1",
    "volle Umdrehung (270+90) oeffnet den Picker; Slot 1 = keine Auswahl (activeTile bleibt nil)")

-- referenzierte Tiles = {1,2,3,4}; ab hier feine Schritte bei offenem Picker
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- ein Kachelschritt vorwaerts
check(lastPickerLabel() == "Tile 2", "30 Grad -> Kachel 2 gewaehlt, Overlay zeigt 'Tile 2'")

mockDrawTextCalls = {}
crankChangeValue = 60; EditorRoom:update(); crankChangeValue = 0   -- zwei weitere Schritte -> Kachel 4
check(lastPickerLabel() == "Tile 4", "weitere 60 Grad -> Kachel 4")

mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- Wrap 4 -> 1
check(lastPickerLabel() == "Tile 1", "Wrap am Listenende: Kachel 4 -> Kachel 1 (= Abwahl)")

mockDrawTextCalls = {}
crankChangeValue = -30; EditorRoom:update(); crankChangeValue = 0  -- rueckwaerts 1 -> 4
check(lastPickerLabel() == "Tile 4", "rueckwaerts vom Anfang -> Kachel 4 (Wrap)")

mockDrawTextCalls = {}
mockTimeMs = mockTimeMs + 2000
EditorRoom:update()
check(lastPickerLabel() == nil, "nach 2s ohne Kurbel: Picker-Overlay ausgeblendet")

-- Tenth Round: nach der Auto-Ausblendung ist der Picker wieder ZU — ein
-- kleiner Anstupser schaltet nichts weiter und oeffnet auch nicht ...
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0
check(lastPickerLabel() == nil, "nach dem Ausblenden: 30-Grad-Anstupser oeffnet den Picker nicht (kein Weiterschalten)")

-- ... erst eine erneute volle Umdrehung bringt ihn zurueck (activeTile bleibt Tile 4).
mockDrawTextCalls = {}
crankChangeValue = 360; EditorRoom:update(); crankChangeValue = 0
check(lastPickerLabel() == "Tile 4", "nach dem Ausblenden: erst eine erneute volle Umdrehung oeffnet den Picker wieder")

mockDrawTextCalls = {}
mockTimeMs = mockTimeMs + 2000
EditorRoom:update()

local pk = EditorRoom:getImageData()
check(#pk.frameLayers == 1 and pk.activeLayer == 1,
    "Kurbeln am Picker liess Frame-Anzahl und aktive Ebene unveraendert (weder Frame- noch Ebenen-Wechsel per Crank)")

section("EditorRoom: Pipette meldet kurz 'Tile N picked' in der Bauchbinde (Spec 010)")
local function lastBandLabel()
    local found = nil
    for _, c in ipairs(mockDrawTextCalls) do
        if type(c.text) == "string" then found = c.text end
    end
    return found
end
-- Cursor steht nach dem Laden auf Zelle 1 (1,1); Composite dort = Tile 2
mockDrawTextCalls = {}
local ph = EditorRoom:inputHandler()
ph.BButtonDown(); ph.BButtonUp()          -- kurzer B-Tipp = Pipette
EditorRoom:update()
check(lastBandLabel() == "Tile 2 picked",
    "B-Tipp auf Zelle 1 (Composite Tile 2) -> Bauchbinde zeigt 'Tile 2 picked'")

mockDrawTextCalls = {}
mockTimeMs = mockTimeMs + 2000
EditorRoom:update()
check((lastBandLabel() or ""):match("^Frame 1/1"),
    "nach 1.5s blendet die Meldung aus -> Bauchbinde zeigt wieder 'Frame 1/1 ...'")

section("EditorRoom: B + D-Pad-Navigation unterdrueckt die Pipette beim B-Release (Spec 010)")
loadEditorV11("nav-nopip", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [1] = 5 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 5)
local np = EditorRoom:getImageData()
local nh = EditorRoom:inputHandler()
heldButtons[playdate.kButtonB] = true
nh.BButtonDown()
nh.upButtonDown(); nh.upButtonUp()        -- B + Hoch -> Ebene 2 (bNavConsumed = true)
check(np.activeLayer == 2, "B + Hoch hat die Ebene gewechselt")
heldButtons[playdate.kButtonB] = false
nh.BButtonUp()                            -- KEINE Pipette, weil B fuer Navigation genutzt wurde
mockDrawTextCalls = {}
EditorRoom:update()
check(not (lastBandLabel() or ""):match("picked"),
    "B-Release nach B+D-Pad loest KEINE Pipette aus (bNavConsumed)")

section("EditorRoom: Tile-Picker erreicht auch verdeckte Kacheln (nur auf einer Ebene) (Spec 010)")
-- Der Picker liest die EBENEN-Positionen, nicht den flachen Composite-Cache:
-- eine Kachel, die nur auf einer verdeckten Ebene liegt, bleibt waehlbar und
-- verschwindet nicht mitten in der Sitzung, wenn eine hoehere Ebene die Zelle abdeckt.
loadEditorV11("picker-covered", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0, { [1] = 7 }), visible = true },  -- Tile 7 NUR hier
        { layerIndex = 2, name = "Effects",    positions = pos375(0, { [1] = 9 }), visible = true },  -- deckt Zelle 1 im Composite
    } },
}, 9)
check(EditorRoom:getImageData().frames[1][1] == 9,
    "Vorbedingung: Composite-Cache an Zelle 1 zeigt nur die oberste Ebene (Tile 9)")
mockDrawTextCalls = {}
openPickerWithFullTurn()   -- Tenth Round: Picker erst nach voller Umdrehung
check(lastPickerLabel() == "Tile 1", "volle Umdrehung oeffnet den Picker (noch keine Auswahl)")
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- referenziert = {1,7,9}; 1 -> 7
-- Spec 013: das Label zeigt die Tile-NUMMER (Rang in {1,2,7,9}), nicht den
-- internen Index: intern 7 = Tile 3, intern 9 = Tile 4.
check(lastPickerLabel() == "Tile 3",
    "Picker erreicht intern 7 = Tile 3 (liegt nur auf der verdeckten Ebene 2, fehlt im Composite-Cache)")
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- 7 -> 9
check(lastPickerLabel() == "Tile 4", "weiter zu intern 9 = Tile 4")

-- Die Pause-/Kontext-Ansicht nutzt seit Spec 010 denselben Scan
-- (referencedTileIndices) -> die verdeckte Kachel 7 wird jetzt mitgezaehlt
-- (frueherer Composite-Cache-Scan hat sie uebersehen).
mockDrawTextCalls = {}
mockDrawScaledCalls = {}
EditorRoom:buildPauseMenuImage()
check(drawTextContains("Tiles: 3"),
    "Pause-Ansicht zaehlt {1,7,9} = 3 (inkl. der nur auf Ebene 2 liegenden Kachel 7) — gemeinsamer Scan mit dem Picker")
check(#mockDrawScaledCalls == 3, "3 Tile-Vorschauen gezeichnet (1, 7, 9)")

mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- 9 -> Wrap -> 1 (Abwahl)
check(lastPickerLabel() == "Tile 1", "Wrap am Listenende zurueck auf Kachel 1")

-- Kachel 1 = echte Abwahl (activeTile == nil, Toggle-Modus): der A-Toggle auf
-- einer weissen Basis-Zelle malt Schwarz (Tile 2) — NICHT Weiss. Faengt den
-- Lua-Fallstrick `(picked == 1) and nil or picked` ab (der immer 1 ergibt).
local pcov = EditorRoom:inputHandler()
pcov.AButtonDown(); pcov.AButtonUp()          -- Zelle 1 / Ebene 1: Toggle Weiss -> Tile 2
local covId = EditorRoom:getImageData()
check(covId.frameLayers[1].layers[1].positions[1] == 2,
    "nach Kachel-1-Abwahl toggelt A auf Schwarz (Tile 2), nicht auf Weiss -> activeTile war nil")

-- ...und die frisch referenzierte Kachel 2 ist sofort im Picker (Cache
-- invalidiert durch recompositeCell).
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- referenziert jetzt {1,2,7,9}; 1 -> 2
check(lastPickerLabel() == "Tile 2",
    "frisch gemalte Kachel 2 ist sofort waehlbar (Picker-Cache invalidiert)")

section("EditorRoom: Bild ohne Zelle=1 — Pause-Anzahl faktisch, Picker haelt trotzdem den Abwahl-Slot (Spec 010)")
-- Basisebene komplett mit Tile 5 gefuellt; keine Zelle referenziert Tile 1.
loadEditorV11("nowhite", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(5), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 5)
mockDrawTextCalls = {}
mockDrawScaledCalls = {}
EditorRoom:buildPauseMenuImage()
check(drawTextContains("Tiles: 1"),
    "Pause-Ansicht zaehlt faktisch: nur Tile 5 referenziert -> 'Tiles: 1' (kein Phantom-Tile 1)")
check(#mockDrawScaledCalls == 1, "genau 1 Tile-Vorschau (Tile 5)")

-- Der Picker haengt den Abwahl-Slot (1) trotzdem an: Liste = {1, 5}.
mockDrawTextCalls = {}
openPickerWithFullTurn()   -- Tenth Round: Picker erst nach voller Umdrehung
check(lastPickerLabel() == "Tile 1", "volle Umdrehung oeffnet den Picker (Abwahl-Slot 1)")
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- Abwahl(1) -> 5
check(lastPickerLabel() == "Tile 3", "Picker: von der Abwahl vorwaerts auf intern 5 = Tile 3 (Spec 013: Nummer = Rang in {1,2,5})")
mockDrawTextCalls = {}
crankChangeValue = 30; EditorRoom:update(); crankChangeValue = 0   -- 5 -> Wrap -> Abwahl(1)
check(lastPickerLabel() == "Tile 1", "Picker: Wrap zurueck auf den Abwahl-Slot (nicht haengengeblieben)")

-- ── US1: Pixel-Shift (Spec 010) ───────────────────────────────────────────

section("LayerModel: shiftTileContent verschiebt nur die Cursor-Zelle; Inhalt wandert in den Nachbarn und bleibt (Spec 010, US1, revidiert)")
do
    local it = playdate.graphics.imagetable.new(2)
    it:setImage(1, newMockImage(16, 16, "white"))
    local reg, nextIdx = {}, 1
    local getT = function(i) return it:getImage(i) end
    local regT = function(img)
        local h = ImageStoreCodec.hashTile(img)
        if reg[h] then return reg[h] end
        nextIdx = nextIdx + 1; it:setImage(nextIdx, img); reg[h] = nextIdx
        return nextIdx
    end

    -- Basisebene, Zelle 1 traegt ein Tile mit einem schwarzen Pixel an der
    -- RECHTEN Kante (15,5); Zelle 2 (rechter Nachbar) hat Pixel an der linken
    -- Kante (0,10) und ganz rechts aussen (15,7).
    local e = LayerModel.newFrameLayersFromFlat(pos375(1))
    local curTile = newMockImage(16, 16, "white"); curTile.pixels["15,5"] = true
    local nbTile = newMockImage(16, 16, "white"); nbTile.pixels["0,10"] = true; nbTile.pixels["15,7"] = true
    it:setImage(2, curTile); reg[ImageStoreCodec.hashTile(curTile)] = 2; nextIdx = 2
    it:setImage(3, nbTile); reg[ImageStoreCodec.hashTile(nbTile)] = 3; nextIdx = 3
    e.layers[1].positions[1] = 2
    e.layers[1].positions[2] = 3

    local changed = LayerModel.shiftTileContent(e, 1, 1, "right", getT, regT)
    check(type(changed) == "table" and #changed == 2 and changed[1] == 1 and changed[2] == 2,
        "'right' auf Zelle 1: genau Zelle 1 + rechter Nachbar (2) geaendert (nicht der ganze Screen)")
    local c1 = it:getImage(e.layers[1].positions[1])
    check(c1:sample(15, 5) ~= "black", "Zelle 1: das Kantenpixel ist ausgetreten (nicht mehr bei (15,5))")
    check(c1:sample(0, 5) ~= "black", "Zelle 1: die von der Schieberichtung abgewandte Spalte 0 ist geleert")
    local c2 = it:getImage(e.layers[1].positions[2])
    check(c2:sample(0, 5) == "black", "Nachbar: der austretende Streifen der Zelle 1 sitzt jetzt an der linken Kante (0,5)")
    check(c2:sample(1, 10) == "black", "Nachbar: sein alter Inhalt (0,10) ist als Teil des 2-Tile-Streifens mitgewandert -> (1,10)")
    check(c2:sample(0, 10) ~= "black", "Nachbar: an (0,10) ist jetzt der Streifen der Zelle 1 (leer hier), nicht mehr das alte Pixel")
    check(c2:sample(15, 7) ~= "black" and c2:sample(14, 7) ~= "black",
        "Nachbar: sein aeusserstes Pixel (15,7) ist an der abgewandten Kante rausgeschoben (kein Wrap, nicht an Zelle 3 weitergereicht)")
    check(e.layers[1].positions[3] == 1, "Zelle 3 (naechster Nachbar) unveraendert -- die Verschiebung reicht nicht weiter")

    -- Wiederholtes Druecken: der Inhalt wandert Spalte fuer Spalte weiter in
    -- den Nachbarn und bleibt dort (Akkumulation).
    local e3 = LayerModel.newFrameLayersFromFlat(pos375(1))
    local edge2 = newMockImage(16, 16, "white"); edge2.pixels["15,9"] = true; edge2.pixels["14,9"] = true
    it:setImage(20, edge2); reg[ImageStoreCodec.hashTile(edge2)] = 20
    e3.layers[1].positions[1] = 20
    LayerModel.shiftTileContent(e3, 1, 1, "right", getT, regT)  -- 15,9->raus in Nachbar 0,9 ; 14,9->15,9
    LayerModel.shiftTileContent(e3, 1, 1, "right", getT, regT)  -- 15,9->raus in Nachbar 0,9 ; Nachbar 0,9->1,9
    local n2 = it:getImage(e3.layers[1].positions[2])
    check(n2:sample(1, 9) == "black" and n2:sample(0, 9) == "black",
        "2x 'right': beide urspruenglichen Pixel sind in den Nachbarn gewandert und geblieben ((0,9)+(1,9))")
    local s1 = it:getImage(e3.layers[1].positions[1])
    check(s1:sample(15, 9) ~= "black" and s1:sample(14, 9) ~= "black",
        "2x 'right': die Ausgangszelle hat diese Pixel abgegeben")

    -- Innerhalb der Zelle: ein Pixel, das NICHT an der Schiebekante liegt,
    -- wandert nur 1px und bleibt in der Zelle.
    local e2 = LayerModel.newFrameLayersFromFlat(pos375(1))
    local mid = newMockImage(16, 16, "white"); mid.pixels["4,4"] = true
    it:setImage(10, mid); reg[ImageStoreCodec.hashTile(mid)] = 10
    e2.layers[1].positions[1] = 10
    LayerModel.shiftTileContent(e2, 1, 1, "right", getT, regT)
    local m1 = it:getImage(e2.layers[1].positions[1])
    check(m1:sample(5, 4) == "black" and m1:sample(4, 4) ~= "black",
        "'right' innerhalb der Zelle: (4,4) -> (5,4), Pixel bleibt in der Zelle")
    check(m1:sample(0, 4) ~= "black", "freigewordene Spalte 0 ist leer (Nicht-Tinte)")
end

section("LayerModel: shiftTileContent -- alle vier Richtungen + Raster-Rand ohne Nachbar (Spec 010, US1)")
do
    local it = playdate.graphics.imagetable.new(1)
    it:setImage(1, newMockImage(16, 16, "white"))
    local reg, nextIdx = {}, 1
    local getT = function(i) return it:getImage(i) end
    local regT = function(img)
        local h = ImageStoreCodec.hashTile(img)
        if reg[h] then return reg[h] end
        nextIdx = nextIdx + 1; it:setImage(nextIdx, img); reg[h] = nextIdx
        return nextIdx
    end
    local function freshEntryAt(cellIdx, pixKey)
        local e = LayerModel.newFrameLayersFromFlat(pos375(1))
        local t = newMockImage(16, 16, "white"); t.pixels[pixKey] = true
        local idx = regT(t)
        e.layers[1].positions[cellIdx] = idx
        return e
    end

    -- Zelle 27 = Raster (2,2): hat in alle vier Richtungen einen Nachbarn.
    -- "up": Kantenpixel (7,0) tritt oben aus -> Nachbar 2 (Zelle darueber)
    -- bekommt es an der UNTEREN Kante (7,15).
    local eu = freshEntryAt(27, "7,0")
    local cu = LayerModel.shiftTileContent(eu, 1, 27, "up", getT, regT)
    check(#cu == 2 and cu[1] == 2 and cu[2] == 27, "'up' Zelle 27: Zelle 2 (darueber) + 27 geaendert")
    check(it:getImage(eu.layers[1].positions[2]):sample(7, 15) == "black",
        "'up': austretender oberer Streifen landet an der Unterkante des oberen Nachbarn (7,15)")

    -- "down": Kantenpixel (7,15) -> Nachbar 52 (darunter) an der OBERKANTE (7,0).
    local ed = freshEntryAt(27, "7,15")
    LayerModel.shiftTileContent(ed, 1, 27, "down", getT, regT)
    check(it:getImage(ed.layers[1].positions[52]):sample(7, 0) == "black",
        "'down': austretender unterer Streifen landet an der Oberkante des unteren Nachbarn (7,0)")

    -- "left": Kantenpixel (0,7) -> Nachbar 26 (links) an der RECHTEN Kante (15,7).
    local el = freshEntryAt(27, "0,7")
    LayerModel.shiftTileContent(el, 1, 27, "left", getT, regT)
    check(it:getImage(el.layers[1].positions[26]):sample(15, 7) == "black",
        "'left': austretender linker Streifen landet an der Rechtskante des linken Nachbarn (15,7)")

    -- Raster-Rand: Zelle 1 nach "up" -> KEIN Nachbar, nur Zelle 1 aendert
    -- sich, der austretende obere Streifen faellt weg.
    local eEdge = freshEntryAt(1, "3,0")
    local ce = LayerModel.shiftTileContent(eEdge, 1, 1, "up", getT, regT)
    check(#ce == 1 and ce[1] == 1, "'up' an der Rasterkante (Zelle 1): nur Zelle 1 geaendert (kein Nachbar)")
    check(it:getImage(eEdge.layers[1].positions[1]):sample(3, 0) ~= "black",
        "'up' an der Kante: das Kantenpixel ist weg (faellt aus dem Raster)")

    -- Zelle 25 (Raster (25,1), rechter Rand) nach "right" -> kein Nachbar.
    local eR = freshEntryAt(25, "15,4")
    local cR = LayerModel.shiftTileContent(eR, 1, 25, "right", getT, regT)
    check(#cR == 1 and cR[1] == 25, "'right' am rechten Rasterrand (Zelle 25): nur Zelle 25 geaendert")
end

section("LayerModel: shiftTileContent auf oberer Ebene -- Nicht-Tinte = transparent, leere Zelle -> absent (Spec 010, US1)")
do
    local it = playdate.graphics.imagetable.new(1)
    it:setImage(1, newMockImage(16, 16, "white"))
    local reg, nextIdx = {}, 1
    local getT = function(i) return it:getImage(i) end
    local regT = function(img)
        local h = ImageStoreCodec.hashTile(img)
        if reg[h] then return reg[h] end
        nextIdx = nextIdx + 1; it:setImage(nextIdx, img); reg[h] = nextIdx
        return nextIdx
    end
    -- 3-Ebenen-Entry; obere Ebene (layerIndex 1) ist aktiv. Zelle 27 traegt
    -- ein echtes Obere-Ebene-Tile (kColorClear-Grund) mit EINEM Ink-Pixel an
    -- der rechten Kante (15,5); Nachbar 28 ist "absent" (0).
    local e = LayerModel.newFrameLayersFromFlat(pos375(1))
    e.layers[2].positions[27] = regT((function() local t = newMockImage(16,16,"clear"); t.pixels["15,5"] = true; return t end)())
    e.layers[2].positions[28] = 0

    local ch = LayerModel.shiftTileContent(e, 2, 27, "right", getT, regT)
    check(#ch == 2, "obere Ebene: Zelle + Nachbar geaendert")
    check(e.layers[2].positions[27] == 0,
        "obere Ebene: die Ausgangszelle ist nach dem Austritt komplett transparent -> 'absent' (0)")
    check(e.layers[2].positions[28] ~= 0,
        "obere Ebene: der zuvor leere Nachbar traegt jetzt ein Tile (der austretende Streifen)")
    check(it:getImage(e.layers[2].positions[28]):sample(0, 5) == "black",
        "obere Ebene: der Streifen liegt an der linken Kante des Nachbarn (0,5)")
end

section("EditorRoom: shiftActiveLayer(dir, cellIdx) verschiebt genau diese Zelle + Nachbar, Rest unberuehrt (Spec 010, US1, FR-004)")
do
loadEditorV11("shift1t", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Base", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Ink",  positions = pos375(0), visible = true },
    } },
    { frameIndex = 1, duration = 100, layers = {
        { layerIndex = 0, name = "Base", positions = pos375(1), visible = true },
    } },
}, 4)
local sd = EditorRoom:getImageData()
-- echtes Obere-Ebene-Tile: kColorClear-Grund + EIN Ink-Pixel an der Rechtskante
local curTile = newMockImage(16, 16, "clear"); curTile.pixels["15,5"] = true
sd.imagetable:setImage(4, curTile)
sd.frameLayers[1].layers[2].positions[1] = 4   -- Zelle 1, obere Ebene
sd.activeLayer = 2
local f2before = {}
for i = 1, 375 do f2before[i] = sd.frameLayers[2].layers[1].positions[i] end
local pos3before = {}
for i = 3, 375 do pos3before[i] = sd.frameLayers[1].layers[2].positions[i] end

check(EditorRoom:shiftActiveLayer("right", 1) == true, "shiftActiveLayer('right', 1) laeuft durch")
check(sd.frameLayers[1].layers[2].positions[1] == 0,
    "Zelle 1 (obere Ebene): nach dem Austritt komplett transparent -> absent")
local nb = sd.imagetable:getImage(sd.frameLayers[1].layers[2].positions[2])
check(nb and nb:sample(0, 5) == "black", "Zelle 2: austretender Streifen an der linken Kante angekommen")
check(sd.frameLayers[1].layers[1].positions[1] == 1, "Basisebene (nicht aktiv) an Zelle 1 unveraendert")
local rest3ok = true
for i = 3, 375 do if sd.frameLayers[1].layers[2].positions[i] ~= pos3before[i] then rest3ok = false end end
check(rest3ok, "obere Ebene: alle Zellen ausser 1 und 2 unveraendert (kein Ganz-Ebenen-Shift)")
local f2same = true
for i = 1, 375 do if sd.frameLayers[2].layers[1].positions[i] ~= f2before[i] then f2same = false end end
check(f2same, "Frame 2 vollstaendig unveraendert (FR-004)")
check(sd.frames[1][1] ~= nil and sd.frames[1][2] ~= nil, "Composite-Cache an Zelle 1 + 2 nachgezogen")

-- ohne cellIdx -> Zelle unter dem Editor-Cursor (Default (1,1) -> Zelle 1)
local curTile2 = newMockImage(16, 16, "clear"); curTile2.pixels["15,8"] = true
sd.imagetable:setImage(5, curTile2)
sd.frameLayers[1].layers[2].positions[1] = 5
check(EditorRoom:shiftActiveLayer("right") == true, "shiftActiveLayer('right') ohne cellIdx nutzt die Cursor-Zelle")
check(sd.imagetable:getImage(sd.frameLayers[1].layers[2].positions[2]):sample(0, 8) == "black",
    "...und verschiebt genau die Cursor-Zelle (1) in den Nachbarn (2)")

-- Struktur ueberlebt Speichern + Laden
sd.id = "shift1t-rt"
local shco = ImageStoreCodec.newSaveOperation(sd)
while coroutine.status(shco) ~= "dead" do coroutine.resume(shco) end
local shrl
local shlco = ImageStoreCodec.newLoadOperation("shift1t-rt")
while coroutine.status(shlco) ~= "dead" do local ok, r = coroutine.resume(shlco); if ok and r then shrl = r end end
check(shrl and #shrl.frameLayers[1].layers == 3 and #shrl.frameLayers[1].layers[2].positions == 375,
    "nach Save+Reload: 3 Ebenen, 375 Positionen erhalten")
check(shrl and shrl.frameLayers[1].layers[1].positions[1] == 1, "nach Save+Reload: Basisebene unveraendert")
end

section("ZoomRoom: B + Pfeiltaste verschiebt die Zelle unter dem Zoom-Cursor (Spec 010, US1, FR-001)")
do
    -- Mock-EditorRoom: prueft, dass ZoomRoom die Richtung UND eine Zell-Nummer
    -- (die Cursor-Zelle) durchreicht.
    local shiftArgs = {}
    local edMock = {
        applyTileEdits = noop,
        shiftActiveLayer = function(_, dir, cellIdx)
            table.insert(shiftArgs, { dir = dir, cellIdx = cellIdx }); return true
        end,
        currentZoomContext = function()
            return { slots = ctxSlots, gridState = ctxGridState, showGrid = true, imageData = {} }
        end,
    }
    ctxSlots[2][2].frameIndexPos = 138   -- Cursor-Slot traegt eine Zell-Nummer
    ZoomRoom:init(noop, {}, edMock)
    ZoomRoom:setFromEditorContext({ slots = ctxSlots, gridState = ctxGridState, showGrid = true, imageData = {} })
    local zh = ZoomRoom:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    zh.upButtonDown()  -- ohne B -> nur Cursorbewegung
    check(#shiftArgs == 0, "Pfeil ohne B verschiebt nichts (nur Cursor, Regressionsschutz)")
    heldButtons[playdate.kButtonB] = true
    zh.rightButtonDown()
    heldButtons[playdate.kButtonB] = false
    check(shiftArgs[1] and shiftArgs[1].dir == "right" and shiftArgs[1].cellIdx == 138,
        "B + Pfeil ruft editorRoom:shiftActiveLayer(dir, <Cursor-Zelle>) auf")
end

section("ZoomRoom: B + Pfeil verschiebt die echte Cursor-Zelle in den Nachbarn (Integration, Spec 010, US1)")
do
loadEditorV11("zoomshift1t", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Base", positions = pos375(1), visible = true },
    } },
}, 2)
local zs = EditorRoom:getImageData()
-- Editor-Cursor auf (1,1) -> Zoom-Kontext hat Zelle 1 im Zentrum (Slot 2,2).
local curTile = newMockImage(16, 16, "white"); curTile.pixels["15,6"] = true
zs.imagetable:setImage(2, curTile)
zs.frameLayers[1].layers[1].positions[1] = 2

local pixelMock = { setCurrentTile = noop }
ZoomRoom:init(function() end, pixelMock, EditorRoom)
ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())
local zih = ZoomRoom:inputHandler()
for b in pairs(heldButtons) do heldButtons[b] = nil end
heldButtons[playdate.kButtonB] = true
zih.rightButtonDown()
heldButtons[playdate.kButtonB] = false
check(zs.frameLayers[1].layers[1].positions[1] ~= 2, "B+Rechts: die Cursor-Zelle (1) wurde neu berechnet")
check(zs.imagetable:getImage(zs.frameLayers[1].layers[1].positions[2]):sample(0, 6) == "black",
    "B+Rechts: austretender Streifen der Cursor-Zelle liegt jetzt im rechten Nachbarn (Zelle 2)")
check(zs.frameLayers[1].layers[1].positions[3] == 1, "andere Zellen der Basisebene unveraendert (kein Ganz-Screen-Shift)")
end

-- ── SelectionRoom: Kreis-Schwenk des selektierten Eintrags (Spec 006 US6, ───
-- revidiert) ──────────────────────────────────────────────────────────────

section("SelectionRoom: selektierter Eintrag bleibt kreisförmig maskiert und schwenkt den Bildausschnitt über die Zeit, nicht selektierte Einträge bleiben unverändert zentriert")

table.insert(storedImages, { id = "panimg", name = "panimg", frameCount = 1, lastEdited = 2 })

local panPreview = newMockImage(400, 240, "white")
local previewsById = { panimg = panPreview, bild1 = newMockImage(400, 240, "white") }
ImageStore.getPreviewImage = function(id) return previewsById[id] end

SelectionRoom:entered()  -- baut Eintraege neu (inkl. panimg)

local function indexOfEntryId(targetId)
    for i, img in ipairs(storedImages) do
        if img.id == targetId then return i end
    end
    return nil
end

local idxPanImg = indexOfEntryId("panimg")
SelectionRoom:setSelectedIndex(idxPanImg)

mockTimeMs = 0
SelectionRoom:update()

-- Der Schwenk-Ausschnitt aendert sich mit der Zeit: getPanningThumbnail()
-- liefert an zwei verschiedenen Zeitpunkten unterschiedliche, aber jeweils
-- gueltige (72x72, maskierte) Thumbnails.
local thumbA = SelectionRoom:getPanningThumbnail("panimg")
mockTimeMs = 1000  -- Viertelperiode von PAN_PERIOD_MS=4000 -> anderer Ausschnitt
local thumbB = SelectionRoom:getPanningThumbnail("panimg")
check(thumbA ~= nil and thumbB ~= nil, "Schwenk-Thumbnail wird zu beiden Zeitpunkten erzeugt")
local thumbAWidth = thumbA:getSize()
check(thumbAWidth == 72, "Schwenk-Thumbnail bleibt auf Kreisdurchmesser (72px) begrenzt, unabhaengig vom Ausschnitt")

-- Nicht selektierte Einträge bleiben unverändert: bild1 ist NICHT selektiert,
-- getThumbnail() liefert weiterhin den gecachten, zentrierten Ausschnitt.
local nonSelectedThumb1 = SelectionRoom:getThumbnail("bild1")
local nonSelectedThumb2 = SelectionRoom:getThumbnail("bild1")
check(nonSelectedThumb1 == nonSelectedThumb2, "Thumbnail nicht selektierter Einträge bleibt gecacht (kein Schwenk)")

check(true, "update() mit selektiertem Bild-Eintrag laeuft ohne Fehler durch")

-- ══════════════════════════════════════════════════════════════════════════════
--  Spec 010: Layer-Datenmodell, Transparenz & Speicherformat v1.1
-- ══════════════════════════════════════════════════════════════════════════════

-- ── PixelTransparency: 3-Zustands-Codec ─────────────────────────────────────

section("PixelTransparency: encode/decode + Praedikate (Spec 010, US2)")
check(PixelTransparency.encode("opaque") == 0 and PixelTransparency.encode("transparent") == 1
    and PixelTransparency.encode("empty") == 2, "encode bildet die drei Zustandsnamen auf 0/1/2 ab")
check(PixelTransparency.decode(0) == "opaque" and PixelTransparency.decode(1) == "transparent"
    and PixelTransparency.decode(2) == "empty", "decode ist die Umkehrung von encode")
check(PixelTransparency.encode("bloedsinn") == 0, "unbekannter Zustandsname faellt auf opaque zurueck")
check(PixelTransparency.isTransparent(1) and not PixelTransparency.isTransparent(0),
    "isTransparent nur fuer Code 1")
check(PixelTransparency.isOpaque(0) and PixelTransparency.isOpaque(nil) and not PixelTransparency.isOpaque(1),
    "isOpaque fuer 0 und nil (Alt-Tiles ohne Transparenzinfo)")
check(PixelTransparency.isEmpty(2) and not PixelTransparency.isEmpty(0), "isEmpty nur fuer Code 2")
check(PixelTransparency.sanitize(7) == 0 and PixelTransparency.sanitize(nil) == 0
    and PixelTransparency.sanitize(1) == 1, "sanitize klemmt Fremdwerte auf opaque, gueltige bleiben")
check(PixelTransparency.fromColor("black") == 0 and PixelTransparency.fromColor("clear") == 1
    and PixelTransparency.fromColor("white") == 2, "fromColor: schwarz->opaque, clear->transparent, weiss->empty")
check(PixelTransparency.toColor(0) == "black" and PixelTransparency.toColor(1) == "clear"
    and PixelTransparency.toColor(2) == "white", "toColor ist die Umkehrung von fromColor")

-- ── LayerModel: Konstruktion & Validierung ─────────────────────────────────

section("LayerModel: Konstruktion neuer Ebenen (Spec 010, Foundational)")
local baseLayer = LayerModel.newLayer(0, nil)
check(baseLayer.layerIndex == 0 and baseLayer.name == "Layer 1", "Basisebene: layerIndex 0, Default-Name 'Layer 1'")
check(#baseLayer.positions == 375, "Basisebene hat genau 375 Positionen")
check(baseLayer.positions[1] == 1 and baseLayer.positions[375] == 1,
    "Basisebene fuellt jede Zelle mit dem Weiss-Tile (Index 1)")
local upperLayer = LayerModel.newLayer(1, "Character")
check(upperLayer.layerIndex == 1 and upperLayer.name == "Character", "Obere Ebene uebernimmt Name")
check(upperLayer.positions[1] == 0 and upperLayer.positions[200] == 0,
    "Obere Ebene startet komplett 'absent' (0) -> Basisebene scheint durch")

local flat = {}
for i = 1, 375 do flat[i] = (i % 2 == 0) and 2 or 1 end
local entry = LayerModel.newFrameLayersFromFlat(flat, 150)
check(entry.duration == 150 and #entry.layers == 3,
    "newFrameLayersFromFlat: IMMER 3 Ebenen (Basis + 2 leere), uebernommene duration")
check(entry.layers[1].layerIndex == 0 and entry.layers[1].name == "Layer 1", "Ebene 1 ist die Basisebene")
check(entry.layers[1].positions[2] == 2 and entry.layers[1].positions[3] == 1,
    "flache Positionen werden 1:1 in die Basisebene uebernommen")
check(entry.layers[1].positions ~= flat, "Positionen werden kopiert, nicht referenziert")
check(entry.layers[2].positions[1] == 0 and entry.layers[3].positions[1] == 0,
    "Ebenen 2 + 3 starten komplett 'absent' (0)")
check(entry.layers[2].layerIndex == 1 and entry.layers[3].layerIndex == 2, "layerIndex fortlaufend 0..2")

section("LayerModel: validate() erzwingt genau 3 Ebenen (Spec 010, Third Round)")
check(LayerModel.validate(entry) == true, "3-Ebenen-Entry ist gueltig")
local badCount = LayerModel.cloneFrameLayers(entry)
badCount.layers[4] = LayerModel.newLayer(3, "L4")
check(LayerModel.validate(badCount) == false, "4 Ebenen -> ungueltig (feste Struktur = 3)")
local badCount2 = LayerModel.cloneFrameLayers(entry)
badCount2.layers[3] = nil
check(LayerModel.validate(badCount2) == false, "2 Ebenen -> ungueltig (feste Struktur = 3)")
local badIndex = LayerModel.cloneFrameLayers(entry)
badIndex.layers[2].layerIndex = 5
check(LayerModel.validate(badIndex) == false, "nicht fortlaufende layerIndex -> ungueltig")
local badLen = LayerModel.cloneFrameLayers(entry)
badLen.layers[1].positions = { 1, 2, 3 }
check(LayerModel.validate(badLen) == false, "positions != 375 -> ungueltig")
local badBase = LayerModel.cloneFrameLayers(entry)
badBase.layers[1].positions[1] = 0
check(LayerModel.validate(badBase) == false, "Basisebene mit 'absent' (0) -> ungueltig (Ebene 1 hat keine Transparenz)")

section("LayerModel: padTo3 fuellt fehlende obere Ebenen leer auf")
local one = { duration = 100, layers = { LayerModel.newLayer(0, "Layer 1") } }
LayerModel.padTo3(one)
check(#one.layers == 3, "1 Ebene -> auf 3 aufgefuellt")
check(one.layers[2].positions[1] == 0 and one.layers[3].positions[7] == 0, "ergaenzte Ebenen sind leer")
local four = LayerModel.cloneFrameLayers(entry)
four.layers[4] = LayerModel.newLayer(3, "L4")
LayerModel.padTo3(four)
check(#four.layers == 3, "4 Ebenen -> auf 3 gestutzt")

-- ── LayerModel: aktive Ebene / Wrap-Around (US3) ───────────────────────────

section("LayerModel: cycleActive/clampActive Wrap-Around (Spec 010, US3, FR-017)")
local cyc = LayerModel.newFrameLayersFromFlat(flat)
check(LayerModel.cycleActive(cyc, 1, 1) == 2 and LayerModel.cycleActive(cyc, 2, 1) == 3,
    "vorwaerts: 1 -> 2 -> 3")
check(LayerModel.cycleActive(cyc, 3, 1) == 1, "vorwaerts-Wrap: 3 -> 1")
check(LayerModel.cycleActive(cyc, 1, -1) == 3, "rueckwaerts-Wrap: 1 -> 3")
check(LayerModel.cycleActive(cyc, 2, -1) == 1, "rueckwaerts: 2 -> 1")
check(LayerModel.clampActive(cyc, 4) == 1, "Index ausserhalb 1..3 -> 1 (defensiv)")
check(LayerModel.clampActive(cyc, 2) == 2, "gueltiger Index bleibt erhalten")
check(LayerModel.clampActive(cyc, nil) == 1, "nil -> 1")

-- ── LayerModel: Compositing ────────────────────────────────────────────────

section("LayerModel: compositeToFlat stapelt Ebenen (Spec 010, US3, data-model 'Three-Layer Frame')")
local comp = LayerModel.newFrameLayersFromFlat(flat)          -- Basis: gerade Zellen = 2, Ebenen 2+3 leer
comp.layers[2].positions[1] = 9                               -- Character deckt Zelle 1
comp.layers[3].positions[1] = 15                              -- Effects deckt Zelle 1 (oberste gewinnt)
comp.layers[2].positions[4] = 7                               -- nur Character deckt Zelle 4
local flatComposite = LayerModel.compositeToFlat(comp)
check(flatComposite[1] == 15, "Zelle 1: oberste beitragende Ebene (Effects, Tile 15) gewinnt")
check(flatComposite[4] == 7, "Zelle 4: nur Character traegt bei -> Tile 7")
check(flatComposite[2] == 2, "Zelle 2: keine obere Ebene -> Basisebene (Tile 2)")
check(#flatComposite == 375, "Compositing liefert exakt 375 Positionen")
comp.layers[3].visible = false
check(LayerModel.compositeToFlat(comp)[1] == 9,
    "unsichtbare Ebene wird uebersprungen -> Character (Tile 9) gewinnt Zelle 1")

-- compositeToTiles: pixel-genaue Ueberblendung. Die Basisebene traegt IMMER
-- bei (nie "absent"). Traegt eine obere Ebene mit tatsaechlich transparenten
-- Pixeln bei, wird gemerged; ist das oberste beitragende Tile hingegen
-- vollstaendig opak, deckt es die Ebenen darunter ohnehin komplett ab und
-- dessen Index bleibt unveraendert (kein unnoetiges neues Tile). Zellen mit
-- nur der Basisebene bleiben ebenfalls unveraendert.
-- (T053 jetzt in den Renderpfad verdrahtet: EditorRoom/ImageStoreCodec
-- nutzen dies statt compositeToFlat; die Merge-Rate wird durch die
-- Opak-Kurzschluss-Pruefung in compositeCellTile niedrig gehalten.)
do
    local c2 = LayerModel.newFrameLayersFromFlat(flat)  -- flat: gerade Zellen = Tile 2, ungerade = Tile 1
    c2.layers[2].positions[4] = 7     -- Zelle 4: Basis (2) + Character (7, mit Transparenz)
    c2.layers[2].positions[1] = 8     -- Zelle 1: Basis (1) + Character (8, mit Transparenz) +
    c2.layers[3].positions[1] = 9     -- Effects (9, mit Transparenz)
    local registered = 0
    -- Tiles 7/8/9 tragen ein transparentes Pixel, damit sie NICHT ueber den
    -- Opak-Kurzschluss zurueckgegeben werden, sondern echt gemerged werden
    -- (siehe compositeCellTile: vollstaendig opake oberste Tiles decken
    -- alles darunter ab und werden unveraendert durchgereicht).
    local getT = function(i)
        local img = newMockImage(16, 16, "white")
        img.pixels["0,0"] = "clear"
        return img
    end
    local regT = function(img) registered = registered + 1; return 100 + registered end
    local out = LayerModel.compositeToTiles(c2, getT, regT)
    check(out[2] == 2, "Zelle 2 (nur Basisebene) -> Basistile-Index unveraendert, kein neues Tile")
    check(out[4] >= 101 and out[1] >= 101, "Zellen mit transparentem oberem Tile -> zusammengefuehrtes Tile")
    check(registered == 2, "genau 2 Merges (Zelle 1 + Zelle 4), nicht pro leerer Zelle")
    check(#out == 375, "375 Positionen")
end

section("LayerModel: compositeBelow liefert Onion-Skin-Hintergrund fuer die Zoomkette (Bugfix, Debugging-Session 2026-09-01)")
do
    local c3 = LayerModel.newFrameLayersFromFlat(flat)  -- Basis: gerade Zellen = 2, ungerade = 1
    c3.layers[2].positions[1] = 20   -- Ebene 2 traegt an Zelle 1 bei
    c3.layers[3].positions[1] = 30   -- Ebene 3 traegt ebenfalls an Zelle 1 bei
    local seen = {}
    local getT = function(i) seen[#seen + 1] = i; return newMockImage(16, 16, "white") end

    check(LayerModel.compositeBelow(c3, 1, 1, getT) == nil,
        "aktive Ebene = Basis (1) -> nichts darunter, nil (Aufrufer faellt auf Weiss zurueck)")

    seen = {}
    local bg2 = LayerModel.compositeBelow(c3, 1, 2, getT)
    check(bg2 ~= nil, "aktive Ebene = 2 -> Hintergrund aus Ebene 1 (Basis) vorhanden")
    check(#seen == 1 and seen[1] == 1, "nur die Basisebene (Tile 1) traegt zum Hintergrund unter Ebene 2 bei")

    seen = {}
    local bg3 = LayerModel.compositeBelow(c3, 1, 3, getT)
    check(bg3 ~= nil, "aktive Ebene = 3 -> Hintergrund aus Ebenen 1+2 vorhanden (zusammengefuehrt)")
    check(#seen == 2 and seen[1] == 1 and seen[2] == 20,
        "Basis (1) UND Ebene 2 (20) tragen zum Hintergrund unter Ebene 3 bei, unten-nach-oben")

    check(LayerModel.compositeBelow(c3, 2, 2, getT) ~= nil,
        "Basisebene traegt praktisch immer bei -> Hintergrund unter Ebene 2 auch fuer unbearbeitete Zellen vorhanden")

    -- unsichtbare Ebene zaehlt nicht zum Hintergrund
    c3.layers[2].visible = false
    seen = {}
    local bg3b = LayerModel.compositeBelow(c3, 1, 3, getT)
    check(bg3b ~= nil and #seen == 1 and seen[1] == 1,
        "ausgeblendete Ebene 2 traegt nicht zum Hintergrund unter Ebene 3 bei -> nur Basis (1)")
end

-- ── ImageStoreCodec: 3-Zustands-Hash & Vergleich (spec.md Edge Case Z.104) ──

section("ImageStoreCodec: hashTile/imagesVisiblyEqual unterscheiden 3 Zustaende (Spec 010)")
local whiteTile = newMockImage(16, 16, "white")
local clearTile = newMockImage(16, 16, "clear")
local whiteTile2 = newMockImage(16, 16, "white")
check(ImageStoreCodec.hashTile(whiteTile) ~= ImageStoreCodec.hashTile(clearTile),
    "voll-weisses und voll-transparentes Tile hashen unterschiedlich (Dedup trennt sie, spec.md:104)")
check(ImageStoreCodec.hashTile(whiteTile) == ImageStoreCodec.hashTile(whiteTile2),
    "zwei gleich aussehende Tiles hashen identisch")
check(ImageStoreCodec.imagesVisiblyEqual(whiteTile, whiteTile2) == true,
    "identische Tiles sind visuell gleich")
check(ImageStoreCodec.imagesVisiblyEqual(whiteTile, clearTile) == false,
    "weiss vs. transparent sind NICHT visuell gleich (3-Zustands-Vergleich)")
local blackOnWhite = newMockImage(16, 16, "white")
blackOnWhite.pixels["0,0"] = true
local blackOnClear = newMockImage(16, 16, "clear")
blackOnClear.pixels["0,0"] = true
check(ImageStoreCodec.hashTile(blackOnWhite) ~= ImageStoreCodec.hashTile(blackOnClear),
    "gleiches Schwarz-Muster, unterschiedlicher Hintergrund -> unterschiedlicher Hash")

-- ── ImageStoreCodec: createFramesTableV11 ──────────────────────────────────

section("ImageStoreCodec: createFramesTableV11 schreibt v1.1, laesst leere obere Ebenen weg (Spec 010, T005)")
-- 3-Ebenen-Entry, Ebene 2 hat Inhalt, Ebene 3 leer -> es werden 2 Eintraege geschrieben.
local twoLayerEntry = LayerModel.newFrameLayersFromFlat(flat)
twoLayerEntry.layers[2].name = "Character"
twoLayerEntry.layers[2].positions[1] = 3
local v11 = ImageStoreCodec.createFramesTableV11("demo", { twoLayerEntry }, 4)
check(v11.version == "1.1", "version-Feld ist der String '1.1'")
check(v11.tileCount == 4 and v11.gridWidth == 25 and v11.gridHeight == 15, "Metafelder wie gehabt")
check(#v11.frames == 1 and v11.frames[1].frameIndex == 0 and v11.frames[1].duration == 100,
    "Frame 0 mit Default-Dauer 100")
check(#v11.frames[1].layers == 2,
    "Ebene 3 ist leer -> nur 2 Ebeneneintraege geschrieben (leere obere Ebenen weggelassen)")
check(v11.frames[1].layers[1].layerIndex == 0 and v11.frames[1].layers[2].layerIndex == 1,
    "fortlaufender layerIndex")
check(v11.frames[1].layers[2].name == "Character" and v11.frames[1].layers[2].positions[1] == 3,
    "Ebenenname und -positionen werden uebernommen")
-- Alle oberen Ebenen leer -> nur Ebene 1 geschrieben.
local baseOnly = LayerModel.newFrameLayersFromFlat(flat)
local v11base = ImageStoreCodec.createFramesTableV11("demo", { baseOnly }, 4)
check(#v11base.frames[1].layers == 1, "nur Basisebene mit Inhalt -> 1 Ebeneneintrag auf Platte")
local badEntry = { duration = 100, layers = { { positions = { 1, 2, 3 } } } }
local v11bad = ImageStoreCodec.createFramesTableV11("demo", { badEntry }, 4)
check(#v11bad.frames == 0, "Frame mit positions-Laenge != 375 wird verworfen")

-- ── ImageStoreCodec: pruneUnusedTilesLayered ───────────────────────────────

section("ImageStoreCodec: pruneUnusedTilesLayered bereinigt ueber alle Ebenen (Spec 010, T009)")
do
    local it = buildTaggedImagetable(6)                       -- 1,2 Basis + 3,4,5,6
    local base = LayerModel.newLayer(0, "Layer 1")
    for i = 1, 375 do base.positions[i] = 1 end
    base.positions[1] = 3
    local upper = LayerModel.newLayer(1, "Character")         -- alles 0
    upper.positions[2] = 6                                    -- referenziert Tile 6
    local pruneEntry = { duration = 100, layers = { base, upper } }
    local newIt, newFL, newCount = ImageStoreCodec.pruneUnusedTilesLayered(it, { pruneEntry }, 6)
    check(newCount == 4, "genutzt: 1,2,3,6 -> 4 Tiles (4 und 5 entfallen)")
    check(newIt:getImage(4).tag == 6, "Tile 6 rueckt auf Index 4")
    check(newFL[1].layers[1].positions[1] == 3, "Basisebene: Tile 3 behaelt Index 3")
    check(newFL[1].layers[2].positions[2] == 4, "obere Ebene: vormals Tile 6 zeigt jetzt auf Index 4")
    check(newFL[1].layers[2].positions[1] == 0, "'absent' (0) bleibt 0 (obere Ebene traegt hier nichts bei)")
    check(#newFL[1].layers == 2, "Ebenenstruktur bleibt erhalten")
end

-- ── ImageStoreCodec: Round-Trip Speichern -> Laden (v1.1) ──────────────────

section("ImageStoreCodec: v1.1 Round-Trip erhaelt Ebenen + Transparenz-Metadaten (Spec 010, T006/T031)")
do
    local it = buildTaggedImagetable(5)
    local base = LayerModel.newLayer(0, "Background")
    for i = 1, 375 do base.positions[i] = 1 end
    base.positions[1] = 3
    local character = LayerModel.newLayer(1, "Character")
    character.positions[5] = 4
    local effects = LayerModel.newLayer(2, "Effects")
    effects.positions[9] = 5
    local imageData = {
        id = "layer-roundtrip",
        name = "layer-roundtrip",
        imagetable = it,
        frameLayers = { { duration = 120, layers = { base, character, effects } } },
        activeLayer = 1,
        hashIndex = {},
    }
    local co = ImageStoreCodec.newSaveOperation(imageData)
    while coroutine.status(co) ~= "dead" do
        local okr, errr = coroutine.resume(co)
        check(okr, "newSaveOperation (3 Ebenen) laeuft ohne Fehler durch: " .. tostring(errr))
    end
    local savedJson = datastoreFiles["saves/layer-roundtrip/frames"]
    check(savedJson and savedJson.version == "1.1", "frames.json v1.1 geschrieben")
    check(savedJson and #savedJson.frames[1].layers == 3, "3 Ebenen persistiert")
    check(savedJson and savedJson.frames[1].layers[2].name == "Character", "Ebenenname 'Character' persistiert")
    check(savedJson and savedJson.frames[1].duration == 120, "Frame-Dauer 120 persistiert")

    local lco = ImageStoreCodec.newLoadOperation("layer-roundtrip")
    local loaded
    while coroutine.status(lco) ~= "dead" do
        local okl, res = coroutine.resume(lco)
        check(okl, "newLoadOperation laeuft ohne Fehler durch: " .. tostring(res))
        if okl and res then loaded = res end
    end
    check(loaded and loaded.frameLayers and #loaded.frameLayers[1].layers == 3,
        "geladen: 3 Ebenen rekonstruiert")
    check(loaded and loaded.frameLayers[1].layers[3].name == "Effects", "Ebenenname 'Effects' rekonstruiert")
    check(loaded and loaded.frameLayers[1].layers[1].layerIndex == 0
        and loaded.frameLayers[1].layers[2].layerIndex == 1
        and loaded.frameLayers[1].layers[3].layerIndex == 2, "layerIndex fortlaufend 0..2")
    check(loaded and loaded.activeLayer == 1, "activeLayer startet bei 1 (Sitzungszustand, nicht persistiert)")
    check(loaded and #loaded.frames == 1 and #loaded.frames[1] == 375,
        "kompositiertes flaches frames-Array fuer Tilemap/Vorschau vorhanden")
end

-- ── ImageStoreCodec: Rueckwaertskompatibilitaet v1.0 -> v1.1 ───────────────

section("ImageStoreCodec: v1.0-Bild laedt als einzelne opake Ebene (Spec 010, US2 FR-010, T021)")
do
    local flatFrame = {}
    for i = 1, 375 do flatFrame[i] = 1 end
    flatFrame[1] = 2
    -- v1.0-Schema: flaches 375er-Array je Frame, KEIN layers-Feld, version = 1
    datastoreFiles["saves/legacy-v10/frames"] =
        { version = 1, name = "legacy", tileCount = 2, frames = { flatFrame } }
    datastoreImages["saves/legacy-v10/sheet"] = newMockImage(32, 16, "white")

    local lco = ImageStoreCodec.newLoadOperation("legacy-v10")
    local loaded
    while coroutine.status(lco) ~= "dead" do
        local okl, res = coroutine.resume(lco)
        if okl and res then loaded = res end
    end
    check(loaded ~= nil, "v1.0-Bild laedt ohne Fehler")
    check(loaded and #loaded.frameLayers[1].layers == 3,
        "Auto-Upgrade: Alt-Inhalt -> Ebene 1, Ebenen 2+3 leer ergaenzt (immer 3)")
    check(loaded and loaded.frameLayers[1].layers[1].name == "Layer 1", "Ebene 1 heisst 'Layer 1'")
    check(loaded and loaded.frameLayers[1].layers[1].positions[1] == 2
        and loaded.frameLayers[1].layers[1].positions[2] == 1, "Alt-Positionen 1:1 in Ebene 1")
    check(loaded and loaded.frameLayers[1].layers[2].positions[1] == 0
        and loaded.frameLayers[1].layers[3].positions[1] == 0, "Ebenen 2+3 komplett leer (0)")
    check(loaded and loaded.frames[1][1] == 2, "kompositiertes frames-Array entspricht der Basisebene")

    -- Re-Save schreibt v1.1, aber nur EINEN Ebeneneintrag (leere obere weggelassen)
    loaded.id = "legacy-v10"
    local sco = ImageStoreCodec.newSaveOperation(loaded)
    while coroutine.status(sco) ~= "dead" do coroutine.resume(sco) end
    local resaved = datastoreFiles["saves/legacy-v10/frames"]
    check(resaved.version == "1.1", "naechstes Speichern hebt die Datei auf v1.1")
    check(#resaved.frames[1].layers == 1,
        "Alt-Bild bleibt auf Platte kompakt: nur 1 Ebeneneintrag (leere Ebenen 2+3 weggelassen)")
end

section("ImageStoreCodec: Laden erzwingt das 3-Layer-Limit (Spec 010, FR-012b, T007)")
do
    local function layerObj(idx0, tile)
        local p = {}
        for i = 1, 375 do p[i] = (idx0 == 0) and 1 or 0 end
        p[1] = tile
        return { layerIndex = idx0, name = "L" .. idx0, positions = p, visible = true }
    end
    datastoreFiles["saves/toomany/frames"] = {
        version = "1.1", name = "toomany", tileCount = 6,
        frames = { { frameIndex = 0, duration = 100,
            layers = { layerObj(0, 3), layerObj(1, 4), layerObj(2, 5), layerObj(3, 6) } } },
    }
    datastoreImages["saves/toomany/sheet"] = newMockImage(112, 16, "white")
    local lco = ImageStoreCodec.newLoadOperation("toomany")
    local loaded
    while coroutine.status(lco) ~= "dead" do
        local okl, res = coroutine.resume(lco)
        if okl and res then loaded = res end
    end
    check(loaded and #loaded.frameLayers[1].layers == 3,
        "vierte Ebene wird beim Laden verworfen -> maximal 3 Ebenen")
end

-- ══════════════════════════════════════════════════════════════════════════════
--  Spec 010 US4: Frame Management View
-- ══════════════════════════════════════════════════════════════════════════════

dofile("Source/FrameManagementView.lua")

-- Baut ein imageData mit n unterscheidbaren Frames (Tile-Index i+10 an Zelle 1
-- der Basisebene UND im flachen Composite-Cache).
local function makeMultiFrameImageData(n)
    local fl, fr = {}, {}
    for i = 1, n do
        local e = LayerModel.newFrameLayersFromFlat(pos375(1))
        e.layers[1].positions[1] = i + 10
        fl[i] = e
        fr[i] = LayerModel.compositeToFlat(e)
    end
    return { id = "fmv", name = "fmv", imagetable = buildTaggedImagetable(2),
             frameLayers = fl, frames = fr, activeLayer = 1, hashIndex = {} }
end

section("FrameManagementView (Room): Navigation, A-Toggle, Verschieben, Menue-Loeschen/-Duplizieren (Spec 010, US4, 8./9. Runde)")
local fmvSwitchedTo = nil
local edStub = {}
FrameManagementView:init(function(r) fmvSwitchedTo = r end, edStub)

local fdata = makeMultiFrameImageData(4)
FrameManagementView:setImageData(fdata, 3)
local fh = FrameManagementView:inputHandler()
for b in pairs(heldButtons) do heldButtons[b] = nil end
crankTicksValue = 0
FrameManagementView:entered()                      -- baut Grid + Thumbnails, registriert das Menue

check(mockMenuItemLabels[1] == "delete frame" and mockMenuItemLabels[2] == "duplicate frame",
    "entered() registriert 'delete frame' + 'duplicate frame' im System-Menue")

-- Frame 3 markieren, nach links schieben -> Reihenfolge 1,3,2,4
fh.AButtonDown()                                   -- markiert Cursor (Frame 3)
fh.leftButtonDown()
check(fdata.frameLayers[2].layers[1].positions[1] == 13
    and fdata.frames[2][1] == 13, "Links: markierter Frame 3 wandert auf Position 2 (beide Arrays im Gleichschritt)")
check(fdata.frameLayers[3].layers[1].positions[1] == 12, "Frame 2 ist nun an Position 3")
fh.leftButtonDown()
check(fdata.frameLayers[1].layers[1].positions[1] == 13, "Links nochmal: jetzt an Position 1 (Reihenfolge 3,1,2,4)")
fh.leftButtonDown()
check(fdata.frameLayers[1].layers[1].positions[1] == 13, "Links am Anfang: No-op (geklemmt)")

-- A ist ein reiner Umschalter: A auf dem markierten Frame hebt die Markierung
-- auf und LOESCHT NICHT (Ninth Round).
fh.AButtonDown()                                   -- Markierung weg (Frame steht auf Position 1)
check(#fdata.frameLayers == 4, "A auf markiertem Frame loescht NICHT (Toggle)")
fh.leftButtonDown()                               -- ohne Markierung: nur Cursor -> No-op am Anfang
check(#fdata.frameLayers == 4 and fdata.frameLayers[1].layers[1].positions[1] == 13,
    "ohne Markierung bewegt das D-Pad nur den Cursor, verschiebt keinen Frame")

-- Loeschen laeuft ueber das System-Menue + A/B-Bestaetigungsdialog.
-- Cursor auf Position 1; "delete frame" -> Dialog -> A bestaetigt.
mockMenuItemCallbacks["delete frame"]()
fh.AButtonDown()                                   -- (A) delete im Dialog
check(#fdata.frameLayers == 3 and #fdata.frames == 3, "'delete frame' + (A) loescht den Cursor-Frame (4 -> 3)")

-- (B) cancel bricht den Dialog folgenlos ab
mockMenuItemCallbacks["delete frame"]()
fh.BButtonDown()                                   -- (B) cancel
check(#fdata.frameLayers == 3, "(B) im Loeschdialog aendert nichts")

-- Bis auf 1 Frame loeschen; danach ist 'delete frame' folgenlos (kein Dialog)
mockMenuItemCallbacks["delete frame"](); fh.AButtonDown()   -- 3 -> 2
mockMenuItemCallbacks["delete frame"](); fh.AButtonDown()   -- 2 -> 1
check(#fdata.frameLayers == 1, "auf 1 Frame heruntergeloescht")
mockMenuItemCallbacks["delete frame"]()
check(#fdata.frameLayers == 1, "'delete frame' bei 1 Frame ist ein No-op (FR-020)")
fh.AButtonDown()                                   -- kein offener Dialog -> nur A-Toggle
check(#fdata.frameLayers == 1, "...und kein Dialog wurde geoeffnet")

-- 'duplicate frame' fuegt eine tiefe Kopie direkt hinter dem Cursor ein
mockMenuItemCallbacks["duplicate frame"]()
check(#fdata.frameLayers == 2 and #fdata.frames == 2, "'duplicate frame' fuegt einen Frame ein (1 -> 2)")

-- Verlassen: B + Kurbel VORWAERTS, scharf erst nach einem B-Release
FrameManagementView:setImageData(makeMultiFrameImageData(3), 2)
for b in pairs(heldButtons) do heldButtons[b] = nil end
crankTicksValue = 0
heldButtons[playdate.kButtonB] = true
FrameManagementView:entered()                      -- bReleasedSinceEnter = false
fmvSwitchedTo = nil
crankTicksValue = 4                                -- Kurbel-Nachlauf der Eintrittsgeste, B noch gehalten
FrameManagementView:update()
check(fmvSwitchedTo == nil, "B noch nie losgelassen -> Kurbel-Nachlauf fuehrt NICHT heraus (FR-022 Arming)")
crankTicksValue = 0
heldButtons[playdate.kButtonB] = false
FrameManagementView:update()                       -- B einmal losgelassen -> armiert
check(fmvSwitchedTo == nil, "B loslassen allein fuehrt nicht heraus")
heldButtons[playdate.kButtonB] = true
crankTicksValue = 4
FrameManagementView:update()                       -- jetzt: B gehalten + Kurbel vorwaerts, armiert
check(fmvSwitchedTo == edStub, "B + Kurbel vorwaerts nach einem B-Release -> switchRoom(editorRoom)")
crankTicksValue = 0
for b in pairs(heldButtons) do heldButtons[b] = nil end

section("FrameManagementView (Room): Raster-Navigation, Hoch/Runter-Umordnung, thumbCache-Invariante (Spec 010, US4)")
do
    local g = makeMultiFrameImageData(7)   -- 3 Spalten -> Zeilen [1,2,3][4,5,6][7]
    FrameManagementView:init(function() end, edStub)
    FrameManagementView:setImageData(g, 1)
    local gh = FrameManagementView:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    crankTicksValue = 0
    FrameManagementView:entered()
    check(#g.frames == 7, "Vorbedingung: 7 Frames")

    -- Reine Cursor-Navigation (keine Markierung): links/rechts +-1 in der Zeile,
    -- hoch/runter +- 3. Kein Frame bewegt sich.
    local order0 = {}
    for i = 1, 7 do order0[i] = g.frameLayers[i].layers[1].positions[1] end
    gh.rightButtonDown()                  -- Cursor 1 -> 2
    gh.downButtonDown()                   -- Cursor 2 -> 5
    gh.rightButtonDown()                  -- Cursor 5 -> 6
    gh.downButtonDown()                   -- Cursor 6 -> 9 ausserhalb -> No-op (bleibt 6)
    local unchanged = true
    for i = 1, 7 do
        if g.frameLayers[i].layers[1].positions[1] ~= order0[i] then unchanged = false end
    end
    check(unchanged, "reine D-Pad-Navigation bewegt keinen Frame; hoch/runter = +-3, an den Rasterenden geklemmt")

    -- Markieren + Runter: der markierte Frame wandert eine Rasterzeile = 3
    -- Positionen als DREI sequenzielle Nachbar-Swaps.
    FrameManagementView:setImageData(g, 1)
    FrameManagementView:entered()
    local reindexOps = {}
    edStub.onFramesReindexed = function(_, op) reindexOps[#reindexOps + 1] = op end
    gh.AButtonDown()                      -- markiert Frame an Position 1 (Inhalt 11)
    gh.downButtonDown()                   -- Position 1 -> 4
    check(g.frameLayers[4].layers[1].positions[1] == 11, "Runter: markierter Frame wandert von Position 1 auf 4")
    check(#reindexOps == 3, "eine Rasterzeile runter = 3 onFramesReindexed({swapped})-Aufrufe")
    check(reindexOps[1].swapped ~= nil and reindexOps[3].swapped ~= nil, "jeder Schritt meldet ein {swapped}-Paar (Spec-011-sicher)")
    edStub.onFramesReindexed = nil

    -- Nach mehreren Struktur-Aenderungen laeuft ein erneuter entered() (baut die
    -- Thumbnails komplett neu) ohne "erfundene SDK-API" durch — Invariante
    -- #thumbCache == frameCount haelt (sonst kaeme spaeter ein nil-Zugriff).
    FrameManagementView:setImageData(makeMultiFrameImageData(3), 2)
    FrameManagementView:entered()
    mockMenuItemCallbacks["duplicate frame"]()   -- 3 -> 4
    mockMenuItemCallbacks["delete frame"](); FrameManagementView:inputHandler().AButtonDown()  -- 4 -> 3
    FrameManagementView:entered()
    FrameManagementView:update()
    check(true, "duplicate + delete + erneuter entered()/update() laufen ohne erfundene SDK-API durch")
end

section("FrameManagementView (Room): 'duplicate frame' respektiert die 12-Frame-Grenze (Spec 010, US4)")
do
    local big = makeMultiFrameImageData(12)
    FrameManagementView:init(function() end, edStub)
    FrameManagementView:setImageData(big, 6)
    local bh = FrameManagementView:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    crankTicksValue = 0
    FrameManagementView:entered()
    mockMenuItemCallbacks["duplicate frame"]()
    check(#big.frameLayers == 12 and #big.frames == 12, "'duplicate frame' bei 12 Frames ist ein No-op (harte Obergrenze)")
end

section("EditorRoom: B + Kurbel rueckwaerts oeffnet die Frame Management View (Spec 010, US4, FR-018)")
local fmvMock = { _opened = false,
    setImageData = function(self, d, cf) self._opened = true; self._cf = cf end }
EditorRoom:init(function(room) editorSwitchedTo = room end, ZoomRoom, {}, fmvMock)
loadEditorV11("fmvgate", { threeLayerFrame(1), threeLayerFrame(2) }, 3)
editorSwitchedTo = nil
heldButtons[playdate.kButtonB] = true
crankTicksValue = -4                               -- B + Kurbel rueckwaerts (>= ZOOM_TICK_THRESHOLD)
EditorRoom:update()
check(fmvMock._opened == true, "FrameManagementView:setImageData wurde aufgerufen")
check(editorSwitchedTo == fmvMock, "switchRoom(frameManagementView) ausgeloest")
heldButtons[playdate.kButtonB] = false
crankTicksValue = 0

-- Rueckkehr: returnFrame klemmt currentFrame in die (evtl. kuerzere) Sequenz
local fg = EditorRoom:getImageData()
table.remove(fg.frameLayers, 2); table.remove(fg.frames, 2)   -- FMV hat Frame 2 geloescht
fg.returnFrame = 5                                            -- ausserhalb -> wird geklemmt
EditorRoom:entered()
check(fg.returnFrame == nil, "returnFrame wird nach dem Lesen zurueckgesetzt")
check(mockLastTilemap.lastFrame ~= nil, "Tilemap nach Rueckkehr aktualisiert (currentFrame geklemmt)")

-- Zurueck auf den echten Raum-Graphen fuer eventuelle Folgetests
EditorRoom:init(function(room) editorSwitchedTo = room end, ZoomRoom, {}, nil)

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011: Schuettel-Undo — Foundational-Module (Phase 2)
-- ══════════════════════════════════════════════════════════════════════════════

section("Spec 011: UndoHistory — Ringpuffer, Verdraengung, peekValid (V1-V4, FR-006/007)")
do
    local function contentEntry(frameIdx)
        return { kind = "content", op = "clear", frameIndex = frameIdx, layerArrayIndex = 1, cells = {} }
    end
    local function deleteEntry(idx)
        return { kind = "deleteFrame", op = "deleteFrame", index = idx, frameLayersEntry = {}, framesEntry = {} }
    end
    local function imgData(nFrames)
        local fl = {}
        for i = 1, nFrames do fl[i] = { layers = {} } end
        return { frameLayers = fl }
    end

    local h = UndoHistory.new()
    check(h:isEmpty(), "V3: neue History ist leer")
    check(h.MAX == 3, "MAX == 3")

    -- V1: 4x push -> nur die letzten 3, aeltester verdraengt (FIFO)
    local e1 = contentEntry(1)
    h:push(e1); h:push(contentEntry(2)); h:push(contentEntry(3)); h:push(contentEntry(4))
    check(#h.entries == 3, "V1: nach 4x push nur 3 Eintraege")
    local stillThere = false
    for _, e in ipairs(h.entries) do if e == e1 then stillThere = true end end
    check(not stillThere, "V1: der zuerst gepushte Eintrag ist verdraengt")

    -- V3: push + pop -> wieder leer
    local h2 = UndoHistory.new()
    h2:push(contentEntry(1)); h2:pop()
    check(h2:isEmpty(), "V3: nach push + pop wieder leer")

    -- V4: clear() leert auch bei 3 Eintraegen
    h:clear()
    check(h:isEmpty(), "V4: clear() leert vollstaendig")

    -- V2: peekValid verwirft content-Eintrag mit fehlendem Ziel-Frame (FR-006)
    local h3 = UndoHistory.new()
    h3:push(contentEntry(1))
    h3:push(contentEntry(5))   -- ungueltig gegen ein 3-Frame-Bild
    local e, reason = h3:peekValid(imgData(3))
    check(e ~= nil and e.frameIndex == 1, "V2: peekValid ueberspringt content mit fehlendem frameIndex")
    check(#h3.entries == 1, "V2: der ungueltige Eintrag wurde entfernt")
    check(reason == nil, "V2: reason nil (kein frame-limit-Fall)")

    -- FR-007: deleteFrame-Undo bei 12 Frames ist nicht anwendbar, liefert reason
    local h4 = UndoHistory.new()
    h4:push(deleteEntry(3))
    local e4, r4 = h4:peekValid(imgData(12))
    check(e4 == nil, "FR-007: deleteFrame-Undo bei 12 Frames nicht anwendbar (kein Dialog)")
    check(r4 == "frame-limit", "FR-007: reason == 'frame-limit'")
    check(#h4.entries == 0, "FR-007: der nicht anwendbare Eintrag wurde entfernt")

    -- deleteFrame unter 12 Frames ist anwendbar
    local h5 = UndoHistory.new()
    h5:push(deleteEntry(2))
    local e5 = h5:peekValid(imgData(3))
    check(e5 ~= nil and e5.kind == "deleteFrame", "deleteFrame-Undo bei < 12 Frames anwendbar")

    -- coalesceTarget: nur bei gleichem op/Ziel UND runOpen
    local h6 = UndoHistory.new()
    local run = { kind = "content", op = "shift", frameIndex = 2, layerArrayIndex = 1, cells = {}, runOpen = true }
    h6:push(run)
    check(h6:coalesceTarget("shift", 2, 1) == run, "coalesceTarget: offener Run wird fortgesetzt")
    check(h6:coalesceTarget("shift", 3, 1) == nil, "coalesceTarget: anderes Ziel -> nil")
    run.runOpen = false
    check(h6:coalesceTarget("shift", 2, 1) == nil, "coalesceTarget: geschlossener Run -> nil")
end

section("Spec 011: ShakeDetector — Kantenerkennung, Fehlalarm-Freiheit, Refraktaer (V12-V16)")
do
    -- V12: saubere Links-Rechts-Folge feuert
    local d = ShakeDetector.new()
    check(d:feed(1.0, 0, 0, 0) == false, "V12: erster +x-Ausschlag feuert noch nicht")
    check(d:feed(-1.0, 0, 0, 200) == true, "V12: -x-Ausschlag <= W ms danach -> Kante")

    -- V16: Refraktaersperre unterdrueckt das Feuern innerhalb R
    check(d:feed(1.0, 0, 0, 600) == false, "V16: +x waehrend Refraktaer (600 < 200+1200) feuert nicht")
    check(d:feed(-1.0, 0, 0, 700) == false, "V16: -x waehrend Refraktaer feuert nicht")
    check(d:feed(1.0, 0, 0, 1500) == false, "nach Refraktaer: erster neuer Ausschlag, noch keine Kante")
    check(d:feed(-1.0, 0, 0, 1600) == true, "V16: nach Refraktaer feuert eine neue Sequenz wieder")

    -- V13: 300 ruhige Samples feuern nie
    local d2 = ShakeDetector.new()
    local fired = false
    for i = 1, 300 do
        if d2:feed(0.1, 0, 0.99, i * 33) then fired = true end
    end
    check(not fired, "V13: 300 ruhige Samples (|x| < T) feuern nie")

    -- V14: Ausschlaege > W ms auseinander feuern nicht
    local d3 = ShakeDetector.new()
    d3:feed(1.0, 0, 0, 0)
    check(d3:feed(-1.0, 0, 0, 900) == false, "V14: -x 900 ms nach +x (> W) -> keine Kante")

    -- V15: nur positive Ausschlaege feuern nie
    local d4 = ShakeDetector.new()
    fired = false
    for i = 1, 10 do
        if d4:feed(1.0, 0, 0, i * 50) then fired = true end
    end
    check(not fired, "V15: nur +x-Ausschlaege feuern nie")

    -- reset() setzt den Zustand zurueck
    local d5 = ShakeDetector.new()
    d5:feed(1.0, 0, 0, 0)
    d5:reset()
    check(d5:feed(-1.0, 0, 0, 100) == false, "reset(): der vorherige +x-Ausschlag zaehlt nicht mehr")
end

section("Spec 011: UndoPrompt — modaler Dialog, handleA/handleB, No-op bei offen (V17-V19)")
do
    UndoPrompt.reset()
    local calls = 0
    UndoPrompt.open("Undo Rotation?", function() calls = calls + 1 end)
    check(UndoPrompt.isOpen() == true, "open() -> isOpen")

    -- V19: zweites open() aendert label/onConfirm nicht
    local otherCalls = 0
    UndoPrompt.open("Undo Clear Screen?", function() otherCalls = otherCalls + 1 end)
    UndoPrompt.handleA()
    check(calls == 1 and otherCalls == 0, "V19: zweites open() ist No-op (erster onConfirm laeuft, genau einmal)")
    check(UndoPrompt.isOpen() == false, "V17: handleA schliesst den Dialog")

    -- V18: handleB schliesst ohne onConfirm
    local cbCalls = 0
    UndoPrompt.open("Undo Frame loeschen?", function() cbCalls = cbCalls + 1 end)
    UndoPrompt.handleB()
    check(cbCalls == 0, "V18: handleB ruft onConfirm nicht")
    check(UndoPrompt.isOpen() == false, "V18: handleB schliesst den Dialog")

    UndoPrompt.draw()  -- No-op bei geschlossenem Dialog
    check(true, "draw() bei geschlossenem Dialog wirft nicht")

    -- offener Dialog: die gfx-Aufrufe (setColor/fillRect/drawRect/drawText +
    -- Integer-Division) muessen gegen den strikten SDK-Mock durchlaufen
    UndoPrompt.open("Undo Pixel-Verschiebung?", nil)
    UndoPrompt.draw()
    check(UndoPrompt.isOpen(), "draw() bei offenem Dialog laeuft ohne erfundene SDK-API durch")
    UndoPrompt.reset()
end

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011: Schuettel-Undo — EditorRoom-Integration (Phase 3, US1)
-- ══════════════════════════════════════════════════════════════════════════════

section("Spec 011: Clear Screen -> Undo stellt die aktive Ebene wieder her (V5, FR-002)")
loadEditorV11("s011clr", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [3] = 2, [7] = 2, [40] = 2 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    local before = {}
    for i = 1, 375 do before[i] = d.frameLayers[1].layers[1].positions[i] end
    mockMenuItemCallbacks["clear screen"]()
    check(d.frameLayers[1].layers[1].positions[3] == 1, "Vorbedingung: Clear Screen hat die aktive Ebene geleert")
    check(EditorRoom:undoLast() == "applied", "V5: undoLast() nach Clear Screen -> 'applied'")
    local same = true
    for i = 1, 375 do if d.frameLayers[1].layers[1].positions[i] ~= before[i] then same = false end end
    check(same, "V5: aktive Ebene elementweise identisch zum Stand vor Clear Screen")
    check(EditorRoom:undoLast() == "empty", "V5: Verlauf danach leer (ein Eintrag je Clear Screen)")

    -- V5b: Clear Screen auf einer OBEREN Ebene (absent-Zellen -> prevImage nil)
    d.activeLayer = 2
    d.frameLayers[1].layers[2].positions[10] = 2
    d.frameLayers[1].layers[2].positions[11] = 2
    mockMenuItemCallbacks["clear screen"]()
    check(d.frameLayers[1].layers[2].positions[10] == 0, "Vorbedingung: obere Ebene geleert (absent)")
    EditorRoom:undoLast()
    check(d.frameLayers[1].layers[2].positions[10] == 2 and d.frameLayers[1].layers[2].positions[11] == 2,
        "V5b: obere Ebene nach Undo wiederhergestellt")
    check(d.frameLayers[1].layers[2].positions[1] == 0, "V5b: unberuehrte absent-Zelle bleibt 0")
end

section("Spec 011: Pixel-Verschiebung — ein B-Halte-Run = ein Undo-Eintrag (V7)")
loadEditorV11("s011sh", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [40] = 2 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    local srcBefore = d.frameLayers[1].layers[1].positions[40]
    local nbrBefore = d.frameLayers[1].layers[1].positions[41]
    EditorRoom:shiftActiveLayer("right", 40)
    EditorRoom:shiftActiveLayer("right", 40)
    EditorRoom:shiftActiveLayer("right", 40)
    EditorRoom:endShiftRun()
    check(EditorRoom:undoLast() == "applied", "V7: undoLast() nach dem Shift-Run -> 'applied'")
    check(d.frameLayers[1].layers[1].positions[40] == srcBefore, "V7: Quellzelle 40 auf den Stand vor dem Run")
    check(d.frameLayers[1].layers[1].positions[41] == nbrBefore, "V7: Nachbarzelle 41 auf den Stand vor dem Run")
    check(EditorRoom:undoLast() == "empty", "V7: nur EIN Eintrag fuer den ganzen Run")
end

section("Spec 011: Rotation -> Undo stellt das Ausgangs-Tile der Zelle wieder her (V6, FR-002)")
loadEditorV11("s011rot", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [40] = 2 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0), visible = true },
        { layerIndex = 2, name = "Effects",    positions = pos375(0), visible = true },
    } },
}, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    local before = d.frameLayers[1].layers[1].positions[40]
    -- Rotation-Snapshot direkt einspielen (PixelRoom-Weg wird in Phase 3b getestet):
    -- prevImage = das aktuelle Tile-Bild der Zelle, danach die Zelle "rotiert"
    -- (hier: auf ein anderes Tile gesetzt, um die Aenderung zu simulieren).
    local prevImg = d.imagetable:getImage(before)
    EditorRoom:recordRotation(40, prevImg)
    d.frameLayers[1].layers[1].positions[40] = 1   -- "rotiertes" Ergebnis
    check(EditorRoom:undoLast() == "applied", "V6: undoLast() nach Rotation -> 'applied'")
    check(d.frameLayers[1].layers[1].positions[40] == before, "V6: Zelle 40 zeigt wieder das Ausgangs-Tile")
end

section("Spec 011: Frame loeschen -> Undo fuegt den Frame wieder ein (V9)")
loadEditorV11("s011del", { threeLayerFrame(11), threeLayerFrame(12), threeLayerFrame(13) }, 3)
do
    local d = EditorRoom:getImageData()
    d.frameLayers[2].layers[1].positions[1] = 99
    d.frames[2][1] = 99
    check(#d.frameLayers == 3, "Vorbedingung: 3 Frames")

    FrameManagementView:init(function() end, EditorRoom)
    FrameManagementView:setImageData(d, 2)
    local fh = FrameManagementView:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    crankTicksValue = 0
    FrameManagementView:entered()               -- registriert das Room-Menue
    mockMenuItemCallbacks["delete frame"]()     -- Cursor steht auf Frame 2
    fh.AButtonDown()                            -- (A) delete -> deleteFrame-Eintrag
    check(#d.frameLayers == 2, "Vorbedingung: Frame 2 geloescht")

    check(EditorRoom:undoLast() == "applied", "V9: undoLast() nach Frame loeschen -> 'applied'")
    check(#d.frameLayers == 3, "V9: Frame-Anzahl wieder 3")
    check(d.frameLayers[2].layers[1].positions[1] == 99, "V9: Frame 2 mit Inhalt an Position 2 zurueck")
    check(d.frames[2][1] == 99, "V9: flacher Composite-Cache von Frame 2 ebenfalls zurueck")
end

section("Spec 011: Malen erzeugt keinen Verlaufseintrag (V8, FR-002)")
loadEditorV11("s011paint", { threeLayerFrame(1) }, 3)
do
    local h = EditorRoom:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    heldButtons[playdate.kButtonA] = true
    h.AButtonDown()
    h.AButtonUp()
    heldButtons[playdate.kButtonA] = false
    check(EditorRoom:undoLast() == "empty", "V8: nach reinem Malen ist der Undo-Verlauf leer")
end

section("Spec 011: Schuetteln nur bei vorhandenem Undo -> Dialog, sonst Meldung (V22/V23)")
loadEditorV11("s011empty", { threeLayerFrame(1) }, 3)
do
    UndoPrompt.reset()
    EditorRoom:undoRequest()
    check(not UndoPrompt.isOpen(), "V23: leerer Verlauf -> kein Dialog")
    mockMenuItemCallbacks["clear screen"]()
    EditorRoom:undoRequest()
    check(UndoPrompt.isOpen(), "V22: nach Clear Screen -> Dialog offen")
    UndoPrompt.handleB()
    check(not UndoPrompt.isOpen(), "V18: (B) Nein schliesst den Dialog")
    check(EditorRoom:hasUndo(), "nach (B) Nein ist der Undo-Eintrag noch da")
    UndoPrompt.reset()
end

section("Spec 011: deleteFrame-Undo an der 12-Frame-Grenze -> kein Dialog (V23b, FR-007)")
do
    local f = {}
    for i = 1, 3 do f[i] = threeLayerFrame(i) end
    loadEditorV11("s011lim", f, 3)
    local d = EditorRoom:getImageData()
    FrameManagementView:init(function() end, EditorRoom)
    FrameManagementView:setImageData(d, 2)
    local fh = FrameManagementView:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    crankTicksValue = 0
    FrameManagementView:entered()
    mockMenuItemCallbacks["delete frame"](); fh.AButtonDown()   -- Frame 2 geloescht -> deleteFrame-Eintrag
    check(#d.frameLayers == 2, "Vorbedingung: Frame geloescht, Eintrag im Verlauf")
    while #d.frameLayers < 12 do
        d.frameLayers[#d.frameLayers + 1] = LayerModel.cloneFrameLayers(d.frameLayers[1])
        d.frames[#d.frames + 1] = LayerModel.copyArray(d.frames[1])
    end
    check(#d.frameLayers == 12, "Vorbedingung: 12 Frames")
    UndoPrompt.reset()
    EditorRoom:undoRequest()
    check(not UndoPrompt.isOpen(), "V23b: deleteFrame-Undo wuerde einen 13. Frame erzeugen -> kein Dialog")
    check(EditorRoom:undoLast() == "empty", "V23b: undoLast() liefert 'empty' (Eintrag ausgesiebt)")
end

section("Spec 011: PixelRoom Rotation-Snapshot-Lebenszyklus (V6/V11 Erfassungspunkt)")
do
    PixelRoom:init(function() end, {
        setNewTile = function() end, updateExistingTile = function() end,
        commitForTerminate = function() end,
    }, { onShakeSample = function() end, recordRotation = function() end })
    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)
    check(PixelRoom:consumeRotationSnapshot() == nil, "vor der ersten Rotation: kein Snapshot")

    -- V11: der Snapshot muss den Zustand UNMITTELBAR VOR der ersten Rotation
    -- festhalten, nicht den von setCurrentTile. Beweis: nach setCurrentTile (alle
    -- Zellen weiss) das Raster ueber "Invert" komplett auf Tinte kippen und ERST
    -- DANN rotieren -- der Snapshot muss schwarz sein.
    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)  -- frische Sitzung
    PixelRoom:entered()                       -- registriert den "Invert"-Menuepunkt
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    mockMenuItemCallbacks["Invert"]()         -- alle Zellen weiss -> Tinte
    crankChangeValue = 360
    PixelRoom:update()          -- erste Rotation -> Snapshot (jetzt: Tinte)
    crankChangeValue = 360
    PixelRoom:update()          -- zweite Rotation -> KEIN neuer Snapshot (coalesced)
    crankChangeValue = 0
    local snap = PixelRoom:consumeRotationSnapshot()
    check(snap ~= nil, "V6: Snapshot beim ERSTEN rotateGrid* genommen")
    check(snap ~= nil and snap:sample(0, 0) == "black",
        "V11: Snapshot zeigt den Post-Invert-Zustand -> Erfassung bei der Rotation, nicht bei setCurrentTile")
    check(PixelRoom:consumeRotationSnapshot() == nil, "V6: consumeRotationSnapshot() setzt zurueck (ein Eintrag je Sitzung)")

    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)
    check(PixelRoom:consumeRotationSnapshot() == nil, "V6: neue setCurrentTile-Sitzung -> Snapshot geleert")
end

section("Spec 011: Accelerometer nur in den Editier-Views gepollt (V21, FR-010)")
loadEditorV11("s011acc", { threeLayerFrame(1) }, 3)
do
    -- FR-017 Lebenszyklus: entered() startet den Sensor; handleLoadSuccess
    -- stoppt ihn NICHT (nur die Wege zurueck zum SelectionRoom tun das).
    check(accelRunning, "V21: nach erfolgreichem Laden laeuft der Accelerometer weiter (kein stop in handleLoadSuccess)")
    accelRunning = false; accelStartCount = 0
    EditorRoom:entered()   -- Rueckkehr aus der Zoomkette (imageData gesetzt)
    check(accelRunning and accelStartCount == 1, "V21: entered() mit geladenem Bild startet den Accelerometer (idempotent)")

    accelReadCount = 0
    EditorRoom:update()
    check(accelReadCount > 0, "V21: EditorRoom:update() liest den Accelerometer")

    ZoomRoom:init(function() end, {}, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())
    accelReadCount = 0
    ZoomRoom:update()
    check(accelReadCount > 0, "V21: ZoomRoom:update() liest den Accelerometer")

    accelReadCount = 0
    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)
    PixelRoom:update()
    check(accelReadCount > 0, "V21: PixelRoom:update() liest den Accelerometer")

    FrameManagementView:init(function() end, EditorRoom)
    FrameManagementView:setImageData(EditorRoom:getImageData(), 1)
    accelReadCount = 0
    FrameManagementView:update()
    check(accelReadCount == 0, "V21: FrameManagementView pollt den Accelerometer NICHT")
    accelXYZ = { 0, 0, 1 }
end

section("Spec 011: Undo-Dialog aus dem Zoom View -> commit + zurueck in den Tile View (V25)")
loadEditorV11("s011z", { threeLayerFrame(1) }, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    mockMenuItemCallbacks["clear screen"]()   -- riskante Operation -> Undo verfuegbar
    local switchedTo = nil
    ZoomRoom:init(function(r) switchedTo = r end, {}, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())
    UndoPrompt.reset()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    accelXYZ = { 1.0, 0, 0 }; mockTimeMs = 20000; ZoomRoom:update()
    accelXYZ = { -1.0, 0, 0 }; mockTimeMs = 20200; ZoomRoom:update()
    check(UndoPrompt.isOpen(), "Schuetteln im Zoom View oeffnet den Undo-Dialog")
    -- Der Commit + Room-Wechsel passiert bereits beim Oeffnen des Dialogs (die
    -- Historie muss VOR der Label-Wahl feststehen -- sonst zeigte der Dialog das
    -- Label eines aelteren Eintrags). Der Dialog erscheint dann im Tile View.
    check(switchedTo == EditorRoom, "V25: Schuetteln committet + wechselt sofort in den Tile View")
    ZoomRoom:inputHandler().AButtonDown()   -- (A) Ja
    check(not UndoPrompt.isOpen(), "V25: (A) Ja schliesst den Dialog")
    check(not EditorRoom:hasUndo(), "V25: der Clear-Screen-Eintrag wurde angewendet und entfernt")
    accelXYZ = { 0, 0, 1 }
end

section("Spec 011: Dialog-Label wird NACH dem Commit aufgeloest (V6/FR-012, Advisor-Review Item 2)")
loadEditorV11("s011lbl", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1), visible = true },
        { layerIndex = 1, name = "Character", positions = pos375(0), visible = true },
    } },
}, 8)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    UndoPrompt.reset()

    -- aelterer Eintrag: Clear Screen
    mockMenuItemCallbacks["clear screen"]()
    check(EditorRoom:hasUndo(), "Vorbedingung: ein Clear-Screen-Eintrag liegt vor")

    -- commitAndReturn-Stub: der Rotation-Eintrag entsteht ERST beim Commit
    -- (analog PixelRoom -> ZoomRoom:setNewTile -> recordRotation). Wuerde
    -- undoRequest das Label vor dem Commit waehlen, stuende hier "Undo Clear
    -- Screen?" -- angewendet wuerde aber die Rotation.
    d.frameLayers[1].layers[1].positions[40] = 2
    local committed = false
    local commitStub = function()
        committed = true
        EditorRoom:recordRotation(40, nil)               -- prevPosIndex = 2
        d.frameLayers[1].layers[1].positions[40] = 1     -- "Rotation" mutiert die Zelle
    end

    EditorRoom:undoRequest(commitStub)
    check(committed, "V6: undoRequest ruft commitAndReturn VOR peekValid")
    check(UndoPrompt.currentLabel() == "Undo Rotation?",
        "V6: Label zeigt den nach dem Commit juengsten Eintrag (Rotation), nicht den aelteren Clear")

    UndoPrompt.handleA()   -- (A) Ja
    check(d.frameLayers[1].layers[1].positions[40] == 2,
        "V6: (A) Ja macht die Rotation rueckgaengig -- die Aktion passt zum Label")
    check(EditorRoom:hasUndo(), "V6: der aeltere Clear-Screen-Eintrag ist noch vorhanden")
end

section("Spec 011: Undo-Dialog ist modal — schluckt D-Pad/Crank/A-Strich (V20, FR-013)")
loadEditorV11("s011mod", { threeLayerFrame(1) }, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    mockMenuItemCallbacks["clear screen"]()
    UndoPrompt.reset()
    EditorRoom:undoRequest()
    check(UndoPrompt.isOpen(), "Vorbedingung: Dialog offen")
    local h = EditorRoom:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end

    -- D-Pad + Crank bei offenem Dialog: wirkungslos, Dialog bleibt offen
    h.downButtonDown(); h.downButtonUp()
    h.rightButtonDown(); h.rightButtonUp()
    h.upButtonDown(); h.upButtonUp()
    check(UndoPrompt.isOpen(), "V20: D-Pad bei offenem Dialog wirkungslos (Dialog bleibt offen)")

    -- B = (B) Nein: schliesst, laesst den Eintrag unberuehrt
    h.BButtonDown()
    check(not UndoPrompt.isOpen(), "V20: B bei offenem Dialog = (B) Nein")
    check(EditorRoom:hasUndo(), "V20: (B) Nein laesst den Undo-Eintrag unberuehrt")

    -- A = (A) Ja: fuehrt den Undo aus
    EditorRoom:undoRequest()
    check(UndoPrompt.isOpen(), "Vorbedingung: Dialog erneut offen")
    heldButtons[playdate.kButtonA] = true
    h.AButtonDown()
    heldButtons[playdate.kButtonA] = false
    check(not UndoPrompt.isOpen(), "V20: A bei offenem Dialog = (A) Ja")
    check(not EditorRoom:hasUndo(), "V20: (A) Ja wendet den Eintrag an und entfernt ihn")
end

section("Spec 011: ZoomRoom:setNewTile reicht den Rotation-Snapshot an EditorRoom:recordRotation (V6-Naht, T014)")
loadEditorV11("s011seam", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Base", positions = pos375(1), visible = true },
    } },
}, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    d.frameLayers[1].layers[1].positions[1] = 2   -- Zentrumszelle traegt ein unterscheidbares Tile
    UndoPrompt.reset()
    EditorRoom:clearUndoHistory()

    -- Realistischer PixelRoom-Stub: genau die zwei Methoden, die ZoomRoom:setNewTile
    -- an der Rotation-Naht aufruft. Der erste consumeRotationSnapshot liefert ein
    -- Bild (= „es wurde rotiert"), danach nil.
    local snapImg = newMockImage(16, 16, "black")
    local consumed = 0
    local pixelMock = {
        setCurrentTile = function() end,
        consumeRotationSnapshot = function() consumed = consumed + 1; return consumed == 1 and snapImg or nil end,
    }
    local zoomSwitchedTo = nil
    ZoomRoom:init(function(r) zoomSwitchedTo = r end, pixelMock, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())

    -- B + Crank vorwaerts -> zoomIntoPixelRoom() setzt lastEditedSlot* + wechselt
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    heldButtons[playdate.kButtonB] = true
    crankTicksValue = 4
    ZoomRoom:update()
    check(zoomSwitchedTo == pixelMock, "Vorbedingung: Zoom-In in den (Mock-)PixelRoom, lastEditedSlot gesetzt")
    heldButtons[playdate.kButtonB] = false
    crankTicksValue = 0

    -- Commit zurueck aus dem PixelRoom: setNewTile konsumiert den Snapshot und
    -- meldet die Rotation an EditorRoom (die Naht, die keine andere V6-Prüfung fährt).
    ZoomRoom:setNewTile(newMockImage(16, 16, "white"))
    check(consumed == 1, "setNewTile konsumiert den Rotation-Snapshot des PixelRoom genau einmal")
    check(EditorRoom:hasUndo(), "V6-Naht: der Rotation-Eintrag ist im Verlauf gelandet")
    EditorRoom:undoRequest()
    check(UndoPrompt.currentLabel() == "Undo Rotation?", "V6-Naht: der Eintrag ist als Rotation gelabelt")
    UndoPrompt.handleB()
    EditorRoom:clearUndoHistory()
end

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011 Code-Review Nachbesserungen — Batch 1: Modal-/Undo-Korrektheit
-- (Findings F3, F5, F4, F9)
-- ══════════════════════════════════════════════════════════════════════════════

section("Review F4: UndoHistory:remapFrames zieht Frame-Umordnung/-Loeschung nach")
do
    -- (A) Swap komponiert wie die echte Frame-Datenbewegung: {1,2} dann {2,3}
    -- schiebt den urspruenglichen Frame 1 auf Slot 3.
    local h = UndoHistory.new()
    h:push({ kind = "content", op = "clear", frameIndex = 1, layerArrayIndex = 1, cells = {} })
    h:remapFrames({ swapped = { 1, 2 } })
    check(h.entries[1].frameIndex == 2, "F4: swap {1,2} -> content frameIndex 1 wird 2")
    h:remapFrames({ swapped = { 2, 3 } })
    check(h.entries[1].frameIndex == 3, "F4: danach swap {2,3} -> frameIndex 2 wird 3 (Umordnung komponiert)")

    -- (B) removed: hoehere Indizes ruecken auf, ein Eintrag AUF dem geloeschten
    -- Frame wird verworfen (sein Ziel existiert nicht mehr).
    local h2 = UndoHistory.new()
    h2:push({ kind = "content", op = "clear",  frameIndex = 2, layerArrayIndex = 1, cells = {} })
    h2:push({ kind = "content", op = "rotate", frameIndex = 4, layerArrayIndex = 1, cells = {} })
    h2:push({ kind = "content", op = "shift",  frameIndex = 1, layerArrayIndex = 1, cells = {} })
    h2:remapFrames({ removed = 2 })
    check(#h2.entries == 2, "F4: removed 2 verwirft den content-Eintrag mit frameIndex == 2")
    check(h2.entries[1].frameIndex == 3, "F4: removed 2 -> frameIndex 4 rueckt auf 3")
    check(h2.entries[2].frameIndex == 1, "F4: removed 2 -> frameIndex 1 (< 2) unveraendert")

    -- (C) deleteFrame-Slot (index) folgt Umordnung/Loeschung, wird nie verworfen.
    local h3 = UndoHistory.new()
    h3:push({ kind = "deleteFrame", op = "deleteFrame", index = 5, frameLayersEntry = {}, framesEntry = {} })
    h3:remapFrames({ removed = 2 })
    check(h3.entries[1].index == 4, "F4: removed 2 -> deleteFrame-Slot 5 rueckt auf 4")
    h3:remapFrames({ swapped = { 4, 1 } })
    check(h3.entries[1].index == 1, "F4: swap {4,1} -> deleteFrame-Slot 4 wird 1")
    check(#h3.entries == 1, "F4: deleteFrame-Eintrag bleibt trotz Umordnung erhalten (FR-007)")

    -- (D) inserted (Spec 010 Ninth Round, "duplicate frame"): Spiegel von
    -- removed — Frames >= idx ruecken um eins nach oben, nichts wird verworfen.
    local h4 = UndoHistory.new()
    h4:push({ kind = "content",     op = "clear", frameIndex = 1, layerArrayIndex = 1, cells = {} })
    h4:push({ kind = "content",     op = "shift", frameIndex = 3, layerArrayIndex = 1, cells = {} })
    h4:push({ kind = "deleteFrame", op = "deleteFrame", index = 4, frameLayersEntry = {}, framesEntry = {} })
    h4:remapFrames({ inserted = 3 })
    check(#h4.entries == 3, "F4: inserted verwirft keinen Eintrag")
    check(h4.entries[1].frameIndex == 1, "F4: inserted 3 -> frameIndex 1 (< 3) unveraendert")
    check(h4.entries[2].frameIndex == 4, "F4: inserted 3 -> frameIndex 3 (>= 3) rueckt auf 4")
    check(h4.entries[3].index == 5,      "F4: inserted 3 -> deleteFrame-Slot 4 (>= 3) rueckt auf 5")
end

section("Review F4: FrameManagementView-Umordnung zieht den Undo-Verlauf mit (Integration)")
loadEditorV11("s011f4", { threeLayerFrame(1), threeLayerFrame(2), threeLayerFrame(3) }, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    EditorRoom:clearUndoHistory()

    -- Auf Frame 3 navigieren, Zelle 7 markant setzen, dann 'clear screen' ->
    -- content-Eintrag mit frameIndex = 3.
    bDpad("rightButtonDown", "rightButtonUp")   -- Frame 2
    bDpad("rightButtonDown", "rightButtonUp")   -- Frame 3
    d.frameLayers[3].layers[1].positions[7] = 2
    mockMenuItemCallbacks["clear screen"]()
    check(EditorRoom:hasUndo(), "Vorbedingung: content-Undo-Eintrag fuer Frame 3 vorhanden")
    check(d.frameLayers[3].layers[1].positions[7] == 1
        and d.frameLayers[3].layers[1].positions[1] == 1, "Vorbedingung: Frame 3 / Ebene 1 geleert")

    -- In der FrameManagementView Frame 3 an Position 1 ziehen (zwei Swaps).
    FrameManagementView:init(function() end, EditorRoom)
    FrameManagementView:setImageData(d, 3)
    local fh = FrameManagementView:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    fh.AButtonDown()        -- markiert Frame 3
    fh.leftButtonDown()     -- swap 3<->2
    fh.leftButtonDown()     -- swap 2<->1  -> Ex-Frame-3 liegt jetzt auf Index 1
    check(d.frameLayers[1].layers[1].positions[7] == 1, "Ex-Frame-3 (geleert) liegt nach der Umordnung auf Index 1")

    EditorRoom:entered()   -- Rueckkehr in den Tile View
    check(EditorRoom:undoLast() == "applied", "F4: undoLast nach FMV-Umordnung -> 'applied'")
    check(d.frameLayers[1].layers[1].positions[7] == 2, "F4: Clear in Ex-Frame-3 (Index 1) rueckgaengig -> Zelle 7 = 2")
    check(d.frameLayers[1].layers[1].positions[1] == 3, "F4: uebrige Zellen von Ex-Frame-3 -> 3 (Basistile) zurueck")
    check(d.frameLayers[2].layers[1].positions[1] == 1, "F4: Nachbar-Frame (Ex-Frame-1) unberuehrt (Basistile 1)")
    check(d.frameLayers[3].layers[1].positions[1] == 2, "F4: Nachbar-Frame (Ex-Frame-2) unberuehrt (Basistile 2)")
    EditorRoom:clearUndoHistory()
end

section("Review F3: Systemmenue ist bei offenem Undo-Dialog gesperrt")
loadEditorV11("s011menu", { threeLayerFrame(1) }, 3)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    UndoPrompt.reset()

    -- Rotation-Eintrag anlegen und den Dialog dafuer oeffnen.
    d.frameLayers[1].layers[1].positions[9] = 2
    EditorRoom:recordRotation(9, d.imagetable:getImage(2))
    d.frameLayers[1].layers[1].positions[9] = 1
    d.frameLayers[1].layers[1].positions[20] = 3   -- Zeuge: 'clear screen' wuerde das auf 1 setzen
    EditorRoom:undoRequest()
    check(UndoPrompt.isOpen() and UndoPrompt.currentLabel() == "Undo Rotation?", "Vorbedingung: Rotation-Dialog offen")

    -- 'clear screen' aus dem Systemmenue bei offenem Dialog: folgenlos.
    mockMenuItemCallbacks["clear screen"]()
    check(UndoPrompt.currentLabel() == "Undo Rotation?", "F3: 'clear screen' bei offenem Dialog legt KEINEN neuen Eintrag an")
    check(d.frameLayers[1].layers[1].positions[20] == 3, "F3: 'clear screen' bei offenem Dialog liess die aktive Ebene unangetastet")

    -- (A) Ja nimmt die im Dialog benannte Rotation zurueck (Aktion == Label).
    UndoPrompt.handleA()
    check(d.frameLayers[1].layers[1].positions[9] == 2, "F3: (A) Ja macht die Rotation rueckgaengig, nicht ein 'clear'")
    EditorRoom:clearUndoHistory()
end

section("Review F5: ein neu geladenes Bild schliesst einen stehen gebliebenen Undo-Dialog")
do
    UndoPrompt.open("Undo Rotation?", function() error("stale onConfirm darf nie laufen") end)
    check(UndoPrompt.isOpen(), "Vorbedingung: Dialog offen")
    loadEditorV11("s011reset", { threeLayerFrame(1) }, 3)
    check(not UndoPrompt.isOpen(), "F5: handleLoadSuccess ruft UndoPrompt.reset() -> Dialog zu")
    EditorRoom:clearUndoHistory()
end

section("Review F9: Schuettel-Commit im Zoom View kehrt sofort aus update() zurueck")
loadEditorV11("s011f9z", { threeLayerFrame(1) }, 3)
do
    EditorRoom:clearUndoHistory()          -- leerer Verlauf -> Schuetteln committet nur, oeffnet keinen Dialog
    local lastRoom = nil
    local pixelMock = { setCurrentTile = function() end }
    ZoomRoom:init(function(r) lastRoom = r end, pixelMock, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    heldButtons[playdate.kButtonB] = true   -- B gehalten: ohne den return wuerde der Crank-Block weiter-zoomen

    accelXYZ = { 1.0, 0, 0 }; mockTimeMs = 41000; crankTicksValue = 0; ZoomRoom:update()
    lastRoom = nil
    -- 2. Sample kippt die Kante -> commitAndReturnToEditor(); im selben update() liegen 4 Crank-Ticks an
    accelXYZ = { -1.0, 0, 0 }; mockTimeMs = 41200; crankTicksValue = 4; ZoomRoom:update()
    check(lastRoom == EditorRoom, "F9: nach dem Schuettel-Commit laeuft der Crank-Block nicht mehr (kein Weiterzoomen in den PixelRoom)")

    crankTicksValue = 0
    heldButtons[playdate.kButtonB] = false
    accelXYZ = { 0, 0, 1 }
    EditorRoom:clearUndoHistory()
end

section("Review F9: Schuettel-Commit im Pixel View kehrt sofort aus update() zurueck")
loadEditorV11("s011f9p", { threeLayerFrame(1) }, 3)
do
    EditorRoom:clearUndoHistory()
    local lastRoom = nil
    local zoomMock = { setNewTile = function() end }
    PixelRoom:init(function(r) lastRoom = r end, zoomMock, EditorRoom)
    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)
    PixelRoom:entered()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    heldButtons[playdate.kButtonB] = true

    accelXYZ = { 1.0, 0, 0 }; mockTimeMs = 42000; crankTicksValue = 0; PixelRoom:update()
    lastRoom = nil
    accelXYZ = { -1.0, 0, 0 }; mockTimeMs = 42200; crankTicksValue = -4; PixelRoom:update()
    check(lastRoom == EditorRoom, "F9: nach dem Schuettel-Commit laeuft der Crank-Block nicht mehr (kein Zoom-Out in den ZoomRoom)")

    crankTicksValue = 0
    heldButtons[playdate.kButtonB] = false
    accelXYZ = { 0, 0, 1 }
    EditorRoom:clearUndoHistory()
end

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011 Code-Review Nachbesserungen — Batch 2: Crank-Rueckstau-Guards
-- (Findings F1, F2 / CR-01 praezisiert, ADR-047)
-- ══════════════════════════════════════════════════════════════════════════════

section("Review F2: EditorRoom entleert BEIDE Crank-Zaehler jeden Frame (B / ohne B / Dialog)")
loadEditorV11("s011cr2", { threeLayerFrame(1) }, 3)
do
    EditorRoom:clearUndoHistory()
    UndoPrompt.reset()
    for b in pairs(heldButtons) do heldButtons[b] = nil end

    -- Ohne B (Picker-Zweig): frueher wurde getCrankTicks NIE gelesen -> Rueckstau.
    crankChangeReadCount = 0; crankTicksReadCount = 0
    EditorRoom:update()
    check(crankTicksReadCount >= 1, "F2: ohne B liest update() getCrankTicks(4) trotzdem (Drain, kein Zoom-Rueckstau)")
    check(crankChangeReadCount >= 1, "F2: ohne B liest update() getCrankChange() (Picker)")

    -- Mit B (Zoom-Zweig): getCrankChange wird jetzt ebenfalls entleert.
    heldButtons[playdate.kButtonB] = true
    crankChangeReadCount = 0; crankTicksReadCount = 0
    EditorRoom:update()
    check(crankTicksReadCount >= 1, "F2: mit B liest update() getCrankTicks(4) (Zoomkette)")
    check(crankChangeReadCount >= 1, "F2: mit B liest update() getCrankChange() trotzdem (Drain, kein Picker-Sprung)")
    heldButtons[playdate.kButtonB] = false

    -- Offener Undo-Dialog: frueher lief handleCrank() gar nicht -> beide Zaehler stauten.
    mockMenuItemCallbacks["clear screen"]()
    EditorRoom:undoRequest()
    check(UndoPrompt.isOpen(), "Vorbedingung: Undo-Dialog offen")
    crankChangeReadCount = 0; crankTicksReadCount = 0
    EditorRoom:update()
    check(crankTicksReadCount >= 1 and crankChangeReadCount >= 1,
        "F2: bei offenem Dialog entleert update() weiterhin beide Crank-Zaehler")
    UndoPrompt.handleB()
    EditorRoom:clearUndoHistory()
end

section("Review F1: PixelRoom entleert BEIDE Crank-Zaehler jeden Frame (B / ohne B / Dialog)")
loadEditorV11("s011cr1", { threeLayerFrame(1) }, 3)
do
    EditorRoom:clearUndoHistory()
    UndoPrompt.reset()
    local zoomMock = { setNewTile = function() end, updateExistingTile = function() end }
    PixelRoom:init(function() end, zoomMock, EditorRoom)
    PixelRoom:setCurrentTile(newMockImage(16, 16, "white"), 5, nil)
    PixelRoom:entered()
    for b in pairs(heldButtons) do heldButtons[b] = nil end

    -- Ohne B (Rotations-Zweig): frueher blieb getCrankTicks ungelesen -> 4 Ticks
    -- aus einer 360-Grad-Rotation stauten sich fuer den naechsten B-Frame auf.
    crankChangeReadCount = 0; crankTicksReadCount = 0
    PixelRoom:update()
    check(crankTicksReadCount >= 1, "F1: ohne B liest update() getCrankTicks(4) trotzdem (Drain)")
    check(crankChangeReadCount >= 1, "F1: ohne B liest update() getCrankChange() (Rotation)")

    heldButtons[playdate.kButtonB] = true
    crankChangeReadCount = 0; crankTicksReadCount = 0
    PixelRoom:update()
    check(crankTicksReadCount >= 1, "F1: mit B liest update() getCrankTicks(4) (Zoom-Out)")
    check(crankChangeReadCount >= 1, "F1: mit B liest update() getCrankChange() trotzdem (Drain)")
    heldButtons[playdate.kButtonB] = false

    UndoPrompt.open("Undo Rotation?", function() end)
    crankChangeReadCount = 0; crankTicksReadCount = 0
    PixelRoom:update()
    check(crankTicksReadCount >= 1 and crankChangeReadCount >= 1,
        "F1: bei offenem Dialog entleert update() weiterhin beide Crank-Zaehler")
    UndoPrompt.reset()
    EditorRoom:clearUndoHistory()
end

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011 Code-Review Nachbesserungen — Batch 3: Zoom-Radieren-Transparenz
-- (Finding F6)
-- ══════════════════════════════════════════════════════════════════════════════

section("Review F6: Radieren auf einer oberen Ebene schreibt kColorClear, nicht opak-weiss")
do
    UndoPrompt.reset()
    local captured = nil
    local edMock = { applyTileEdits = function(_, e) captured = e end }

    local function ctxWith(originalImage, isBase)
        local slots3 = {}
        for sr = 1, 3 do
            slots3[sr] = {}
            for sc = 1, 3 do
                slots3[sr][sc] = (sr == 2 and sc == 2)
                    and { oob = false, originalImage = originalImage, frameIndexPos = 200, originalIndex = 7 }
                    or { oob = true }
            end
        end
        local g = {}
        for r = 1, 24 do g[r] = {}; for c = 1, 24 do g[r][c] = false end end
        g[12][12] = true   -- der Ink-Pixel an der Cursor-Zelle im 24x24-Raster
        return { slots = slots3, gridState = g, showGrid = true, imageData = {}, activeLayerIsBase = isBase }
    end

    local function eraseCursorCellAndCommit()
        for b in pairs(heldButtons) do heldButtons[b] = nil end
        heldButtons[playdate.kButtonA] = true
        ZoomRoom:inputHandler().AButtonDown()   -- beginStroke: Cursor-Zelle ist "an" -> Strich radiert
        ZoomRoom:inputHandler().AButtonUp()
        heldButtons[playdate.kButtonA] = false
        ZoomRoom:commitForTerminate()
    end

    -- Obere Ebene: der radierte 2x2-Block muss transparent werden.
    ZoomRoom:init(noop, {}, edMock)
    local upperTile = newMockImage(16, 16, "clear"); upperTile.pixels["6,6"] = true
    ZoomRoom:setFromEditorContext(ctxWith(upperTile, false))
    eraseCursorCellAndCommit()
    check(captured and captured[1], "F6: der radierte Slot erzeugt einen Edit")
    check(captured[1].newImage:sample(6, 6) == "clear",
        "F6: obere Ebene -> radierte 2x2-Zelle ist im Arbeitsbild transparent (kColorClear)")

    -- Gegenprobe Basisebene: dort bleibt der radierte Zustand opak-weiss.
    captured = nil
    local baseTile = newMockImage(16, 16, "white"); baseTile.pixels["6,6"] = true
    ZoomRoom:setFromEditorContext(ctxWith(baseTile, true))
    eraseCursorCellAndCommit()
    check(captured and captured[1].newImage:sample(6, 6) == "white",
        "F6: Basisebene -> radierter Zustand bleibt opak-weiss (keine Ueberkorrektur)")
end

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 011 Code-Review Nachbesserungen — Batch 4: Perf + Rest-Cleanup
-- (Findings F7, F11, F8, F10)
-- ══════════════════════════════════════════════════════════════════════════════

section("Review F7: applyDeleteFrameEntry haelt frameLayers/frames im Gleichschritt (framesEntry == nil)")
loadEditorV11("s011f7", { threeLayerFrame(1), threeLayerFrame(2), threeLayerFrame(3) }, 3)
do
    local d = EditorRoom:getImageData()
    d.frameLayers[2].layers[1].positions[5] = 3   -- unterscheidbare Zelle auf Frame 2
    EditorRoom:clearUndoHistory()

    -- deleteFrame-Eintrag OHNE gepufferten flachen Cache (defensiver Pfad).
    EditorRoom:recordDeleteFrame(2, LayerModel.cloneFrameLayers(d.frameLayers[2]), nil)
    table.remove(d.frameLayers, 2)
    table.remove(d.frames, 2)
    check(#d.frameLayers == 2 and #d.frames == 2, "Vorbedingung: Frame 2 entfernt, Arrays gleich lang")

    check(EditorRoom:undoLast() == "applied", "F7: undoLast des framesEntry-losen deleteFrame -> 'applied'")
    check(#d.frameLayers == #d.frames, "F7: frameLayers und frames sind nach dem Undo wieder gleich lang")
    check(#d.frameLayers == 3, "F7: Frame-Anzahl wieder 3")
    check(type(d.frames[2]) == "table" and #d.frames[2] == 375,
        "F7: der fehlende flache Cache-Eintrag wurde rekonstruiert (375 Positionen)")
    check(d.frames[2][5] == 3, "F7: der rekonstruierte Cache spiegelt die Ebenen-Struktur (Zelle 5 = Tile 3)")
    EditorRoom:clearUndoHistory()
end

section("Review F11: Pipette greift von der aktiven Ebene ab, nicht aus dem Composite-Cache")
loadEditorV11("s011f11", { threeLayerFrame(2) }, 4)
do
    local d = EditorRoom:getImageData()
    d.activeLayer = 1
    d.frameLayers[1].layers[1].positions[1] = 2   -- aktive (Basis-)Ebene: Tile 2 an der Cursor-Zelle
    d.frames[1][1] = 99                            -- Composite-Cache: kuenstlicher "merged"-Index

    -- evtl. stehen gebliebene status-/pick-Meldung aus frueheren Abschnitten per
    -- Timeout raeumen (draw() zeichnet statusMessage sonst ueber die Bauchbinde)
    mockTimeMs = mockTimeMs + 10000
    EditorRoom:update()

    local function bandText()
        local t = nil
        for _, c in ipairs(mockDrawTextCalls) do
            if type(c.text) == "string" then t = c.text end
        end
        return t
    end
    local ph = EditorRoom:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end

    mockDrawTextCalls = {}
    ph.BButtonDown(); ph.BButtonUp()   -- kurzer B-Tipp = Pipette
    EditorRoom:update()
    check(bandText() == "Tile 2 picked",
        "F11: Pipette meldet den Tile-Index der AKTIVEN Ebene (2), nicht den Composite-Cache-Wert (99)")

    d.activeLayer = 2                   -- obere, hier leere Ebene
    mockDrawTextCalls = {}
    ph.BButtonDown(); ph.BButtonUp()
    EditorRoom:update()
    check(bandText() == "Layer empty here", "F11: Pipette auf leerer oberer Ebene meldet 'Layer empty here'")
end

section("Review F8: 'All Similar' (updateExistingTile) stoesst ein Recomposite des aktuellen Frames an")
loadEditorV11("s011f8", { threeLayerFrame(2) }, 3)
do
    local d = EditorRoom:getImageData()

    -- (a) EditorRoom-Seite: onTileImageReplaced ersetzt den flachen Cache des Frames.
    local before = d.frames[1]
    EditorRoom:onTileImageReplaced(2)
    check(d.frames[1] ~= before, "F8: onTileImageReplaced kompositiert den aktuellen Frame neu (frisches frames-Array)")

    -- (b) ZoomRoom-Seite: updateExistingTile ruft editorRoom:onTileImageReplaced(tileIndex).
    local replacedIdx = nil
    local realFn = EditorRoom.onTileImageReplaced
    EditorRoom.onTileImageReplaced = function(self, idx) replacedIdx = idx; return realFn(self, idx) end
    ZoomRoom:init(function() end, { setCurrentTile = noop }, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())
    ZoomRoom:updateExistingTile(newMockImage(16, 16, "black"), 2)
    check(replacedIdx == 2, "F8: updateExistingTile ruft editorRoom:onTileImageReplaced(tileIndex)")
    EditorRoom.onTileImageReplaced = realFn
end

section("Review F10: ZoomRoom-Shift frischt nur die 1-2 betroffenen Slots auf (kein 3x3-Vollaufbau)")
loadEditorV11("s011f10", { threeLayerFrame(1) }, 3)
do
    UndoPrompt.reset()
    local d = EditorRoom:getImageData()
    d.frameLayers[1].layers[1].positions[1] = 2
    d.imagetable:setImage(2, (function() local t = newMockImage(16, 16, "white"); t.pixels["15,6"] = true; return t end)())

    local ctxCalls = 0
    local realCtx = EditorRoom.currentZoomContext
    EditorRoom.currentZoomContext = function(self) ctxCalls = ctxCalls + 1; return realCtx(self) end

    local pickedIdx = nil
    local pixelMock = { setCurrentTile = function(_, img, idx) pickedIdx = idx end }
    ZoomRoom:init(function() end, pixelMock, EditorRoom)
    ZoomRoom:setFromEditorContext(EditorRoom:currentZoomContext())   -- Vorbereitung (1 Aufruf)
    ctxCalls = 0

    local zih = ZoomRoom:inputHandler()
    for b in pairs(heldButtons) do heldButtons[b] = nil end
    heldButtons[playdate.kButtonB] = true
    zih.rightButtonDown()
    zih.rightButtonDown()
    zih.rightButtonDown()

    check(ctxCalls == 0,
        "F10: drei Shifts holen NICHT den vollen currentZoomContext (kein 9x compositeBelow / 576-Zellen-Rebuild je Tastendruck)")
    check(d.frameLayers[1].layers[1].positions[1] ~= 2,
        "F10: der Shift wirkt weiterhin (Cursor-Zelle der aktiven Ebene neu berechnet)")
    check(d.frameLayers[1].layers[1].positions[2] ~= 1,
        "F10: der austretende Streifen ist in den rechten Nachbarn (Zelle 2) gewandert")

    -- Nach dem Shift in den PixelRoom zoomen: die ZoomRoom MUSS den frischen
    -- Tile-Index der Cursor-Zelle durchreichen, nicht den PRE-Shift-Index --
    -- sonst ueberschreibt "All Similar" spaeter das falsche Tile in-place.
    crankTicksValue = 4
    ZoomRoom:update()
    crankTicksValue = 0
    heldButtons[playdate.kButtonB] = false
    check(pickedIdx == d.frameLayers[1].layers[1].positions[1],
        "F10: Zoom-In nach dem Shift reicht den AKTUELLEN Tile-Index der Cursor-Zelle durch (slot.originalIndex frisch)")

    EditorRoom.currentZoomContext = realCtx
end

-- ══ Spec 012: Kurbel in beide Richtungen + Download ═════════════════════════

section("Spec 012: gestureFromDegrees ordnet Richtung und Fortschritt zu (G-02)")
check(SyncService:gestureFromDegrees(0) == nil, "0 Grad: keine Anzeige")
check(SyncService:gestureFromDegrees(14) == nil and SyncService:gestureFromDegrees(-14) == nil,
    "unter 15 Grad (Wackeln): keine Anzeige")
local g = SyncService:gestureFromDegrees(360)
check(g and g.direction == "upload" and g.fraction == 0.5, "+360 Grad: Upload, 50 %")
g = SyncService:gestureFromDegrees(-180)
check(g and g.direction == "download" and g.fraction == 0.25, "-180 Grad: Download, 25 %")
check(SyncService:gestureFromDegrees(-5000).fraction == 1, "Fortschritt ist auf 100 % begrenzt")
local drawOk = pcall(function()
    SyncService:drawGesture(SyncService:gestureFromDegrees(400))
    SyncService:drawGesture(SyncService:gestureFromDegrees(-400))
end)
check(drawOk, "drawGesture zeichnet beide Richtungen ohne Fehler")

section("Spec 012: Kurbel rueckwaerts loest Download aus, vorwaerts Upload (G-01)")
do
    local uploads, downloads = {}, 0
    local realStartSync, realStartDownload = SyncService.startSync, SyncService.startDownload
    SyncService.startSync = function(self, id) table.insert(uploads, id) end
    SyncService.startDownload = function(self) downloads = downloads + 1 end

    SelectionRoom:entered()
    SelectionRoom:setSelectedIndex(1)  -- Bild
    crankChangeValue = -400; SelectionRoom:update()
    check(downloads == 0 and SelectionRoom:getCrankAccumDegrees() == -400, "-400 Grad: noch kein Download, Akkumulator -400")
    crankChangeValue = -400; SelectionRoom:update()
    check(downloads == 1 and #uploads == 0, "-800 Grad kumuliert: genau ein Download, kein Upload")
    check(SelectionRoom:getCrankAccumDegrees() == 0, "Akkumulator nach Ausloesen 0")

    crankChangeValue = 600; SelectionRoom:update()
    crankChangeValue = -100; SelectionRoom:update()
    check(SelectionRoom:getCrankAccumDegrees() == 500 and downloads == 1,
        "Richtungswechsel baut erst den Upload-Fortschritt ab (600 -> 500), kein Download")
    crankChangeValue = 300; SelectionRoom:update()
    check(#uploads == 1 and uploads[1] == "bild1", "+720 erreicht: Upload des selektierten Bildes")

    for _ = 1, 20 do
        crankChangeValue = 10; SelectionRoom:update()
        crankChangeValue = -10; SelectionRoom:update()
    end
    check(#uploads == 1 and downloads == 1 and SyncService:gestureFromDegrees(SelectionRoom:getCrankAccumDegrees()) == nil,
        "Wackeln (+-10 Grad) loest nichts aus und zeigt keine Gesten-Anzeige")

    SelectionRoom:setSelectedIndex(#storedImages + 1)  -- "+ New Image" (letzter Eintrag)
    crankChangeValue = 800; SelectionRoom:update()
    check(#uploads == 1 and SelectionRoom:getCrankAccumDegrees() == 0, "Neu-Eintrag: vorwaerts bleibt wirkungslos (kein Upload)")
    crankChangeValue = -800; SelectionRoom:update()
    check(downloads == 2, "Neu-Eintrag: rueckwaerts startet den Download")
    crankChangeValue = 0
    SyncService.startSync, SyncService.startDownload = realStartSync, realStartDownload
end

-- ── Download-Ablauf mit gemocktem HTTP ──────────────────────────────────────

-- Steuerbarer lokaler Index fuer die Download-Tests (ImageStore ist gemockt)
local testIndex = { version = 1, images = {} }
local realGetIndex, realIsIdTaken = ImageStore.getIndex, ImageStore.isIdTaken
ImageStore.getIndex = function() return testIndex end
ImageStore.isIdTaken = function(id)
    for _, img in ipairs(testIndex.images) do if img.id == id then return true end end
    return false
end

local function positionsJson(value)
    local p = {}
    for i = 1, 375 do p[i] = tostring(value) end
    return "[" .. table.concat(p, ",") .. "]"
end
local function framesJsonV11(name)
    return '{"version":"1.1","name":"' .. name .. '","gridWidth":25,"gridHeight":15,"tileCount":3,'
        .. '"frames":[{"frameIndex":0,"duration":100,"layers":[{"layerIndex":0,"name":"Layer 1","positions":'
        .. positionsJson(3) .. ',"visible":true}]}]}'
end
local function listJson(entries)
    local parts = {}
    for _, e in ipairs(entries) do
        parts[#parts + 1] = string.format(
            '{"id":"%s","client_image_id":%s,"name":"%s","frame_count":1,"hash":"%s","last_edited":1764400000}',
            e.id, e.client and ('"' .. e.client .. '"') or "null", e.name, e.hash)
    end
    return '{"status":"success","images":[' .. table.concat(parts, ",") .. ']}'
end
local function pump(n)
    for _ = 1, (n or 6) do
        if not SyncService:isBusy() then return end
        SyncService:tick()
    end
end
local function lastConn() return mockConnections[#mockConnections] end

local function resetDownloadState(images, records)
    testIndex.images = images
    SyncService:saveState({ uid = "pd-test", pin = "1234", paired = true, crankUsed = true, images = records })
    while SyncService:isModal() do SyncService:handleButton("B") end
    SyncService:consumeLibraryChange()
    SyncService:clearRemoteCache()   -- Spec 014: Server-Liste aus dem Vortest vergessen
end

-- Startet den Download und spielt Login + Liste durch
local function runListPhase(listBody)
    SyncService:startDownload()
    pump(2)
    check(lastConn().lastPath == "/login", "Download beginnt mit Login (gleiche Kette wie Upload)")
    simulateHttpResponse(200, '{"status":"success","session_token":"tok-dl","expires_at":"x"}')
    pump(2)
    local conn = lastConn()
    check(conn.lastMethod == "GET" and conn.lastPath == "/sync/images", "danach GET /sync/images")
    check(conn.lastHeaders and conn.lastHeaders["X-Session-Token"] == "tok-dl", "mit X-Session-Token-Header")
    simulateHttpResponse(200, listBody)
    pump(4)
end

-- Spielt nach A die beiden Datei-Downloads durch
local function runFilePhase(sheetBytes, framesBody)
    SyncService:handleButton("A")
    pump(2)
    check(lastConn().lastPath:match("^/sync/sheet/") ~= nil, "A laedt zuerst /sync/sheet/{id}")
    simulateHttpResponse(200, sheetBytes)
    pump(2)
    check(lastConn().lastPath:match("^/sync/frames/") ~= nil, "danach /sync/frames/{id}")
    simulateHttpResponse(200, framesBody)
    pump(10)
end

section("Spec 012: Download eines neuen Server-Bildes (US1, FR-006/FR-007/FR-009)")
resetDownloadState(
    { { id = "hero", name = "hero", frameCount = 1, lastEdited = 100 } },
    { hero = { hash = "h-hero", lastEdited = 100 } })
runListPhase(listJson({
    { id = "aaaaaaaa-0000-4000-8000-000000000001", client = "hero", name = "hero", hash = "h-hero" },
    { id = "aaaaaaaa-0000-4000-8000-000000000002", client = "sunset", name = "sunset", hash = "h-sunset" },
}))
check(SyncService:isPickerOpen(), "Liste ist offen")
check(not SyncService:isBusy(), "keine laufende Operation waehrend der Auswahl")
runFilePhase("Playdate IMG" .. string.rep("\0", 40), framesJsonV11("sunset"))
check(not SyncService:isBusy(), "Download-Kette beendet")
check(not SyncService:isModal() and SyncService:getTransientStatusMessage() == "Downloaded: sunset",
    "Spec 014: kein Ergebnis-Screen mehr, Hinweis 'Downloaded: sunset'")
check(type(mockRawFiles["saves/sunset/sheet"]) == "string" and mockRawFiles["saves/sunset/sheet"]:sub(1, 12) == "Playdate IMG",
    "sheet roh unter saves/sunset/sheet (ohne Endung) geschrieben")
check(datastoreFiles["saves/sunset/frames"] and datastoreFiles["saves/sunset/frames"].name == "sunset",
    "frames.json ueber datastore.write geschrieben")
check(datastoreImages["saves/sunset/preview"] ~= nil, "Vorschau vom Geraet erzeugt")
check(SyncService:findLocalEntry("sunset") ~= nil, "Index-Eintrag angelegt")
check(SyncService:getSyncRecords().sunset and SyncService:getSyncRecords().sunset.hash == "h-sunset",
    "Sync-Record mit Server-Hash gespeichert")
check(mockRawFiles["saves/_incoming/sheet"] == nil and datastoreFiles["saves/_incoming/frames"] == nil,
    "Staging-Ordner wieder entfernt")
SyncService:handleButton("B")
check(not SyncService:isModal(), "nichts Modales offen")
check(SyncService:consumeLibraryChange() == "sunset", "SelectionRoom bekommt die neue Bild-ID")
check(SyncService:consumeLibraryChange() == nil, "Bibliotheks-Aenderung wird nur einmal gemeldet")

section("Spec 012: Liste filtert Aktuelles, B schliesst ohne Aenderung")
resetDownloadState(
    { { id = "hero", name = "hero", frameCount = 1, lastEdited = 100 } },
    { hero = { hash = "h-hero", lastEdited = 100 } })
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000001", client = "hero", name = "hero", hash = "h-hero" } }))
check(not SyncService:isPickerOpen(), "gleicher Hash: nichts anzubieten, keine Liste")
check(SyncService:getTransientStatusMessage() == "Everything up to date", "Meldung 'Everything up to date'")

resetDownloadState({}, {})
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000003", client = "moon", name = "moon", hash = "h-moon" } }))
local connsBefore = #mockConnections
SyncService:handleButton("B")
check(not SyncService:isPickerOpen() and #mockConnections == connsBefore and SyncService:findLocalEntry("moon") == nil,
    "B schliesst die Liste ohne Download")

section("Spec 012: Konflikt - ungesicherte lokale Aenderungen ergeben eine Kopie (US4, FR-008)")
resetDownloadState(
    { { id = "hero", name = "hero", frameCount = 1, lastEdited = 200 } },  -- seit Sync (100) bearbeitet
    { hero = { hash = "h-old", lastEdited = 100 } })
mockRawFiles["saves/hero/sheet"] = "ORIGINAL-LOCAL-SHEET"
datastoreFiles["saves/hero/frames"] = { name = "hero", marker = "original" }
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000001", client = "hero", name = "hero", hash = "h-new" } }))
check(SyncService:isPickerOpen(), "geaenderter Server-Stand wird angeboten")
-- Tag pruefen ueber die oeffentliche Klassifikation
local cands = SyncService:classifyRemote({ { id = "x", client_image_id = "hero", name = "hero", hash = "h-new" } })
check(#cands == 1 and cands[1].status == "updated" and cands[1].asCopy == true
    and SyncService:candidateTag(cands[1]) == "UPDATED -> copy", "Eintrag als 'UPDATED -> copy' markiert")
runFilePhase("Playdate IMG" .. string.rep("\1", 40), framesJsonV11("hero"))
check(mockRawFiles["saves/hero/sheet"] == "ORIGINAL-LOCAL-SHEET" and datastoreFiles["saves/hero/frames"].marker == "original",
    "Original bleibt bytegleich erhalten (SC-002)")
check(SyncService:findLocalEntry("hero-copy") ~= nil and mockRawFiles["saves/hero-copy/sheet"] ~= nil,
    "Server-Stand als Kopie 'hero-copy' angelegt")
check(datastoreFiles["saves/hero-copy/frames"].name == "hero-copy", "Kopie traegt den neuen Namen in frames.json")
check(SyncService:getSyncRecords()["hero-copy"].hash == "h-new" and SyncService:getSyncRecords().hero.hash == "h-old",
    "Sync-Record fuer die Kopie, Original-Record unveraendert")
SyncService:handleButton("B")

section("Spec 012: Kopie-Suffix zaehlt hoch, wenn -copy schon existiert")
testIndex.images = {
    { id = "hero", name = "hero", lastEdited = 300 },
    { id = "hero-copy", name = "hero-copy", lastEdited = 1 },
}
local target = SyncService:resolveTarget({ id = "y", client_image_id = "hero", name = "hero", hash = "h" })
check(target.asCopy and target.id == "hero-copy-1", "naechste freie Kopie: hero-copy-1")

section("Spec 012: unveraendertes lokales Bild wird durch neueren Server-Stand ersetzt (US4)")
resetDownloadState(
    { { id = "hero", name = "hero", frameCount = 1, lastEdited = 100 } },
    { hero = { hash = "h-old", lastEdited = 100 } })
mockRawFiles["saves/hero/sheet"] = "ORIGINAL-LOCAL-SHEET"
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000001", client = "hero", name = "hero", hash = "h-newer" } }))
cands = SyncService:classifyRemote({ { id = "x", client_image_id = "hero", name = "hero", hash = "h-newer" } })
check(cands[1].status == "updated" and not cands[1].asCopy and SyncService:candidateTag(cands[1]) == "UPDATED",
    "ohne lokale Aenderung: 'UPDATED' ohne Kopie")
runFilePhase("Playdate IMG" .. string.rep("\2", 40), framesJsonV11("hero"))
check(mockRawFiles["saves/hero/sheet"]:sub(1, 12) == "Playdate IMG", "lokales Bild ersetzt")
check(SyncService:findLocalEntry("hero-copy") == nil, "keine Kopie angelegt")
check(SyncService:getSyncRecords().hero.hash == "h-newer"
    and SyncService:getSyncRecords().hero.lastEdited == SyncService:findLocalEntry("hero").lastEdited,
    "Sync-Record auf neuen Hash und neuen lastEdited gesetzt")
SyncService:handleButton("B")

section("Spec 012: ungueltige Daten hinterlassen nichts (FR-010)")
resetDownloadState({}, {})
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000004", client = "bad", name = "bad", hash = "h-bad" } }))
runFilePhase("GARBAGE-NOT-PDI", framesJsonV11("bad"))
check(not SyncService:isModal(), "kein Ergebnis-Screen")
check(SyncService:getTransientStatusMessage() == "Download failed: invalid data", "Meldung 'invalid data'")
check(mockRawFiles["saves/bad/sheet"] == nil and SyncService:findLocalEntry("bad") == nil, "keine Datei, kein Index-Eintrag")

resetDownloadState({}, {})
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000005", client = "nojson", name = "nojson", hash = "h" } }))
runFilePhase("Playdate IMG" .. string.rep("\0", 8), '{"version":"1.1","name":"nojson"}')
check(SyncService:findLocalEntry("nojson") == nil and mockRawFiles["saves/_incoming/sheet"] == nil,
    "frames.json ohne frames: abgebrochen, nichts angelegt")

section("Spec 012: Netzwerkfehler beim Laden der Liste")
resetDownloadState({}, {})
SyncService:startDownload()
pump(2)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-dl","expires_at":"x"}')
pump(2)
simulateHttpResponse(0, "")  -- keine Antwort (DNS/TLS)
pump(4)
check(not SyncService:isBusy() and not SyncService:isPickerOpen(), "Kette beendet, keine Liste")
check(SyncService:getTransientStatusMessage() == "Network error - try again later", "Netzwerk-Meldung wie beim Upload")

section("Spec 012: abgelaufenes Token beim Datei-Download -> genau ein Re-Login")
resetDownloadState({}, {})
runListPhase(listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000006", client = "late", name = "late", hash = "h-late" } }))
SyncService:handleButton("A")
pump(2)
simulateHttpResponse(401, '{"error":"Ungueltiges Token"}')
pump(2)
check(lastConn().lastPath == "/login", "401 -> erneuter Login")
simulateHttpResponse(200, '{"status":"success","session_token":"tok-2","expires_at":"x"}')
pump(2)
check(lastConn().lastPath:match("^/sync/sheet/") and lastConn().lastHeaders["X-Session-Token"] == "tok-2",
    "Wiederholung mit frischem Token")
simulateHttpResponse(200, "Playdate IMG" .. string.rep("\0", 8))
pump(2)
simulateHttpResponse(200, framesJsonV11("late"))
pump(10)
check(SyncService:findLocalEntry("late") ~= nil, "Download nach Re-Login erfolgreich")
SyncService:handleButton("B")

section("Spec 012: Upload speichert den Server-Hash als Sync-Record (FR-009, S-04)")
resetDownloadState({ { id = "bild1", name = "bild1", frameCount = 1, lastEdited = 42 } }, {})
mockRawFiles["saves/bild1/sheet"] = "RAWSHEET"
mockRawFiles["saves/bild1/frames.json"] = '{"a":1}'
SyncService:startSync("bild1")
pump(2)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-up","expires_at":"x"}')
pump(2)
simulateHttpResponse(201, '{"status":"success","image_id":"u-1","hash":"h-upload"}')
pump(3)
check(SyncService:getSyncRecords().bild1 and SyncService:getSyncRecords().bild1.hash == "h-upload"
    and SyncService:getSyncRecords().bild1.lastEdited == 42, "Sync-Record = Upload-Hash + lokaler lastEdited")
check(not SyncService:hasUnsyncedChanges("bild1"), "direkt nach dem Upload keine ungesicherten Aenderungen")
testIndex.images[1].lastEdited = 43
check(SyncService:hasUnsyncedChanges("bild1"), "nach erneutem Speichern: ungesicherte Aenderungen")
SyncService:handleButton("B")

section("Spec 012: SelectionRoom leitet Tasten an die Download-Liste weiter und laedt danach neu")
resetDownloadState({}, {})
SelectionRoom:entered()
runListPhase(listJson({
    { id = "aaaaaaaa-0000-4000-8000-000000000007", client = "one", name = "one", hash = "h1" },
    { id = "aaaaaaaa-0000-4000-8000-000000000008", client = "two", name = "two", hash = "h2" },
}))
SelectionRoom:handleDownButton()
SelectionRoom:handleAButton()
pump(2)
check(lastConn().lastPath == "/sync/sheet/aaaaaaaa-0000-4000-8000-000000000008", "Runter + A waehlt den zweiten Eintrag")
simulateHttpResponse(200, "Playdate IMG" .. string.rep("\0", 8))
pump(2)
simulateHttpResponse(200, framesJsonV11("two"))
pump(10)
local reloaded = false
local realReload = SelectionRoom.reloadEntries
SelectionRoom.reloadEntries = function(self) reloaded = true; return realReload(self) end
SelectionRoom:update()
check(reloaded and not SyncService:isModal(), "Spec 014: ohne Ergebnis-Screen wird das Raster sofort neu geladen")
SelectionRoom.reloadEntries = realReload

-- Aufraeumen: Mocks zuruecksetzen
ImageStore.getIndex, ImageStore.isIdTaken = realGetIndex, realIsIdTaken
SyncService:saveState({})
crankChangeValue = 0

-- ══════════════════════════════════════════════════════════════════════════════
--  Spec 013: Tilemap-Ansicht, Nummerierung, Umordnen
-- ══════════════════════════════════════════════════════════════════════════════

dofile("Source/TilemapView.lua")

-- Eigener Funktions-Scope: der Haupt-Chunk ist nahe an Luas Limit von 200
-- lokalen Variablen; aeussere Helfer werden als Upvalues genutzt.
;(function()

-- Unterscheidbares Mock-Tile (eigener Pixel -> eigener Hash) mit tag.
local function distinctTile(tag)
    local img = newMockImage(16, 16, "white")
    img.pixels[(tag % 16) .. "," .. (tag // 16)] = true
    img.tag = tag
    return img
end

-- Bild je (Frame, Ebene, Zelle) — false fuer "absent".
local function cellImages(d)
    local out = {}
    for f, entry in ipairs(d.frameLayers) do
        for l, layer in ipairs(entry.layers) do
            for i, p in ipairs(layer.positions) do
                out[#out + 1] = (p ~= 0) and d.imagetable:getImage(p) or false
            end
        end
    end
    return out
end
local function sameCellImages(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

-- Distinkte Bilder fuer 3..n, hashIndex neu aufbauen (Mock-Sheet liefert sonst
-- lauter identische Slices).
local function distinctify(d, n)
    for i = 3, n do d.imagetable:setImage(i, distinctTile(i)) end
    d.hashIndex = {}
    for i = 1, n do d.hashIndex[ImageStoreCodec.hashTile(d.imagetable:getImage(i))] = i end
end

section("Spec 013: TileOrder — kanonische Reihe, Nummern, swapRaw (TO-01..TO-03)")
do
    local it = buildTaggedImagetable(9)
    local e = LayerModel.newFrameLayersFromFlat(pos375(1, { [1] = 7, [2] = 4 }))
    e.layers[2].positions[5] = 9            -- nur auf einer oberen Ebene
    local d = { imagetable = it, frameLayers = { e }, frames = { LayerModel.compositeToFlat(e) },
                hashIndex = { h4 = 4, h7 = 7, h3 = 3 } }
    local list = TileOrder.canonicalList(d)
    check(table.concat(list, ",") == "1,2,4,7,9",
        "Reihe = {1,2} + verwendete Tiles (inkl. oberer Ebene), ohne absent/unbenutzte: " .. table.concat(list, ","))
    local num = TileOrder.numberMap(list)
    check(num[1] == 1 and num[2] == 2 and num[4] == 3 and num[7] == 4 and num[9] == 5,
        "Nummer = Rang in der Reihe (intern 7 -> Tile 4)")

    local before = cellImages(d)
    local img4, img7 = it:getImage(4), it:getImage(7)
    check(TileOrder.swapRaw(d, 4, 7) == true, "swapRaw(4,7) tauscht")
    check(it:getImage(4) == img7 and it:getImage(7) == img4, "Bilder in der Imagetable getauscht")
    check(e.layers[1].positions[1] == 4 and e.layers[1].positions[2] == 7, "Ebenen-Positionen umnummeriert")
    check(d.frames[1][1] == 4 and d.frames[1][2] == 7, "Composite-Cache umnummeriert")
    check(d.hashIndex.h4 == 7 and d.hashIndex.h7 == 4 and d.hashIndex.h3 == 3, "hashIndex-Werte getauscht, andere unberuehrt")
    check(sameCellImages(before, cellImages(d)), "jede Zelle zeigt nach dem Tausch dasselbe Bild (SC-001)")
    check(TileOrder.swapRaw(d, 4, 4) == false and TileOrder.swapRaw(d, 4, 99) == false,
        "swapRaw: a == b oder ungueltiger Index -> No-op")
end

section("Spec 013: Frame-Verwaltung -> Tilemap-Ansicht (B + Kurbel rueckwaerts, armiert) und zurueck (FR-001)")
loadEditorV11("s013", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [1] = 3, [2] = 4, [3] = 5, [4] = 6, [5] = 7, [6] = 8 }), visible = true },
        { layerIndex = 1, name = "Character",  positions = pos375(0, { [20] = 6 }), visible = true },
    } },
    { frameIndex = 1, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [10] = 5 }), visible = true },
    } },
}, 8)
local s13 = EditorRoom:getImageData()
distinctify(s13, 8)
s13.activeLayer = 1
EditorRoom:clearUndoHistory()
UndoPrompt.reset()
local s13Switched = nil
FrameManagementView:init(function(r) s13Switched = r end, EditorRoom, TilemapView)
TilemapView:init(function(r) s13Switched = r end, FrameManagementView, EditorRoom)
FrameManagementView:setImageData(s13, 1)
for b in pairs(heldButtons) do heldButtons[b] = nil end
crankTicksValue = 0; crankChangeValue = 0
heldButtons[playdate.kButtonB] = true
FrameManagementView:entered()
crankTicksValue = -4
FrameManagementView:update()
check(s13Switched == nil, "Nachlauf der Eintrittsgeste (B nie losgelassen) oeffnet die Tilemap-Ansicht NICHT")
crankTicksValue = 0
heldButtons[playdate.kButtonB] = false
FrameManagementView:update()
heldButtons[playdate.kButtonB] = true
crankTicksValue = -4
FrameManagementView:update()
check(s13Switched == TilemapView, "B + Kurbel rueckwaerts (armiert) -> switchRoom(TilemapView)")
crankTicksValue = 0

mockMenuItemLabels = { "delete frame", "duplicate frame" }
TilemapView:entered()                       -- B noch gehalten (Eintrittsgeste)
check(#mockMenuItemLabels == 0, "TilemapView entfernt die Menueeintraege der Frame-Verwaltung (FR-013)")
check(TilemapView:getState().count == 8, "Tilemap-Reihe hat 8 Tiles (1, 2 + 3..8)")

mockDrawTextCalls = {}
s13Switched = nil
crankTicksValue = 4
TilemapView:update()
check(s13Switched == nil, "B + Kurbel vorwaerts ohne vorherigen B-Release fuehrt NICHT heraus")
crankTicksValue = 0
local headerOk = false
for _, c in ipairs(mockDrawTextCalls) do
    if type(c.text) == "string" and c.text:match("^Tilemap 8") then headerOk = true end
end
check(headerOk, "Kopfzeile nennt die Tile-Anzahl ('Tilemap 8 ...')")
mockDrawTextCalls = {}
mockDrawScaledCalls = {}
TilemapView:drawCell(1, 1, 3, false, 0, 0, 50, 54)
check(drawTextContains("3") and #mockDrawScaledCalls == 1 and mockDrawScaledCalls[1].scale == 2,
    "Zelle zeigt das Tile doppelt vergroessert mit seiner Nummer (FR-002)")
heldButtons[playdate.kButtonB] = false
TilemapView:update()                        -- B-Release -> armiert

section("Spec 013: Umordnen in der Tilemap-Ansicht — Basistiles fest, Verschieben, Bild unveraendert (US2)")
do
    local th = TilemapView:inputHandler()
    local before = cellImages(s13)
    th.AButtonDown()                         -- Cursor auf Tile 1
    check(TilemapView:getState().marked == nil and TilemapView:getState().hint == "Tile 1 + 2 are fixed",
        "A auf Tile 1 markiert nicht, zeigt Hinweis (FR-005)")
    for _ = 1, 4 do th.rightButtonDown() end -- Cursor -> Tile 5
    th.AButtonDown()
    check(TilemapView:getState().marked == 5, "A auf Tile 5 markiert")
    th.leftButtonDown()
    check(s13.imagetable:getImage(4).tag == 5 and s13.imagetable:getImage(5).tag == 4,
        "Links: Tile 5 steht jetzt auf 4, bisheriges Tile 4 auf 5")
    check(s13.frameLayers[2].layers[1].positions[10] == 4, "Frame 2 (andere Frames) umnummeriert")
    check(s13.frameLayers[1].layers[2].positions[20] == 6, "obere Ebene mit unbeteiligtem Tile unveraendert")
    th.leftButtonDown(); th.leftButtonDown()
    check(TilemapView:getState().marked == 3 and s13.imagetable:getImage(3).tag == 5,
        "Links bis Position 3, dann geklemmt (1/2 fest, FR-006)")
    check(s13.imagetable:getImage(1) ~= nil and s13.imagetable:getImage(1).tag == nil,
        "Tile 1 nicht angetastet (SC-005)")
    th.downButtonDown()                      -- +8 Schritte, stoppt am Ende (8)
    check(TilemapView:getState().marked == 8, "Runter: Tile wandert bis ans Ende (geklemmt)")
    local tags = {}
    for i = 3, 8 do tags[#tags + 1] = s13.imagetable:getImage(i).tag end
    check(table.concat(tags, ",") == "3,4,6,7,8,5", "Einfuege-Semantik: Reihenfolge 3,4,6,7,8,5 (" .. table.concat(tags, ",") .. ")")
    crankChangeValue = -30
    TilemapView:update()
    crankChangeValue = 0
    check(TilemapView:getState().marked == 7 and s13.imagetable:getImage(7).tag == 5,
        "Kurbel -30 Grad verschiebt das markierte Tile um eine Position")
    check(sameCellImages(before, cellImages(s13)), "alle Frames + Ebenen zeigen pixelgleich dasselbe Bild (SC-001)")
    th.AButtonDown()                         -- Markierung aufheben -> Run zu
    check(TilemapView:getState().marked == nil, "A hebt die Markierung auf")

    -- Undo (US5): ein Markier-Vorgang = ein Eintrag
    EditorRoom:undoRequest()
    check(UndoPrompt.currentLabel() == "Undo Tile-Umordnung?", "Undo-Dialog zeigt 'Undo Tile-Umordnung?' (FR-012)")
    UndoPrompt.handleA()
    local tags2 = {}
    for i = 3, 8 do tags2[#tags2 + 1] = s13.imagetable:getImage(i).tag end
    check(table.concat(tags2, ",") == "3,4,5,6,7,8", "Undo stellt die Reihenfolge vor dem Markier-Vorgang wieder her")
    check(sameCellImages(before, cellImages(s13)), "nach Undo zeigt jede Zelle weiterhin dasselbe Bild")
    check(EditorRoom:undoLast() == "empty", "genau EIN Eintrag fuer den ganzen Markier-Vorgang")

    th.AButtonDown(); th.AButtonDown()       -- markieren + aufheben ohne Bewegung
    check(not EditorRoom:hasUndo(), "Markieren ohne Bewegung erzeugt keinen Undo-Eintrag")

    -- Rueckweg: B + Kurbel vorwaerts (armiert)
    s13Switched = nil
    heldButtons[playdate.kButtonB] = true
    crankTicksValue = 4
    TilemapView:update()
    check(s13Switched == FrameManagementView, "B + Kurbel vorwaerts -> zurueck in die Frame-Verwaltung")
    crankTicksValue = 0
    heldButtons[playdate.kButtonB] = false
end

section("Spec 013: Nummern ueberall gleich + Speichern erhaelt die Reihenfolge (US3, FR-008, SC-002/SC-003)")
do
    -- intern 8 (Tag 8, Zelle 6) an Position 3 holen -> Tile-Tag 3 (Zelle 1) wird Nummer 4
    TilemapView:setImageData(s13)
    TilemapView:entered()
    local th = TilemapView:inputHandler()
    for _ = 1, 7 do th.rightButtonDown() end -- Cursor 8
    th.AButtonDown()
    for _ = 1, 5 do th.leftButtonDown() end
    th.AButtonDown()
    check(s13.imagetable:getImage(3).tag == 8, "Vorbedingung: Tag-8-Tile steht auf Nummer 3")
    check(EditorRoom:tileNumber(s13.frameLayers[1].layers[1].positions[1]) == 4,
        "EditorRoom:tileNumber: Zelle 1 (Tag 3) hat jetzt Nummer 4")

    EditorRoom:entered()
    mockDrawTextCalls = {}
    local ph = EditorRoom:inputHandler()
    ph.BButtonDown(); ph.BButtonUp()          -- Pipette auf Zelle 1
    EditorRoom:update()
    check(lastBandLabel() == "Tile 4 picked", "Pipette nennt die Tile-Nummer nach dem Umordnen ('Tile 4 picked')")

    mockDrawTextCalls = {}
    mockDrawScaledCalls = {}
    EditorRoom:buildPauseMenuImage()
    check(drawTextContains("Tiles: 7") and drawTextContains("Frames: 2"), "Pause: 'Tiles: 7' (1, 3..8) + 'Frames: 2'")
    check(drawTextContains("8") and drawTextContains("3") and #mockDrawScaledCalls == 7,
        "Pause: jedes Tile mit seiner Nummer darunter (FR-009)")

    local numbersBefore = {}
    for i, p in ipairs(s13.frameLayers[1].layers[1].positions) do numbersBefore[i] = EditorRoom:tileNumber(p) end
    local co = ImageStoreCodec.newSaveOperation(s13)
    while coroutine.status(co) ~= "dead" do
        local ok, err = coroutine.resume(co)
        if not ok then check(false, "Save: " .. tostring(err)) break end
    end
    local saved = datastoreFiles["saves/s013/frames"]
    check(saved and saved.tileCount == 8, "gespeicherter tileCount = 8 (nichts zusammengelegt)")
    local same = saved ~= nil
    for i, p in ipairs(saved and saved.frames[1].layers[1].positions or {}) do
        if p ~= numbersBefore[i] then same = false end
    end
    check(same, "gespeicherte Indizes = vor dem Speichern angezeigte Nummern (Reihenfolge bleibt, SC-002)")
    check(saved and saved.frames[1].layers[1].positions[6] == 3 and saved.frames[1].layers[1].positions[1] == 4,
        "Zelle 6 (Tag 8) gespeichert als 3, Zelle 1 (Tag 3) als 4")
    check(saved and saved.frames[2].layers[1].positions[10] == 6, "Frame 2 mit derselben Reihenfolge gespeichert")
end

section("Spec 013: Zoom-Commit behaelt die Nummer eines nur einmal verwendeten Tiles (US4, FR-011)")
loadEditorV11("s013edit", {
    { frameIndex = 0, duration = 100, layers = {
        { layerIndex = 0, name = "Background", positions = pos375(1, { [1] = 3, [2] = 4, [3] = 4, [4] = 5, [5] = 2 }), visible = true },
    } },
}, 5)
do
    local d = EditorRoom:getImageData()
    distinctify(d, 5)
    d.activeLayer = 1
    EditorRoom:clearUndoHistory()
    local L = d.frameLayers[1].layers[1].positions

    local X = distinctTile(40)
    EditorRoom:applyTileEdits({ { frameIndexPos = 1, newImage = X } })
    check(L[1] == 3 and d.imagetable:getImage(3) == X, "Einzel-Tile 3 behaelt Nummer 3 mit neuem Inhalt")

    local Y = distinctTile(41)
    EditorRoom:applyTileEdits({ { frameIndexPos = 2, newImage = Y } })
    check(L[2] > 5 and L[3] == 4 and d.imagetable:getImage(4).tag == 4,
        "mehrfach verwendetes Tile 4: geaenderte Stelle bekommt ein neues Tile am Ende, die andere bleibt")

    EditorRoom:applyTileEdits({ { frameIndexPos = 4, newImage = d.imagetable:getImage(4):copy() } })
    check(L[4] == 4, "neuer Inhalt existiert schon als Tile 4 -> Dedup statt Ersetzen")

    local black = d.imagetable:getImage(2)
    EditorRoom:applyTileEdits({ { frameIndexPos = 5, newImage = distinctTile(42) } })
    check(L[5] ~= 2 and d.imagetable:getImage(2) == black, "Basistile 2 wird nie ueberschrieben")

    -- Snapshot eines geloeschten Frames verweist auf Tile 3 -> nicht ersetzen
    EditorRoom:recordDeleteFrame(2, { duration = 100, layers = { { layerIndex = 0, positions = pos375(1, { [1] = 3 }) } } }, nil)
    local W = distinctTile(43)
    EditorRoom:applyTileEdits({ { frameIndexPos = 1, newImage = W } })
    check(L[1] ~= 3 and d.imagetable:getImage(3) == X,
        "Tile im Undo-Snapshot eines geloeschten Frames wird nicht in place ersetzt")
    EditorRoom:clearUndoHistory()

    -- Rotation + Undo behalten die Nummer
    local k = L[1]
    EditorRoom:recordRotation(1, d.imagetable:getImage(k))
    EditorRoom:applyTileEdits({ { frameIndexPos = 1, newImage = distinctTile(44) } })
    check(L[1] == k, "Rotation eines Einzel-Tiles behaelt die Nummer")
    check(EditorRoom:undoLast() == "applied", "Undo Rotation -> 'applied'")
    check(L[1] == k and ImageStoreCodec.imagesVisiblyEqual(d.imagetable:getImage(k), W),
        "Undo Rotation stellt den Inhalt unter derselben Nummer wieder her")
end
end)()

-- ── TitleRoom: fester Dither-Hintergrund (Spec 002 Nachtrag 2026-11-29) ─────

section("TitleRoom: Startscreen zeigt festes Dither-Bild statt des zuletzt bearbeiteten Bildes")
do
    dofile("Source/TitleRoom.lua")
    local ditherCalls = {}
    rawset(playdate.graphics, "setDitherPattern", function(alpha, ditherType)
        table.insert(ditherCalls, alpha)
    end)
    -- Der strikte ImageStore-Mock kennt getLastEditedPreview NICHT: ein
    -- Rueckfall auf das zuletzt bearbeitete Bild wuerde hier einen Fehler werfen.
    local ok, err = pcall(function() TitleRoom:drawBackground() end)
    check(ok, "drawBackground laeuft ohne ImageStore-Zugriff (" .. tostring(err) .. ")")
    check(#ditherCalls == TitleRoom.DITHER_STEPS,
        "drawBackground zeichnet " .. TitleRoom.DITHER_STEPS .. " Dither-Streifen")
    local monotone = true
    for i = 2, #ditherCalls do
        if ditherCalls[i] < ditherCalls[i - 1] then monotone = false end
    end
    check(monotone and ditherCalls[1] == 0 and ditherCalls[#ditherCalls] == 1,
        "Dither-Verlauf steigt monoton von 0 (weiss) bis 1 (schwarz)")
    check((400 / TitleRoom.DITHER_STEPS) % 1 == 0, "Streifen fuellen die 400 px Breite lueckenlos")
    rawset(playdate.graphics, "setDitherPattern", nil)
end

-- ══════════════════════════════════════════════════════════════════════════════
--  Spec 014: Geraete-ID, Sync-Code, Hintergrund-Sync und Abgleich
-- ══════════════════════════════════════════════════════════════════════════════

-- Eigener Funktions-Scope (Limit lokaler Variablen im Haupt-Chunk, s. Spec 013)
;(function()

local TEST_UID = "pd-0123456789abcdef"
local TEST_PIN = "4711"   -- wird NIE in eine Check-Meldung geschrieben (FR-010)

-- drawTextAligned beobachtbar machen (Grafik-Mock faellt sonst auf No-op)
local alignedTexts = {}
rawset(playdate.graphics, "drawTextAligned", function(text, x, y, align)
    table.insert(alignedTexts, tostring(text))
end)
local function drawnContains(fragment)
    for _, t in ipairs(alignedTexts) do
        if t:find(fragment, 1, true) then return true end
    end
    return false
end

-- Editor-Oeffnungen beobachten ('switchedTo' ist im Haupt-Chunk spaeter
-- neu deklariert und daher hier nicht das von SelectionRoom genutzte)
local openedInEditor = nil
local realEditorSetImage = editorMock.setImage
editorMock.setImage = function(self, id) openedInEditor = id; return realEditorSetImage(self, id) end

local function linkedState(extra)
    local st = { uid = TEST_UID, pin = TEST_PIN, paired = true, crankUsed = true }
    for k, v in pairs(extra or {}) do st[k] = v end
    SyncService:saveState(st)
end
local function closeAllModals()
    while SyncService:isModal() do SyncService:handleButton("B") end
end
local function drainJobs()
    -- haengende Jobs aus Vortests beenden (Antwort "keine Verbindung")
    for _ = 1, 30 do
        if not SyncService:isBusy() then return end
        simulateHttpResponse(0, "")
        SyncService:tick()
    end
end

testIndex.images = { { id = "bild1", name = "bild1", frameCount = 1, lastEdited = 0 } }
ImageStore.getIndex = function() return testIndex end
ImageStore.isIdTaken = function(id)
    for _, img in ipairs(testIndex.images) do if img.id == id then return true end end
    return false
end
-- Restmeldung aus Vortests ablaufen lassen (Anzeigedauer startet beim Abholen)
local function expireStatus()
    SyncService:getTransientStatusMessage()
    mockTimeMs = mockTimeMs + 10000
    SyncService:getTransientStatusMessage()
end
drainJobs()
closeAllModals()
SyncService:clearRemoteCache()
expireStatus()

section("Spec 014: Statuszeile zeigt die UID nur bei Verknuepfung (FR-001)")
SyncService:saveState({})
check(SyncService:getStatusText() == "not linked yet", "ohne Zustand: 'not linked yet'")
SyncService:saveState({ uid = TEST_UID, pin = TEST_PIN })
check(SyncService:getStatusText() == "not linked yet", "lokale UID ohne erfolgreichen Login: weiterhin 'not linked yet'")
linkedState()
check(SyncService:getStatusText() == "ID " .. TEST_UID, "verknuepft: 'ID <UID>' mit vollstaendiger UID")
alignedTexts = {}
SelectionRoom:entered()
SelectionRoom:update()
check(drawnContains("ID " .. TEST_UID), "Auswahlscreen zeichnet die ID in der Statuszeile")
SelectionRoom:handleRightButton()
alignedTexts = {}
SelectionRoom:update()
check(drawnContains("ID " .. TEST_UID), "ID bleibt nach Navigation sichtbar")
check(not drawnContains(TEST_PIN), "Statuszeile zeigt keine PIN")

expireStatus()
section("Spec 014: Systemmenue 'sync code' statt 'new image' (FR-004)")
SelectionRoom:entered()
check(mockMenuItemLabels[1] == "sync code" and mockMenuItemLabels[2] == "copy image"
    and mockMenuItemLabels[3] == "delete image" and #mockMenuItemLabels == 3,
    "Eintraege: sync code, copy image, delete image")
local hasNewImage = false
for _, l in ipairs(mockMenuItemLabels) do if l == "new image" then hasNewImage = true end end
check(not hasNewImage, "'new image' entfaellt")

section("Spec 014: 'sync code' bei Verknuepfung zeigt QR, PIN, ID (FR-005, FR-008)")
linkedState()
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(1)
local connsBeforeCode = #mockConnections
mockMenuItemCallbacks["sync code"]()
check(SyncService:isShowingQrOverlay() and SyncService:getCodeScreenKind() == "code", "Code-Screen offen (Art 'code')")
alignedTexts = {}
SelectionRoom:update()
check(drawnContains("Sync code - PIN: " .. TEST_PIN), "Ueberschrift mit PIN gezeichnet")
check(drawnContains("ID: " .. TEST_UID), "UID als Text gezeichnet")
check(drawnContains("Scan or open hans-dither.de") and drawnContains("(B) close"), "Web-Hinweis und '(B) close'")
check(#mockConnections == connsBeforeCode, "kein Netzwerkzugriff")
local st = SyncService:getState()
check(st.uid == TEST_UID and st.pin == TEST_PIN, "UID/PIN unveraendert")
openedInEditor = nil
SelectionRoom:handleDownButton()
check(SyncService:isShowingQrOverlay() and openedInEditor == nil, "D-Pad: wirkungslos, Screen bleibt offen")
-- Spec 018 FR-010: A oeffnet die Debug-Ansicht (statt wirkungslos), B schliesst sie
SelectionRoom:handleAButton()
check(SyncService:isDebugViewOpen() and not SyncService:isShowingQrOverlay() and openedInEditor == nil,
    "A: Debug-Ansicht statt Code-Screen, kein Editor")
SelectionRoom:handleBButton()
SyncService:openSyncCode()
do
    local starts = 0
    local realStartSync = SyncService.startSync
    SyncService.startSync = function() starts = starts + 1 end
    crankChangeValue = 800; SelectionRoom:update(); crankChangeValue = 0
    SyncService.startSync = realStartSync
    check(starts == 0 and SelectionRoom:getCrankAccumDegrees() == 0, "Kurbel: keine Sync-Geste unter dem Screen")
end
SelectionRoom:handleBButton()
check(not SyncService:isShowingQrOverlay(), "B schliesst den Code-Screen")
mockMenuItemCallbacks["sync code"]()
mockMenuItemCallbacks["sync code"]()
check(SyncService:isShowingQrOverlay(), "zweimal waehlen: bleibt einfach offen")
SelectionRoom:handleBButton()

section("Spec 014: 'sync code' ohne Verknuepfung zeigt nur einen Hinweis (FR-006, FR-003)")
SyncService:saveState({})
mockMenuItemCallbacks["sync code"]()
check(SyncService:isShowingQrOverlay() and SyncService:getCodeScreenKind() == "unlinked", "Hinweis-Screen offen (Art 'unlinked')")
alignedTexts = {}
SelectionRoom:update()
check(drawnContains("*Not linked yet*"), "Text 'Not linked yet'")
check(not drawnContains("PIN"), "kein PIN-Text")
check(datastoreFiles["sync/state"].uid == nil and datastoreFiles["sync/state"].pin == nil, "keine UID/PIN erzeugt")
SelectionRoom:handleBButton()
check(not SyncService:isShowingQrOverlay(), "B schliesst den Hinweis")
SyncService:saveState({ uid = TEST_UID, paired = true })   -- verknuepft, aber PIN fehlt
mockMenuItemCallbacks["sync code"]()
check(SyncService:getCodeScreenKind() == "unlinked" and SyncService:getState().pin == nil,
    "fehlende PIN: Hinweis statt leerer PIN, keine neue PIN")
SelectionRoom:handleBButton()

section("Spec 014: 'sync code' wirkt nicht waehrend Dialog/Liste (FR-007)")
linkedState()
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(1)
SelectionRoom:handleDeleteImage()
mockMenuItemCallbacks["sync code"]()
check(not SyncService:isShowingQrOverlay(), "Loesch-Bestaetigung offen: nichts passiert")
SelectionRoom:handleBButton()

section("Spec 014: Upload-Ergebnis beim ersten Verknuepfen mit ID (FR-009)")
closeAllModals()
SyncService:saveState({ uid = TEST_UID, pin = TEST_PIN })
mockRawFiles["saves/bild1/sheet"] = "PDIRAWBYTES"
mockRawFiles["saves/bild1/frames.json"] = '{"frames":[]}'
SyncService:startSync("bild1")
pump(2)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-14","expires_at":"x"}')
pump(2)
simulateHttpResponse(201, '{"status":"success","image_id":"u-14","hash":"h-14"}')
pump(4)
check(SyncService:isShowingQrOverlay() and SyncService:getCodeScreenKind() == "upload", "erstes Verknuepfen: Code-Screen 'upload'")
alignedTexts = {}
SyncService:draw()
check(drawnContains("Uploaded! PIN: ") and drawnContains("ID: " .. TEST_UID), "Upload-Screen zeigt PIN-Zeile und UID")
SyncService:handleButton("B")

section("Spec 014: Upload laeuft im Hintergrund, Bedienung bleibt frei (FR-013, FR-014, FR-015)")
linkedState()
SelectionRoom:entered()
SelectionRoom:setSelectedIndex(1)
SyncService:startSync("bild1")
check(SyncService:isBusy() and not SyncService:isModal(), "Job laeuft, aber nichts Modales")
check((SyncService:getJobStatusText() or ""):find("uploading bild1", 1, true) ~= nil, "dezente Fortschrittszeile 'uploading bild1'")
local before = SelectionRoom:getCrankAccumDegrees()
SelectionRoom:handleRightButton()
check(lastSelectedIndex() == 2, "Navigation waehrend des Uploads moeglich")
SyncService:startSync("bild1")
check(SyncService:getTransientStatusMessage() == "Already uploading bild1", "gleicher Upload nicht doppelt")
SyncService:startDownload()
check((SyncService:getJobStatusText() or ""):find("(+1)", 1, true) ~= nil, "Download wird eingereiht (+1)")
openedInEditor = nil
SelectionRoom:setSelectedIndex(1)
SelectionRoom:handleAButton()
check(openedInEditor == "bild1", "A oeffnet den Editor trotz laufendem Upload")
pump(2)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-15","expires_at":"x"}')
pump(2)
simulateHttpResponse(201, '{"status":"success","image_id":"u-15","hash":"h-15"}')
pump(2)
check(not SyncService:isShowingQrOverlay(), "schon verknuepft: kein Vollbild nach dem Upload")
check(SyncService:isBusy() and lastConn().lastPath == "/login", "danach startet der eingereihte Download (Login)")
drainJobs()
closeAllModals()

section("Spec 014: PIN erscheint in keiner Log-Ausgabe (FR-010, SC-004)")
do
    local logged = {}
    local realPrint = print
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        logged[#logged + 1] = table.concat(parts, " ")
    end
    linkedState()
    SyncService:openSyncCode(); SyncService:draw(); SyncService:handleButton("B")
    SyncService:devDumpState()
    SyncService:startSync("bild1")
    pump(2)
    simulateHttpResponse(400, "")
    pump(2)
    simulateHttpResponse(201, '{"status":"success"}')
    pump(2)
    simulateHttpResponse(200, '{"status":"success","session_token":"tok-16","expires_at":"x"}')
    pump(2)
    simulateHttpResponse(201, '{"status":"success","hash":"h-16"}')
    pump(4)
    SyncService:startDownload()
    pump(2)
    simulateHttpResponse(200, '{"status":"success","session_token":"tok-17","expires_at":"x"}')
    pump(2)
    simulateHttpResponse(0, "")
    pump(4)
    print = realPrint
    local leaked = false
    for _, line in ipairs(logged) do
        if line:find(TEST_PIN, 1, true) then leaked = true end
    end
    check(#logged > 0, "Sync-Pfade haben geloggt (Test greift)")
    check(not leaked, "keine Log-Zeile enthaelt die PIN (Code-Screen, Dev-Dump, Upload mit Re-Pair, Download)")
    closeAllModals()
end

section("Spec 014: Hintergrund-Abgleich beim Betreten, gedrosselt (FR-017)")
SyncService.AUTO_REFRESH = true
linkedState({ images = { bild1 = { hash = "h-old", lastEdited = 0 } } })
SyncService:clearRemoteCache()
SelectionRoom:entered()
check(SyncService:isBusy(), "Betreten startet den Abgleich im Hintergrund")
pump(1)
check(lastConn().lastPath == "/login", "Abgleich beginnt mit Login")
simulateHttpResponse(200, '{"status":"success","session_token":"tok-r","expires_at":"x"}')
pump(2)
check(lastConn().lastPath == "/sync/images", "danach GET /sync/images")
simulateHttpResponse(200, listJson({
    { id = "aaaaaaaa-0000-4000-8000-000000000141", client = "bild1", name = "bild1", hash = "h-new" },
    { id = "aaaaaaaa-0000-4000-8000-000000000142", client = "stern", name = "stern", hash = "h-stern" },
}))
pump(4)
check(not SyncService:isBusy() and not SyncService:isModal(), "Abgleich fertig, kein Picker, nichts Modales")
local remoteOnly = SyncService:getRemoteOnlyProjects()
check(#remoteOnly == 1 and remoteOnly[1].id == "stern", "Server-Projekt ohne lokale Kopie erkannt")
SelectionRoom:update()
local entries14 = SelectionRoom:getEntries()
local remoteIdx = nil
for i, e in ipairs(entries14) do if e.kind == "remote" and e.id == "stern" then remoteIdx = i end end
check(remoteIdx ~= nil and entries14[#entries14].kind == "new", "Raster zeigt den Server-Eintrag vor '+ New Image'")
check(entries14[1].syncStatus == "serverNewer", "bild1: Server-Stand neuer (Hash weicht ab)")
check(SelectionRoom.entryLabel(entries14[remoteIdx]) == "stern (on server, A: download)", "Namenszeile des Server-Eintrags")
local connsThrottle = #mockConnections
SelectionRoom:entered()
check(not SyncService:isBusy() and #mockConnections == connsThrottle, "erneutes Betreten innerhalb 60 s: kein weiterer Abgleich")
mockTimeMs = mockTimeMs + 61000
SelectionRoom:entered()
check(SyncService:isBusy(), "nach 60 s: erneuter Abgleich")
pump(1)
simulateHttpResponse(0, "")   -- offline
pump(3)
check(#SyncService:getRemoteOnlyProjects() == 1, "Netzwerkfehler: letzte Liste bleibt stehen")
-- Spec 018 FR-007/FR-008: offline still, aber Drossel zurueckgesetzt
check(SyncService:getTransientStatusMessage() == nil, "offline: kein Hinweis")
do
    local c = #mockConnections
    SelectionRoom:entered()
    check(SyncService:isBusy(), "nach gescheitertem Abgleich: naechstes Betreten versucht sofort erneut")
    pump(1); simulateHttpResponse(0, ""); pump(3)
end

section("Spec 014: A auf Server-Eintrag laedt im Hintergrund (FR-018)")
closeAllModals()
SyncService.AUTO_REFRESH = false   -- Spec 018: Drossel ist nach dem Offline-Fehler zurueckgesetzt
SelectionRoom:entered()   -- kein Abgleich
SyncService.AUTO_REFRESH = true
SelectionRoom:update()
entries14 = SelectionRoom:getEntries()
for i, e in ipairs(entries14) do if e.kind == "remote" and e.id == "stern" then remoteIdx = i end end
SelectionRoom:setSelectedIndex(remoteIdx)
openedInEditor = nil
SelectionRoom:handleAButton()
check(openedInEditor == nil and SyncService:isBusy() and not SyncService:isModal(), "kein Editor, Download-Job laeuft ohne Modal")
pump(1)
check(lastConn().lastPath == "/login", "ohne Token: zuerst Login")
simulateHttpResponse(200, '{"status":"success","session_token":"tok-d","expires_at":"x"}')
pump(2)
check(lastConn().lastPath == "/sync/sheet/aaaaaaaa-0000-4000-8000-000000000142", "dann das Sheet des Server-Projekts")
simulateHttpResponse(200, "Playdate IMG" .. string.rep("\0", 40))
pump(2)
simulateHttpResponse(200, framesJsonV11("stern"))
pump(10)
check(SyncService:findLocalEntry("stern") ~= nil, "Projekt lokal angelegt")
check(SyncService:getTransientStatusMessage() == "Downloaded: stern", "Hinweis 'Downloaded: stern'")
check(SyncService:isBusy() and lastConn().lastPath == "/login", "nach dem Sync startet ein Abgleich")
pump(1)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-r2","expires_at":"x"}')
pump(2)
simulateHttpResponse(200, listJson({
    { id = "aaaaaaaa-0000-4000-8000-000000000141", client = "bild1", name = "bild1", hash = "h-new" },
    { id = "aaaaaaaa-0000-4000-8000-000000000142", client = "stern", name = "stern", hash = "h-stern" },
}))
pump(4)
check(#SyncService:getRemoteOnlyProjects() == 0, "nach dem Download kein Server-only-Eintrag mehr")
SyncService.AUTO_REFRESH = false

section("Spec 014: Kennzeichnung lokaler Bilder (FR-019)")
linkedState({ images = { a = { hash = "h-a", lastEdited = 5 }, b = { hash = "h-b", lastEdited = 5 } } })
SyncService:clearRemoteCache()
check(SyncService:localSyncStatus("a", 5) == "synced", "ohne Server-Liste, Record passt: synced")
check(SyncService:localSyncStatus("a", 6) == "changed", "lokal neu gespeichert: changed")
check(SyncService:localSyncStatus("neu", 1) == "localOnly", "nie hochgeladen: localOnly")
SyncService:saveState({})
check(SyncService:localSyncStatus("a", 5) == nil, "nicht verknuepft: keine Kennzeichnung")
check(SelectionRoom.entryLabel({ kind = "image", name = "x", syncStatus = "localOnly" }) == "x (not uploaded)"
    and SelectionRoom.entryLabel({ kind = "image", name = "x", syncStatus = "changed" }) == "x (changed)"
    and SelectionRoom.entryLabel({ kind = "image", name = "x", syncStatus = "serverNewer" }) == "x (newer on server)"
    and SelectionRoom.entryLabel({ kind = "image", name = "x", syncStatus = "synced" }) == "x",
    "Namenszeile nennt den Sync-Zustand")
local badgeOk = pcall(function()
    for _, s in ipairs({ "localOnly", "changed", "serverNewer", "synced" }) do SelectionRoom:drawSyncBadge(s, 50, 50) end
    SelectionRoom:drawRemoteCell(60, 40, 36)
end)
check(badgeOk, "Plaketten und Server-Zelle zeichnen ohne Fehler")

section("Spec 014: im Editor offenes Bild wird nie ersetzt, Picker nur im Auswahlscreen (FR-020, FR-016)")
testIndex.images = { { id = "hero", name = "hero", frameCount = 1, lastEdited = 100 } }
linkedState({ images = { hero = { hash = "h-old", lastEdited = 100 } } })
local realOpen, realActive = SyncService.isImageOpen, SyncService.isSelectionActive
SyncService.isImageOpen = function(id) return id == "hero" end
local tgt = SyncService:resolveTarget({ id = "x", client_image_id = "hero", name = "hero", hash = "h-new" })
check(tgt.asCopy == true, "Bild im Editor offen: Download wird Kopie")
SyncService.isImageOpen = realOpen
SyncService.isSelectionActive = function() return false end
SyncService:startDownload()
pump(1)
simulateHttpResponse(200, '{"status":"success","session_token":"tok-p","expires_at":"x"}')
pump(2)
simulateHttpResponse(200, listJson({ { id = "aaaaaaaa-0000-4000-8000-000000000143", client = "mond", name = "mond", hash = "h-m" } }))
pump(4)
check(not SyncService:isPickerOpen() and SyncService:getTransientStatusMessage() == "1 new on server - crank back",
    "ausserhalb des Auswahlscreens: Hinweis statt Liste")
SyncService.isSelectionActive = realActive

-- Aufraeumen
editorMock.setImage = realEditorSetImage
rawset(playdate.graphics, "drawTextAligned", nil)
ImageStore.getIndex, ImageStore.isIdTaken = realGetIndex, realIsIdTaken
SyncService:clearRemoteCache()
SyncService:saveState({})
crankChangeValue = 0
end)()

-- ══════════════════════════════════════════════════════════════════════════════
--  Spec 017: Token-Cache, Verbindungswiederverwendung, WLAN vorwaermen, Messzeilen
-- ══════════════════════════════════════════════════════════════════════════════

;(function()

local UID17 = "pd-fedcba9876543210"
local PIN17 = "8264"             -- wird NIE in eine Check-Meldung geschrieben
local TOK1 = "tok-geheim-017a"   -- dito (FR-011)
local TOK2 = "tok-geheim-017b"

local function login200(tok)
    simulateHttpResponse(200, '{"status":"success","session_token":"' .. tok
        .. '","expires_at":"2026-11-29 12:30:00"}')
end
local function drain17()
    for _ = 1, 40 do
        if not SyncService:isBusy() then return end
        simulateHttpResponse(0, "")
        SyncService:tick()
    end
end
local function closeModals17()
    while SyncService:isModal() do SyncService:handleButton("B") end
end
local function linked17(extra)
    local st = { uid = UID17, pin = PIN17, paired = true, crankUsed = true }
    for k, v in pairs(extra or {}) do st[k] = v end
    SyncService:saveState(st)
end
local function uploadFiles()
    mockRawFiles["saves/bild1/sheet"] = "S17"
    mockRawFiles["saves/bild1/frames.json"] = '{"frames":[]}'
end
-- Upload bis zum Ende durchspielen; loginTok = nil: kein Login erwartet
local function runUpload(loginTok)
    SyncService:startSync("bild1")
    pump(1)
    if loginTok then
        login200(loginTok)
        pump(1)
    end
    simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
    pump(3)
end

testIndex.images = { { id = "bild1", name = "bild1", frameCount = 1, lastEdited = 0 } }
ImageStore.getIndex = function() return testIndex end
ImageStore.isIdTaken = function(id)
    for _, img in ipairs(testIndex.images) do if img.id == id then return true end end
    return false
end
drain17()
closeModals17()
SyncService.AUTO_REFRESH = false
SyncService.TOKEN_CACHE = true
SyncService.KEEP_ALIVE = false
SyncService:clearSession()
SyncService:clearRemoteCache()
uploadFiles()

section("Spec 017: Hilfsfunktionen maskUid und shortPath (FR-011, ST-01)")
check(SyncService.maskUid("pd-0123456789abcdef") == "..cdef", "UID nur mit den letzten 4 Zeichen")
check(SyncService.maskUid(nil) == "nil", "fehlende UID")
check(SyncService.shortPath("/sync/sheet/aaaaaaaa-0000-4000-8000-000000000142") == "/sync/sheet/aaaa..0142",
    "UUID im Pfad gekuerzt")
check(SyncService.shortPath("/login") == "/login" and SyncService.shortPath("/sync/images") == "/sync/images",
    "kurze Pfade unveraendert")

section("Spec 017: Token-Cache - zweiter Vorgang ohne Login (FR-001, FR-002)")
linked17()
SyncService:startSync("bild1")
pump(1)
check(lastConn().lastPath == "/login", "ohne gemerktes Token: zuerst Login")
login200(TOK1)
pump(1)
check(lastConn().lastPath == "/upload" and lastConn().lastBody:find(TOK1, 1, true) ~= nil,
    "Upload mit dem frischen Token")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(not SyncService:isBusy() and SyncService:hasValidSession(), "Token gemerkt")
check(SyncService:getLastTiming().login == "fresh" and SyncService:getLastTiming().requests == 2,
    "Messung: login=fresh, 2 Requests")
check(datastoreFiles["sync/state"] == nil or datastoreFiles["sync/state"].token == nil,
    "Token nicht in sync/state")
local conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
check(#mockConnections == conns17 + 1 and lastConn().lastPath == "/upload",
    "zweiter Upload: kein /login, direkt /upload")
check(lastConn().lastBody:find(TOK1, 1, true) ~= nil, "mit dem gemerkten Token")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(SyncService:getLastTiming().login == "cached" and SyncService:getLastTiming().requests == 1,
    "Messung: login=cached, 1 Request")
check(SyncService:getTransientStatusMessage() == "Uploaded: bild1", "Hinweis wie bisher")

section("Spec 017: Token laeuft nach 25 min ab (Spielzeit und Wanduhr)")
mockTimeMs = mockTimeMs + SyncService.TOKEN_TTL_MS
check(not SyncService:hasValidSession(), "nach TOKEN_TTL_MS Spielzeit ungueltig")
runUpload(TOK1)
check(SyncService:getLastTiming().login == "fresh", "abgelaufen: frischer Login")
local realEpoch = playdate.getSecondsSinceEpoch
playdate.getSecondsSinceEpoch = function() return realEpoch() + 26 * 60 end
check(not SyncService:hasValidSession(), "26 min Wanduhr (Ruhezustand): ungueltig, obwohl Spielzeit kurz")
runUpload(TOK2)
check(SyncService:getLastTiming().login == "fresh", "nach Ruhezustand: frischer Login")
playdate.getSecondsSinceEpoch = realEpoch
SyncService:clearSession()
runUpload(TOK1)

section("Spec 017: Token gilt nur fuer seine UID")
linked17({ uid = "pd-1111222233334444" })
SyncService:startSync("bild1")
pump(1)
check(lastConn().lastPath == "/login", "andere UID: gemerktes Token wird nicht benutzt")
login200(TOK2)
pump(1)
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
linked17()
SyncService:clearSession()
runUpload(TOK1)

section("Spec 017: 401 beim Upload mit gemerktem Token -> genau ein Re-Login (FR-004, T022)")
check(SyncService:hasValidSession(), "Vorbedingung: Token gemerkt")
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
check(lastConn().lastPath == "/upload", "erst Upload mit gemerktem Token")
simulateHttpResponse(401, "")
pump(1)
check(lastConn().lastPath == "/login", "401 -> frischer Login")
login200(TOK2)
pump(1)
check(lastConn().lastPath == "/upload" and lastConn().lastBody:find(TOK2, 1, true) ~= nil,
    "Upload wird mit dem neuen Token wiederholt")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(#mockConnections == conns17 + 3, "genau 3 Requests (Upload, Login, Upload)")
check(SyncService:getLastTiming().relogin == 1 and SyncService:getLastTiming().login == "fresh",
    "Messung: relogin=1")
check(SyncService:getTransientStatusMessage() == "Uploaded: bild1", "Erfolg nach dem Re-Login")

section("Spec 017: zweites 401 beendet den Upload (kein dritter Versuch)")
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
simulateHttpResponse(401, "")
pump(1)
login200(TOK1)
pump(1)
simulateHttpResponse(401, "")
pump(3)
check(not SyncService:isBusy() and #mockConnections == conns17 + 3, "nach dem zweiten 401 Schluss")
check(SyncService:getTransientStatusMessage() == "Upload failed", "Fehlermeldung wie bisher")
SyncService:getTransientStatusMessage(); mockTimeMs = mockTimeMs + 10000; SyncService:getTransientStatusMessage()

section("Spec 017: 401 bei der Liste -> genau ein Re-Login")
SyncService:clearSession()
runUpload(TOK1)
SyncService:startDownload()
pump(1)
check(lastConn().lastPath == "/sync/images" and lastConn().lastHeaders["X-Session-Token"] == TOK1,
    "Liste mit gemerktem Token, kein Login")
simulateHttpResponse(401, "")
pump(1)
check(lastConn().lastPath == "/login", "401 -> Login")
login200(TOK2)
pump(1)
check(lastConn().lastPath == "/sync/images" and lastConn().lastHeaders["X-Session-Token"] == TOK2,
    "Liste mit neuem Token wiederholt")
simulateHttpResponse(200, listJson({}))
pump(3)
check(SyncService:getTransientStatusMessage() == "Everything up to date", "Liste geladen")
check(SyncService:getLastTiming().name == "list" and SyncService:getLastTiming().relogin == 1, "Messung list, relogin=1")

section("Spec 017: ohne keep-alive eine Verbindung je Request (FR-007)")
conns17 = #mockConnections
SyncService:clearSession()
runUpload(TOK1)
check(#mockConnections == conns17 + 2 and not mockConnections[conns17 + 1].keepAlive,
    "KEEP_ALIVE aus: 2 Verbindungen, kein setKeepAlive")
check(mockConnections[conns17 + 1].closeCount == 1 and mockConnections[conns17 + 2].closeCount == 1,
    "jede Verbindung nach ihrem Request geschlossen")

section("Spec 017: keep-alive - Login und Upload auf einer Verbindung (FR-005)")
SyncService.KEEP_ALIVE = true
SyncService:clearSession()
conns17 = #mockConnections
local httpLines = {}
local realPrint17 = print
print = function(line) httpLines[#httpLines + 1] = tostring(line) end
runUpload(TOK1)
print = realPrint17
local ka = mockConnections[conns17 + 1]
check(#mockConnections == conns17 + 1, "nur ein http.new fuer Login + Upload")
check(ka.keepAlive == true, "setKeepAlive(true) gesetzt")
check(ka.lastPath == "/upload", "zweiter Request lief auf derselben Verbindung")
check(ka.closeCount == 1, "am Ende (Queue leer) geschlossen")
check(SyncService:getLastTiming().requests == 2 and SyncService:getLastTiming().connects == 1,
    "Messung: requests=2 connects=1")
local sawNew, sawReused = false, false
for _, l in ipairs(httpLines) do
    if l:match("^SYNC%-HTTP POST /login status=200 %d+ms %d+B conn=new$") then sawNew = true end
    if l:match("^SYNC%-HTTP POST /upload status=201 %d+ms %d+B conn=reused$") then sawReused = true end
end
check(sawNew and sawReused, "SYNC-HTTP-Zeilen: Login conn=new, Upload conn=reused")

-- Spec 018 FR-004: die Liste laeuft nie ueber keep-alive; der Abgleich nach
-- dem Upload schliesst die Job-Verbindung und baut eine eigene auf.
section("Spec 017/018: Abgleich nach Upload - Liste auf eigener Verbindung ohne keep-alive")
SyncService.AUTO_REFRESH = true
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
local kb = lastConn()
check(#mockConnections == conns17 + 1 and kb.lastPath == "/upload", "Upload mit gemerktem Token auf neuer Verbindung")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(1)
check(SyncService:isBusy() and kb.closeCount == 0, "Abgleich startet, Verbindung bleibt offen")
pump(1)
local kl = lastConn()
check(#mockConnections == conns17 + 2 and kl.lastPath == "/sync/images" and kl.keepAlive == false,
    "Abgleich: Liste auf neuer Verbindung ohne keep-alive")
check(kb.closeCount == 1, "Job-Verbindung des Uploads vorher geschlossen")
simulateHttpResponse(200, listJson({}))
pump(3)
check(not SyncService:isBusy() and kl.closeCount == 1, "danach geschlossen")
check(SyncService:getLastTiming().name == "refresh" and SyncService:getLastTiming().connects == 1
    and SyncService:getLastTiming().login == "cached", "Messung refresh: connects=1, login=cached")
SyncService.AUTO_REFRESH = false

section("Spec 017: Server schliesst die Verbindung -> naechster Request baut neu auf (FR-006)")
SyncService:clearSession()
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
login200(TOK1)
lastConn().onClosed()   -- Server schliesst nach der Antwort
pump(1)
check(#mockConnections == conns17 + 2 and lastConn().lastPath == "/upload", "Upload auf neuer Verbindung")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(SyncService:getLastTiming().connects == 2 and SyncService:getLastTiming().ok == true,
    "Messung: connects=2, ok")

section("Spec 017: wiederverwendete Verbindung ohne Antwort -> einmal auf neuer wiederholt (FR-006)")
SyncService:clearSession()
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
login200(TOK1)
pump(1)
local kc = lastConn()
check(#mockConnections == conns17 + 1 and kc.lastPath == "/upload", "Upload auf der Login-Verbindung")
simulateHttpResponse(0, "")
pump(1)
check(#mockConnections == conns17 + 2 and lastConn().lastPath == "/upload" and kc.closeCount == 1,
    "Upload auf neuer Verbindung wiederholt, alte geschlossen")
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(SyncService:getTransientStatusMessage() == "Uploaded: bild1", "Upload erfolgreich")
check(SyncService:getLastTiming().requests == 3, "Messung zaehlt den wiederholten Request")
conns17 = #mockConnections
SyncService:startSync("bild1")
pump(1)
simulateHttpResponse(0, "")   -- neue Verbindung ohne Antwort: kein weiterer Versuch
pump(3)
check(not SyncService:isBusy() and #mockConnections == conns17 + 1, "neue Verbindung ohne Antwort: kein Retry")
check(SyncService:getState().pendingUpload ~= nil, "Netzwerkfehler wie bisher (pendingUpload)")
check(SyncService:getLastTiming().ok == false, "Messung ok=false")
linked17()

section("Spec 017: Download eines Server-Projekts - 2 Requests, 1 Verbindung (SC-001)")
SyncService:clearSession()
runUpload(TOK1)
conns17 = #mockConnections
SyncService:downloadRemoteProject({ id = "komet", name = "komet", remote = {
    id = "aaaaaaaa-0000-4000-8000-000000000171", client_image_id = "komet", name = "komet", hash = "h-k" } })
pump(1)
check(lastConn().lastPath == "/sync/sheet/aaaaaaaa-0000-4000-8000-000000000171", "direkt das Sheet, kein Login")
simulateHttpResponse(200, "Playdate IMG" .. string.rep("\0", 40))
pump(1)
check(#mockConnections == conns17 + 1 and lastConn().lastPath:match("^/sync/frames/") ~= nil,
    "Frames auf derselben Verbindung")
simulateHttpResponse(200, framesJsonV11("komet"))
pump(10)
check(SyncService:findLocalEntry("komet") ~= nil, "Projekt angelegt")
local lt = SyncService:getLastTiming()
check(lt.name == "download" and lt.requests == 2 and lt.connects == 1 and lt.login == "cached",
    "Messung download: requests=2 connects=1 login=cached")

section("Spec 017: WLAN vorwaermen nur verknuepft, im tick, gedrosselt (FR-008)")
SyncService:resetWifiPrewarm()
local wifiBefore = #mockWifiEnableCalls
SyncService:saveState({})
check(SyncService:prewarmWifi() == false, "nicht verknuepft: kein Vorwaermen")
SyncService:tick()
check(#mockWifiEnableCalls == wifiBefore, "kein setEnabled ohne Verknuepfung")
linked17()
check(SyncService:prewarmWifi() == true and #mockWifiEnableCalls == wifiBefore, "verknuepft: vorgemerkt, noch kein Aufruf")
SyncService:tick()
check(#mockWifiEnableCalls == wifiBefore + 1 and mockWifiEnableCalls[#mockWifiEnableCalls].flag == true,
    "im tick: setEnabled(true, callback)")
check(SyncService:prewarmWifi() == false, "erneut innerhalb 20 s: gedrosselt")
SyncService:clearSession()
SyncService:startSync("bild1")
pump(1)
login200(TOK1)
pump(1)
simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
pump(3)
check(SyncService:getLastTiming().wifi == "pending", "Callback noch offen: wifi=pending")
mockTimeMs = mockTimeMs + 1500
mockWifiEnableCalls[#mockWifiEnableCalls].callback(nil)
runUpload(nil)
check(SyncService:getLastTiming().wifi:match("^%d+ms$") ~= nil, "nach dem Callback: wifi=<ms>ms")
mockTimeMs = mockTimeMs + 21000
SyncService:resetWifiPrewarm()
SelectionRoom:entered()
SyncService:tick()
check(#mockWifiEnableCalls == wifiBefore + 2, "Betreten des Auswahlscreens waermt vor")
SyncService:resetWifiPrewarm()
local lastNoWifi = nil
runUpload(nil)
lastNoWifi = SyncService:getLastTiming().wifi
check(lastNoWifi == "off", "ohne Vorwaermen: wifi=off")

section("Spec 017: SYNC-TIMING-Format und keine Geheimnisse im Log (FR-009 bis FR-011, SC-004)")
do
    local logged = {}
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        logged[#logged + 1] = table.concat(parts, " ")
    end
    SyncService:clearSession()
    linked17()
    -- Upload mit Re-Pair (Login 400 -> /pair -> Login), dann gemerktes Token
    SyncService:startSync("bild1")
    pump(1); simulateHttpResponse(400, "")
    pump(1); simulateHttpResponse(201, '{"status":"success"}')
    pump(1); login200(TOK1)
    pump(1); simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
    pump(3)
    -- 401-Retry
    SyncService:startSync("bild1")
    pump(1); simulateHttpResponse(401, "")
    pump(1); login200(TOK2)
    pump(1); simulateHttpResponse(201, '{"status":"success","hash":"h17"}')
    pump(3)
    -- Liste, Abgleich, Download, Code-Screen, Dev-Trigger
    SyncService:startDownload()
    pump(1); simulateHttpResponse(200, listJson({}))
    pump(3)
    SyncService.AUTO_REFRESH = true
    SyncService:clearRemoteCache()
    SyncService:refreshRemote(true)
    pump(1); simulateHttpResponse(200, listJson({}))
    pump(3)
    SyncService.AUTO_REFRESH = false
    SyncService:downloadRemoteProject({ id = "nebel", name = "nebel", remote = {
        id = "aaaaaaaa-0000-4000-8000-000000000172", client_image_id = "nebel", name = "nebel", hash = "h-n" } })
    pump(1); simulateHttpResponse(200, "Playdate IMG" .. string.rep("\0", 40))
    pump(1); simulateHttpResponse(200, framesJsonV11("nebel"))
    pump(10)
    SyncService:openSyncCode(); SyncService:draw(); SyncService:handleButton("B")
    SyncService:devDumpState()
    SyncService:devTestLogin()
    pump(1); login200(TOK1)
    pump(3)
    SyncService:devTestPair()
    pump(1); simulateHttpResponse(201, '{"status":"success"}')
    pump(3)
    print = realPrint17

    local leaked, fullUid, masked = false, false, false
    local httpCount, timingCount, timingOk, sheetShort = 0, 0, true, false
    for _, line in ipairs(logged) do
        if line:find(PIN17, 1, true) or line:find(TOK1, 1, true) or line:find(TOK2, 1, true) then leaked = true end
        if line:find(UID17, 1, true) or line:find("fedcba98765432", 1, true) then fullUid = true end
        if line:find("..3210", 1, true) then masked = true end
        if line:match("^SYNC%-HTTP ") then
            httpCount = httpCount + 1
            if line:find("/sync/sheet/aaaa..0172", 1, true) then sheetShort = true end
        end
        if line:match("^SYNC%-TIMING ") then
            timingCount = timingCount + 1
            if not line:match("^SYNC%-TIMING %a+: total=%d+ms requests=%d+ connects=%d+ login=%a+ relogin=[01] wifi=%S+ ok=%a+$") then
                timingOk = false
            end
        end
    end
    check(#logged > 0 and httpCount >= 13, "Sync-Pfade haben SYNC-HTTP-Zeilen geschrieben (Test greift)")
    check(not leaked, "keine Log-Zeile enthaelt PIN oder Session-Token")
    check(not fullUid, "keine Log-Zeile enthaelt die volle UID")
    check(masked, "UID erscheint hoechstens maskiert (..xxxx)")
    check(timingCount == 7 and timingOk, "je Vorgang genau eine SYNC-TIMING-Zeile im vereinbarten Format")
    check(sheetShort, "Pfad-ID in SYNC-HTTP gekuerzt")
    closeModals17()
end

-- Aufraeumen: Alt-Verhalten fuer evtl. spaetere Abschnitte
drain17()
SyncService.TOKEN_CACHE = false
SyncService.KEEP_ALIVE = false
SyncService:clearSession()
SyncService:resetWifiPrewarm()
ImageStore.getIndex, ImageStore.isIdTaken = realGetIndex, realIsIdTaken
SyncService:clearRemoteCache()
SyncService:saveState({})
end)()

-- ══════════════════════════════════════════════════════════════════════════════
-- Spec 018: Server-Projekte trotz chunked/keep-alive, sichtbare Fehler, Debug
-- ══════════════════════════════════════════════════════════════════════════════

;(function()

local UID18 = "pd-0a1b2c3d4e5f6789"
local PIN18 = "5731"             -- wird NIE in eine Check-Meldung geschrieben
local TOK18 = "tok-geheim-018x"  -- dito

-- Gemessene Antwort (spec.md Input): chunked, kein Content-Length, keep-alive
local CHUNKED_HEADERS = {
    ["Content-Type"] = "application/json",
    ["Transfer-Encoding"] = "chunked",
    ["Connection"] = "keep-alive",
    ["Vary"] = "Accept-Encoding,User-Agent",
}
local PLAIN_NO_LENGTH = { ["Content-Type"] = "application/json", ["Connection"] = "keep-alive" }
local LIST18 = '{"status":"success","images":['
    .. '{"id":"aaaaaaaa-0000-4000-8000-000000000181","client_image_id":"pocket-tilemap","name":"pocket-tilemap",'
    .. '"frame_count":7,"hash":"h-pt","last_edited":1764420000},'
    .. '{"id":"aaaaaaaa-0000-4000-8000-000000000182","client_image_id":"service-manager","name":"service-manager",'
    .. '"frame_count":3,"hash":"h-sm","last_edited":1764410000},'
    .. '{"id":"aaaaaaaa-0000-4000-8000-000000000183","client_image_id":"csm-demo-1","name":"csm-demo-1",'
    .. '"frame_count":1,"hash":"h-csm","last_edited":1764400000}]}'
local LOGIN18 = '{"status":"success","session_token":"' .. TOK18 .. '","expires_at":"2026-11-29 12:30:00"}'

-- Rohstrom mit Chunk-Rahmen (zwei Chunks + Abschluss)
local function chunkedWire(body)
    local cut = math.floor(#body / 2)
    local a, b = body:sub(1, cut), body:sub(cut + 1)
    return string.format("%x\r\n%s\r\n%x\r\n%s\r\n0\r\n\r\n", #a, a, #b, b)
end
-- in Stuecke zerlegen, die die Chunk-Grenzen nicht beachten
local function pieces(wire, n)
    local out, size = {}, math.ceil(#wire / n)
    for i = 1, #wire, size do out[#out + 1] = wire:sub(i, i + size - 1) end
    return out
end
-- Antwort ohne requestComplete (SDK: kommt ohne Content-Length erst beim Timeout)
local function deliver(conn, status, headers, parts, opts)
    conn.status = status
    conn.responseHeaders = headers or false
    if conn.onHeaders then conn.onHeaders() end
    for _, p in ipairs(parts) do
        conn.pendingBody = p
        conn.bytesAvailable = #p
        if conn.onData then conn.onData() end
    end
    if opts and opts.complete and conn.onComplete then conn.onComplete() end
    if opts and opts.closed and conn.onClosed then conn.onClosed() end
end
local function drain18()
    for _ = 1, 40 do
        if not SyncService:isBusy() then return end
        simulateHttpResponse(0, "")
        SyncService:tick()
    end
end
local function remoteIds()
    local ids = {}
    for _, p in ipairs(SyncService:getRemoteOnlyProjects()) do ids[#ids + 1] = p.id end
    return table.concat(ids, ",")
end
local function clearStatus()
    SyncService:getTransientStatusMessage()
    mockTimeMs = mockTimeMs + 10000
    SyncService:getTransientStatusMessage()
end
local function reset18()
    drain18()
    while SyncService:isModal() do SyncService:handleButton("B") end
    SyncService:clearSession()
    SyncService:clearRemoteCache()
    SyncService:resetWifiPrewarm()
    SyncService:resetDebugState()
    SyncService:saveState({ uid = UID18, pin = PIN18, paired = true, crankUsed = true })
    clearStatus()
end
local function hasLine(lines, fragment)
    for _, l in ipairs(lines) do if l:find(fragment, 1, true) then return true end end
    return false
end

local realGetIndex18, realIsIdTaken18 = ImageStore.getIndex, ImageStore.isIdTaken
testIndex.images = { { id = "bild1", name = "bild1", frameCount = 1, lastEdited = 0 } }
ImageStore.getIndex = function() return testIndex end
ImageStore.isIdTaken = function(id)
    for _, img in ipairs(testIndex.images) do if img.id == id then return true end end
    return false
end
SyncService.AUTO_REFRESH = true
SyncService.TOKEN_CACHE = true
SyncService.KEEP_ALIVE = true
SyncService.WIFI_WAIT_MS = 10000

section("Spec 018: decodeChunked (FR-001)")
check(SyncService.decodeChunked(chunkedWire(LIST18)) == LIST18, "Chunk-Folge wird exakt dekodiert")
check(SyncService.decodeChunked("5;ext=1\r\nhallo\r\n0\r\n\r\n") == "hallo", "Chunk-Erweiterung ignoriert")
check(SyncService.decodeChunked(LIST18) == nil, "normales JSON bleibt unberuehrt (nil)")
check(SyncService.decodeChunked("ff\r\nzu kurz\r\n") == nil, "unvollstaendige Folge: nil")
check(SyncService.decodeChunked("beef") == nil, "Hex-Wort ohne Rahmen: nil")

section("Spec 018: Regression - gemessene Antwort (chunked, kein Content-Length, keep-alive) -> Server-Eintrag (SC-001)")
reset18()
local c0 = #mockConnections
SelectionRoom:entered()
check(SyncService:isBusy(), "Betreten startet den Abgleich")
pump(1)
check(#mockWifiEnableCalls > 0 and #mockConnections == c0, "Abgleich wartet auf das laufende WLAN-Vorwaermen (FR-006)")
pump(2)
check(#mockConnections == c0, "auch nach weiteren Frames noch kein Request")
mockWifiEnableCalls[#mockWifiEnableCalls].callback(nil)
pump(1)
local loginConn = lastConn()
check(#mockConnections == c0 + 1 and loginConn.lastPath == "/login" and loginConn.keepAlive == true,
    "nach dem WLAN-Callback: Login mit keep-alive")
deliver(loginConn, 200, CHUNKED_HEADERS, pieces(chunkedWire(LOGIN18), 3))
pump(1)
local listConn = lastConn()
check(listConn ~= loginConn and listConn.lastPath == "/sync/images", "Login-Ende am Abschluss-Chunk erkannt, Liste folgt")
check(listConn.lastHeaders and listConn.lastHeaders["X-Session-Token"] == TOK18, "Token aus dem dekodierten Login-Body")
check(listConn.keepAlive == false, "Liste ohne keep-alive (FR-004)")
check(loginConn.closeCount == 1, "Login-Verbindung ohne Content-Length nicht wiederverwendet")
check(SyncService:isKeepAliveOff(), "keep-alive fuer die Sitzung aus")
deliver(listConn, 200, CHUNKED_HEADERS, pieces(chunkedWire(LIST18), 4))
pump(3)
check(not SyncService:isBusy(), "Abgleich beendet ohne requestComplete")
check(remoteIds() == "pocket-tilemap,service-manager,csm-demo-1", "alle drei Server-Eintraege erkannt (snake_case, 7 Frames)")
SelectionRoom:update()
do
    local entries = SelectionRoom:getEntries()
    local ptIdx, newIdx, remotes = nil, nil, 0
    for i, e in ipairs(entries) do
        if e.kind == "remote" then remotes = remotes + 1 end
        if e.kind == "remote" and e.id == "pocket-tilemap" then ptIdx = i end
        if e.kind == "new" then newIdx = i end
    end
    check(ptIdx ~= nil and newIdx ~= nil and ptIdx < newIdx, "Auswahlscreen-Modell: 'pocket-tilemap' als Server-Eintrag vor '+ New Image'")
    check(remotes == 3 and entries[newIdx - 3].id == "pocket-tilemap" and entries[newIdx - 1].id == "csm-demo-1",
        "3 Server-Eintraege in Server-Reihenfolge direkt vor dem Neu-Eintrag")
    check(SelectionRoom.entryLabel(entries[ptIdx]) == "pocket-tilemap (on server, A: download)", "Namenszeile des Server-Eintrags")
end
do
    local lines = SyncService:getDebugLines()
    check(hasLine(lines, "server 3  server-only 3") and hasLine(lines, "keep-alive: off"), "Debug-Zustand: Zaehler und keep-alive")
    check(hasLine(lines, "last: refresh") and hasLine(lines, " ok"), "Debug-Zustand: letzter Abgleich ok")
end

section("Spec 018: SDK dekodiert chunked selbst, Ende kommt spaet (US1 Szenario 2)")
reset18()
SyncService.WIFI_WAIT_MS = 0
SyncService:refreshRemote(true)
pump(1)
local lc = lastConn()
check(lc.lastPath == "/login" and lc.keepAlive == true, "Login mit keep-alive")
deliver(lc, 200, PLAIN_NO_LENGTH, { LOGIN18 })
pump(1)
check(lastConn() == lc and SyncService:isBusy(), "ohne Content-Length: noch kein Ende direkt nach den Daten")
mockTimeMs = mockTimeMs + SyncService.IDLE_COMPLETE_MS + 1
pump(1)
local lc2 = lastConn()
check(lc2 ~= lc and lc2.lastPath == "/sync/images", "Ruhe + vollstaendiges JSON = Ende, Liste folgt")
deliver(lc2, 200, PLAIN_NO_LENGTH, { LIST18 }, { closed = true })
pump(3)
check(not SyncService:isBusy() and remoteIds() == "pocket-tilemap,service-manager,csm-demo-1",
    "Liste endet mit dem Schliessen durch den Server")

section("Spec 018: Antwort mit Content-Length - keep-alive bleibt (Backend-Fix)")
reset18()
SyncService:refreshRemote(true)
pump(1)
local kc = lastConn()
deliver(kc, 200, { ["Content-Length"] = tostring(#LOGIN18) }, { LOGIN18 }, { complete = true })
pump(1)
check(kc.keepAlive == true and lastConn() ~= kc and lastConn().lastPath == "/sync/images", "Login mit Content-Length per keep-alive, Liste folgt")
check(not SyncService:isKeepAliveOff(), "keep-alive bleibt an")
deliver(lastConn(), 200, { ["Content-Length"] = tostring(#LIST18) }, { LIST18 }, { complete = true })
pump(3)
check(remoteIds() == "pocket-tilemap,service-manager,csm-demo-1", "Liste geladen")

section("Spec 018: Timeout - kein Request haengt (FR-003, SC-002)")
reset18()
SyncService:refreshRemote(true)
pump(1)
check(lastConn().lastPath == "/login", "Login gesendet")
mockTimeMs = mockTimeMs + SyncService.REQUEST_TIMEOUT_MS - 1000
pump(1)
check(SyncService:isBusy(), "vor der Grenze: wartet noch")
mockTimeMs = mockTimeMs + 1001
pump(3)
check(not SyncService:isBusy(), "nach 20 s: Vorgang beendet")
check(SyncService:getTransientStatusMessage() == "Server timeout - list not loaded", "Timeout beim Abgleich sichtbar")
check(hasLine(SyncService:getDebugLines(), "FAIL timeout"), "Timeout im Debug-Zustand")
check(hasLine(SyncService:getDebugLogLines(), "err=timeout"), "SYNC-HTTP-Zeile mit err=timeout")
SyncService:refreshRemote(false)
check(SyncService:isBusy(), "Drossel nach Fehler zurueckgesetzt (FR-007)")
drain18()

section("Spec 018: Parse-Fehler und unerwarteter Status sichtbar, offline still (FR-005, FR-008)")
reset18()
SyncService:refreshRemote(true)
pump(1)
simulateHttpResponse(200, "<html>Wartung</html>")
pump(3)
check(SyncService:getTransientStatusMessage() == "Server list: invalid data", "ungueltiger Login-Body: Hinweis statt still")
reset18()
SyncService:refreshRemote(true)
pump(1)
simulateHttpResponse(200, LOGIN18); pump(1)
simulateHttpResponse(200, "1f3\r\n{kaputt"); pump(3)
check(SyncService:getTransientStatusMessage() == "Server list: invalid data", "ungueltige Liste: Hinweis")
reset18()
SyncService:refreshRemote(true)
pump(1); simulateHttpResponse(200, LOGIN18); pump(1)
simulateHttpResponse(500, "{}"); pump(3)
check(SyncService:getTransientStatusMessage() == "Server list: HTTP 500", "HTTP 500: Hinweis mit Status")
check(hasLine(SyncService:getDebugLines(), "HTTP 500"), "Status im Debug-Zustand")
reset18()
SyncService:refreshRemote(true)
pump(1); simulateHttpResponse(0, ""); pump(3)
check(SyncService:getTransientStatusMessage() == nil, "offline: kein Hinweis")
check(hasLine(SyncService:getDebugLines(), "FAIL network"), "offline im Debug-Zustand vermerkt")

section("Spec 018: Debug-Ansicht - oeffnen, scrollen, schliessen, keine Geheimnisse (FR-009..FR-011, SC-004)")
reset18()
for _ = 1, 12 do   -- mehr als 20 SYNC-Zeilen erzeugen
    SyncService:refreshRemote(true)
    pump(1)
    if lastConn().lastPath == "/login" then simulateHttpResponse(200, LOGIN18); pump(1) end
    simulateHttpResponse(200, LIST18); pump(3)
end
check(hasLine(SyncService:getDebugLines(), "last: refresh") and not hasLine(SyncService:getDebugLines(), "FAIL"),
    "letzter Abgleich ok")
check(#SyncService:getDebugLogLines() == 20, "Ringpuffer haelt genau die letzten 20 Zeilen")
check(SyncService:openSyncCode() and SyncService:getCodeScreenKind() == "code", "Code-Screen offen")
SyncService:handleButton("A")
check(SyncService:isDebugViewOpen() and SyncService:isModal() and not SyncService:isShowingQrOverlay(),
    "A im Code-Screen oeffnet die Debug-Ansicht")
local realDrawText18 = playdate.graphics.drawText
local realDrawAligned18 = playdate.graphics.drawTextAligned
local alignedTexts18 = {}
mockDrawTextCalls = {}
rawset(playdate.graphics, "drawText", function(text, x, y) table.insert(mockDrawTextCalls, { text = text, x = x, y = y }) end)
rawset(playdate.graphics, "drawTextAligned", function(text) table.insert(alignedTexts18, tostring(text)) end)
SelectionRoom:update()
local drawn = {}
for _, c in ipairs(mockDrawTextCalls) do drawn[#drawn + 1] = tostring(c.text) end
for _, t in ipairs(alignedTexts18) do drawn[#drawn + 1] = t end
check(hasLine(drawn, "Sync debug") and hasLine(drawn, "..6789"), "Ansicht gezeichnet, ID maskiert")
check(hasLine(drawn, "token cached: yes"), "Token nur als 'cached yes'")
local leak = false
for _, t in ipairs(drawn) do
    if t:find(PIN18, 1, true) or t:find(TOK18, 1, true) or t:find(UID18, 1, true) or t:find("0a1b2c3d4e5f", 1, true) then leak = true end
end
for _, t in ipairs(SyncService:getDebugLines()) do
    if t:find(PIN18, 1, true) or t:find(TOK18, 1, true) or t:find(UID18, 1, true) then leak = true end
end
check(not leak, "weder PIN noch Token noch volle UID in der Debug-Ansicht")
local function shown()
    local t = {}
    for _, c in ipairs(mockDrawTextCalls) do t[#t + 1] = tostring(c.text) end
    return table.concat(t, "|")
end
local before = shown()
SelectionRoom:handleDownButton()
SelectionRoom:handleDownButton()
mockDrawTextCalls = {}
SelectionRoom:update()
local afterDpad = shown()
check(afterDpad ~= before and not afterDpad:find("linked: yes", 1, true), "D-Pad runter scrollt")
crankChangeValue = 90
mockDrawTextCalls = {}
SelectionRoom:update()
crankChangeValue = 0
check(shown() ~= afterDpad and SyncService:isDebugViewOpen() and SelectionRoom:getCrankAccumDegrees() == 0,
    "Kurbel scrollt, keine Sync-Geste")
SelectionRoom:handleBButton()
check(not SyncService:isDebugViewOpen() and not SyncService:isModal(), "B schliesst die Debug-Ansicht")
rawset(playdate.graphics, "drawText", realDrawText18)
rawset(playdate.graphics, "drawTextAligned", realDrawAligned18)

-- Aufraeumen
drain18()
SyncService.AUTO_REFRESH = false
SyncService.TOKEN_CACHE = false
SyncService.KEEP_ALIVE = false
SyncService.WIFI_WAIT_MS = 0
SyncService:clearSession()
SyncService:resetWifiPrewarm()
SyncService:resetDebugState()
ImageStore.getIndex, ImageStore.isIdTaken = realGetIndex18, realIsIdTaken18
SyncService:clearRemoteCache()
SyncService:saveState({})
end)()

-- ── Ergebnis ──────────────────────────────────────────────────────────────────

print("")
if #failures > 0 then
    print(#failures .. " TEST(S) FEHLGESCHLAGEN:")
    for _, msg in ipairs(failures) do print("  - " .. msg) end
    os.exit(1)
else
    print("ALLE TESTS BESTANDEN")
end
