-- PragueAfterDark: shortcuts to places in the offline game (runs on UE4SS).
--   F1 bot arena   F2 add bots   F3 Prague (experimental)   F4 hub   F5 tutorial
-- The game logs in to the local server by itself. When it asks for a place to play,
-- the server leaves the map's name in TRAVEL_FILE and this mod opens it.
-- Game functions are only called on the game thread, once per timer step.

local UEHelpers = require("UEHelpers")

local INTERVAL_MS = 2000
local MOVIE_MS = 250      -- how often to look for the opening movie
local SPAWN_WAIT = 6     -- seconds in the arena before adding bots
local BOTS = 5
local MAX_PLAYERS = 32  -- the game allows 8 local players, and bots count
local GAS_SIZE = 1000000 -- circumference of the safe area, in centimeters
local DISTANCE = 1500    -- from the player to the new bots, in centimeters
local TRAVEL_FILE = (os.getenv("TEMP") or ".") .. "\\PragueAfterDark-travel.txt"
local MAPS = {
    -- The hub's own game mode only accepts players who connect over the network; for a
    -- local player it closes the game ("Couldn't spawn player"). The tutorial mode works.
    hub = "/Game/Maps/Elysium/ML_Elysium?game=Tutorial",
    arena = "/Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial",
    prague = "/Game/Generated/WorldStreaming/ML_Prague_Streamed?game=Tutorial",
}

local lastMap = nil
local since = 0          -- when the current map was first seen
local botsAdded = false
local firstBot = nil     -- position of our first bot among the local players
local placed = 0         -- position of the last bot already put near the player
local awake = {}         -- bots whose behavior was logged
local armed = {}         -- bots that already got their weapon
local ownMap = nil       -- last map this mod opened; the real tutorial is not one
local movieSkipped = false

local function log(text) print("[PragueAfterDark] " .. text .. "\n") end

-- The game does not expose the current size of the gas, which is kept 0x2C bytes after
-- the time of its first wave. A failure here must not stop the rest of the mod.
local registered, problem = pcall(RegisterCustomProperty, {
    Name = "CurrentCircumference",
    Type = PropertyTypes.FloatProperty,
    BelongsToClass = "/Script/Tiger.TigerHolyIncenseWaveComponent",
    OffsetInternal = { Property = "AssaultStartTime", RelativeOffset = 0x2C },
})
if not registered then log("error: " .. tostring(problem)) end

local function valid(object) return object ~= nil and object:IsValid() end

local function guarded(callback, ...)
    local ok, err = pcall(callback, ...)
    if not ok then log("error: " .. tostring(err)) end
end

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

-- Bots would follow the player to the next map, so they leave first.
local function removeBots()
    local game = UEHelpers.GetGameInstance()
    for i = #game.LocalPlayers, 2, -1 do
        local bot = game.LocalPlayers[i].PlayerController
        if valid(bot) then UEHelpers.GetGameplayStatics():RemovePlayer(bot, true) end
    end
end

local function openMap(name)
    local world, player = UEHelpers.GetWorld(), human()
    local system = UEHelpers.GetKismetSystemLibrary()
    if not (valid(world) and player and valid(system)) then
        log("not ready to open: " .. name)
        return false
    end
    log("opening: " .. name)
    removeBots()
    system:ExecuteConsoleCommand(world, "open " .. MAPS[name], player)
    ownMap, movieSkipped = MAPS[name]:lower():match("^[^?]+"), false
    return true
end

local function onOwnMap() return ownMap ~= nil and currentMap():find(ownMap, 1, true) ~= nil end

-- The tutorial mode also shows its list of objectives, which stays empty on these maps.
local function hideObjectives()
    local mode, collapsed = UEHelpers.GetGameModeBase(), 1
    if not (onOwnMap() and valid(mode) and mode:IsA(StaticFindObject("/Script/Tiger.TigerTutorialGameMode"))) then return end
    local list = mode.ObjectiveTracker
    if valid(list) and list:GetVisibility() ~= collapsed then
        list:SetVisibility(collapsed)
        log("empty list of objectives hidden")
    end
end

-- The tutorial takes place inside Prague: its missions wait there for the tutorial mode to
-- announce the start, right after the opening movie. With nobody listening, the city stays free.
local function silenceTutorial()
    local mode = UEHelpers.GetGameModeBase()
    if not (valid(mode) and mode:IsA(StaticFindObject("/Script/Tiger.TigerTutorialGameMode"))) then return end
    mode.OnTutorialStart:Clear()
    log("tutorial missions silenced")
end

-- The tutorial mode plays its opening movie on every map. This ends it the way the game's
-- own skip key does, so the mode goes on normally. The real tutorial keeps its movie.
local function skipMovie()
    if movieSkipped or not onOwnMap() then return end
    for _, movie in ipairs(FindAllOf("TBP_UI_MoviePlayer_C") or {}) do
        if valid(movie) and movie:IsInViewport() and movie.AnimaticPlayer:IsPlaying() then
            movieSkipped = true
            guarded(silenceTutorial)
            movie:CancelPlayback()
            log("opening movie skipped")
            return
        end
    end
end

