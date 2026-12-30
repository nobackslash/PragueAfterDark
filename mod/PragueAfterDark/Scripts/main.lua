-- PragueAfterDark: shortcuts to places in the offline game (runs on UE4SS).
--   F1 bot arena   F2 add bots   F3 Prague (experimental)   F4 hub   F5 tutorial
-- The game logs in to the local server by itself. When it asks for a place to play,
-- the server leaves the map's name in TRAVEL_FILE and this mod opens it.
-- Game functions are only called on the game thread, once per timer step.

local UEHelpers = require("UEHelpers")

local INTERVAL_MS = 2000
local SPAWN_WAIT = 6     -- seconds in the arena before adding bots
local BOTS = 5
local MAX_PLAYERS = 32  -- the game allows 4 local players by default, and bots count
local TRAVEL_FILE = (os.getenv("TEMP") or ".") .. "\\PragueAfterDark-travel.txt"
local MAPS = {
    -- The hub's own game mode only accepts players who connect over the network; for a
    -- local player it closes the game ("Couldn't spawn player"). The tutorial mode works.
    hub = "/Game/Maps/Elysium/ML_Elysium?game=Tutorial",
    arena = "/Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial",
    prague = "/Game/Generated/WorldStreaming/ML_Prague_Streamed",
}

local lastMap = nil
local since = 0          -- when the current map was first seen
local botsAdded = false
local waiting = false    -- a step is queued; do not pile up more while the game loads

local function log(text) print("[PragueAfterDark] " .. text .. "\n") end

local function valid(object) return object ~= nil and object:IsValid() end

local function currentMap()
    local world = UEHelpers.GetWorld()
    return valid(world) and world:GetFullName():lower() or ""
end

-- Bots are local players too, so the person playing is always the first one.
local function human()
    local game = UEHelpers.GetGameInstance()
    if not valid(game) or #game.LocalPlayers == 0 then return nil end
    local player = game.LocalPlayers[1]
    return valid(player) and valid(player.PlayerController) and player.PlayerController or nil
end

local function openMap(name)
    local world, player = UEHelpers.GetWorld(), human()
    local system = UEHelpers.GetKismetSystemLibrary()
    if not (valid(world) and player and valid(system)) then
        log("not ready to open: " .. name)
        return false
    end
    log("opening: " .. name)
    system:ExecuteConsoleCommand(world, "open " .. MAPS[name], player)
    return true
end

local function addBots()
    local player = human()
    if not (player and valid(player.Pawn)) then
        log("not ready to add bots")
        return false
    end
    local game = UEHelpers.GetGameInstance()
    local before = #game.LocalPlayers
    local viewport = game.LocalPlayers[1].ViewportClient
    if valid(viewport) then
        log("local player limit: " .. tostring(viewport.MaxSplitscreenPlayers) .. " -> " .. MAX_PLAYERS)
        viewport.MaxSplitscreenPlayers = MAX_PLAYERS
    else
        log("no viewport: the player limit was not changed")
    end
    log("bot module: " .. (valid(FindFirstOf("TigerPlayerBotsSubsystem")) and "found" or "missing"))
    log("adding " .. BOTS .. " bots")
    player:Server_SpawnBots(BOTS)
    log("local players: " .. before .. " -> " .. #game.LocalPlayers)
    return true
end

local function startTutorial()
    local game = UEHelpers.GetGameInstance()
    if not valid(game) then return log("not ready to start the tutorial") end
    log("starting the tutorial")
    game:LaunchTutorialNative()
end

-- The request stays in the file until the map can be opened.
local function travel()
    local file = io.open(TRAVEL_FILE, "r")
    if not file then return end
    local name = file:read("l")
    file:close()
    if not MAPS[name] or openMap(name) then os.remove(TRAVEL_FILE) end
end

local function step()
    local map = currentMap()
    if map ~= lastMap then
        lastMap, since, botsAdded = map, os.time(), false
        log("map: " .. map)
    end
    if not botsAdded and os.time() - since >= SPAWN_WAIT and map:find("gym_botarena", 1, true) then
        botsAdded = addBots()
    end
    travel()
end

local function guarded(callback, ...)
    local ok, err = pcall(callback, ...)
    if not ok then log("error: " .. tostring(err)) end
end

LoopAsync(INTERVAL_MS, function()
    if not waiting then
        waiting = true
        ExecuteInGameThread(function()
            guarded(step)
            waiting = false
        end)
    end
    return false  -- keep running
end)

local function bind(key, callback, ...)
    local args = { ... }
    RegisterKeyBind(key, function()
        ExecuteInGameThread(function() guarded(callback, table.unpack(args)) end)
    end)
end

bind(Key.F1, openMap, "arena")
bind(Key.F2, addBots)
bind(Key.F3, openMap, "prague")
bind(Key.F4, openMap, "hub")
bind(Key.F5, startTutorial)

log("loaded (F1 bot arena, F2 add bots, F3 Prague, F4 hub, F5 tutorial)")
