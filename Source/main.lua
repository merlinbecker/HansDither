-- main.lua — Einstiegspunkt der App.
--
-- Playdate-Grundlagen, die man hier sieht:
--  * import ist eine pdc-Compile-Direktive (wie #include, einmalig pro Datei);
--    sie darf NUR auf Dateiebene stehen, nie in Funktionen.
--  * Das SDK ruft playdate.update() ca. 30x/Sekunde auf — unsere einzige
--    "Game Loop". Wir delegieren an den jeweils aktiven Raum.
--  * playdate.inputHandlers ist ein Stack: push/pop tauscht die Button-
--    Callbacks aus, ohne dass Räume sich gegenseitig kennen müssen.

-- CoreLibs sind optionale SDK-Lua-Module; erst nach dem Import existieren
-- z.B. playdate.timer oder playdate.ui.gridview.
import "CoreLibs/graphics"
import "CoreLibs/timer"
import "CoreLibs/ui"
import "CoreLibs/animation"
import "CoreLibs/crank"
import "CoreLibs/object"

-- Räume und Module (Reihenfolge egal, import lädt jede Datei genau einmal;
-- weitere Module wie ImageStore/RoomOperation importieren die Räume selbst)
import "PixelTransparency"
import "LayerModel"
import "UndoHistory"        -- Spec 011: Ringpuffer der letzten 3 riskanten Operationen
import "ShakeDetector"      -- Spec 011: Links-Rechts-Schuettelerkennung auf dem Accelerometer
import "UndoPrompt"         -- Spec 011: modaler Undo-Bestaetigungsdialog
import "TitleRoom"
import "PixelRoom"
import "ZoomRoom"
import "SelectionRoom"
import "EditorRoom"
import "FrameManagementView"
import "TileOrder"          -- Spec 013: Tile-Nummerierung + Umordnen
import "TilemapView"        -- Spec 013: Tilemap-Ansicht
import "ImageStoreCodec"
import "SyncService"        -- Spec 014: Hintergrund-Jobs auch ausserhalb des Auswahlscreens

-- Natives 400×240-Rendering ohne Skalierung
-- (SDK: playdate.display.setScale — 2/4/8 würden das Bild vergrößern)
playdate.display.setScale(1)

-- Der aktuell aktive Raum; jeder Raum implementiert das gleiche Interface:
-- init(...), entered(), update(), inputHandler()
local currentRoom = nil

-- Zentraler Raumwechsel: Input-Handler tauschen und den neuen Raum
-- über entered() initialisieren. Wird per Dependency Injection an alle
-- Räume gereicht — kein Raum importiert einen anderen direkt.
function switchRoom(newRoom)
    currentRoom = newRoom
    playdate.display.setScale(1)
    playdate.inputHandlers.pop()                             -- alten Handler entfernen
    playdate.inputHandlers.push(currentRoom:inputHandler())  -- neuen aktivieren
    currentRoom:entered()
end

-- Raum-Graph verdrahten (siehe arc42 Kap. 5):
-- TitleRoom → SelectionRoom → EditorRoom ⇄ ZoomRoom ⇄ PixelRoom
--                                  ↕ (B + Kurbel rueckwaerts, Spec 010 US4)
--                          FrameManagementView
--                                  ↕ (B + Kurbel rueckwaerts, Spec 013)
--                              TilemapView
TitleRoom:init(switchRoom, SelectionRoom)
SelectionRoom:init(switchRoom, EditorRoom)
EditorRoom:init(switchRoom, ZoomRoom, SelectionRoom, FrameManagementView)
ZoomRoom:init(switchRoom, PixelRoom, EditorRoom)
PixelRoom:init(switchRoom, ZoomRoom, EditorRoom)   -- Spec 011: EditorRoom fuer Rotation-Snapshot + Schuettel-Weiterleitung (T014)
FrameManagementView:init(switchRoom, EditorRoom, TilemapView)
TilemapView:init(switchRoom, FrameManagementView, EditorRoom)

-- Spec 014: Sync-Jobs laufen im Hintergrund weiter, auch im Editor.
-- SyncService kennt die Raeume nicht; main.lua beantwortet seine zwei Fragen.
SyncService.isSelectionActive = function()
    return currentRoom == SelectionRoom
end
SyncService.isImageOpen = function(id)
    if currentRoom == SelectionRoom or currentRoom == TitleRoom then
        return false
    end
    local data = EditorRoom:getImageData()
    return data ~= nil and data.id == id
end

-- Startraum aktivieren (wie switchRoom, nur ohne pop — der Stack ist noch leer)
currentRoom = TitleRoom
currentRoom:entered()
playdate.inputHandlers.push(currentRoom:inputHandler())

-- Die Game Loop des SDK: muss definiert sein, sonst zeigt der Simulator
-- nur einen schwarzen Bildschirm. Räume zeichnen selbst (kein Sprite-System).
function playdate.update()
    -- playdate.graphics.generateQRCode (Spec 004, SyncService) ist Timer-
    -- getrieben (siehe CoreLibs/qrcode.lua) und braucht daher eine laufende
    -- Timer-Pumpe, sonst feuert ihr Callback nie.
    playdate.timer.updateTimers()
    -- Spec 014: SelectionRoom treibt SyncService selbst an (vor ihren
    -- fruehen Returns); in allen anderen Raeumen uebernimmt das main.lua,
    -- damit Upload/Download beim Weiterarbeiten nicht einfrieren.
    if currentRoom ~= SelectionRoom then
        SyncService:tick()
    end
    currentRoom:update()
end

-- SDK-Lifecycle-Hook: wird beim Beenden/Home-Button aufgerufen (Contract E-03,
-- Spec 001 FR-005). Zeit ist knapp, daher läuft die Save-Coroutine hier
-- synchron bis zum Ende durch statt frameweise wie im EditorRoom.
function playdate.gameWillTerminate()
    -- Aktive Zoomstufen committen zuerst ihren Zustand in Richtung EditorRoom
    if currentRoom == PixelRoom then
        PixelRoom:commitForTerminate()
        ZoomRoom:commitForTerminate()
    elseif currentRoom == ZoomRoom then
        ZoomRoom:commitForTerminate()
    end

    -- Spec 013 (FR-014): auch Frame-Verwaltung und Tilemap-Ansicht arbeiten am
    -- geteilten imageData des EditorRoom -> beim Beenden ebenso speichern.
    if currentRoom == EditorRoom or currentRoom == ZoomRoom or currentRoom == PixelRoom
        or currentRoom == FrameManagementView or currentRoom == TilemapView then
        local imageData = EditorRoom:getImageData()
        if imageData then
            local saveCo = ImageStoreCodec.newSaveOperation(imageData)
            local ok, err = true, nil
            while coroutine.status(saveCo) ~= "dead" do
                ok, err = coroutine.resume(saveCo)
                if not ok then break end
            end
            print("Terminate save:", ok and "success" or tostring(err))
        end
    end
end

-- Spec 006 R4/AD-031: SDK-Lifecycle-Hook, wird kurz vor dem Pausieren
-- aufgerufen — genau der laut SDK-Doku vorgesehene Zeitpunkt, um das
-- Menü-Bild zu aktualisieren. Läuft nur beim tatsächlichen Pausieren
-- (nicht pro Frame), kein Performance-Risiko.
function playdate.gameWillPause()
    if currentRoom == EditorRoom or currentRoom == ZoomRoom or currentRoom == PixelRoom
        or currentRoom == FrameManagementView or currentRoom == TilemapView then   -- Spec 013
        playdate.setMenuImage(EditorRoom:buildPauseMenuImage())
    else
        playdate.setMenuImage(nil)
    end
end
