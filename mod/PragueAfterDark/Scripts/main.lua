-- PragueAfterDark: takes the offline game to the hub and the arenas (runs on UE4SS).
--   boot -> tutorial -> hub (Elysium) -> F1 opens the bot arena
--   F1 bot arena   F2 add bots   F3 Prague (experimental)   F4 hub
-- Game functions are only called on the game thread, once per timer step.

local UEHelpers = require("UEHelpers")

local INTERVAL_MS = 2000
local MIN_WAIT = 15      -- seconds at boot before starting the tutorial
local MAX_WAIT = 60      -- go on even if the movie still looks active
local LOGIN_WAIT = 45    -- seconds the game gets to log in by itself after the tutorial
local SPAWN_WAIT = 6     -- seconds in the arena before adding bots
local BOTS = 5
local MAPS = {
    hub = "/Game/Maps/Elysium/ML_Elysium?game=Tutorial",
    arena = "/Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial",
    prague = "/Game/Generated/WorldStreaming/ML_Prague_Streamed",
}

local stage = "boot"     -- boot -> tutorial -> free
local sawPrague = false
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
    log("adding " .. BOTS .. " bots")
    player:Server_SpawnBots(BOTS)
    log("local players: " .. before .. " -> " .. #game.LocalPlayers)
    return true
end

local function startTutorial()
    local game = UEHelpers.GetGameInstance()
    if not valid(game) then return false end
    log("starting the tutorial")
    game:LaunchTutorialNative()
    return true
end

local function step()
    local map = currentMap()
    if map ~= lastMap then
        lastMap, since, botsAdded = map, os.time(), false
        log("map: " .. map)
    end
    local seconds = os.time() - since
    local atBoot = map:find("ml_boot", 1, true) ~= nil

    if stage == "boot" and atBoot then
        local movie = valid(FindFirstOf("TBP_UI_MoviePlayer_C"))
        local ready = seconds >= MIN_WAIT and not movie
        if (ready or seconds >= MAX_WAIT) and startTutorial() then
            stage = "tutorial"
        end
    elseif stage == "tutorial" then
        sawPrague = sawPrague or map:find("ml_prague", 1, true) ~= nil
        -- Finishing the tutorial sends the game back to boot, where it logs in by itself.
        if sawPrague and not atBoot and not map:find("ml_prague", 1, true) and map ~= "" then
            log("the game left boot by itself")
            stage = "free"
        elseif sawPrague and atBoot and seconds >= LOGIN_WAIT and openMap("hub") then
            stage = "free"
        end
    end

    if not botsAdded and seconds >= SPAWN_WAIT and map:find("gym_botarena", 1, true) then
        botsAdded = addBots()
    end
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

local function go(name)
    if openMap(name) then stage = "free" end
end

bind(Key.F1, go, "arena")
bind(Key.F2, addBots)
bind(Key.F3, go, "prague")
bind(Key.F4, go, "hub")

log("loaded (F1 bot arena, F2 add bots, F3 Prague, F4 hub)")