-- Bots choose where to walk by asking the red gas which places are safe, and without it
-- they never find a destination. The arena has no gas, so it gets a hidden one with no
-- waves, which makes every place safe. Bots also search only as far as the size of the
-- gas, which is -1 before the first wave, so it gets a size larger than the arena.
local function addGas()
    local world = UEHelpers.GetWorld()
    local state = valid(world) and world.GameState
    if not valid(state) or valid(state.HolyIncense:Get()) then return end
    local origin = { X = 0, Y = 0, Z = 0 }
    local gas = world:SpawnActor(StaticFindObject("/Script/Tiger.TigerHolyIncense"), origin, { Pitch = 0, Yaw = 0, Roll = 0 })
    if not valid(gas) then return log("could not create the red gas") end
    gas:SetActorHiddenInGame(true)
    gas:SetActorEnableCollision(false)
    state.HolyIncense = gas
    gas.WaveComponent.CurrentCircumference = GAS_SIZE
    log("red gas ready: " .. tostring(valid(state.HolyIncense:Get())) .. ", size " .. gas.WaveComponent.CurrentCircumference)
end

-- Gives a bot the game's own starting weapon and ammunition, as the match does when a
-- player is born. Unarmed bots only run away.
local function arm(i, bot)
    local combat, slot, spawned = bot.Pawn.CombatComponent, 0, 2
    local weapon = combat:GetDefaultRangedItem()
    if not valid(weapon) then return log("bot " .. i .. " has no starting weapon") end
    bot.Pawn.InventoryComponent:AddToInventory(weapon, spawned, combat:GetDefaultRangedStartingAmmo(), nil, false)
    bot:EquipWeaponForSlot(slot, true, true)
    log("bot " .. i .. " armed: " .. tostring(bot:HasRangedWeaponCurrentlyEquipped()))
end

-- Server_SpawnBots is locked in the released game (its check always refuses), but the
-- tutorial game mode, which the arena uses, can still create one bot at a time.
local function addBots()
    local player, mode = human(), UEHelpers.GetGameModeBase()
    if not (player and valid(player.Pawn) and valid(mode)) then
        log("not ready to add bots")
        return false
    end
    if not mode:IsA(StaticFindObject("/Script/Tiger.TigerTutorialGameMode")) then
        log("this map's game mode cannot add bots")
        return true
    end
    local players = UEHelpers.GetGameInstance().LocalPlayers
    local viewport = players[1].ViewportClient
    if valid(viewport) then viewport.MaxSplitscreenPlayers = MAX_PLAYERS end
    guarded(addGas)
    local before = #players
    firstBot = firstBot or before + 1
    for _ = 1, BOTS do mode:SpawnTutorialBot() end
    log("local players: " .. before .. " -> " .. #UEHelpers.GetGameInstance().LocalPlayers)
    return true
end

-- Puts each new bot in a circle around the player, once its body exists, and keeps it
-- fighting: the tutorial mode gives bots a behavior that stands still, and the one real
-- matches use is stored in their controller. Asking for the current behavior does nothing.
-- Bots created by the game's own tutorial are left alone.
local function guideBots()
    if not firstBot then return end
    local game, player = UEHelpers.GetGameInstance(), human()
    if not (player and valid(player.Pawn)) then return end
    for i = firstBot, #game.LocalPlayers do
        local bot = game.LocalPlayers[i].PlayerController
        if valid(bot) and valid(bot.Pawn) then
            if i > placed then
                local center, angle = player.Pawn:K2_GetActorLocation(), i * 2 * math.pi / BOTS
                local spot = { X = center.X + DISTANCE * math.cos(angle), Y = center.Y + DISTANCE * math.sin(angle), Z = center.Z + 100 }
                bot.Pawn:K2_TeleportTo(spot, { Pitch = 0, Yaw = 0, Roll = 0 })
                placed = i
            end
            if not armed[i] then
                armed[i] = true  -- even if it fails, so it is not repeated
                guarded(arm, i, bot)
            end
            local mind = bot.LocalAIController
            if valid(mind) and valid(mind.BehaviorTree) then
                local running = mind:RunBehaviorTree(mind.BehaviorTree)
                if not awake[i] then
                    awake[i] = true
                    log("bot " .. i .. " behavior: " .. mind.BehaviorTree:GetFullName() .. " " .. tostring(running))
                end
            end
        end
    end
end

local function startTutorial()
    local game = UEHelpers.GetGameInstance()
    if not valid(game) then return log("not ready to start the tutorial") end
    log("starting the tutorial")
    ownMap = nil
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
        firstBot, placed, awake, armed = nil, 0, {}, {}
        log("map: " .. map)
    end
    if not botsAdded and os.time() - since >= SPAWN_WAIT and map:find("gym_botarena", 1, true) then
        botsAdded = true  -- even if it fails halfway, so bots do not pile up
        botsAdded = addBots()
    end
    travel()
    guarded(hideObjectives)
    guideBots()
end

local function every(interval, callback)
    local waiting = false  -- one call is queued; do not pile up more while the game loads
    LoopAsync(interval, function()
        if not waiting then
            waiting = true
            ExecuteInGameThread(function()
                guarded(callback)
                waiting = false
            end)
        end
        return false  -- keep running
    end)
end

every(INTERVAL_MS, step)
every(MOVIE_MS, skipMovie)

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
