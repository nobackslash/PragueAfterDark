-- PragueAfterDark: takes the offline game to the hub and the arenas (runs on UE4SS).
--   boot -> tutorial -> hub (Elysium) -> F1 opens the bot arena
-- Game functions are only called on the game thread, once per timer step.

local UEHelpers = require("UEHelpers")

local INTERVAL_MS = 2000
local MIN_WAIT = 15    -- seconds at boot before starting the tutorial
local MAX_WAIT = 60    -- go on even if the movie still looks active
local OPTIONS = "?game=Tutorial"
local MAPS = {
    hub = "/Game/Maps/Elysium/ML_Elysium",
    arena = "/Game/Maps/BenchmarkLevels/Gym_BotArena",
}

local stage = "boot"    -- boot -> tutorial -> free
local seconds = 0
local sawPrague = false
local lastMap = nil

local function log(text) print("[PragueAfterDark] " .. text .. "\n") end

local function valid(object) return object ~= nil and object:IsValid() end

local function currentMap()
    local world = UEHelpers.GetWorld()
    return valid(world) and world:GetFullName():lower() or ""
end

local function openMap(name)
    local world, player = UEHelpers.GetWorld(), UEHelpers.GetPlayerController()
    local system = UEHelpers.GetKismetSystemLibrary()
    if not (valid(world) and valid(player) and valid(system)) then
        log("not ready to open: " .. name)
        return false
    end
    log("opening: " .. name)
    system:ExecuteConsoleCommand(world, "open " .. MAPS[name] .. OPTIONS, player)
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
        lastMap = map
        log("map: " .. map)
    end
    local atBoot = map:find("ml_boot", 1, true) ~= nil

    if stage == "boot" and atBoot then
        seconds = seconds + INTERVAL_MS / 1000
        local movie = valid(FindFirstOf("TBP_UI_MoviePlayer_C"))
        local ready = seconds >= MIN_WAIT and not movie
        if (ready or seconds >= MAX_WAIT) and startTutorial() then
            stage = "tutorial"
        end
    elseif stage == "tutorial" then
        sawPrague = sawPrague or map:find("ml_prague", 1, true) ~= nil
        -- Finishing the tutorial sends the game back to boot.
        if sawPrague and atBoot and openMap("hub") then
            stage = "free"
        end
    end
end

local function guarded(callback, ...)
    local ok, err = pcall(callback, ...)
    if not ok then log("error: " .. tostring(err)) end
end

LoopAsync(INTERVAL_MS, function()
    ExecuteInGameThread(function() guarded(step) end)
    return stage == "free"  -- true stops the timer
end)

RegisterKeyBind(Key.F1, function()
    ExecuteInGameThread(function() guarded(openMap, "arena") end)
end)

log("loaded (F1 = bot arena)")
