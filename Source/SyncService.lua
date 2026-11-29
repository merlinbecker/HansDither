-- SyncService.lua — Backend-Synchronisation für Hans Dither (Spec 004).
--
-- Pairing + Einzelbild-Upload zu einem bestehenden PHP/MySQL-Backend
-- (Spec 005, backend/). Eingestiegen wird ausschließlich über eine
-- Crank-Geste in SelectionRoom (kein System-Menü-Slot mehr frei,
-- research.md R1) — SelectionRoom misst die Rotation und ruft bei
-- Erreichen der Schwelle SyncService:startSync(imageId) auf.
--
-- SDK-Bausteine hier:
--  * playdate.network.http  — HTTP-Client (ab Playdate OS 2.7), nur aus
--    einer via playdate.update() getriebenen Coroutine aufrufbar
--    (Permission-Dialog nutzt intern coroutine.yield())
--  * playdate.graphics.generateQRCode — asynchrone QR-Code-Erzeugung
--    (generateQRCodeSync ist in SDK v3.0.6 defekt: CoreLibs/qrcode.lua
--    referenziert generateQRCodeImage VOR dessen lokaler Deklaration im
--    selben File, greift also zur Laufzeit auf ein nie gesetztes Global
--    zu -> "global 'generateQRCodeImage' is not callable". Nur auf echtem
--    Gerät/Simulator sichtbar, kein Mock-fähiger API-Erfindungsfehler.)
--  * playdate.datastore     — lokale Persistenz des Sync-Zustands
--  * playdate.file          — rohes Lesen von sheet/frames.json (auf der
--    Disk heißt die Sheet-Datei "sheet" OHNE .pdi-Endung — writeImage()
--    hängt die Endung anders als datastore.write() NICHT automatisch an,
--    siehe R22)
--
-- Lange Vorgänge (Login-Check, Upload) laufen als RoomOperation-Coroutine
-- wie Save/Load in ImageStoreCodec — SelectionRoom treibt sie per
-- SyncService:tick() aus ihrem update() an.
--
-- Pairing-Ablauf (research.md R13, Redesign nach Nutzer-Feedback):
-- Das Gerät generiert uid+pin lokal und meldet sich damit SELBST beim
-- Backend an (POST /pair — derselbe Endpunkt, den bisher nur das
-- Web-Formular aufrief, siehe backend/public/index.php:handlePairRequest,
-- der ohne "web=1"-Feld bereits JSON statt eines Redirects liefert). Eine
-- Bestätigung auf der Website VOR dem Upload bringt hier keine zusätzliche
-- Sicherheit: uid UND pin werden beide ausschließlich vom Gerät erzeugt,
-- der QR-Code auf dem Display IST bereits der komplette Nachweis "physischer
-- Zugriff aufs Gerät" — ein Website-Login mit denselben Werten beweist
-- exakt dasselbe, nur später. Der Ablauf ist daher: Crank -> Login-Versuch
-- -> bei 404 (unbekannt) ODER 400 (PIN passt nicht, z. B. Altlast aus einem
-- früheren Tippfehler-Pairing) automatisch (Re-)Pair mit der lokalen PIN,
-- dann Login-Retry -> Upload. Auth::pair() erlaubt das Überschreiben von
-- pin_hash, solange die UID noch nie einen erfolgreichen Login hatte
-- (confirmed_at IS NULL), macht diesen Self-Heal-Pfad also sicher (research.md
-- R12). Die Website-PIN-Eingabe ist damit kein Upload-Gate mehr, sondern nur
-- noch der Weg, die bereits hochgeladenen Bilder anzusehen.

import "CoreLibs/graphics"
import "CoreLibs/qrcode"
import "RoomOperation"
import "ImageStore"

local gfx = playdate.graphics

SyncService = {}

-- ── Konstanten ────────────────────────────────────────────────────────────

local BACKEND_HOST = "www.hans-dither.de"
local BACKEND_URL = "https://" .. BACKEND_HOST
SyncService.SYNC_GESTURE_THRESHOLD_DEGREES = 720
-- Spec 012: Gesten-Anzeige erst ab diesem Betrag (Wackeln laesst nichts aufblitzen)
SyncService.GESTURE_VISIBLE_DEGREES = 15
-- Spec 012: Download-Dateien werden erst hier abgelegt und mit dem regulaeren
-- Lader geprueft, bevor sie das Zielbild ersetzen (FR-010). "_" kommt in
-- sanitizeName()-IDs nie vor -> keine Kollision mit echten Bildern.
SyncService.DOWNLOAD_STAGING_ID = "_incoming"
-- Spec 014: Hintergrund-Abgleich (beim Start, beim Betreten des Auswahl-
-- screens, nach jedem Sync). AUTO_REFRESH schaltet ihn ab (Headless-Tests).
SyncService.AUTO_REFRESH = true
SyncService.REFRESH_MIN_INTERVAL_MS = 60000
-- Spec 014: Hooks, die main.lua setzt (Standard: nur Auswahlscreen aktiv,
-- kein Bild im Editor offen) — SyncService kennt die Raeume nicht direkt.
SyncService.isSelectionActive = function() return true end
SyncService.isImageOpen = function(id) return false end
-- Spec 017: Session-Token im Speicher merken (research.md R5). Backend-
-- SESSION_TIMEOUT 1800 s minus 5 min Sicherheitsabstand; expires_at aus
-- /login hat keine Zeitzone und wird daher nicht ausgewertet. 401 fuehrt
-- immer zu genau einem Re-Login. TOKEN_CACHE = false: Verhalten wie Spec 014.
SyncService.TOKEN_CACHE = true
SyncService.TOKEN_TTL_MS = 25 * 60 * 1000
-- Spec 017: eine Verbindung je Job per keep-alive (research.md R2).
-- KEEP_ALIVE = false: eine Verbindung je Request wie bis Spec 014 (Notbremse).
SyncService.KEEP_ALIVE = true
-- Spec 017: WLAN vorwaermen beim Betreten des Auswahlscreens (research.md R4)
SyncService.WIFI_PREWARM_MIN_INTERVAL_MS = 20000
-- Spec 018: Ende-Erkennung und Zeitgrenzen (research.md R1)
SyncService.REQUEST_TIMEOUT_MS = 20000   -- harte Grenze je Request
SyncService.IDLE_COMPLETE_MS = 300       -- keep-alive ohne Content-Length: Ruhe + JSON = fertig
SyncService.WIFI_WAIT_MS = 10000         -- automatischer Abgleich wartet aufs Vorwaermen
SyncService.TIMEOUT_ERROR = "timeout"
SyncService.DEBUG_LOG_LINES = 20         -- Ringpuffer der SYNC-Zeilen

-- ── Logging (Nutzer-Feedback: Ablauf im Simulator-Log nachvollziehen) ────
--
-- Ein einheitliches Präfix macht die Sync-Zeilen in der (sonst von jedem
-- Raum bestückten) Simulator-Konsole leicht filterbar/grep-bar.
local function logSync(fmt, ...)
    print("[Sync] " .. string.format(fmt, ...))
end

-- Spec 017 FR-011: die UID erscheint in keinem Log vollstaendig, hoechstens
-- ihre letzten 4 Zeichen. PIN und Session-Token werden nie geloggt.
local function maskUid(uid)
    if type(uid) ~= "string" or uid == "" then
        return "nil"
    end
    return ".." .. uid:sub(-4)
end

-- Spec 017 contracts/sync-timing.md ST-01: lange Pfad-Segmente (UUIDs)
-- auf erste und letzte 4 Zeichen kuerzen.
local function shortPath(path)
    return (tostring(path or ""):gsub("[^/]+", function(seg)
        if #seg > 8 then
            return seg:sub(1, 4) .. ".." .. seg:sub(-4)
        end
        return seg
    end))
end

function SyncService.maskUid(uid) return maskUid(uid) end
function SyncService.shortPath(path) return shortPath(path) end

-- ── Modul-Zustand ─────────────────────────────────────────────────────────

local cachedState = nil        -- sync/state, lazy geladen
local operation = nil          -- aktive RoomOperation (laufender Hintergrund-Job)
local pinSeeded = false

-- Spec 017: nur im Speicher (data-model.md)
local session = nil            -- { token, uid, receivedMs, receivedEpoch }
local jobConn = nil            -- { conn = http-Objekt, closed = bool } des laufenden Jobs
local timing = nil             -- Messung des laufenden Jobs
local lastTiming = nil         -- Messung des zuletzt beendeten Jobs (Tests)
local wifi = { wanted = false, requestedMs = nil, startedMs = nil, doneMs = nil, error = nil }

-- Spec 014: Sync-Jobs laufen im Hintergrund. Statt des modalen loadingBar
-- bekommt RoomOperation ein "stilles" Overlay, das nur den Phasentext fuer
-- die dezente Statuszeile mitschreibt. Weitere Jobs warten in einer Queue.
local jobQueue = {}            -- { { label, phase, factory, onDone, key }, ... }
local jobLabel = nil           -- Text des laufenden Jobs fuer die Statuszeile
local jobKey = nil             -- Kennung des laufenden Jobs (Duplikat-Schutz)
local silentOverlay = {
    show = function(self, title, detail) end,
    setDetail = function(self, detail) end,
    finish = function(self) end,
    fail = function(self, err) end,
}

-- Spec 014: Hintergrund-Abgleich. Letzte Server-Liste nur im Speicher
-- (research.md R3); stateVersion zaehlt jede fuer die Anzeige relevante
-- Aenderung (Liste geladen, Sync-Record geschrieben), damit SelectionRoom
-- ihr Raster neu aufbaut.
local remoteList = nil         -- Array der Server-Projekte (GET /sync/images) oder nil
local lastRefreshMs = nil
local stateVersion = 0

-- Spec 018: Debug-Zustand und Ringpuffer (nur im Speicher, data-model.md)
local debugLines = {}          -- letzte DEBUG_LOG_LINES SYNC-HTTP/SYNC-TIMING-Zeilen
local debugInfo = { lastKind = nil, lastClock = nil, lastOk = nil, lastReason = nil, lastDetail = nil }
local keepAliveOff = false     -- Server lieferte bei keep-alive kein Content-Length
local debugView = nil          -- { top = n } solange die Debug-Ansicht offen ist
local safeDecode               -- unten definiert (vor requestOnce gebraucht)
local waitForWifiPrewarm       -- Download-Abschnitt

local function pushDebugLine(line)
    debugLines[#debugLines + 1] = line
    while #debugLines > SyncService.DEBUG_LOG_LINES do
        table.remove(debugLines, 1)
    end
end
local pickerWanted = false     -- Kurbel rueckwaerts: Liste nach dem Laden als Picker zeigen

local resultModalActive = false  -- Vollbild-Code-Screen (QR+ID+PIN bzw. Hinweis)
local resultModalKind = "upload" -- Spec 014: "upload" | "code" | "unlinked"
local qrImage = nil
local qrForUid = nil
local qrPendingForUid = nil    -- uid, für die aktuell asynchron generiert wird

-- Spec 012: Download-Liste, Ergebnis-Screen und Bibliotheks-Aenderung
local downloadPicker = nil      -- { items = {...}, selected = n, top = n, token = "..." }
local libraryChangedId = nil    -- einmalig von SelectionRoom abgeholt (consumeLibraryChange)
local statusMessage = nil      -- kurzzeitige Statusmeldung (z. B. Fehlertext)
local statusUntilMs = nil
local statusDurationMs = 3000

-- ── Persistenz (data-model.md SyncState) ─────────────────────────────────

function SyncService:getState()
    if cachedState == nil then
        cachedState = playdate.datastore.read("sync/state") or {}
    end
    return cachedState
end

function SyncService:saveState(newState)
    cachedState = newState
    playdate.datastore.write(cachedState, "sync/state")
end

-- ── PIN-/UID-Generierung (research.md R7, R10) ────────────────────────────
--
-- WICHTIG: Das SDK bietet KEINE Geräte-Seriennummer/eindeutige Hardware-ID
-- für Lua-Spiele (verifiziert gegen CoreLibs/__stub.lua — kein
-- getDeviceUniqueIdentifier() o.ä. vorhanden). FR-001s ursprüngliche Annahme
-- "UID wird vom Playdate SDK bereitgestellt" war falsch. Die UID wird daher
-- wie die PIN lokal zufällig generiert und beim ersten Sync-Versuch
-- dauerhaft in sync/state gecacht (research.md R10).
--
-- Die PIN wird EXAKT EINMAL generiert und danach für die gesamte Lebens-
-- dauer der App-Installation unverändert wiederverwendet (research.md R12)
-- — auch für jeden weiteren Upload wird nur noch die gecachte PIN verwendet,
-- nie erneut abgefragt oder neu generiert.

local function ensureSeeded()
    if not pinSeeded then
        math.randomseed(playdate.getSecondsSinceEpoch() + playdate.getCurrentTimeMilliseconds())
        pinSeeded = true
    end
end

function SyncService:generatePin()
    ensureSeeded()
    return string.format("%04d", math.random(0, 9999))
end

local HEX_CHARS = "0123456789abcdef"

function SyncService:generateUid()
    ensureSeeded()
    local chars = {}
    for i = 1, 16 do
        local idx = math.random(1, #HEX_CHARS)
        chars[i] = HEX_CHARS:sub(idx, idx)
    end
    return "pd-" .. table.concat(chars)
end

-- Liefert die lokal gecachte UID, generiert und persistiert bei Bedarf eine neue.
function SyncService:getOrCreateUid()
    local st = SyncService:getState()
    if not st.uid then
        st.uid = SyncService:generateUid()
        SyncService:saveState(st)
    end
    return st.uid
end

-- ── Crank-Hinweis: nur bis zur ersten tatsächlichen Kurbel-Nutzung ────────
--
-- Nutzer-Feedback: der "crank to sync"-Hinweis soll nicht dauerhaft bei
-- jeder Bildauswahl erscheinen, sobald der Nutzer die Geste einmal
-- ausgeführt hat. Persistiert in sync/state (wie uid/pin), damit der
-- Hinweis auch nach einem App-Neustart nicht wieder auftaucht.
function SyncService:hasUsedCrank()
    return SyncService:getState().crankUsed == true
end

function SyncService:markCrankUsed()
    local st = SyncService:getState()
    if not st.crankUsed then
        st.crankUsed = true
        SyncService:saveState(st)
    end
end

-- ── QR-Code (research.md R3) ──────────────────────────────────────────────

-- Erzeugt/cached den QR-Code für die Ansichts-URL dieser UID (zeigt nach
-- erfolgreichem Upload).
--
-- Asynchron (generateQRCode statt generateQRCodeSync, siehe Kommentar am
-- Dateianfang): liefert nil, solange die Generierung noch läuft. Wird
-- bereits bei SyncService:startSync() angestoßen (uid ist rein lokal, ohne
-- Netzwerk-Roundtrip bekannt) — die eigentlich langsame, frameweise verteilte
-- QR-Erzeugung läuft dadurch PARALLEL zum Pairing/Login/Upload-Netzwerk-
-- Roundtrip, statt sich als zusätzliche sichtbare Wartezeit erst danach
-- anzuschließen.
function SyncService:getQrImage(uid)
    if qrImage and qrForUid == uid then
        return qrImage
    end
    if qrPendingForUid == uid then
        return nil
    end
    qrPendingForUid = uid
    local startMs = playdate.getCurrentTimeMilliseconds()
    logSync("QR: generating for uid=%s ...", maskUid(uid))
    local url = BACKEND_URL .. "/?uid=" .. uid
    gfx.generateQRCode(url, 128, function(img, err)
        if qrPendingForUid == uid then
            qrPendingForUid = nil
        end
        local elapsedMs = playdate.getCurrentTimeMilliseconds() - startMs
        if img then
            qrImage = img
            qrForUid = uid
            logSync("QR: done for uid=%s in %dms", maskUid(uid), elapsedMs)
        else
            logSync("QR: FAILED for uid=%s after %dms: %s", maskUid(uid), elapsedMs, tostring(err))
        end
    end)
    return nil
end

-- ── URL-Encoding (minimal, für uid/pin im Login-Body) ────────────────────

local function urlEncode(value)
    value = tostring(value or "")
    return (value:gsub("[^%w%-%.%_%~]", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Spec 017 contracts/sync-timing.md ST-01: genau eine Zeile je Request.
-- Bewusst ohne "[Sync] "-Praefix, damit grep '^SYNC-' alle Messzeilen findet.
local function logHttp(host, method, path, status, elapsedMs, bytes, reused, err)
    local line = string.format("SYNC-HTTP %s %s status=%s %dms %dB conn=%s",
        method, shortPath(path), (status and status ~= 0) and tostring(status) or "ERR",
        elapsedMs, bytes, reused and "reused" or "new")
    if host ~= BACKEND_HOST then
        line = line .. " host=" .. tostring(host)
    end
    if err then
        line = line .. " err=" .. tostring(err)
    end
    print(line)
    pushDebugLine(line)
end

-- Spec 018: Header-Wert ohne Ruecksicht auf Gross-/Kleinschreibung
local function headerValue(hdrs, name)
    if type(hdrs) ~= "table" then return nil end
    for k, v in pairs(hdrs) do
        if type(k) == "string" and k:lower() == name then
            return tostring(v)
        end
    end
    return nil
end

-- Spec 018 FR-005: json.decode geschuetzt; nur Tabellen gelten als Ergebnis
safeDecode = function(str)
    if type(str) ~= "string" or str == "" then
        return nil
    end
    local ok, value = pcall(json.decode, str)
    if ok and type(value) == "table" then
        return value
    end
    return nil
end

-- Spec 018 FR-001: Transfer-Encoding chunked dekodieren. Exakt: liefert nil,
-- sobald die Folge nicht vollstaendig aufgeht (dann bleibt der Body roh).
function SyncService.decodeChunked(raw)
    if type(raw) ~= "string" or raw == "" then
        return nil
    end
    local out, pos = {}, 1
    while true do
        local _, e, hex = raw:find("^(%x+)[^\r\n]*\r\n", pos)
        if not e then
            return nil
        end
        local size = tonumber(hex, 16)
        pos = e + 1
        if size == 0 then
            local rest = raw:sub(pos)
            if rest == "" or rest == "\r\n" or rest:sub(-4) == "\r\n\r\n" or rest:sub(-2) == "\r\n" then
                return table.concat(out)
            end
            return nil
        end
        if pos + size - 1 > #raw then
            return nil
        end
        out[#out + 1] = raw:sub(pos, pos + size - 1)
        pos = pos + size
        if raw:sub(pos, pos + 1) ~= "\r\n" then
            return nil
        end
        pos = pos + 2
    end
end

-- Spec 017: offene Job-Verbindung schliessen (Queue leer, Absturz, Fehler)
local function closeJobConnection()
    if jobConn then
        jobConn.conn:close()
        jobConn = nil
    end
end

local function openConnection(host)
    -- Port EXPLIZIT 443 statt nil (siehe R20): eine Live-Socket-Aufzeichnung
    -- zeigte den Simulator-Prozess mindestens einmal tatsächlich auf Port 80
    -- statt 443 verbunden, obwohl usessl=true gesetzt ist — das offizielle
    -- SDK-Beispiel übergibt in JEDEM gezeigten Aufruf einen expliziten Port,
    -- nie nil+usessl=true. Verlässt sich also nicht auf denselben
    -- undokumentierten Port-Default, der hier offenbar fehlerhaft ist.
    local connection, connErr = playdate.network.http.new(host, 443, true, "Hans Dither Sync")
    if not connection then
        return nil, connErr
    end
    -- Explizit statt auf einen undokumentierten SDK-Default zu vertrauen —
    -- so im offiziellen Lua-Beispiel (SDK Examples/Networking/.../main.lua:
    -- "http_conn:setConnectTimeout(2)"). Ändert nichts an EINER tatsächlichen
    -- Netzwerkstörung, macht das Verhalten aber deterministisch/dokumentiert
    -- statt vom SDK-internen Default abhängig zu sein (research.md R18).
    connection:setConnectTimeout(8)
    if timing then
        timing.connects = timing.connects + 1
    end
    return connection
end

-- Spec 018: genau eine Antwort lesen. Ende-Erkennung (research.md R1):
-- requestComplete (SDK: nur mit Content-Length sicher, sonst erst beim
-- Timeout), connectionClosed, getProgress (Gesamtgroesse bekannt), dazu
-- ohne Content-Length der Abschluss-Chunk "0\r\n\r\n" im Rohstrom bzw. bei
-- keep-alive IDLE_COMPLETE_MS Ruhe mit vollstaendigem JSON, und als harte
-- Grenze REQUEST_TIMEOUT_MS. Rueckgabe: status, body, err, notSent, meta
-- (meta.noLength = Header gelesen, kein Content-Length; meta.timedOut).
local function requestOnce(state, path, headers, body, phaseLabel, method, keepAlive)
    local connection = state.conn
    local done = false
    local status = nil
    local chunks = {}
    local received = 0
    local tail = ""
    local lastDataMs = nil
    local respHeaders = nil
    local meta = { noLength = false, chunked = false, timedOut = false }
    local triedAt = -1

    local function drain()
        local avail = connection:getBytesAvailable()
        if avail and avail > 0 then
            local chunk = connection:read(avail)
            if chunk and #chunk > 0 then
                chunks[#chunks + 1] = chunk
                received = received + #chunk
                tail = (tail .. chunk):sub(-7)
                lastDataMs = playdate.getCurrentTimeMilliseconds()
            end
        end
    end
    -- Rohstrom endet mit dem Abschluss-Chunk (nur ohne Content-Length)
    local function rawTerminated()
        return tail == "\r\n0\r\n\r\n" or (received == 5 and tail == "0\r\n\r\n")
    end
    local function readHeaders()
        local ok, hdrs = pcall(function() return connection:getResponseHeaders() end)
        if ok and type(hdrs) == "table" then
            respHeaders = hdrs
            meta.noLength = headerValue(hdrs, "content-length") == nil
            local te = headerValue(hdrs, "transfer-encoding")
            meta.chunked = te ~= nil and te:lower():find("chunked", 1, true) ~= nil
        end
    end

    connection:setHeadersReadCallback(function()
        status = connection:getResponseStatus()
        readHeaders()
    end)
    connection:setRequestCallback(function()
        drain()
        -- Spec 017 research.md R3: Gesamtgroesse bekannt und erreicht = fertig
        if keepAlive then
            local _, total = connection:getProgress()
            if total and total > 0 and received >= total then
                done = true
            end
        end
        if meta.noLength and rawTerminated() then
            done = true
        end
    end)
    connection:setRequestCompleteCallback(function()
        done = true
    end)
    connection:setConnectionClosedCallback(function()
        done = true
        state.closed = true
    end)
    if keepAlive then
        connection:setKeepAlive(true)
    end

    local ok, sendErr
    if method == "GET" then
        ok, sendErr = connection:get(path, headers)
    else
        ok, sendErr = connection:post(path, headers, body)
    end
    if not ok then
        return nil, "", sendErr or "Request could not be sent", true, meta
    end

    local startMs = playdate.getCurrentTimeMilliseconds()
    while not done do
        coroutine.yield(phaseLabel)
        if not done then
            drain()
            local now = playdate.getCurrentTimeMilliseconds()
            if (meta.noLength or respHeaders == nil) and status and rawTerminated() then
                done = true
            elseif keepAlive and meta.noLength and status and lastDataMs
                and now - lastDataMs >= SyncService.IDLE_COMPLETE_MS and triedAt ~= received then
                -- SDK hat chunked evtl. selbst dekodiert: vollstaendiges JSON = fertig
                triedAt = received
                local raw = table.concat(chunks)
                if safeDecode(SyncService.decodeChunked(raw) or raw) then
                    done = true
                    state.closed = true
                end
            end
            if not done and now - startMs >= SyncService.REQUEST_TIMEOUT_MS then
                meta.timedOut = true
                state.closed = true
                done = true
            end
        end
    end
    drain()
    if status == nil and respHeaders == nil then
        -- Header-Callback evtl. verpasst (z. B. Antwort und Ende im selben Frame)
        local late = connection:getResponseStatus()
        if type(late) == "number" then
            status = late
            readHeaders()
        end
    end
    local raw = table.concat(chunks)
    local bodyOut = raw
    -- Chunk-Rahmen nur ohne Content-Length entfernen; decodeChunked ist exakt
    -- (liefert nil, wenn die Folge nicht vollstaendig aufgeht)
    if meta.chunked or meta.noLength or respHeaders == nil then
        local decoded = SyncService.decodeChunked(raw)
        if decoded then
            bodyOut = decoded
            meta.dechunked = true
        end
    end
    local err = connection:getError()
    if meta.timedOut and (status == nil or status == 0) then
        err = SyncService.TIMEOUT_ERROR
    end
    return status, bodyOut, err, false, meta
end

-- ── Roher HTTP-Request als Coroutine-Baustein (research.md R4) ───────────
--
-- MUSS aus einer via playdate.update() getriebenen Coroutine aufgerufen
-- werden (http.new() nutzt intern coroutine.yield() für den Permission-
-- Dialog). Nicht-blockierend: wartet callback-getrieben, niemals über
-- connection:read() mit SDK-internem Timeout (das würde den Frame blockieren).
--
-- Gibt (statusCode, bodyString) oder (nil, nil, errorMessage) zurück.
--
-- host/method sind parametrisiert (statt fest auf BACKEND_HOST/POST), damit
-- devTestNetworkProbe (weiter unten) exakt denselben Verbindungsaufbau/
-- Wartepfad gegen einen bekannt funktionierenden externen Host abfeuern
-- kann — das einzige, was zwischen "Backend erreichbar" und "gar nichts
-- erreichbar" unterscheidet (R19).
--
-- Spec 017 (ADR-062): Mit KEEP_ALIVE laufen alle Backend-Requests eines Jobs
-- ueber EINE Verbindung (setKeepAlive(true); SDK: get()/post() "opens the
-- connection to the server if it's not already open (e.g. from a previous
-- request with keep-alive enabled)"). Hat der Server geschlossen, wird neu
-- aufgebaut; scheitert ein Request auf einer wiederverwendeten Verbindung
-- ohne Antwort, wird er genau einmal auf einer neuen wiederholt (Upload ist
-- serverseitig idempotent, Update-in-place per image_id).
local function httpAndWait(host, path, headers, body, phaseLabel, method)
    -- Spec 018 FR-004: die Liste laeuft nie ueber keep-alive (Antwort ohne
    -- Content-Length, Apache schickt dann chunked); nach einer keep-alive-
    -- Antwort ohne Content-Length bleibt keep-alive bis zum Neustart aus.
    local keepAlive = SyncService.KEEP_ALIVE and not keepAliveOff and host == BACKEND_HOST
        and operation ~= nil and path ~= "/sync/images"
    local attempt = 0
    while true do
        attempt = attempt + 1
        local state, reused
        if keepAlive and jobConn and not jobConn.closed then
            state, reused = jobConn, true
        else
            if host == BACKEND_HOST then
                closeJobConnection()   -- hoechstens eine Backend-Verbindung offen
            end
            local connection, connErr = openConnection(host)
            if not connection then
                logHttp(host, method, path, nil, 0, 0, false, connErr or "could not open connection")
                return nil, nil, connErr or "Connection failed"
            end
            state, reused = { conn = connection, closed = false }, false
            if keepAlive then
                if type(connection.setKeepAlive) == "function" then
                    jobConn = state
                else
                    keepAlive = false   -- SDK ohne keep-alive: Rueckfall
                end
            end
        end

        if timing then
            timing.requests = timing.requests + 1
        end
        local startMs = playdate.getCurrentTimeMilliseconds()
        local status, responseBody, requestErr, notSent, meta =
            requestOnce(state, path, headers, body, phaseLabel, method, keepAlive)
        local elapsedMs = playdate.getCurrentTimeMilliseconds() - startMs
        meta = meta or {}

        -- status 0 ist KEIN echter HTTP-Statuscode (die kleinste reale Antwort
        -- ist 100) — er bedeutet, dass getResponseStatus() nie eine tatsächliche
        -- Server-Antwort gesehen hat (z. B. DNS/TLS/Verbindungsfehler). Ohne
        -- diese Unterscheidung landete 0 in login()/pair() im generischen
        -- "unauthorized"/"invalid"-Zweig (Nutzer-Feedback nach Simulator-Log).
        if notSent or status == nil or status == 0 then
            logHttp(host, method, path, nil, elapsedMs, #responseBody, reused,
                requestErr or (notSent and "not sent" or "no response"))
            state.closed = true
            if keepAlive then
                closeJobConnection()
            else
                state.conn:close()
            end
            -- Timeout wird nicht wiederholt (sonst bis zu 40 s Wartezeit)
            if not (reused and attempt == 1) or meta.timedOut then
                if notSent then
                    return nil, nil, requestErr or "Request could not be sent"
                end
                return nil, nil, requestErr or "No response from server"
            end
            logSync("HTTP: reused connection failed, retrying once on a new connection")
        else
            local note = nil
            if meta.timedOut then
                note = "timeout"
            elseif meta.dechunked then
                note = "dechunked"
            end
            logHttp(host, method, path, status, elapsedMs, #responseBody, reused, note)
            if keepAlive and meta.noLength then
                -- Spec 018 FR-004: Antwortende unsicher -> nicht wiederverwenden
                state.closed = true
                if not keepAliveOff then
                    keepAliveOff = true
                    logSync("HTTP: response without Content-Length on keep-alive, keep-alive off until restart")
                end
            end
            if not keepAlive then
                state.conn:close()
            elseif state.closed then
                closeJobConnection()
            end
            return status, responseBody, nil
        end
    end
end


local function httpPostAndWait(path, headers, body, phaseLabel)
    return httpAndWait(BACKEND_HOST, path, headers, body, phaseLabel, "POST")
end

-- Spec 012: GET mit Session-Token-Header (contracts/sync-api.md) — SDK:
-- http:get(path, headers) nimmt eine Key/Value-Tabelle als Header.
local function httpGetAndWait(path, token, phaseLabel)
    return httpAndWait(BACKEND_HOST, path, { ["X-Session-Token"] = token }, nil, phaseLabel, "GET")
end

-- Spec 018: Fehlergrund eines Transportfehlers ("timeout" wird sichtbar,
-- "network" = offline bzw. keine Verbindung, beim Abgleich still)
local function netReason(err)
    if err == SyncService.TIMEOUT_ERROR then
        return "timeout"
    end
    return "network"
end

-- ── Schritt A: Pair (contracts/sync-protocol.md Abschnitt 2) ─────────────
--
-- Registriert uid+pin autonom beim Backend — derselbe Endpunkt, den bisher
-- nur das Web-Formular aufrief (backend/public/index.php). Wird NUR nach
-- einem gescheiterten Login aufgerufen (siehe ensurePairedAndLoggedIn),
-- daher kein Overhead im Normalfall (bereits verknüpftes Gerät). Gibt
-- zurück:
--   { ok = true }                                                      (201)
--   { ok = false, reason = "uid_taken" }                               (409, konfirmierte UID gehört einem anderen Gerät)
--   { ok = false, reason = "invalid", detail = "..." }                 (400, sollte bei gültig generierter uid/pin nie auftreten)
--   { ok = false, reason = "network", detail = "..." }                 (Fehler)
local function pair(uid, pin)
    local body = "uid=" .. urlEncode(uid) .. "&pin=" .. urlEncode(pin)
    local headers = { ["Content-Type"] = "application/x-www-form-urlencoded" }

    local status, respBody, err = httpPostAndWait("/pair", headers, body, "Registering...")

    if err then
        logSync("pair: network error: %s", tostring(err))
        return { ok = false, reason = netReason(err), detail = err }
    end

    if status == 201 then
        logSync("pair: ok (uid=%s)", maskUid(uid))
        return { ok = true }
    elseif status == 409 then
        logSync("pair: uid_taken (409) - uid=%s already confirmed to another device", maskUid(uid))
        return { ok = false, reason = "uid_taken" }
    else
        logSync("pair: invalid (status=%s)", tostring(status))
        return { ok = false, reason = "invalid", detail = respBody }
    end
end

-- ── Schritt B: Login (contracts/sync-protocol.md Abschnitt 2) ────────────
--
-- Liefert bei Erfolg das Session-Token fürs Upload. Gibt zurück:
--   { ok = true, sessionToken = "...", expiresAt = "..." }             (200)
--   { ok = false, reason = "not_paired" }                              (404)
--   { ok = false, reason = "unauthorized" }                            (400)
--   { ok = false, reason = "locked" }                                  (429)
--   { ok = false, reason = "network", detail = "..." }                 (Fehler)
local function login(uid, pin)
    local body = "uid=" .. urlEncode(uid) .. "&pin=" .. urlEncode(pin)
    local headers = { ["Content-Type"] = "application/x-www-form-urlencoded" }

    local status, respBody, err = httpPostAndWait("/login", headers, body, "Logging in...")

    if err then
        logSync("login: network error: %s", tostring(err))
        return { ok = false, reason = netReason(err), detail = err }
    end

    if status == 200 then
        local decoded = safeDecode(respBody)
        if not decoded or type(decoded.session_token) ~= "string" then
            -- Spec 018 FR-005: Parse-Fehler, kein Netzwerkfehler (sonst still)
            logSync("login: 200 but invalid response body (%dB)", #(respBody or ""))
            return { ok = false, reason = "invalid_data", detail = "login: invalid response" }
        end
        logSync("login: ok, session token received")
        return { ok = true, sessionToken = decoded.session_token, expiresAt = decoded.expires_at }
    elseif status == 404 then
        logSync("login: not_paired (404)")
        return { ok = false, reason = "not_paired" }
    elseif status == 429 then
        logSync("login: locked (429) - rate limited")
        return { ok = false, reason = "locked" }
    else
        logSync("login: unauthorized (status=%s)", tostring(status))
        return { ok = false, reason = "unauthorized" }
    end
end

-- Kombiniert Login + autonomes (Re-)Pairing zu einem einzigen Ergebnis.
-- Erst wird ganz normal eingeloggt (Normalfall: bereits verknüpftes Gerät,
-- ein einziger Request). Schlägt das mit "not_paired" (UID unbekannt) ODER
-- "unauthorized" (UID bekannt, aber pin_hash passt nicht — z. B. eine
-- Altlast aus einem früheren, inzwischen abgeschafften Web-Pairing-Schritt)
-- fehl, registriert das Gerät sich selbst per pair() mit der lokal
-- gecachten PIN und versucht den Login danach genau einmal erneut. pair()
-- überschreibt pin_hash nur, solange die UID noch nie erfolgreich
-- eingeloggt war (confirmed_at IS NULL, siehe Auth::pair()/research.md
-- R12) — der Self-Heal ist also nur für tatsächlich unbestätigte UIDs
-- wirksam, eine fremde bereits bestätigte UID bleibt geschützt (409 ->
-- "uid_taken", praktisch unerreichbar bei 2^64 zufälligen UIDs).
local function ensurePairedAndLoggedIn(uid, pin)
    logSync("auth: login uid=%s", maskUid(uid))
    local loginResult = login(uid, pin)
    if loginResult.ok then
        return loginResult
    end
    if loginResult.reason ~= "not_paired" and loginResult.reason ~= "unauthorized" then
        logSync("auth: login failed (%s), no auto-pair (not eligible)", loginResult.reason)
        return loginResult
    end

    logSync("auth: login failed (%s), attempting auto-pair", loginResult.reason)
    local pairResult = pair(uid, pin)
    if not pairResult.ok then
        local reason = (pairResult.reason == "uid_taken") and "uid_taken" or loginResult.reason
        logSync("auth: auto-pair failed (%s)", pairResult.reason)
        return { ok = false, reason = reason, detail = pairResult.detail }
    end

    logSync("auth: auto-pair ok, retrying login")
    return login(uid, pin)
end

-- ── Spec 017: Session-Token-Cache (ADR-062, research.md R5/R6) ───────────

local function markPaired()
    local st = SyncService:getState()
    if not st.paired then
        st.paired = true
        SyncService:saveState(st)
    end
end

-- Gemerktes Token gueltig? Spielzeit UND Wanduhr (laeuft auch im Ruhezustand)
-- muessen beide unter TOKEN_TTL_MS liegen; gebunden an die UID.
local function sessionValid(uid)
    if not SyncService.TOKEN_CACHE or session == nil or session.uid ~= uid then
        return false
    end
    local ageMs = playdate.getCurrentTimeMilliseconds() - session.receivedMs
    local ageS = playdate.getSecondsSinceEpoch() - session.receivedEpoch
    return ageMs >= 0 and ageMs < SyncService.TOKEN_TTL_MS
        and ageS >= 0 and ageS * 1000 < SyncService.TOKEN_TTL_MS
end

local function invalidateSession()
    session = nil
end

-- Token aus dem Cache oder per Login-Kette (Login, ggf. Re-Pair). forceFresh
-- erzwingt den Login (zweiter Versuch nach 401). Das Token selbst wird nie
-- geloggt.
local function acquireToken(uid, pin, forceFresh)
    if not forceFresh and sessionValid(uid) then
        if timing and timing.login == "none" then
            timing.login = "cached"
        end
        logSync("auth: cached session (uid=%s)", maskUid(uid))
        return { ok = true, sessionToken = session.token, cached = true }
    end
    session = nil
    if timing then
        timing.login = "fresh"
    end
    local auth = ensurePairedAndLoggedIn(uid, pin)
    if auth.ok and SyncService.TOKEN_CACHE then
        session = {
            token = auth.sessionToken,
            uid = uid,
            receivedMs = playdate.getCurrentTimeMilliseconds(),
            receivedEpoch = playdate.getSecondsSinceEpoch(),
        }
    end
    return auth
end

-- Fuehrt fn(token) mit gueltigem Token aus. Liefert fn "token_expired"
-- (401), wird das Token verworfen, genau einmal frisch angemeldet und fn
-- genau einmal wiederholt (FR-004). initialToken (z. B. vom Picker) ersetzt
-- den ersten Cache-/Login-Schritt.
local function withSession(uid, pin, fn, initialToken)
    local token = initialToken
    if token then
        if timing and timing.login == "none" then
            timing.login = "cached"
        end
    else
        local auth = acquireToken(uid, pin, false)
        if not auth.ok then
            return { ok = false, reason = auth.reason, detail = auth.detail }
        end
        markPaired()
        token = auth.sessionToken
    end
    local result = fn(token)
    if not result.ok and result.reason == "token_expired" then
        logSync("auth: token rejected (401), logging in again once")
        invalidateSession()
        if timing then
            timing.relogin = 1
        end
        local auth = acquireToken(uid, pin, true)
        if not auth.ok then
            return { ok = false, reason = auth.reason, detail = auth.detail }
        end
        markPaired()
        result = fn(auth.sessionToken)
    end
    return result
end

-- Nur fuer Tests/Reset: gemerktes Token vergessen
function SyncService:clearSession()
    session = nil
end

function SyncService:hasValidSession()
    return session ~= nil and sessionValid(session.uid)
end

-- ── Rohes Datei-Lesen (T017) ──────────────────────────────────────────────
--
-- NICHT über playdate.datastore.read() — das würde die JSON-Datei zu einer
-- Lua-Tabelle deserialisieren statt die Rohbytes für den Multipart-Body zu
-- liefern (data-model.md).
function SyncService:readFileBytes(path)
    local size = playdate.file.getSize(path)
    if not size or size <= 0 then
        return nil
    end
    local f = playdate.file.open(path, playdate.file.kFileRead)
    if not f then
        return nil
    end
    local data = f:read(size)
    f:close()
    return data
end

-- ── Multipart-Body-Konstruktion (T018, contracts/sync-protocol.md) ───────
--
-- playdate.network.http liefert keinen Multipart-Encoder (research.md R4),
-- daher String-Konkatenation. Boundary-Kollision mit PDI-Binärdaten ist ein
-- akzeptiertes Restrisiko (siehe plan.md, Security-Review).
local function generateBoundary()
    ensureSeeded()
    local chars = {}
    for i = 1, 24 do
        local idx = math.random(1, #HEX_CHARS)
        chars[i] = HEX_CHARS:sub(idx, idx)
    end
    return "----HansDitherSync" .. table.concat(chars)
end

local function multipartField(boundary, name, value)
    return "--" .. boundary .. "\r\n"
        .. 'Content-Disposition: form-data; name="' .. name .. '"\r\n\r\n'
        .. tostring(value) .. "\r\n"
end

local function multipartFile(boundary, name, filename, contentType, bytes)
    return "--" .. boundary .. "\r\n"
        .. 'Content-Disposition: form-data; name="' .. name .. '"; filename="' .. filename .. '"\r\n'
        .. 'Content-Type: ' .. contentType .. '\r\n\r\n'
        .. bytes .. "\r\n"
end

function SyncService:buildMultipartBody(boundary, uid, token, imageId, pdiBytes, jsonBytes)
    return multipartField(boundary, "uid", uid)
        .. multipartField(boundary, "token", token)
        .. multipartField(boundary, "image_id", imageId)
        .. multipartFile(boundary, "pdi", imageId .. ".pdi", "application/octet-stream", pdiBytes)
        .. multipartFile(boundary, "json", imageId .. ".json", "application/json", jsonBytes)
        .. "--" .. boundary .. "--\r\n"
end

-- ── Schritt C: Upload (T019, contracts/sync-protocol.md Abschnitt 2) ─────
--
-- Ein Versuch: ensurePairedAndLoggedIn() (liefert session_token, pairt bei
-- Bedarf autonom nach) + Multipart-POST /upload. Gibt zurück:
--   { ok = true }                                                      (201)
--   { ok = false, reason = "not_paired"|"unauthorized"|"locked"|"uid_taken" } (Auth schlug fehl)
--   { ok = false, reason = "token_expired" }                           (401 beim Upload)
--   { ok = false, reason = "too_large" }                               (413)
--   { ok = false, reason = "limit_reached" }                           (403, Spec 007)
--   { ok = false, reason = "local_read_error" }                        (sheet/frames.json fehlt)
--   { ok = false, reason = "network", detail = "..." }
--   { ok = false, reason = "upload_failed", detail = "..." }
-- Spec 014: snapshot = { pdi, json } wird beim Start gelesen (startSync);
-- ohne snapshot (Dev-Trigger) wie bisher erst nach dem Login.
local function attemptUpload(imageId, snapshot, forceFresh)
    logSync("upload: attempt imageId=%s", imageId)
    local st = SyncService:getState()
    -- Spec 017: gemerktes Token, Login nur ohne gueltiges Token bzw. im
    -- zweiten Versuch nach 401 (forceFresh)
    local authResult = acquireToken(st.uid, st.pin, forceFresh)
    if not authResult.ok then
        logSync("upload: aborted, auth failed (%s)", authResult.reason)
        return { ok = false, reason = authResult.reason, detail = authResult.detail }
    end

    if not st.paired then
        st.paired = true
        SyncService:saveState(st)
    end

    local pdiBytes, jsonBytes
    if snapshot then
        pdiBytes, jsonBytes = snapshot.pdi, snapshot.json
    else
        pdiBytes = SyncService:readFileBytes("saves/" .. imageId .. "/sheet")
        jsonBytes = SyncService:readFileBytes("saves/" .. imageId .. "/frames.json")
    end
    if not pdiBytes or not jsonBytes then
        logSync("upload: local_read_error (pdi=%s json=%s)", tostring(pdiBytes ~= nil), tostring(jsonBytes ~= nil))
        return { ok = false, reason = "local_read_error" }
    end
    logSync("upload: read %d bytes pdi, %d bytes json", #pdiBytes, #jsonBytes)

    local boundary = generateBoundary()
    local body = SyncService:buildMultipartBody(boundary, st.uid, authResult.sessionToken, imageId, pdiBytes, jsonBytes)
    local headers = { ["Content-Type"] = "multipart/form-data; boundary=" .. boundary }

    local status, respBody, err = httpPostAndWait("/upload", headers, body, "Uploading...")

    if err then
        logSync("upload: network error: %s", tostring(err))
        return { ok = false, reason = netReason(err), detail = err }
    elseif status == 201 then
        -- Spec 012 S-04: Hash des gespeicherten Stands fuer den Sync-Record
        local decoded = safeDecode(respBody)
        local hash = type(decoded) == "table" and decoded.hash or nil
        logSync("upload: ok (hash=%s)", tostring(hash))
        return { ok = true, hash = hash }
    elseif status == 401 then
        logSync("upload: token_expired (401)")
        return { ok = false, reason = "token_expired" }
    elseif status == 413 then
        logSync("upload: too_large (413)")
        return { ok = false, reason = "too_large" }
    elseif status == 403 then
        logSync("upload: limit_reached (403)")
        return { ok = false, reason = "limit_reached" }
    else
        logSync("upload: upload_failed (status=%s)", tostring(status))
        return { ok = false, reason = "upload_failed", detail = respBody }
    end
end

-- T022: 401 (abgelaufenes Token) -> genau ein Retry mit frischem Login.
-- Alle anderen Fehler werden nicht automatisch wiederholt.
-- Spec 017: das abgelehnte Token wird verworfen, der zweite Versuch meldet
-- sich frisch an (forceFresh).
local function uploadWithRetry(imageId, snapshot)
    local result = attemptUpload(imageId, snapshot, false)
    if not result.ok and result.reason == "token_expired" then
        logSync("upload: token expired, retrying once with fresh login")
        invalidateSession()
        if timing then
            timing.relogin = 1
        end
        result = attemptUpload(imageId, snapshot, true)
    end
    return result
end

-- ── Statusanzeige (FR-012; Spec 014 FR-001) ───────────────────────────────
--
-- ASCII-only: der Playdate-System-Font ersetzt Umlaute/Em-Dash/Ellipsis
-- durch ein Ersatzzeichen ("�") statt sie darzustellen — auf echtem Gerät
-- sichtbar geworden (Nutzer-Screenshot), von den SDK-Mocks der Testsuite
-- nicht erkennbar. Alle Sync-UI-Strings sind daher bewusst Englisch (wie
-- der Rest der App-UI) und ASCII-only.

-- Spec 014: Die Anzeigedauer startet erst beim ersten Abholen (= erstes
-- Zeichnen im Auswahlscreen). So geht ein Hinweis aus einem Hintergrund-Job,
-- der waehrend der Arbeit im Editor fertig wurde, nicht ungesehen verloren.
local function showStatus(text, durationMs)
    statusMessage = text
    statusDurationMs = durationMs or 3000
    statusUntilMs = nil
end

-- Spec 014: verknuepft = mindestens ein erfolgreicher Login (paired) + UID
function SyncService:isLinked()
    local st = SyncService:getState()
    return st.paired == true and type(st.uid) == "string"
end

-- Statuszeile unten rechts im Auswahlscreen: die vollstaendige UID, damit
-- der Nutzer sie im Web eintippen kann (Spec 014 FR-001). Nie die PIN.
function SyncService:getStatusText()
    if SyncService:isLinked() then
        return "ID " .. SyncService:getState().uid
    end
    return "not linked yet"
end

function SyncService:getTransientStatusMessage()
    if statusMessage then
        local now = playdate.getCurrentTimeMilliseconds()
        if statusUntilMs == nil then
            statusUntilMs = now + (statusDurationMs or 3000)
        elseif now > statusUntilMs then
            statusMessage = nil
            statusUntilMs = nil
        end
    end
    return statusMessage
end

-- Spec 014: dezente Fortschrittsanzeige des laufenden Hintergrund-Jobs
-- (ASCII-Spinner + Text, z. B. "/ uploading hero (+1)"), nil ohne Job.
local SPINNER = { "|", "/", "-", "\\" }
function SyncService:getJobStatusText()
    if operation == nil or jobLabel == nil then
        return nil
    end
    local frame = (playdate.getCurrentTimeMilliseconds() // 150) % #SPINNER + 1
    local text = SPINNER[frame] .. " " .. jobLabel
    if #jobQueue > 0 then
        text = text .. " (+" .. #jobQueue .. ")"
    end
    return text
end

-- Spec 014: Zaehler fuer anzeigerelevante Aenderungen (Server-Liste geladen,
-- Sync-Record geschrieben). SelectionRoom baut ihr Raster neu, wenn er sich
-- aendert.
function SyncService:getStateVersion()
    return stateVersion
end

local function bumpStateVersion()
    stateVersion = stateVersion + 1
end

-- ── Code-Screen: QR + ID + PIN (Vollbild, modal; Spec 004 FR-007a, Spec 014) ─

function SyncService:isShowingQrOverlay()
    return resultModalActive
end

-- "upload" | "code" | "unlinked" (nur aussagekraeftig, solange sichtbar)
function SyncService:getCodeScreenKind()
    return resultModalKind
end

-- B-Taste: aktives Ergebnis-Overlay schließen (SelectionRoom ruft das aus
-- ihrem B-Handler auf, bevor sie ihre eigene B-Logik ausführt).
function SyncService:dismissQrOverlay()
    if resultModalActive then
        resultModalActive = false
        return true
    end
    return false
end

-- Spec 014 FR-005/FR-006: Systemmenue "sync code". Oeffnet den Code-Screen
-- (verknuepft + PIN vorhanden) bzw. den Hinweis "Not linked yet". Erzeugt
-- NIE eine UID/PIN und startet keinen Netzwerkzugriff (FR-003). Gibt true
-- zurueck, wenn etwas geoeffnet wurde.
function SyncService:openSyncCode()
    if SyncService:isModal() then
        return false
    end
    local st = SyncService:getState()
    if SyncService:isLinked() and type(st.pin) == "string" then
        resultModalKind = "code"
        SyncService:getQrImage(st.uid)  -- asynchron, Cache wie nach dem Upload
    else
        resultModalKind = "unlinked"
    end
    resultModalActive = true
    return true
end

-- ── Betriebszustand ───────────────────────────────────────────────────────

-- true, solange ein Hintergrund-Job laeuft. Spec 014: blockiert die Bedienung
-- NICHT mehr (SelectionRoom sperrt nur noch bei isModal()).
function SyncService:isBusy()
    return operation ~= nil
end

local startNextJob
local runWifiPrewarm
local finishTiming
local noteJobResult
local wifiText

-- Jeden Frame aufgerufen (SelectionRoom:update, sonst main.lua): treibt den
-- laufenden Job ein Stueck weiter. Netzwerk-Wartezeit kostet hier nur ein
-- coroutine.resume pro Frame (httpAndWait wartet callback-getrieben).
function SyncService:tick()
    runWifiPrewarm()
    if operation == nil then
        startNextJob()
        return
    end
    operation:resume(function(err)
        operation = nil
        jobLabel, jobKey = nil, nil
        logSync("chain CRASHED: %s", tostring(err))
        noteJobResult(timing and timing.name, { ok = false, reason = "crash", detail = tostring(err) })
        finishTiming(false)
        closeJobConnection()
        showStatus("Error: " .. tostring(err))
    end)
    if operation == nil then
        startNextJob()
    end
end

-- Nur noch modale Screens; kein Warte-Overlay mehr (Spec 014)
function SyncService:draw()
    if debugView then
        SyncService:drawDebugView()
    elseif resultModalActive then
        SyncService:drawResultModal()
    elseif downloadPicker then
        SyncService:drawDownloadPicker()
    end
end

-- Vollbild statt kleiner Box (Nutzer-Feedback: eine schwebende Box ließ das
-- Kreisraster im Hintergrund durchscheinen und wirkte unaufgeräumt) —
-- deckt zusätzlich Statuszeile/Crank-Hinweis darunter vollständig ab.
-- Spec 014: gleiches Layout nach dem Upload ("Uploaded!") und ueber das
-- Systemmenue ("Sync code"); dazu UID als Text und Web-Adresse.
function SyncService:drawResultModal()
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(0, 0, 400, 240)
    gfx.setColor(gfx.kColorBlack)

    local st = SyncService:getState()
    if resultModalKind == "unlinked" or not st.uid or not st.pin then
        gfx.drawTextAligned("*Not linked yet*", 200, 60, kTextAlignment.center)
        gfx.drawTextAligned("Crank forward 2 turns on an image to upload it", 200, 100, kTextAlignment.center)
        gfx.drawTextAligned("(or back to download). That links this", 200, 118, kTextAlignment.center)
        gfx.drawTextAligned("Playdate with " .. BACKEND_HOST .. ".", 200, 136, kTextAlignment.center)
        gfx.drawTextAligned("(A) debug   (B) close", 200, 200, kTextAlignment.center)
        return
    end

    local qr = SyncService:getQrImage(st.uid)
    if qr then
        local qrW, qrH = qr:getSize()
        qr:draw((400 - qrW) // 2, 12)
    else
        gfx.drawTextAligned("Generating QR code...", 200, 70, kTextAlignment.center)
    end

    local headline = (resultModalKind == "code") and "Sync code - PIN: " or "Uploaded! PIN: "
    gfx.drawTextAligned(headline .. st.pin, 200, 150, kTextAlignment.center)
    gfx.drawTextAligned("ID: " .. st.uid, 200, 168, kTextAlignment.center)
    gfx.drawTextAligned("Scan or open hans-dither.de", 200, 186, kTextAlignment.center)
    gfx.drawTextAligned("(A) debug   (B) close", 200, 214, kTextAlignment.center)
end

-- ══ Spec 018: Debug-Ansicht (A im Code-Screen, research.md R3) ═══════════
--
-- Vollbild, modal. Zeigt den Sync-Zustand und die letzten SYNC-Zeilen aus
-- dem Ringpuffer. NIE PIN, Token oder volle UID (FR-011): die UID nur als
-- maskUid, das Token nur als "cached yes/no", die Log-Zeilen enthalten
-- ohnehin keine Geheimnisse (Spec 017 FR-011).

local DEBUG_ROWS = 11
local DEBUG_WRAP = 46

function SyncService:openDebugView()
    resultModalActive = false
    debugView = { top = 1, crank = 0 }
    return true
end

function SyncService:isDebugViewOpen()
    return debugView ~= nil
end

function SyncService:closeDebugView()
    debugView = nil
end

-- Kopie des Ringpuffers (aelteste zuerst)
function SyncService:getDebugLogLines()
    local copy = {}
    for i, line in ipairs(debugLines) do copy[i] = line end
    return copy
end

-- Nur fuer Tests/Reset: Debug-Zustand und keep-alive-Rueckfall vergessen
function SyncService:resetDebugState()
    debugLines = {}
    debugInfo = { lastKind = nil, lastClock = nil, lastOk = nil, lastReason = nil, lastDetail = nil }
    keepAliveOff = false
    debugView = nil
end

function SyncService:isKeepAliveOff()
    return keepAliveOff
end

-- Systemfont: "*" und "_" sind Markup; verdoppelt = literal (SDK drawText)
local function escapeMarkup(text)
    return (tostring(text):gsub("[%*_]", "%0%0"))
end

local function wifiStatusText()
    local net = playdate.network
    local ok, status = pcall(function() return net.getStatus() end)
    if not ok or status == nil then
        return "?"
    end
    local okC, connected = pcall(function() return net.kStatusConnected end)
    local okN, notAvail = pcall(function() return net.kStatusNotAvailable end)
    if okC and status == connected then return "connected" end
    if okN and status == notAvail then return "no AP" end
    return "not connected"
end

-- Inhalt der Ansicht als Textzeilen (auch fuer Tests)
function SyncService:getDebugLines()
    local st = SyncService:getState()
    local lines = {}
    local function add(text) lines[#lines + 1] = text end

    add("linked: " .. (SyncService:isLinked() and "yes" or "no") .. "   id: " .. maskUid(st.uid))
    if debugInfo.lastKind then
        local result = debugInfo.lastOk and "ok" or ("FAIL " .. tostring(debugInfo.lastReason))
        add("last: " .. debugInfo.lastKind .. " " .. tostring(debugInfo.lastClock) .. " " .. result)
        if not debugInfo.lastOk and debugInfo.lastDetail then
            add("  " .. debugInfo.lastDetail)
        end
    else
        add("last: none yet")
    end
    local localCount = 0
    local okIdx, index = pcall(ImageStore.getIndex)
    if okIdx and type(index) == "table" and type(index.images) == "table" then
        localCount = #index.images
    end
    local serverCount = remoteList and tostring(#remoteList) or "?"
    add(string.format("local %d  server %s  server-only %d",
        localCount, serverCount, #SyncService:getRemoteOnlyProjects()))
    add("token cached: " .. (SyncService:hasValidSession() and "yes" or "no")
        .. "   keep-alive: " .. ((SyncService.KEEP_ALIVE and not keepAliveOff) and "on" or "off"))
    add("wifi: prewarm " .. wifiText() .. "   status " .. wifiStatusText())
    add("-- last " .. #debugLines .. " SYNC lines --")
    for i = #debugLines, 1, -1 do   -- neueste zuerst
        local line = debugLines[i]
        local first = true
        while #line > 0 do
            local width = first and DEBUG_WRAP or (DEBUG_WRAP - 2)
            add((first and "" or "  ") .. line:sub(1, width))
            line = line:sub(width + 1)
            first = false
        end
    end
    return lines
end

function SyncService:scrollDebugView(rows)
    if not debugView then return end
    local maxTop = math.max(1, #SyncService:getDebugLines() - DEBUG_ROWS + 1)
    debugView.top = math.max(1, math.min(maxTop, debugView.top + rows))
end

-- Kurbel: je 30 Grad eine Zeile
function SyncService:crankDebugView(degrees)
    if not debugView or not degrees or degrees == 0 then return end
    debugView.crank = debugView.crank + degrees
    while debugView.crank >= 30 do
        debugView.crank = debugView.crank - 30
        SyncService:scrollDebugView(1)
    end
    while debugView.crank <= -30 do
        debugView.crank = debugView.crank + 30
        SyncService:scrollDebugView(-1)
    end
end

function SyncService:drawDebugView()
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(0, 0, 400, 240)
    gfx.setColor(gfx.kColorBlack)
    gfx.drawText("*Sync debug*", 6, 2)
    local lines = SyncService:getDebugLines()
    local y = 22
    for i = debugView.top, math.min(#lines, debugView.top + DEBUG_ROWS - 1) do
        gfx.drawText(escapeMarkup(lines[i]), 6, y)
        y = y + 17
    end
    gfx.drawLine(0, 214, 400, 214)
    gfx.drawText("(up/down/crank) scroll   (B) close", 6, 220)
    gfx.drawTextAligned(string.format("%d/%d", debugView.top, #lines), 394, 220, kTextAlignment.right)
end

-- ── WLAN vorwaermen (Spec 017 FR-008, ADR-063, research.md R4) ──────────
--
-- SDK: "Playdate will connect to the configured access point automatically
-- as needed and turn off the wifi radio after a 30 second idle timeout. This
-- function allows a game to start connecting to the access point sooner,
-- since that can take upwards of 10 seconds". Nicht blockierend (Callback).
-- prewarmWifi() merkt den Wunsch nur vor (entered() kann aus einem Eingabe-
-- Handler kommen); ausgefuehrt wird im naechsten tick() aus playdate.update.

function SyncService:prewarmWifi()
    if not SyncService:isLinked() then
        return false
    end
    local now = playdate.getCurrentTimeMilliseconds()
    if wifi.requestedMs and now - wifi.requestedMs < SyncService.WIFI_PREWARM_MIN_INTERVAL_MS then
        return false
    end
    wifi.requestedMs = now
    wifi.wanted = true
    return true
end

runWifiPrewarm = function()
    if not wifi.wanted then
        return
    end
    wifi.wanted = false
    local net = playdate.network
    if not net or type(net.setEnabled) ~= "function" then
        logSync("wifi: setEnabled not available, no prewarm")
        return
    end
    local startMs = playdate.getCurrentTimeMilliseconds()
    wifi.startedMs, wifi.doneMs, wifi.error = startMs, nil, nil
    local ok, err = pcall(net.setEnabled, true, function(connectErr)
        -- nur reagieren, wenn kein neueres Vorwaermen gestartet wurde
        if wifi.startedMs ~= startMs then return end
        wifi.doneMs = playdate.getCurrentTimeMilliseconds()
        wifi.error = connectErr
        if connectErr then
            logSync("wifi: prewarm failed after %dms: %s", wifi.doneMs - startMs, tostring(connectErr))
        else
            logSync("wifi: ready after %dms", wifi.doneMs - startMs)
        end
    end)
    if not ok then
        wifi.error = tostring(err)
        logSync("wifi: setEnabled failed: %s", tostring(err))
    else
        logSync("wifi: prewarm started")
    end
end

-- Nur fuer Tests: letzte Messung bzw. Vorwaerm-Zustand
function SyncService:getLastTiming()
    return lastTiming
end

function SyncService:resetWifiPrewarm()
    wifi = { wanted = false, requestedMs = nil, startedMs = nil, doneMs = nil, error = nil }
end

-- ── Job-Runner (Spec 014: Hintergrund + Queue) ────────────────────────────

-- Spec 017 contracts/sync-timing.md ST-02: WLAN-Anteil fuer die Messzeile
wifiText = function()
    if wifi.startedMs == nil then
        return "off"
    elseif wifi.error then
        return "error"
    elseif wifi.doneMs == nil then
        return "pending"
    end
    return tostring(wifi.doneMs - wifi.startedMs) .. "ms"
end

-- Spec 017: genau eine SYNC-TIMING-Zeile je Job (auch bei Absturz)
finishTiming = function(ok)
    if timing == nil then
        return
    end
    local t = timing
    timing = nil
    t.totalMs = playdate.getCurrentTimeMilliseconds() - t.startMs
    t.wifi = wifiText()
    t.ok = ok == true
    lastTiming = t
    local line = string.format(
        "SYNC-TIMING %s: total=%dms requests=%d connects=%d login=%s relogin=%d wifi=%s ok=%s",
        t.name, t.totalMs, t.requests, t.connects, t.login, t.relogin, t.wifi, tostring(t.ok))
    print(line)
    pushDebugLine(line)
end

-- Spec 018: lokale Uhrzeit HH:MM:SS (SDK playdate.getTime), sonst Platzhalter
local function clockText()
    local ok, t = pcall(function() return playdate.getTime() end)
    if ok and type(t) == "table" and t.hour then
        return string.format("%02d:%02d:%02d", t.hour, t.minute or 0, t.second or 0)
    end
    return "--:--:--"
end

-- Spec 018: Ergebnis des letzten Vorgangs fuer die Debug-Ansicht. detail
-- stammt aus Fehlertexten des SDK bzw. eigenen Texten (nie Token/PIN/UID).
noteJobResult = function(kind, result)
    debugInfo.lastKind = kind or "dev"
    debugInfo.lastClock = clockText()
    debugInfo.lastOk = type(result) == "table" and result.ok == true
    if debugInfo.lastOk then
        debugInfo.lastReason, debugInfo.lastDetail = nil, nil
    else
        debugInfo.lastReason = type(result) == "table" and tostring(result.reason) or "unknown"
        local detail = type(result) == "table" and result.detail or nil
        if result and result.status then
            detail = "HTTP " .. tostring(result.status)
        end
        debugInfo.lastDetail = type(detail) == "string" and detail:sub(1, 60) or nil
    end
end

-- Spec 017: Verbindung nur offen halten, solange direkt ein weiterer Job folgt
local function closeConnectionIfIdle()
    if operation == nil and #jobQueue == 0 then
        closeJobConnection()
    end
end

local function startJob(job)
    local op = RoomOperation.new(silentOverlay)
    operation = op
    jobLabel, jobKey = job.label, job.key
    timing = {
        name = job.kind or "dev",
        startMs = playdate.getCurrentTimeMilliseconds(),
        requests = 0, connects = 0, login = "none", relogin = 0,
    }
    op:start(job.label, job.phase, job.factory, function(result)
        operation = nil
        jobLabel, jobKey = nil, nil
        finishTiming(type(result) == "table" and result.ok == true)
        noteJobResult(job.kind, result)
        job.onDone(result)
        closeConnectionIfIdle()
    end)
end

startNextJob = function()
    if operation == nil and #jobQueue > 0 then
        startJob(table.remove(jobQueue, 1))
    end
end

-- true, wenn ein Job mit dieser Kennung laeuft oder wartet
local function hasJob(key)
    if key == nil then return false end
    if jobKey == key then return true end
    for _, job in ipairs(jobQueue) do
        if job.key == key then return true end
    end
    return false
end

-- Gemeinsames Gerüst für alle Vorgänge (Upload, Liste, Download, Dev-
-- Trigger). Laeuft sofort, wenn nichts laeuft; sonst hinten in die Queue.
-- label = Text der Statuszeile, key = Duplikat-Kennung (optional).
-- Spec 017: kind = Vorgangsname der Messzeile (upload|list|refresh|download).
local function runOperation(label, phaseText, coroutineFn, onDone, key, kind)
    local job = { label = label, phase = phaseText, factory = coroutineFn, onDone = onDone, key = key, kind = kind }
    if operation == nil then
        startJob(job)
    else
        jobQueue[#jobQueue + 1] = job
    end
end

-- Spec 014: nach jedem Sync einen Abgleich anstossen (definiert im
-- Download-Abschnitt, weil er currentCredentials braucht)
local requestRefreshAfterSync

-- Pairing+Login+Upload-Kette (T020): läuft immer als EIN Vorgang, ohne auf
-- eine externe Website-Bestätigung zu warten (siehe Kommentar am
-- Dateianfang). Spec 014: im Hintergrund; der Code-Screen erscheint nur
-- noch, wenn DIESER Upload das Geraet erstmals verknuepft hat und der
-- Auswahlscreen aktiv ist — sonst ein kurzer Hinweis.
local function startUpload(imageId, snapshot, wasLinked)
    local chainStartMs = playdate.getCurrentTimeMilliseconds()
    runOperation("uploading " .. imageId, "Logging in...", function()
        return coroutine.create(function()
            return uploadWithRetry(imageId, snapshot)
        end)
    end, function(result)
        local elapsedMs = playdate.getCurrentTimeMilliseconds() - chainStartMs
        logSync("chain finished in %dms: ok=%s reason=%s", elapsedMs, tostring(result.ok), tostring(result.reason))

        local st = SyncService:getState()

        if result.ok then
            if st.pendingUpload and st.pendingUpload.imageId == imageId then
                st.pendingUpload = nil
                SyncService:saveState(st)
            end
            -- Spec 012 FR-009: Server-Stand == lokaler Stand merken
            if result.hash then
                local entry = SyncService:findLocalEntry(imageId)
                SyncService:recordSync(imageId, result.hash, entry and entry.lastEdited or nil)
            end
            if not wasLinked and SyncService.isSelectionActive() and not SyncService:isModal() then
                resultModalKind = "upload"
                resultModalActive = true
            else
                showStatus("Uploaded: " .. imageId)
            end
            requestRefreshAfterSync()
        elseif result.reason == "locked" then
            showStatus("Too many attempts - wait 5 min", 5000)
        elseif result.reason == "uid_taken" then
            showStatus("Device ID conflict - reinstall app", 5000)
        elseif result.reason == "not_paired" or result.reason == "unauthorized" then
            showStatus("Pairing failed - try again", 4000)
        elseif result.reason == "too_large" then
            showStatus("File too large to upload")
        elseif result.reason == "limit_reached" then
            showStatus("Upload limit reached (12 images)", 5000)
        elseif result.reason == "local_read_error" then
            showStatus("Could not read image data")
        elseif result.reason == "network" or result.reason == "timeout" then
            st.pendingUpload = { imageId = imageId, attemptedAt = playdate.getCurrentTimeMilliseconds() }
            SyncService:saveState(st)
            showStatus(result.reason == "timeout" and "Server timeout - try again later"
                or "Network error - try again later")
        elseif result.reason == "invalid_data" then
            showStatus("Server reply invalid - try again", 4000)
        else
            showStatus("Upload failed")
        end
    end, "upload:" .. imageId, "upload")
end

-- Haupt-Einstiegspunkt: von SelectionRoom bei erreichter Crank-Schwelle
-- (≥720°) für das aktuell selektierte Bild aufgerufen. Spec 014: laeuft
-- im Hintergrund; ist schon ein Job aktiv, wird der Upload eingereiht.
function SyncService:startSync(imageId)
    if hasJob("upload:" .. tostring(imageId)) then
        logSync("startSync: ignored, upload of %s already queued", tostring(imageId))
        showStatus("Already uploading " .. tostring(imageId))
        return
    end

    local uid = SyncService:getOrCreateUid()
    local st = SyncService:getState()

    if not st.pin then
        st.pin = SyncService:generatePin()
        SyncService:saveState(st)
    end

    logSync("startSync: imageId=%s uid=%s paired=%s", imageId, maskUid(uid), tostring(st.paired == true))

    -- QR hängt nur von der (lokal bereits bekannten) uid ab -> parallel zum
    -- Netzwerk-Roundtrip anstoßen, siehe Kommentar bei getQrImage.
    SyncService:getQrImage(uid)

    -- Spec 014: Dateien JETZT lesen (Auswahlscreen aktiv, kein Editor-Save
    -- kann dazwischenkommen), nicht erst nach dem Login — der Nutzer darf
    -- waehrenddessen weiterarbeiten und dasselbe Bild schon wieder speichern.
    local snapshot = {
        pdi = SyncService:readFileBytes("saves/" .. imageId .. "/sheet"),
        json = SyncService:readFileBytes("saves/" .. imageId .. "/frames.json"),
    }

    startUpload(imageId, snapshot, SyncService:isLinked())
end


-- ══ Spec 012: Download (Kurbel rueckwaerts) ═══════════════════════════════
--
-- Ablauf (contracts/sync-api.md): Login-Kette wie beim Upload -> GET
-- /sync/images -> Klassifikation gegen Index + Sync-Record -> Liste (modal)
-- -> A: GET /sync/sheet/{id} + /sync/frames/{id} -> im Staging-Ordner
-- ablegen und mit dem regulaeren Lader pruefen -> Zielbild schreiben
-- (Kopie bei ungesicherten lokalen Aenderungen) -> Vorschau -> Index ->
-- Sync-Record -> Ergebnis-Screen.


local PICKER_ROWS = 7

-- ── Gesten-Zuordnung (contracts/device-gesture-ui.md G-02) ────────────────

-- Grad (vorzeichenbehaftet) -> { direction, fraction } oder nil unterhalb
-- der Anzeigeschwelle. Positiv = Uhrzeigersinn = Upload.
function SyncService:gestureFromDegrees(degrees)
    degrees = tonumber(degrees) or 0
    if math.abs(degrees) < SyncService.GESTURE_VISIBLE_DEGREES then
        return nil
    end
    local fraction = math.min(1, math.abs(degrees) / SyncService.SYNC_GESTURE_THRESHOLD_DEGREES)
    return {
        direction = degrees > 0 and "upload" or "download",
        fraction = fraction,
    }
end

-- Mittige Box: Fortschrittsring in Drehrichtung, Pfeil, Beschriftung.
-- SDK: gfx.drawArc(x, y, r, startAngle, endAngle) — Winkel in Grad, 0 = 12 Uhr,
-- im Uhrzeigersinn; gfx.fillTriangle / fillRect / drawCircleAtPoint.
function SyncService:drawGesture(gesture)
    if not gesture then return end
    local boxW, boxH = 220, 76
    local boxX, boxY = (400 - boxW) // 2, (240 - boxH) // 2
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRoundRect(boxX, boxY, boxW, boxH, 6)
    gfx.setColor(gfx.kColorBlack)
    gfx.setLineWidth(2)
    gfx.drawRoundRect(boxX, boxY, boxW, boxH, 6)

    local cx, cy, r = boxX + 40, boxY + boxH // 2, 24
    gfx.setLineWidth(1)
    gfx.drawCircleAtPoint(cx, cy, r)
    local sweep = math.floor(360 * gesture.fraction)
    gfx.setLineWidth(4)
    if sweep > 0 then
        if gesture.direction == "upload" then
            gfx.drawArc(cx, cy, r, 0, sweep)
        else
            gfx.drawArc(cx, cy, r, 360 - sweep, 360)
        end
    end
    gfx.setLineWidth(1)

    -- Pfeil: Schaft + Spitze (hoch = Upload, runter = Download)
    if gesture.direction == "upload" then
        gfx.fillRect(cx - 3, cy - 2, 6, 12)
        gfx.fillTriangle(cx, cy - 13, cx - 9, cy - 2, cx + 9, cy - 2)
    else
        gfx.fillRect(cx - 3, cy - 10, 6, 12)
        gfx.fillTriangle(cx, cy + 13, cx - 9, cy + 2, cx + 9, cy + 2)
    end

    local textX = boxX + 78
    local title = gesture.direction == "upload" and "UPLOAD" or "DOWNLOAD"
    gfx.drawText("*" .. title .. "*", textX, boxY + 10)
    gfx.drawText(string.format("%d%%", math.floor(gesture.fraction * 100)), textX, boxY + 30)
    local hint = gesture.direction == "upload" and "crank fwd: send image" or "crank back: get images"
    gfx.drawText(hint, textX, boxY + 50)
end

-- ── Lokaler Bestand + Sync-Record (data-model.md) ────────────────────────

function SyncService:findLocalEntry(id)
    local index = ImageStore.getIndex()
    for _, img in ipairs((index and index.images) or {}) do
        if img.id == id then
            return img
        end
    end
    return nil
end

function SyncService:getSyncRecords()
    local st = SyncService:getState()
    return st.images or {}
end

function SyncService:recordSync(id, hash, lastEdited)
    if not id or not hash then return end
    local st = SyncService:getState()
    st.images = st.images or {}
    st.images[id] = { hash = hash, lastEdited = lastEdited }
    SyncService:saveState(st)
    bumpStateVersion()  -- Spec 014: Kennzeichnung im Auswahlscreen aktualisieren
end

-- Ungesicherte Aenderungen = lokal vorhanden UND (nie synchronisiert ODER seit
-- dem letzten Sync gespeichert). Konservativ: im Zweifel "ja" (-> Kopie).
function SyncService:hasUnsyncedChanges(id)
    local entry = SyncService:findLocalEntry(id)
    if not entry then return false end
    local record = SyncService:getSyncRecords()[id]
    return record == nil or record.lastEdited ~= entry.lastEdited
end

-- Lokale Basis-ID eines Server-Projekts (Alt-Uploads ohne client_image_id:
-- aus dem Namen abgeleitet).
local function remoteBaseId(remote)
    local raw = remote.client_image_id
    if type(raw) ~= "string" or raw == "" then
        raw = remote.name
    end
    return ImageStore.sanitizeName(type(raw) == "string" and raw or "download")
end

-- Zielbild bestimmen (FR-008): ersetzen nur ohne ungesicherte Aenderungen,
-- sonst Kopie mit Auto-Suffix wie ImageStore.copyImage (-copy, -copy-1, ...).
function SyncService:resolveTarget(remote)
    local baseId = remoteBaseId(remote)
    local name = (type(remote.name) == "string" and remote.name ~= "") and remote.name or baseId
    if not SyncService:findLocalEntry(baseId) then
        return { id = baseId, name = name, asCopy = false }
    end
    -- Spec 014: im Editor offenes Bild nie unter dem Nutzer ersetzen
    -- (Download laeuft im Hintergrund weiter, auch waehrend der Arbeit)
    if not SyncService:hasUnsyncedChanges(baseId) and not SyncService.isImageOpen(baseId) then
        return { id = baseId, name = name, asCopy = false }
    end
    local copyName = name .. "-copy"
    local copyId = ImageStore.sanitizeName(copyName)
    local suffix = 1
    while ImageStore.isIdTaken(copyId) do
        copyName = name .. "-copy-" .. suffix
        copyId = ImageStore.sanitizeName(copyName)
        suffix = suffix + 1
    end
    return { id = copyId, name = copyName, asCopy = true }
end

-- Nur Neues/Geaendertes anbieten (FR-006): lokal fehlend -> "new", Hash weicht
-- vom Sync-Record ab -> "updated"; gleicher Hash -> aktuell, nicht gelistet.
function SyncService:classifyRemote(remoteImages)
    local records = SyncService:getSyncRecords()
    local candidates = {}
    for _, remote in ipairs(remoteImages or {}) do
        if type(remote) == "table" and type(remote.id) == "string" and type(remote.hash) == "string" then
            local baseId = remoteBaseId(remote)
            local status = nil
            if not SyncService:findLocalEntry(baseId) then
                status = "new"
            elseif not records[baseId] or records[baseId].hash ~= remote.hash then
                status = "updated"
            end
            if status then
                local target = SyncService:resolveTarget(remote)
                candidates[#candidates + 1] = {
                    remote = remote,
                    baseId = baseId,
                    status = status,
                    asCopy = target.asCopy,
                    label = (type(remote.name) == "string" and remote.name ~= "") and remote.name or baseId,
                }
            end
        end
    end
    return candidates
end

-- ── Netzwerk-Schritte ─────────────────────────────────────────────────────

local function fetchRemoteList(token)
    local status, body, err = httpGetAndWait("/sync/images", token, "Loading list...")
    if err then return { ok = false, reason = netReason(err), detail = err } end
    if status == 401 then return { ok = false, reason = "token_expired" } end
    if status ~= 200 then return { ok = false, reason = "download_failed", status = status } end
    local decoded = safeDecode(body)
    if type(decoded) ~= "table" or type(decoded.images) ~= "table" then
        logSync("list: invalid body (%dB)", #(body or ""))
        return { ok = false, reason = "invalid_data", detail = "list: invalid JSON" }
    end
    return { ok = true, images = decoded.images }
end

local function fetchProjectFiles(token, remoteId)
    local status, sheet, err = httpGetAndWait("/sync/sheet/" .. remoteId, token, "Downloading...")
    if err then return { ok = false, reason = netReason(err), detail = err } end
    if status == 401 then return { ok = false, reason = "token_expired" } end
    if status ~= 200 then return { ok = false, reason = "download_failed" } end
    local fstatus, framesBody, ferr = httpGetAndWait("/sync/frames/" .. remoteId, token, "Downloading...")
    if ferr then return { ok = false, reason = netReason(ferr), detail = ferr } end
    if fstatus == 401 then return { ok = false, reason = "token_expired" } end
    if fstatus ~= 200 then return { ok = false, reason = "download_failed" } end
    -- Plausibilitaet vor jedem Schreibzugriff (FR-007)
    if type(sheet) ~= "string" or sheet:sub(1, 12) ~= "Playdate IMG" then
        return { ok = false, reason = "invalid_data" }
    end
    local frames = safeDecode(framesBody)
    if type(frames) ~= "table" or type(frames.frames) ~= "table" then
        return { ok = false, reason = "invalid_data" }
    end
    return { ok = true, sheet = sheet, frames = frames }
end

-- ── Lokales Ablegen (FR-007, FR-010) ──────────────────────────────────────

-- Rohbytes per playdate.file schreiben (SDK: file.open(path, kFileWrite),
-- file:write(string)). Pfad OHNE .pdi-Endung wie writeImage (Spec 004 R22).
local function writeRawFile(path, bytes)
    local f = playdate.file.open(path, playdate.file.kFileWrite)
    if not f then return false end
    f:write(bytes)
    f:close()
    return true
end

local function writeProjectFiles(id, sheetBytes, framesTable)
    local savePath = "saves/" .. id
    playdate.file.mkdir(savePath)
    if not writeRawFile(savePath .. "/sheet", sheetBytes) then
        return false
    end
    playdate.datastore.write(framesTable, savePath .. "/frames")
    return true
end

-- Treibt die Load-Coroutine des Codecs synchron durch (wie ImageStore.createImage
-- mit der Save-Coroutine). Ergebnis: imageData oder nil.
local function runLoad(id)
    local co = ImageStoreCodec.newLoadOperation(id)
    local ok, result = coroutine.resume(co)
    while ok and coroutine.status(co) == "suspended" do
        ok, result = coroutine.resume(co)
    end
    if not ok or type(result) ~= "table" or type(result.frames) ~= "table" or not result.frames[1] then
        logSync("download: validation failed: %s", tostring(result))
        return nil
    end
    return result
end

-- Legt ein heruntergeladenes Projekt an. Laeuft innerhalb der RoomOperation-
-- Coroutine. Rueckgabe { ok, id, name, asCopy } bzw. { ok = false, reason }.
function SyncService:installDownloadedProject(remote, sheetBytes, framesTable)
    local staging = SyncService.DOWNLOAD_STAGING_ID
    local stagingPath = "saves/" .. staging

    -- 1. Staging schreiben und mit dem regulaeren Lader pruefen — das Zielbild
    --    bleibt bis hierhin unberuehrt (FR-010)
    if not writeProjectFiles(staging, sheetBytes, framesTable) then
        playdate.file.delete(stagingPath, true)
        return { ok = false, reason = "write_failed" }
    end
    coroutine.yield("Checking...")
    local imageData = runLoad(staging)
    playdate.file.delete(stagingPath, true)
    if not imageData then
        return { ok = false, reason = "invalid_data" }
    end

    -- 2. Ziel bestimmen (erst jetzt, damit es den aktuellen Index sieht)
    local target = SyncService:resolveTarget(remote)
    framesTable.name = target.name
    coroutine.yield("Saving...")
    if not writeProjectFiles(target.id, sheetBytes, framesTable) then
        return { ok = false, reason = "write_failed" }
    end

    -- 3. Vorschau erzeugt das Geraet selbst; Index zuletzt (Spec 001 C-06)
    local preview = ImageStoreCodec.createPreviewFromFrame(imageData.frames[1], imageData.imagetable)
    playdate.datastore.writeImage(preview, "saves/" .. target.id .. "/preview")
    local frameCount = (imageData.frameLayers and #imageData.frameLayers) or #imageData.frames
    ImageStoreCodec.updateIndexAfterSave(target.id, target.name, frameCount, preview)

    -- 4. Sync-Record: lokaler Stand == Server-Stand (FR-009)
    local entry = SyncService:findLocalEntry(target.id)
    SyncService:recordSync(target.id, remote.hash, entry and entry.lastEdited or nil)

    logSync("download: installed %s as %s (copy=%s)", tostring(remote.id), target.id, tostring(target.asCopy))
    return { ok = true, id = target.id, name = target.name, asCopy = target.asCopy }
end

-- ── Ketten ────────────────────────────────────────────────────────────────

local function currentCredentials()
    local uid = SyncService:getOrCreateUid()
    local st = SyncService:getState()
    if not st.pin then
        st.pin = SyncService:generatePin()
        SyncService:saveState(st)
    end
    return uid, st.pin
end

-- Spec 018 FR-006: laeuft ein gerade gestartetes Vorwaermen noch, warten
-- (hoechstens WIFI_WAIT_MS), damit der erste Request nicht ins Verbinden faellt
waitForWifiPrewarm = function()
    if wifi.startedMs == nil or wifi.doneMs ~= nil or wifi.error ~= nil then
        return
    end
    local startMs = playdate.getCurrentTimeMilliseconds()
    while wifi.doneMs == nil and wifi.error == nil
        and playdate.getCurrentTimeMilliseconds() - startMs < SyncService.WIFI_WAIT_MS do
        coroutine.yield("Waiting for wifi...")
    end
    logSync("refresh: waited %dms for wifi", playdate.getCurrentTimeMilliseconds() - startMs)
end

local function showDownloadError(reason)
    if reason == "locked" then
        showStatus("Too many attempts - wait 5 min", 5000)
    elseif reason == "uid_taken" then
        showStatus("Device ID conflict - reinstall app", 5000)
    elseif reason == "not_paired" or reason == "unauthorized" then
        showStatus("Pairing failed - try again", 4000)
    elseif reason == "network" then
        showStatus("Network error - try again later")
    elseif reason == "timeout" then
        showStatus("Server timeout - try again later", 4000)
    elseif reason == "invalid_data" then
        showStatus("Download failed: invalid data", 4000)
    else
        showStatus("Download failed")
    end
end

-- Spec 018 FR-008: Hinweis fuer einen gescheiterten automatischen Abgleich
local function showRefreshError(result)
    local reason = result.reason
    if reason == "invalid_data" then
        showStatus("Server list: invalid data", 4000)
    elseif reason == "download_failed" then
        showStatus("Server list: HTTP " .. tostring(result.status or "?"), 4000)
    elseif reason == "timeout" then
        showStatus("Server timeout - list not loaded", 4000)
    else
        showDownloadError(reason)
    end
end

-- Login + GET /sync/images als Coroutine-Rumpf (Kurbel-Download UND
-- Hintergrund-Abgleich teilen ihn)
-- Spec 017: Token aus dem Cache, 401 -> genau ein Re-Login (withSession)
local function loginAndFetchList(uid, pin)
    local usedToken = nil
    local list = withSession(uid, pin, function(token)
        usedToken = token
        return fetchRemoteList(token)
    end)
    if not list.ok then
        return { ok = false, reason = list.reason, detail = list.detail, status = list.status }
    end
    return { ok = true, token = usedToken, images = list.images }
end

local function storeRemoteList(images)
    remoteList = images
    bumpStateVersion()
end

-- Picker nur oeffnen, wenn der Nutzer ihn noch sehen kann (Auswahlscreen
-- aktiv, kein anderes Modal); sonst ein Hinweis (Spec 014 FR-016).
local function offerCandidates(candidates, token)
    if #candidates == 0 then
        showStatus("Everything up to date", 3000)
        return
    end
    if SyncService.isSelectionActive() and not SyncService:isModal() then
        downloadPicker = { items = candidates, selected = 1, top = 1, token = token }
    else
        showStatus(#candidates .. " new on server - crank back", 4000)
    end
end

-- Einstieg: von SelectionRoom bei -720 Grad aufgerufen (Kurbel rueckwaerts).
-- Spec 014: Login + Liste laufen im Hintergrund; die Liste (Picker) oeffnet
-- sich, sobald sie da ist. Laeuft schon ein Job, wird eingereiht.
function SyncService:startDownload()
    if SyncService:isModal() then
        logSync("startDownload: ignored, modal")
        return
    end
    if hasJob("list") then
        -- laufender Abgleich liefert die Liste gleich: dann als Picker zeigen
        pickerWanted = true
        return
    end
    local uid, pin = currentCredentials()
    logSync("startDownload: uid=%s", maskUid(uid))
    runOperation("loading server list", "Logging in...", function()
        return coroutine.create(function()
            return loginAndFetchList(uid, pin)
        end)
    end, function(result)
        pickerWanted = false
        if not result.ok then
            logSync("download: list failed (%s)", tostring(result.reason))
            showDownloadError(result.reason)
            return
        end
        lastRefreshMs = playdate.getCurrentTimeMilliseconds()
        storeRemoteList(result.images)
        offerCandidates(SyncService:classifyRemote(result.images), result.token)
    end, "list", "list")
end

-- ── Hintergrund-Abgleich (Spec 014 FR-013) ────────────────────────────────

-- Laedt die Server-Liste still im Hintergrund (nur verknuepft). force=false
-- beachtet REFRESH_MIN_INTERVAL_MS (Betreten des Auswahlscreens), force=true
-- nicht (nach jedem Sync). Netzwerkfehler bleiben still (offline beim Start
-- ist normal); die zuletzt geladene Liste bleibt dann stehen.
function SyncService:refreshRemote(force)
    if not SyncService.AUTO_REFRESH or not SyncService:isLinked() then
        return false
    end
    if hasJob("list") then
        return false
    end
    local now = playdate.getCurrentTimeMilliseconds()
    if not force and lastRefreshMs and now - lastRefreshMs < SyncService.REFRESH_MIN_INTERVAL_MS then
        return false
    end
    lastRefreshMs = now
    local uid, pin = currentCredentials()
    runOperation("checking server", "Logging in...", function()
        return coroutine.create(function()
            -- Spec 018 FR-006: nicht ins noch verbindende WLAN hinein
            waitForWifiPrewarm()
            return loginAndFetchList(uid, pin)
        end)
    end, function(result)
        if not result.ok then
            logSync("refresh: failed (%s)", tostring(result.reason))
            -- Spec 018 FR-007: naechster Anlass versucht es sofort erneut
            lastRefreshMs = nil
            -- Spec 018 FR-008: offline still (Debug-Ansicht), alles andere sichtbar
            if result.reason ~= "network" then
                showRefreshError(result)
            end
            pickerWanted = false
            return
        end
        storeRemoteList(result.images)
        if pickerWanted then
            pickerWanted = false
            offerCandidates(SyncService:classifyRemote(result.images), result.token)
        end
    end, "list", "refresh")
    return true
end

requestRefreshAfterSync = function()
    SyncService:refreshRemote(true)
end

-- Nur fuer Tests/Reset: Server-Liste und Drossel vergessen
function SyncService:clearRemoteCache()
    remoteList = nil
    lastRefreshMs = nil
    pickerWanted = false
    bumpStateVersion()
end

-- Server-Projekte ohne lokales Gegenstueck (Spec 014 FR-014), in
-- Server-Reihenfolge. Leer, solange nicht verknuepft oder keine Liste da.
function SyncService:getRemoteOnlyProjects()
    local result = {}
    if not remoteList or not SyncService:isLinked() then
        return result
    end
    local seen = {}
    for _, remote in ipairs(remoteList) do
        if type(remote) == "table" and type(remote.id) == "string" and type(remote.hash) == "string" then
            local baseId = remoteBaseId(remote)
            if not seen[baseId] and not SyncService:findLocalEntry(baseId) then
                seen[baseId] = true
                result[#result + 1] = {
                    id = baseId,
                    name = (type(remote.name) == "string" and remote.name ~= "") and remote.name or baseId,
                    remote = remote,
                }
            end
        end
    end
    return result
end

-- Spec 014 FR-015: Kennzeichnung eines lokalen Bildes im Auswahlscreen.
--   nil          nicht verknuepft (keine Kennzeichnung)
--   "synced"     lokal == Server
--   "localOnly"  noch nie hochgeladen (bzw. auf dem Server nicht mehr da)
--   "changed"    seit dem letzten Sync lokal gespeichert
--   "serverNewer" Server-Stand weicht vom letzten Sync ab (Download bietet ihn an)
function SyncService:localSyncStatus(id, lastEdited)
    if not SyncService:isLinked() then
        return nil
    end
    local record = SyncService:getSyncRecords()[id]
    local remote = nil
    if remoteList then
        for _, r in ipairs(remoteList) do
            if type(r) == "table" and type(r.hash) == "string" and remoteBaseId(r) == id then
                remote = r
                break
            end
        end
    end
    if record == nil and remote == nil then
        return "localOnly"
    end
    if remoteList and remote == nil then
        return "localOnly"
    end
    if remote and (record == nil or record.hash ~= remote.hash) then
        return "serverNewer"
    end
    if record and record.lastEdited ~= lastEdited then
        return "changed"
    end
    return "synced"
end

-- Download eines Server-Projekts als Hintergrund-Job (Picker-Auswahl und
-- A auf einem ausgegrauten Server-Eintrag). token darf nil sein (-> Login).
local function startProjectDownload(remote, token, label)
    local key = "download:" .. tostring(remote.id)
    if hasJob(key) then
        showStatus("Already downloading " .. label)
        return
    end
    runOperation("downloading " .. label, "Downloading...", function()
        return coroutine.create(function()
            -- Spec 017: Token vom Picker bzw. aus dem Cache, sonst Login;
            -- 401 -> genau ein (Re-)Login (wie Upload T022)
            local uid, pin = currentCredentials()
            local files = withSession(uid, pin, function(t)
                return fetchProjectFiles(t, remote.id)
            end, token)
            if not files.ok then
                return files
            end
            return SyncService:installDownloadedProject(remote, files.sheet, files.frames)
        end)
    end, function(result)
        if result.ok then
            -- Spec 014: kein Ergebnis-Screen mehr, nur ein Hinweis
            showStatus((result.asCopy and "Downloaded as copy: " or "Downloaded: ") .. result.name, 4000)
            libraryChangedId = result.id
            requestRefreshAfterSync()
        else
            logSync("download: failed (%s)", tostring(result.reason))
            showDownloadError(result.reason)
        end
    end, key, "download")
end

-- A in der Liste: markierten Eintrag laden (FR-007); Liste schliesst sofort
function SyncService:downloadSelected()
    if not downloadPicker then return end
    local candidate = downloadPicker.items[downloadPicker.selected]
    local token = downloadPicker.token
    downloadPicker = nil
    if not candidate then return end
    logSync("download: selected %s (%s)", tostring(candidate.remote.id), candidate.status)
    startProjectDownload(candidate.remote, token, candidate.label)
end

-- Spec 014 FR-014: A auf einem ausgegrauten Server-Eintrag
function SyncService:downloadRemoteProject(project)
    if not project or not project.remote then return end
    logSync("download: remote entry %s", tostring(project.remote.id))
    startProjectDownload(project.remote, nil, project.name or project.id)
end

-- ── Modale Zustaende + Eingabe (G-03/G-04) ────────────────────────────────

function SyncService:isPickerOpen()
    return downloadPicker ~= nil
end

-- Alles, was die Eingabe des SelectionRoom an SyncService bindet. Spec 014:
-- laufende Jobs zaehlen NICHT mehr dazu (Hintergrund).
function SyncService:isModal()
    return downloadPicker ~= nil or resultModalActive or debugView ~= nil
end

-- Einmalig: ID eines frisch geladenen Bildes (SelectionRoom laedt neu + selektiert)
function SyncService:consumeLibraryChange()
    local id = libraryChangedId
    libraryChangedId = nil
    return id
end

-- Tasten waehrend modaler Sync-Zustaende. Rueckgabe true = verbraucht.
function SyncService:handleButton(button)
    if downloadPicker then
        local p = downloadPicker
        if button == "up" then
            p.selected = math.max(1, p.selected - 1)
        elseif button == "down" then
            p.selected = math.min(#p.items, p.selected + 1)
        elseif button == "A" then
            SyncService:downloadSelected()
            return true
        elseif button == "B" then
            downloadPicker = nil
            return true
        end
        if p.selected < p.top then
            p.top = p.selected
        elseif p.selected >= p.top + PICKER_ROWS then
            p.top = p.selected - PICKER_ROWS + 1
        end
        return true
    end
    if debugView then
        if button == "up" then
            SyncService:scrollDebugView(-1)
        elseif button == "down" then
            SyncService:scrollDebugView(1)
        elseif button == "B" then
            debugView = nil
        end
        return true
    end
    if resultModalActive then
        if button == "B" then
            resultModalActive = false
        elseif button == "A" then
            -- Spec 018 FR-010: aus dem Code-Screen in die Debug-Ansicht
            SyncService:openDebugView()
        end
        return true
    end
    return false
end

-- Text rechts in der Liste (ASCII, R14)
function SyncService:candidateTag(candidate)
    if candidate.status == "new" then
        return "NEW"
    end
    return candidate.asCopy and "UPDATED -> copy" or "UPDATED"
end

function SyncService:drawDownloadPicker()
    local p = downloadPicker
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRect(0, 0, 400, 240)
    gfx.setColor(gfx.kColorBlack)
    gfx.drawText("*Download from " .. BACKEND_HOST .. "*", 10, 8)
    gfx.drawLine(0, 30, 400, 30)
    local y = 38
    for i = p.top, math.min(#p.items, p.top + PICKER_ROWS - 1) do
        local item = p.items[i]
        if i == p.selected then
            gfx.fillRect(4, y - 2, 392, 22)
            gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
        end
        gfx.drawText(item.label, 12, y + 1)
        gfx.drawTextAligned(SyncService:candidateTag(item), 388, y + 1, kTextAlignment.right)
        gfx.setImageDrawMode(gfx.kDrawModeCopy)
        y = y + 24
    end
    gfx.drawLine(0, 214, 400, 214)
    gfx.drawText("(A) download   (B) cancel", 10, 220)
    if #p.items > PICKER_ROWS then
        gfx.drawTextAligned(string.format("%d/%d", p.selected, #p.items), 390, 220, kTextAlignment.right)
    end
end


-- ── Dev-Testtrigger (Nutzer-Feedback: Roundtrip modular im Simulator
-- abfeuern können) ─────────────────────────────────────────────────────
--
-- playdate.keyPressed wird laut SDK-Dokumentation NUR im Simulator
-- aufgerufen, nie auf echtem Gerät — kein zusätzliches isSimulator-Gate
-- nötig, dieser ganze Block ist auf dem Gerät automatisch totes Gewicht.
-- Tastenbelegung (nur wirksam, während SelectionRoom aktiv ist, da nur
-- deren update() SyncService:tick() antreibt, genau wie beim Crank-Pfad):
--   1  nur Login (aktuell gecachte uid/pin)
--   2  nur Pair (aktuell gecachte uid/pin)
--   3  voller Roundtrip (Login/Pair/Upload) für das erste gespeicherte Bild
--   4  aktuellen sync/state-Inhalt ins Log ausgeben
--   0  lokalen Pairing-Zustand löschen (simuliert eine frische Installation)
--   5  Netzwerk-Sonde gegen example.com (R19) — unterscheidet "Simulator
--      erreicht GAR KEIN HTTPS" von "nur unser Backend nicht erreichbar"
function SyncService:devTestLogin()
    if SyncService:isBusy() then
        logSync("dev[1]: busy, ignoring")
        return
    end
    local uid = SyncService:getOrCreateUid()
    local st = SyncService:getState()
    if not st.pin then
        st.pin = SyncService:generatePin()
        SyncService:saveState(st)
    end
    logSync("dev[1]: TEST login only (uid=%s)", maskUid(uid))
    runOperation("Sync", "Logging in...", function()
        return coroutine.create(function() return login(uid, st.pin) end)
    end, function(result)
        logSync("dev[1]: result ok=%s reason=%s", tostring(result.ok), tostring(result.reason))
        showStatus(result.ok and "TEST: login OK" or ("TEST: login failed - " .. tostring(result.reason)))
    end)
end

function SyncService:devTestPair()
    if SyncService:isBusy() then
        logSync("dev[2]: busy, ignoring")
        return
    end
    local uid = SyncService:getOrCreateUid()
    local st = SyncService:getState()
    if not st.pin then
        st.pin = SyncService:generatePin()
        SyncService:saveState(st)
    end
    logSync("dev[2]: TEST pair only (uid=%s)", maskUid(uid))
    runOperation("Sync", "Registering...", function()
        return coroutine.create(function() return pair(uid, st.pin) end)
    end, function(result)
        logSync("dev[2]: result ok=%s reason=%s", tostring(result.ok), tostring(result.reason))
        showStatus(result.ok and "TEST: pair OK" or ("TEST: pair failed - " .. tostring(result.reason)))
    end)
end

function SyncService:devTestFullRoundtrip()
    if SyncService:isBusy() then
        logSync("dev[3]: busy, ignoring")
        return
    end
    local images = ImageStore.listImages() or {}
    if #images == 0 then
        logSync("dev[3]: no saved images to test upload with - create one first")
        return
    end
    local entry = images[1]
    logSync("dev[3]: TEST full roundtrip (imageId=%s name=%s)", entry.id, tostring(entry.name))
    SyncService:startSync(entry.id)
end

function SyncService:devDumpState()
    local st = SyncService:getState()
    logSync(
        -- Spec 014 FR-010: die PIN NIE ins Log, nur ob eine gesetzt ist
        -- Spec 017 FR-011: UID nur maskiert
        "dev[4]: state uid=%s pin=%s paired=%s pendingUpload=%s",
        maskUid(st.uid), st.pin and "set" or "nil", tostring(st.paired == true),
        (st.pendingUpload and st.pendingUpload.imageId) or "nil"
    )
end

-- R19: das Backend liefert "NO RESPONSE" nach ~3.4s ohne PDNetErr, obwohl
-- curl/Python vom selben Rechner aus sofort erfolgreich sind — der einzige
-- Unterschied ist der Prozess (Simulator bringt sein eigenes libcurl/OpenSSL
-- mit, siehe research.md R19). Diese Sonde fährt EXAKT denselben Verbindungs-
-- code gegen einen bekannt funktionierenden Drittanbieter-Host statt gegen
-- BACKEND_HOST — schlägt sie GENAUSO fehl, liegt das Problem am Simulator-
-- Prozess/Netzwerkpfad selbst (z. B. eine prozessspezifische Filterung),
-- nicht am Backend. Kommt sie durch, ist es host-spezifisch (z. B. TLS-
-- Zertifikatskette/CA-Bundle, siehe R19).
function SyncService:devTestNetworkProbe()
    if SyncService:isBusy() then
        logSync("dev[5]: busy, ignoring")
        return
    end
    logSync("dev[5]: TEST network probe against example.com (isolates simulator-wide vs. backend-specific failure)")
    runOperation("Sync", "Probing...", function()
        return coroutine.create(function()
            local status, _, err = httpAndWait("example.com", "/", nil, nil, "Probing...", "GET")
            return { status = status, err = err }
        end)
    end, function(result)
        logSync("dev[5]: probe result status=%s err=%s", tostring(result.status), tostring(result.err))
        showStatus(result.status and ("TEST: probe OK (" .. tostring(result.status) .. ")") or ("TEST: probe failed - " .. tostring(result.err)))
    end)
end

function SyncService:devResetPairing()
    if SyncService:isBusy() then
        logSync("dev[0]: busy, ignoring")
        return
    end
    SyncService:saveState({})
    SyncService:clearRemoteCache()
    session = nil   -- Spec 017: Token gehoert zur alten UID
    logSync("dev[0]: local pairing state cleared - next sync generates a fresh uid/pin")
end

function playdate.keyPressed(key)
    if key == "1" then
        SyncService:devTestLogin()
    elseif key == "2" then
        SyncService:devTestPair()
    elseif key == "3" then
        SyncService:devTestFullRoundtrip()
    elseif key == "4" then
        SyncService:devDumpState()
    elseif key == "5" then
        SyncService:devTestNetworkProbe()
    elseif key == "0" then
        SyncService:devResetPairing()
    end
end

return SyncService
