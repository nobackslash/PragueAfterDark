-- PragueAfterDark: shortcuts to places in the offline game (runs on UE4SS).
--   F1 bot arena   F2 add bots   F3 Prague   F4 hub   F5 tutorial   F6 bot difficulty
-- The game logs in to the local server by itself. When it asks for a place to play,
-- the server leaves the map's name and the player's login in TRAVEL_FILE and this mod opens it.
-- Game functions are only called on the game thread, once per timer step.

local UEHelpers = require("UEHelpers")
local looks = require("looks")

local INTERVAL_MS = 2000
local MOVIE_MS = 250      -- how often to look for the opening movie
local SPAWN_WAIT = 6     -- seconds in the arena before adding bots
local COVER_LIMIT = 60   -- seconds after which the loading screen leaves even if something failed
local CITY_WAIT = 8      -- seconds for the streets around the player to load in Prague
local BOTS = 5           -- how many each press of F2 and the arena add
local CITY_PLAYERS = 40  -- in a match in Prague; bots fill the places nobody took
local BATCH = 3          -- bots created per step, so the game does not freeze
local MAX_PLAYERS = 64   -- the game allows 8 local players, and bots count
local WAVE_SIZES = { 0.753, 0.493, 0.285, 0.1, 0.01 }  -- 57, 24, 8, 1 and 0% of the city, as in the original table
local GAS_LIMIT = 30     -- seconds a bot lasts in the red gas, about what it takes to kill who does not heal
local GAS_DOWNED_LIMIT = 10  -- the same for who is down
local REAL_MATCH, TUTORIAL_GAME = 1, 2  -- kinds of match; the game thinks this is the second
local GAS_SIZE = 1000000 -- circumference of the safe area, in centimeters
local CIVILIANS = { CIV = 280, CIV_HIGH = 50 }  -- people in the city, as in real matches (DT_NpcSpawnBudget)
local SOLDIERS = 4       -- in each of the places they guard, also from there
local PEOPLE_BATCH = 15  -- people created per step
local PEOPLE_RANGE = 12000  -- the streets are only loaded about 150 m around the player, in centimeters
local DEFEAT_WAIT = 8    -- seconds the defeat stays on the screen
local FIRE_DELAY = 1     -- longest wait of a bot between seeing somebody and shooting, in seconds
local POWER_SLOTS = { 0, 2 }  -- the clan's power and the archetype's
local MAX_LEVEL = 1000   -- modes that ask for more than this are not ready
local GAS_PACE = 0.6     -- of the original times; bots fall faster than people did
local CHASE_RANGE = 15000  -- how far the blood hunt calls bots from, in centimeters
local CHASE_REACH = 2000   -- from this close they fight on their own
local CHASERS = 3        -- how many come at once
local SOLDIER_MS = 2500  -- between one burst of each soldier and the next
local NOTICE_MS = 200    -- the game shows 00 until the number is written
-- How close somebody must be to start a fist fight and how far to end it, in how many seconds
-- it ends anyway, and how far a fist goes.
local BRAWL_REACH, BRAWL_END, BRAWL_LIMIT, FIST_REACH = 500, 900, 8, 180
-- The numbers of ETigerPowerKitType.
local CLANS = {
    { name = "Brujah", archetypes = { 1, 2 } }, { name = "Toreador", archetypes = { 3, 4 } },
    { name = "Nosferatu", archetypes = { 5, 6 } }, { name = "Ventrue", archetypes = { 7, 8 } },
    { name = "Epsilon", archetypes = { 9 } },
}
local QUEUE_WAIT = 3     -- seconds counted down before entering the match
local HUNT_MS = 500      -- how often to look for downed players to finish
local HUNT_RANGE = 3000  -- how far a bot goes to finish a downed player, in centimeters
local HUNT_REACH = 190   -- from this close it can start, in centimeters
local HUNT_LIMIT = 12    -- seconds to get there before giving up, close to what the game allows
local STUCK_WAIT = 14    -- seconds a bot may stay in one place in the city
local FAR = 4000         -- bots closer to the player than this are never moved, in centimeters
local NEARBY = 12000     -- about as far as the streets are loaded, in centimeters
local CROWD = 14         -- bots this many or more near the player bring no others
local DISTANCE = 1500    -- from the player to the new bots, in centimeters
local TRAVEL_FILE = (os.getenv("TEMP") or ".") .. "\\PragueAfterDark-travel.txt"
-- Exists once the training video was shown; it stays next to the game's own saved files.
local VIDEO_FILE = (os.getenv("LOCALAPPDATA") or ".") .. "\\Tiger\\Saved\\PragueAfterDark-video-seen.txt"
-- The game goes from 0 (the tutorial's bots) to 1. Each bot draws one of the numbers of the level.
local DIFFICULTIES = {
    { name = "mixed", 0.3, 0.3, 0.6, 0.6, 0.6, 1, 1 },
    { name = "easy", 0.3 },
    { name = "medium", 0.6 },
    { name = "hard", 1 },
}
local TUTORIAL_MODE = "/Game/GameBlueprints/Tutorial/TBP_TutorialGameMode.Default__TBP_TutorialGameMode_C"
local GAME_MODE = "br_solo"  -- the first one the server offers
local RANKED = "br_solo_ranked"
local PICK_MODE = "/Script/Tiger.TigerElysiumPlayerState:Server_SetSelectedGameMode"
-- The original rules of the respawn, from TBP_RespawnFeature.
local LAND_WAIT, LAND_DROP = 3, 500  -- seconds held up before each try, and how far down means no ground
local LIVES, RESPAWN_WAIT, SAFE_TIME, LAST_WAVE = 1, 8, 8, 4
local HUB_MODE = "/Game/GameBlueprints/Elysium/TBP_ElysiumGameMode.Default__TBP_ElysiumGameMode_C"
local PARTS = { "HUDClass", "PlayerControllerClass", "PlayerStateClass", "GameStateClass", "DefaultPawnClass" }
-- Kept by the body of who shoots and played only for them.
local WIN_SCREEN = "/Game/UI/Widgets/PostMatch/TBP_UI_WinScreen.TBP_UI_WinScreen_C"
local HIT_SOUNDS = { "HitEnemyAudioEvent", "HitEnemyHeadAudioEvent", "ExtraHealthHitAudioEvent", "VentrueClanBuffHitAudioEvent", "HalfHealthBreakAudioEvent" }
local COVER_GOODBYE = "/Game/UI/Widgets/Loading/TBP_UI_LoadingScreen_Simple.TBP_UI_LoadingScreen_Simple_C:StartFadeOut"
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
local placed = {}        -- bots already put near the player
local awake = {}         -- bots whose behavior was logged
local still = {}         -- where and since when each bot has stayed in one place
local hunters = {}       -- bots on their way to finish somebody: who, and since when
local spared = {}        -- until when nobody goes after a downed player again
local nearby = 0         -- living bots near the player
local started = nil      -- how many players the match in Prague began with
local ended = false      -- the match already showed its result
local lostAt = nil       -- when the defeat was shown
local places = nil       -- where people of the city are still to be created
local armed = {}         -- bots that already got their weapon
local ownMap = nil       -- last map this mod opened; the real tutorial is not one
local movieSkipped = false
local arrivedAt = nil    -- when the player was taken to a street in Prague
local taken = {}         -- who the red gas finished: dead for the match, whatever the game says
local chosenMode = GAME_MODE  -- in the hub's mode screen
local lives = {}         -- extra lives each player has already spent
local fallen = {}        -- when each player died, until coming back
local kills = 0          -- of the player in this match
local landing = nil      -- where the player is coming back, until the feet touch the ground
local safeUntil = nil   -- the player is back but still out of reach
local readyHeard, giveUp = false, false
-- What the match counts for the player, and its summary. In a table because Lua allows 200 locals.
local recap = {}
local queueTicks = nil    -- how long the count of the match found is running
local modeToTell = false -- the menu does not know yet which mode was chosen
local noticeTexts = {}   -- the text on the screen of each notice of the red gas
local inGas = {}         -- since when each bot is in the red gas
local haven = nil        -- where the red gas closes
local cityGas = false    -- the red gas of the real matches is in this map
local ownGas = false     -- this map already has our red gas
local coverHeld = false  -- the game no longer takes our loading screen away
local covered = nil      -- when our loading screen was asked for, to hide the arrival in Prague
local released = false   -- the player can move in Prague
local difficulty = 1       -- position in DIFFICULTIES
local skills = {}          -- the difficulty each bot drew
local clans = {}           -- the clan each bot drew
local brawlers = {}        -- bots out of bullets that fight with their fists
local queued = 0           -- bots still to be created
local videoPending = false -- the training video was still to be shown
local login = ""           -- map options that tell the game who is playing; the server gives them
local searching = false   -- a match was asked for since the player became ready
local hubDressed = false   -- the body in the hub already wears the saved looks
local hubIncomplete = false -- the hub was opened before its own parts were loaded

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

local function any(list) return list[math.random(#list)] end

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

-- The hub runs on the tutorial mode, which would bring the interface of a match. Giving that
-- mode the hub's own parts brings the hub's menus; every other map gets the original parts.
-- The two modes swap parts, because the game deletes from memory a part that no mode holds.
-- The game only loads the hub's parts together with the hub, so the first visit opens it twice.
local function chooseParts(name)
    local mode, hub = StaticFindObject(TUTORIAL_MODE), StaticFindObject(HUB_MODE)
    if not (valid(mode) and valid(hub)) then
        hubIncomplete = name == "hub"
        return log("interface not loaded yet")
    end
    hubIncomplete = false
    local inHub = mode.HUDClass:GetFullName():find("TBP_ElysiumHUD", 1, true) ~= nil
    if inHub ~= (name == "hub") then
        for _, part in ipairs(PARTS) do mode[part], hub[part] = hub[part], mode[part] end
    end
    log("interface: " .. mode.HUDClass:GetFullName())
end

local function hubState()
    local player = human()
    local state = player and player.PlayerState
    if valid(state) and state:IsA(StaticFindObject("/Script/Tiger.TigerElysiumPlayerState")) then return state end
end

-- When the hub closes, the game announces that the player is no longer ready, and the menu
-- answers by asking for keys that no longer exist, which closes the game. Nobody may listen.
local function leaveHub()
    local state = hubState()
    if not state then return end
    state.OnGroupReadyStateChanged:Clear()
end

-- The game takes its loading screen away as soon as the map opens; while ours is wanted, its
-- goodbye is held at the first frame.
local function holdCover()
    if coverHeld or not valid(StaticFindObject(COVER_GOODBYE)) then return end
    coverHeld = true
    local function hold(context)
        guarded(function()
            local screen = context:get()
            if covered and valid(screen) then screen:PauseAnimation(screen.FadeOutAnimation) end
        end)
    end
    RegisterHook(COVER_GOODBYE, hold, hold)
    log("loading screen can be held")
end

local function showCover()
    local game = UEHelpers.GetGameInstance()
    holdCover()
    if valid(game:GetCurrentLoadingScreen()) then
        covered = covered or os.time()
    elseif os.time() - (covered or 0) >= 2 then  -- it takes a moment to appear
        local mode
        game:GetLoadingScreenAssets().LoadingScreenAssets:ForEach(function(key) mode = mode or key:get() end)
        covered = os.time()
        game:CreateLoadingScreenForGameMode(mode, 0)
        log("loading screen asked for")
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
    recap.left = true
    if name == "prague" then guarded(showCover) end
    removeBots()
    guarded(chooseParts, name)
    guarded(leaveHub)
    system:ExecuteConsoleCommand(world, "open " .. MAPS[name] .. login, player)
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

-- Hub and matches run on the tutorial mode, so the pause menu offers to leave the tutorial.
-- While it is open, this keeps the buttons for the place the player is in.
local function fixPauseMenu()
    if not onOwnMap() then return end
    local menu, visible, collapsed = UEHelpers.GetGameInstance().MatchMenuWB, 0, 1
    if not (menu and valid(menu)) then return end
    local leave = ownMap:find("ml_elysium", 1, true) and collapsed or visible
    if menu.ButtonLeaveTutorial:GetVisibility() ~= collapsed then menu.ButtonLeaveTutorial:SetVisibility(collapsed) end
    if menu.LeaveSessionButton:GetVisibility() ~= leave then menu.LeaveSessionButton:SetVisibility(leave) end
end

-- The first match of an account is preceded by a two-minute video. The game forgets that it was
-- shown when it closes, so a file remembers it. Without the entry, there is no video.
local function trainingVideo(state)
    local seen, pending = io.open(VIDEO_FILE, "r"), valid(state.TrainingVideoGrimoireEntry)
    if seen then
        seen:close()
        if pending then state.TrainingVideoGrimoireEntry = nil end
    elseif pending then
        videoPending = true
    elseif videoPending then  -- the game has just shown it
        videoPending = false
        local file = io.open(VIDEO_FILE, "w")
        if file then
            file:write("seen\n")
            file:close()
            log("training video shown; it will not come back")
        end
    end
end

-- The modes that are not ready ask for a level nobody has. The game knows they are closed but
-- draws them as open; its cards have a padlock for that. Our server's description of these modes
-- starts with "Coming soon.", already in the player's language.
local function lockModes()
    if not hubState() then return end
    for _, card in ipairs(FindAllOf("TBP_UI_GameModeCard_C") or {}) do
        if valid(card) and card.GameMode.PlayerLevelMin > MAX_LEVEL then
            card:SetWarning(true, FText(card.GameMode.Body:ToString():match("^[^.]*")), true, 0)
        end
    end
end

-- In the hub, the button that says the player is ready only tells the server, whose hub mode
-- would start the search. Here the mod starts it; the game then asks our server for a match.
-- The tutorial mode also brings the counter of players and kills, which belongs to matches.
-- The original server answered the choice of a mode, and only then the menu unmarks the other
-- card and the corner of the hub changes. Answering during the click counts as a second one,
-- which looks for a match.
local function tellMode()
    if not modeToTell then return end
    modeToTell = false
    local state = hubState()
    if state then state:Client_OnSelectedGameModeChanged(chosenMode) end
end

local function runHub()
    if not (onOwnMap() and ownMap:find("ml_elysium", 1, true)) then return end
    for _, counter in ipairs(FindAllOf("TBP_UI_GameStateTimer_C") or {}) do
        if valid(counter) and counter:IsInViewport() and counter:GetVisibility() ~= 1 then
            counter:SetVisibility(1)
            log("match counter hidden in the hub")
        end
    end
    local state = hubState()
    if not state then return end
    trainingVideo(state)
    -- The body may appear before the saved looks arrive, and then it keeps the default ones.
    if not hubDressed and state.bHasLoadedAppearance and valid(human().Pawn) then
        hubDressed = true
        state:OnRep_CharacterAppearance()
        log("looks put on the player in the hub")
    end
end

-- The notice of a match found, with the game's own window and numbers.
local function showCount()
    local game = UEHelpers.GetGameInstance()
    game:CreateJoinGameMenu({})
    local window = game.JoinGameMenuWB
    if not valid(window) then return end
    if not window:IsInViewport() then window:AddToViewport(100) end
    local language = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary"):GetCurrentLanguage():ToString()
    window.TitleText = FText(language:sub(1, 2) == "pt" and "PARTIDA ENCONTRADA" or "MATCH FOUND")
    for _, part in ipairs { "RootWidget", "PopupRoot", "Countdown" } do window[part]:SetVisibility(4) end
    window.BackButton:SetVisibility(1)  -- it leaves a search on the internet
    window:TriggerCountdownAnimation(QUEUE_WAIT)
    -- The window takes the keys, and the ready key is what gives up.
    local player = game.LocalPlayers[1].PlayerController
    StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(player)
    player.bShowMouseCursor = false
end

-- The corner of the Elysium hears the ready key again, but does not know there is a match to give up.
local function hearReady()
    local corner = FindFirstOf("TBP_UI_Elysium_InGameQueueIndicator_C")
    if readyHeard or not (corner and valid(corner)) then return end
    RegisterHook(corner:GetClass():GetFullName():match(" (.*)$") .. ":OnReadyInput", function() giveUp = true end)
    readyHeard = true
end

local function closeCount()
    local game = UEHelpers.GetGameInstance()
    if valid(game.JoinGameMenuWB) then game:CloseJoinGameMenu() end
end

-- The match is ready at once: it is announced and counted down, with time to give up.
local function queueUp()
    if not (onOwnMap() and ownMap:find("ml_elysium", 1, true)) then return end
    local state = hubState()
    if not state then return end
    if not state.bIsReadyForMatchmaking then
        if queueTicks and not searching then guarded(closeCount) end
        queueTicks, searching = nil, false
    elseif not queueTicks then
        queueTicks, giveUp = 0, false
        log("match found")
        guarded(showCount)
        guarded(hearReady)
    elseif giveUp and not searching then
        giveUp = false
        log("the player gave up")
        state:SetReadyState(false)
    elseif not searching then
        queueTicks = queueTicks + 1
        local window = UEHelpers.GetGameInstance().JoinGameMenuWB
        -- At the end of the count the window would look for a server that is gone.
        if valid(window) and window.CountdownValueLeft <= 1 then window.CountdownValueLeft = 2 end
        if queueTicks * NOTICE_MS < QUEUE_WAIT * 1000 then return end
        searching = true
        log("looking for a match")
        guarded(closeCount)
        guarded(showCover)
        UEHelpers.GetGameInstance():FindMatch(chosenMode, chosenMode == RANKED and 1 or 0)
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

-- The places where players are born in Prague's matches, closest to a point first.
local function birthplaces(center)
    local places = {}
    for _, start in ipairs(FindAllOf("TBP_PlayerStart_C") or {}) do
        if valid(start) then
            local at = start:K2_GetActorLocation()
            local distance = (at.X - center.X) ^ 2 + (at.Y - center.Y) ^ 2 + (at.Z - center.Z) ^ 2
            places[#places + 1] = { X = at.X, Y = at.Y, Z = at.Z, distance = distance }
        end
    end
    table.sort(places, function(a, b) return a.distance < b.distance end)
    return places
end

-- Bots choose where to walk by asking the red gas which places are safe, and without it
-- they never find a destination. The arena has no gas, so it gets a hidden one with no
-- waves, which makes every place safe. Bots also search only as far as the size of the
-- gas, which is -1 before the first wave, so it gets a size larger than the arena.
local function addGas()
    local world = UEHelpers.GetWorld()
    local state = valid(world) and world.GameState
    if ownGas or not valid(state) then return end
    local old = state.HolyIncense:Get()
    if valid(old) and (cityGas or not onOwnMap()) then return end  -- the real tutorial needs its gas
    local origin = { X = 0, Y = 0, Z = 0 }
    local gas = world:SpawnActor(StaticFindObject("/Script/Tiger.TigerHolyIncense"), origin, { Pitch = 0, Yaw = 0, Roll = 0 })
    if not valid(gas) then return log("could not create the red gas") end
    gas:SetActorHiddenInGame(true)
    gas:SetActorEnableCollision(false)
    state.HolyIncense = gas
    ownGas = true
    if valid(old) then
        old:K2_DestroyActor()
        log("red gas of the map removed")
    end
    gas.WaveComponent.CurrentCircumference = GAS_SIZE
    log("red gas ready: " .. tostring(valid(state.HolyIncense:Get())) .. ", size " .. gas.WaveComponent.CurrentCircumference)
end

-- Prague comes with two gases: the one of the real matches, with the outline of the whole
-- city, and the tutorial's, which leaves only the streets around the sewer free. When the
-- match starts, the game keeps the one made for its kind of match and removes the other.
-- This runs just before that and swaps the two kinds.
local function chooseGas()
    cityGas = false
    if not (ownMap and ownMap:find("prague", 1, true)) then return end
    local gases = {}
    for _, gas in ipairs(FindAllOf("TBP_HolyIncense_C") or {}) do
        if valid(gas) then
            local isCity = gas:GetFullName():find("GL_Gameplay", 1, true) ~= nil
            cityGas = cityGas or isCity
            gases[#gases + 1] = { gas = gas, kind = isCity and TUTORIAL_GAME or REAL_MATCH }
        end
    end
    if not cityGas then return log("the red gas of the city was not found") end
    for _, one in ipairs(gases) do one.gas.ValidForGameType = one.kind end
    log("red gas of the whole city chosen")
end

-- The game prepares the waves only for a known kind of match, which the tutorial is not.
local function startGas()
    if not cityGas then return end
    local world = UEHelpers.GetWorld()
    local gas = world.GameState.HolyIncense:Get()
    if not valid(gas) then return log("no red gas to start") end
    local waves = gas.WaveComponent
    waves.Settings.BalanceMode = 0
    waves.Settings.TimeScale = GAS_PACE
    waves:OnRep_Settings()
    if #waves.Waves == 0 then return log("the red gas has no waves") end
    waves:Multicast_BeginAssaults(StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetTimeSeconds(world))
    log("the red gas starts, with " .. #waves.Waves .. " waves")
end

-- The game reveals and moves each wave by itself, but only the servers of the real matches drew
-- where it ends. So the outline of the city shrinks here towards one of the havens, drawn once
-- per match, down to the share of the city that each original wave left free.
local function drawWaves()
    if not (cityGas and started) then return end
    local gas = UEHelpers.GetWorld().GameState.HolyIncense:Get()
    if not valid(gas) then return end
    local waves = gas.WaveComponent
    local wave = #waves.RevealedWaves > 0 and waves.RevealedWaves[#waves.RevealedWaves]
    if not wave or #wave.Positions > 0 then return end
    if not haven then
        local havens = FindAllOf("TBP_TigerHaven_C") or {}
        if #havens == 0 then return end
        haven = any(havens)
    end
    local center, size, ends = haven:K2_GetActorLocation(), WAVE_SIZES[wave.Index + 1] or 0.01, {}
    for i = 1, #gas.InitialVertices do
        local from = gas.InitialVertices[i]
        ends[i] = { VertexIndex = i - 1, FinalPosition = { X = center.X + (from.X - center.X) * size, Y = center.Y + (from.Y - center.Y) * size } }
    end
    wave.RevealedHaven, wave.Positions, wave.TotalVerts = haven, ends, #ends
    waves:OnRep_RevealedWaves()
    log(("wave %d of the red gas drawn, down to %.0f%% of the city"):format(wave.Index + 1, size * size * 100))
end

-- The birthplaces the red gas will not reach in the wave being shown.
local function safePlaces(center)
    local places, gas = birthplaces(center), cityGas and UEHelpers.GetWorld().GameState.HolyIncense:Get()
    if not (gas and valid(gas)) then return places end
    local safe = {}
    for _, place in ipairs(places) do
        if not gas:IsLocationInsideHolyIncense(place, false) and not gas:IsLocationInsideHolyIncense(place, true) then safe[#safe + 1] = place end
    end
    return safe
end

-- In Prague the player is born locked in the tutorial's sewer, waiting for a mission to
-- release them. This moves them to a random birthplace and releases them once it has loaded.
local function enterCity()
    if released or not movieSkipped or not onOwnMap() or not ownMap:find("prague", 1, true) then return end
    local player, mode = human(), UEHelpers.GetGameModeBase()
    if not (player and valid(player.Pawn) and valid(mode)) then return end
    if not arrivedAt then
        local places = birthplaces(player.Pawn:K2_GetActorLocation())
        if #places == 0 then return end
        local spot = places[math.random(#places)]
        arrivedAt = os.time()
        guarded(addGas)
        local moved = player.Pawn:K2_TeleportTo({ X = spot.X, Y = spot.Y, Z = spot.Z + 50 }, { Pitch = 0, Yaw = 0, Roll = 0 })
        log(("taken to the city: %d %d %d %s"):format(spot.X // 1, spot.Y // 1, spot.Z // 1, tostring(moved)))
    elseif os.time() - arrivedAt >= CITY_WAIT then
        released = true
        mode:UnlockPlayer()
        log("player released in the city")
    end
end

-- The tutorial mode plays its opening movie on every map. This ends it the way the game's
-- own skip key does, so the mode goes on normally. The real tutorial keeps its movie. In the
-- hub it plays once more after the title screen; other videos, such as the menus', stay.
-- The loading screen comes when the match is found and stays over the sewer, the fall and
-- the default clothes until the player can move in Prague.
local function coverArrival()
    local arriving = onOwnMap() and ownMap:find("prague", 1, true) and currentMap() == lastMap
    if arriving and not released and os.time() - since <= COVER_LIMIT then
        showCover()
    elseif covered and (arriving or os.time() - covered > COVER_LIMIT) then
        covered = nil
        local screen = UEHelpers.GetGameInstance():GetCurrentLoadingScreen()
        if valid(screen) then screen:RaiseFadeOutComplete() end
        -- The one asked for in the hub stays in sight, but the game forgets it when the map changes.
        -- Hiding is not enough: a hidden loading screen still takes every key and the mouse.
        for _, left in ipairs(FindAllOf("TBP_UI_LoadingScreen_Simple_C") or {}) do
            if valid(left) then left:RemoveFromParent() end
        end
        -- While the game holds on to one, it refuses to open the pause menu.
        UEHelpers.GetGameInstance():CloseLoadingScreen()
        log("loading screen gone")
    end
end

local function skipMovie()
    guarded(coverArrival)
    if not onOwnMap() then return end
    for _, movie in ipairs(FindAllOf("TBP_UI_MoviePlayer_C") or {}) do
        if valid(movie) and movie:IsInViewport() and movie.AnimaticPlayer:IsPlaying()
            and valid(movie.MovieFile) and movie.MovieFile:GetFullName():find("V_TUTORIAL_INTRO", 1, true) then
            movieSkipped = true
            guarded(silenceTutorial)
            movie:CancelPlayback()
            log("opening movie skipped")
            return
        end
    end
end

-- In a real match everyone is born with the game's starting weapon (a common pistol and 36
-- bullets) unless they already carry a gun. The tutorial mode skips that.
local function giveWeapon(pawn, notify)
    local combat, guns, spawned = pawn.CombatComponent, 0, 2
    local weapon = combat:GetDefaultRangedItem()
    if not valid(weapon) or pawn.InventoryComponent:HasItemInCategory(guns) then return false end
    pawn.InventoryComponent:AddToInventory(weapon, spawned, combat:GetDefaultRangedStartingAmmo(), nil, notify)
    return true
end

local function armPlayer()
    local player = human()
    if player and valid(player.Pawn) then log("starting weapon given to the player: " .. tostring(giveWeapon(player.Pawn, true))) end
end

-- The tutorial locks the powers until its lessons about them. The icons on the screen only
-- notice the change when they are set up again.
local function openPowers(player)
    local powers = player:GetDisciplineComponenet()  -- the game's own spelling
    for _, slot in ipairs(POWER_SLOTS) do powers:UnlockDisciplineSlot(slot) end
end

local function unlockPowers()
    local player = human()
    if not (player and valid(player.Pawn)) then return end
    openPowers(player)
    for _, icons in ipairs(FindAllOf("TBP_UI_Disciplines_C") or {}) do
        if valid(icons) then
            icons:OnInitializeDisciplineUi()
            icons:Tutorial_Toggle_Silence_VFX(false)  -- the haze that covers them until the lesson
        end
    end
    log("powers unlocked")
end

-- The body appears before the character's looks arrive from the server. In a network game,
-- their arrival dresses it; here nothing does, so the game's own function is called.
local function dressPlayer()
    local player = human()
    if not (player and valid(player.Pawn) and valid(player.PlayerState)) then return end
    player.PlayerState:OnRep_CharacterAppearance()
    log("looks put on the player")
end

-- The tutorial mode gives every bot the same looks. Each one gets a clan, a body and pieces that
-- fit both. The numbers stay valid as they are: the game reads their 64 bits without a sign.
local function dressBot(i, bot)
    local state, fitting = bot.PlayerState, {}
    if not valid(state) then return end
    for _, character in ipairs(looks.characters) do
        if not clans[i] or character.clan == clans[i].name then fitting[#fitting + 1] = character end
    end
    local character = any(fitting)
    local appearance = state.CharacterAppearance
    for field, item in pairs(character.base) do appearance[field] = item end
    appearance.BodyType, appearance.SkinColorIndex = character.body, character.skin
    appearance.HeadId, appearance.HairId = any(character.heads), any(character.hair)
    appearance.HairColorId = any(looks.hairColors)
    local own, shared = character.outfits, character.shared
    local pick = math.random(#own + #shared)
    appearance.PersistentAppearance.OutfitId = own[pick] or shared[pick - #own]
    state:OnRep_CharacterAppearance()
    log(string.format("bot %d dressed: %s, archetype %s, outfit %016X", i, character.clan, tostring(state.ArchetypeType), appearance.PersistentAppearance.OutfitId))
end

-- What a player hears when they hit or down somebody, or when they die, sounds for every local
-- player, so that of the bots was heard here too. The game's own silent event takes its place.
local function hushBot(bot)
    local silence = bot.PlayerDownedAudioEvent
    if not (valid(silence) and silence:GetFullName():find("test_silence", 1, true)) then return end
    bot.TargetDownedAudioEvent, bot.DeathNotifierAkAudioEvent = silence, silence
    for _, sound in ipairs(HIT_SOUNDS) do bot.Pawn[sound] = silence end
    bot.Pawn.TakeDamageAkComp:SetOutputBusVolume(0)  -- what a player hears when they are hit
end

-- Bots also draw it: unarmed bots only run away. They run too when their only gun is the starting
-- one, looking for something better, so theirs is no longer marked as such.
local function arm(i, bot)
    local slot, fists = 0, 3
    -- A body only knows how it fights bare-handed after doing so once. Without that, the game
    -- closes when another bot looks at one that is not holding its gun, as when it feeds.
    bot:EquipWeaponForSlot(fists, true, true)
    log("bot " .. i .. " knows its fists: " .. tostring(valid(bot.Pawn.MeleeWeaponComponent.EquippedWeaponType)))
    giveWeapon(bot.Pawn, false)
    bot.Pawn.CombatComponent.DefaultRangedItemAsset = nil
    bot:EquipWeaponForSlot(slot, true, true)
    log("bot " .. i .. " armed: " .. tostring(bot:HasRangedWeaponCurrentlyEquipped()))
end

-- A bot without bullets only runs away, staring at who shoots it. In a real match it would find
-- some on the way; here most ran dry within two minutes. Some also forget to reload.
local function reload(i, bot)
    local pawn = bot.Pawn
    if pawn.bIsDowned or pawn:IsDead() then return end
    local gun, spawned, bag = pawn.RangedWeaponComponent, 2, pawn.InventoryComponent
    if gun:HasAmmo() or gun:IsInReload() then return end  -- HasAmmo is about the magazine only
    if gun:GetInventoryAmmo() > 0 then bot:TryReload() return end
    for slot = 0, 1 do
        local bullets = bag:GetAmmoAssetOfSlot(slot)
        if valid(bullets) then
            bag:AddToInventory(bullets, spawned, pawn.CombatComponent:GetDefaultRangedStartingAmmo(), nil, false)
            log("bot " .. i .. " got bullets")
            return
        end
    end
end

-- The game makes weaker bots wait up to 3 seconds before shooting and care less about who
-- shoots them, which looks like they are frozen. The weakest also never fight back when shot
-- while they heal. Their aim already sets them apart.
local function tuneBots()
    local settings = StaticFindObject("/Script/Tiger.Default__TigerPlayerBotSubsystemSettings")
    if not valid(settings) then return end
    settings.BotCombatTransitionDelayMax = FIRE_DELAY
    settings.AttackedResponsePriorityDifficultyThresholdMin = settings.AttackedResponsePriorityDifficultyThresholdMax
    settings.MidHealFightOrFlightThreshold = 0
end

-- Server_SpawnBots is locked in the released game (its check always refuses), but the
-- tutorial game mode, which the arena uses, can still create one bot at a time.
local function addBots(count)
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
    guarded(tuneBots)
    firstBot = firstBot or #players + 1
    queued = queued + count
    return true
end

local function spawnBots()
    if queued == 0 then return end
    local mode, players = UEHelpers.GetGameModeBase(), UEHelpers.GetGameInstance().LocalPlayers
    for _ = 1, math.min(BATCH, queued) do
        local i = #players + 1
        skills[i] = any(DIFFICULTIES[difficulty])
        mode.BotDifficulty = skills[i]
        clans[i] = any(CLANS)
        mode.TutorialBotArchetype = UEHelpers.GetGameInstance():GetArchetypeData(any(clans[i].archetypes))
        mode:SpawnTutorialBot()
        queued = queued - 1
        if #players < i then
            queued = 0
            log("the game refused another bot")
        end
    end
    if queued == 0 then log("bots in the match: " .. #players - firstBot + 1) end
end

-- In the arena bots stand in a circle around the player; in the city, where that could be
-- inside a wall, they take the closest birthplaces, except the player's own.
local function botSpot(i, center)
    local places = released and birthplaces(center) or {}
    if #places > 1 then
        -- The whole city is used, and the places right beside the player stay empty.
        local step = math.max(1, (#places - 1) // (CITY_PLAYERS - 1))
        local place = places[((i - firstBot + 1) * step - 1) % (#places - 1) + 2]
        return { X = place.X, Y = place.Y, Z = place.Z + 50 }
    end
    local angle = i * 2 * math.pi / BOTS
    return { X = center.X + DISTANCE * math.cos(angle), Y = center.Y + DISTANCE * math.sin(angle), Z = center.Z + 100 }
end

local function apart(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) end
local function reach(a, b) return math.sqrt(apart(a, b) ^ 2 + (a.Z - b.Z) ^ 2) end  -- one may be on a roof

-- A bot can be born where the city has not loaded, or get caught on something. If it stays
-- in one place, out of the player's sight, it tries another of the ten closest birthplaces.
-- Only the streets around the player are loaded, so most bots start far away, waiting. They
-- come a few at a time, to take the places of who fell, and never crowd the player.
local function unstick(i, bot, center)
    if not released or bot.Pawn:IsDead() then return end
    if hunters[i] or bot.Pawn.bIsDowned then still[i] = nil return end  -- these stay put for a reason
    local at, rest = bot.Pawn:K2_GetActorLocation(), still[i]
    if not rest or apart(at, rest) > 100 then
        still[i] = { X = at.X, Y = at.Y, since = os.time() }
    elseif os.time() - rest.since >= STUCK_WAIT and apart(at, center) > FAR then
        local gas = cityGas and UEHelpers.GetWorld().GameState.HolyIncense:Get()
        local doomed = gas and valid(gas) and gas:IsLocationInsideHolyIncense(at, true)
        if nearby >= CROWD and not doomed then return end
        local places = safePlaces(center)
        if #places < 2 then return end
        -- Near the player if there is room, or else just away from the gas.
        local place = places[math.random(2, nearby < CROWD and math.min(#places, 11) or #places)]
        bot.Pawn:K2_TeleportTo({ X = place.X, Y = place.Y, Z = place.Z + 50 }, { Pitch = 0, Yaw = 0, Roll = 0 })
        still[i] = nil
        if apart(place, center) < NEARBY then nearby = nearby + 1 end
        log("bot " .. i .. " was stuck and moved")
    end
end

-- The body of a player who is still alive.
local function bodyOf(i)
    local players = UEHelpers.GetGameInstance().LocalPlayers
    if i > #players then return nil end  -- asking for a place beyond the end creates it, and the game closes
    local player = players[i]
    local pawn = valid(player) and valid(player.PlayerController) and player.PlayerController.Pawn
    return valid(pawn) and not taken[i] and not pawn:IsDead() and pawn or nil
end

-- Outside the original match nothing finishes who is down inside the red gas, where nobody heals
-- either: they would stay there forever, and so would the match. Bots standing in it for too long
-- are taken as well. Whoever is taken counts as dead from then on.
local function gasToll()
    if not (cityGas and started and firstBot) or ended then return end
    local gas = UEHelpers.GetWorld().GameState.HolyIncense:Get()
    if not valid(gas) then return end
    for i = 1, #UEHelpers.GetGameInstance().LocalPlayers do
        local body, bot = bodyOf(i), i >= firstBot
        if not body or not (bot or body.bIsDowned) or not gas:IsLocationInsideHolyIncense(body:K2_GetActorLocation(), false) then
            inGas[i] = nil
        else
            inGas[i] = inGas[i] or os.time()
            if os.time() - inGas[i] >= (body.bIsDowned and GAS_DOWNED_LIMIT or GAS_LIMIT) then
                inGas[i], taken[i] = nil, true
                log("the red gas took player " .. i)
            end
        end
    end
end

-- Puts each new bot near the player, once its body exists, and keeps it
-- fighting: the tutorial mode gives bots a behavior that stands still, and the one real
-- matches use is stored in their controller. Asking for the current behavior does nothing.
-- Bots created by the game's own tutorial are left alone.
local function guideBots()
    if not firstBot then return end
    local game, player = UEHelpers.GetGameInstance(), human()
    if not (player and valid(player.Pawn)) then return end
    local center = player.Pawn:K2_GetActorLocation()
    nearby = 0
    for i = firstBot, #game.LocalPlayers do
        local body = bodyOf(i)
        -- Whoever hangs where the city has not loaded is not here yet.
        if body and apart(body:K2_GetActorLocation(), center) < NEARBY and not body.CharacterMovement:IsFalling() then nearby = nearby + 1 end
    end
    for i = firstBot, #game.LocalPlayers do
        local bot = game.LocalPlayers[i].PlayerController
        if valid(bot) and valid(bot.Pawn) then
            if not placed[i] then
                bot.Pawn:K2_TeleportTo(botSpot(i, center), { Pitch = 0, Yaw = 0, Roll = 0 })
                placed[i] = true
            end
            guarded(unstick, i, bot, center)
            if armed[i] and not brawlers[i] then guarded(reload, i, bot) end
            if not armed[i] then
                armed[i] = true  -- even if it fails, so it is not repeated
                -- Bots play on this same screen: without this, the numbers of the damage they
                -- cause show up here and give them away from afar. The game draws nothing for a
                -- component without an owner, which is what one created in the world itself is.
                -- It must exist and have a world: without either, the game closes.
                guarded(function()
                    local quiet = StaticConstructObject(StaticFindObject("/Script/Tiger.TigerDamageFeedbackComponent"), UEHelpers.GetWorld())
                    if valid(quiet) then bot.DamageFeedbackComponent = quiet end
                end)
                guarded(arm, i, bot)
                guarded(dressBot, i, bot)
                guarded(openPowers, bot)
                guarded(hushBot, bot)
            end
            local mind = bot.LocalAIController
            -- In a match nobody fights before everybody has arrived.
            local waiting = released and not started
            if valid(mind) and valid(mind.BehaviorTree) and not hunters[i] and not brawlers[i] and not waiting then
                skills[i] = skills[i] or any(DIFFICULTIES[difficulty])
                mind.BotDifficulty = skills[i]
                local running = mind:RunBehaviorTree(mind.BehaviorTree)
                if not awake[i] then
                    awake[i] = true
                    log("bot " .. i .. " behavior: " .. mind.BehaviorTree:GetFullName() .. " " .. tostring(running) .. ", difficulty " .. skills[i])
                end
            end
        end
    end
end

-- In matches bots finish who they down by diablerie, but in the tutorial mode the game makes
-- them turn away from anybody downed. So the closest standing bot is taken there by hand, uses
-- the game's own diablerie and then goes back to its behavior in guideBots.
-- Whether a bot has somebody standing in sight. The game's own IsInCombat lasts long after the
-- fight, and with it almost nobody was ever free.
local function fighting(i)
    local mind = UEHelpers.GetGameInstance().LocalPlayers[i].PlayerController.LocalAIController
    if not (valid(mind) and valid(mind.Blackboard)) then return false end
    if not mind.Blackboard:GetValueAsBool(FName("bTargetAtLos")) then return false end
    local target = mind.Blackboard:GetValueAsObject(FName("LureTarget"))
    return valid(target) and target.bIsDowned == false
end

-- On the way a bot looks at nobody, but feels the shots.
local function shot(bot, hunter)
    hunter.health = hunter.health or bot:GetCurrentHealth()
    return bot:GetCurrentHealth() < hunter.health
end

local function bloodHunted(i)
    local state = UEHelpers.GetGameInstance().LocalPlayers[i].PlayerController.PlayerState
    return valid(state) and valid(state.PlayerMasqueradeComponent) and state.PlayerMasqueradeComponent:IsBloodHunted()
end

-- Who breaks the Masquerade is shown to everybody, and in real matches people came.
local function chase(i, hunter)
    local bot, prey = bodyOf(i), bodyOf(hunter.prey)
    local mind = UEHelpers.GetGameInstance().LocalPlayers[i].PlayerController.LocalAIController
    if bot and prey and valid(mind) and not bot.bIsDowned and not prey.bIsDowned and not shot(bot, hunter)
        and bloodHunted(hunter.prey) and reach(bot:K2_GetActorLocation(), prey:K2_GetActorLocation()) > CHASE_REACH then
        mind:MoveToActor(prey, 5, true, true, true, nil, true)
    else
        hunters[i] = nil
        if valid(mind) then mind:StopMovement() end
    end
end

local function hunt(i, hunter)
    if i > #UEHelpers.GetGameInstance().LocalPlayers then hunters[i] = nil return end
    local bot, prey = bodyOf(i), bodyOf(hunter.prey)
    local mind = UEHelpers.GetGameInstance().LocalPlayers[i].PlayerController.LocalAIController
    if not valid(mind) then hunters[i] = nil return end
    local feeding = prey and prey:IsGettingDiablerized()
    -- When somebody else got there first, there is nothing left to wait for.
    local late = feeding and not hunter.bit
    if feeding and not late and not hunter.feeding then
        hunter.feeding = true
        log("bot " .. i .. " feeds on player " .. hunter.prey)
    end
    -- Whoever is shot on the way goes back to fighting.
    if late or not bot or bot.bIsDowned or not prey or not prey.bIsDowned
        or not feeding and (os.time() - hunter.since > HUNT_LIMIT or shot(bot, hunter)) then
        log("bot " .. i .. (prey and " gave up on player " or " finished player ") .. hunter.prey)
        spared[hunter.prey], hunters[i] = os.time() + HUNT_LIMIT, nil
        mind:StopMovement()
    elseif not feeding then
        if reach(bot:K2_GetActorLocation(), prey:K2_GetActorLocation()) > HUNT_REACH then
            mind:MoveToActor(prey, 5, true, true, true, nil, true)
        else
            mind:StopMovement()
            hunter.bit = true
            mind.InteractionControllerComponent:Server_StartDiablerize(prey)
        end
    end
end

-- The game's own bots stand still while the magazine is empty. With somebody close by, these
-- put the gun away and use their fists, and take it back once there is nobody left to hit.
local function fistFight(i, seat, body, mind)
    local fight = brawlers[i]
    local foe = fight and fight.foe or mind.Blackboard:GetValueAsObject(FName("LureTarget"))
    local distance = foe and valid(foe) and foe.bIsDowned == false and not foe:IsDead()
        and reach(body:K2_GetActorLocation(), foe:K2_GetActorLocation()) or math.huge
    if not fight then
        if distance > BRAWL_REACH then return end
        brawlers[i] = { foe = foe, since = os.time() }
        mind.BrainComponent:StopLogic("fists")
        seat:AttackRelease()
        seat:EquipWeaponForSlot(3, true, true)
        mind:K2_SetFocus(foe)
        log("bot " .. i .. " fights with its fists")
    elseif distance > BRAWL_END or os.time() - fight.since > BRAWL_LIMIT then
        brawlers[i] = nil
        seat:AttackRelease()
        seat:EquipWeaponForSlot(0, true, true)
        log("bot " .. i .. " goes back to its gun")
        return
    end
    mind:MoveToActor(foe, 5, true, true, true, nil, true)
    if distance < FIST_REACH then
        seat:AttackRelease()  -- each blow is one press of the button
        seat:StartAttackMouse()
    end
end

local function brawl()
    if not (firstBot and started) or ended then return end
    local players = UEHelpers.GetGameInstance().LocalPlayers
    for i = firstBot, #players do
        local body, seat = armed[i] and awake[i] and not hunters[i] and bodyOf(i), players[i].PlayerController
        local mind = body and seat.LocalAIController
        if not (mind and valid(mind) and valid(mind.Blackboard)) or body.bIsDowned then
            brawlers[i] = nil
        elseif brawlers[i] or not (body.RangedWeaponComponent:HasAmmo() or body.RangedWeaponComponent:IsInReload()) then
            guarded(fistFight, i, seat, body, mind)
        end
    end
end

local function finishDowned()
    if not firstBot then return end
    local players, busy = UEHelpers.GetGameInstance().LocalPlayers, {}
    for i, hunter in pairs(hunters) do
        if hunter.chasing then
            guarded(chase, i, hunter)
        else
            busy[hunter.prey] = true
            guarded(hunt, i, hunter)
        end
    end
    for i = 1, #players do
        local prey = not busy[i] and os.time() >= (spared[i] or 0) and bodyOf(i)
        if prey and prey.bIsDowned and not prey:IsGettingDiablerized() then
            local best, distance = nil, HUNT_RANGE
            for j = firstBot, #players do
                local bot = j ~= i and awake[j] and not hunters[j] and not brawlers[j] and bodyOf(j)
                if bot and not bot.bIsDowned and not fighting(j) then
                    local away = reach(bot:K2_GetActorLocation(), prey:K2_GetActorLocation())
                    if away < distance then best, distance = j, away end
                end
            end
            if best then
                hunters[best] = { prey = i, since = os.time() }
                players[best].PlayerController.LocalAIController.BrainComponent:StopLogic("diablerie")
                log("bot " .. best .. " goes after player " .. i)
            end
        end
    end
end

-- In real matches the blood hunt brought other players; here it calls the closest free bots.
local function answerHunt()
    if not (firstBot and started) or ended then return end
    local players, coming = UEHelpers.GetGameInstance().LocalPlayers, {}
    for _, hunter in pairs(hunters) do
        if hunter.chasing then coming[hunter.prey] = (coming[hunter.prey] or 0) + 1 end
    end
    for i = 1, #players do
        local prey = bodyOf(i)
        if prey and not prey.bIsDowned and (coming[i] or 0) < CHASERS and bloodHunted(i) then
            local best, distance = nil, CHASE_RANGE
            for j = firstBot, #players do
                local bot = j ~= i and awake[j] and not hunters[j] and not brawlers[j] and bodyOf(j)
                if bot and not bot.bIsDowned and not fighting(j) then
                    local away = reach(bot:K2_GetActorLocation(), prey:K2_GetActorLocation())
                    if away > CHASE_REACH and away < distance then best, distance = j, away end
                end
            end
            if best then
                hunters[best] = { prey = i, since = os.time(), chasing = true }
                players[best].PlayerController.LocalAIController.BrainComponent:StopLogic("blood hunt")
                log("the blood hunt calls bot " .. best .. " to player " .. i)
            end
        end
    end
end

-- The map already holds the points where civilians and soldiers are born, but the tutorial mode
-- has none of them in its budget. Each point can still be asked to create its own, once the
-- player is close: where the streets are not loaded, nobody is born.
local function choosePlaces()
    local groups, chosen = {}, {}
    for _, class in ipairs({ "TigerNpcCapSpawner", "TBP_AISpawner_C" }) do
        for _, point in ipairs(FindAllOf(class) or {}) do
            local group = valid(point) and point.SpawningGroup:ToString() or "Temp"
            if CIVILIANS[group] or group:find("^entity_") then
                groups[group] = groups[group] or {}
                -- the points of civilians have no position; what they lean or sit on does
                local owner = CIVILIANS[group] and point.OwningSpawningCap or point
                if valid(owner) then table.insert(groups[group], { point = point, at = owner:K2_GetActorLocation() }) end
            end
        end
    end
    for group, points in pairs(groups) do
        for _ = 1, math.min(CIVILIANS[group] or SOLDIERS, #points) do
            chosen[#chosen + 1] = table.remove(points, math.random(#points))
        end
    end
    log("people to create in the city: " .. #chosen)
    return chosen
end

local function populate()
    if not released or queued > 0 or not botsAdded then return end
    places = places or choosePlaces()
    local player, created = human(), 0
    if not (player and valid(player.Pawn)) then return end
    local at = player.Pawn:K2_GetActorLocation()
    for i = #places, 1, -1 do
        if created < PEOPLE_BATCH and apart(at, places[i].at) < PEOPLE_RANGE then
            local place = table.remove(places, i)
            if valid(place.point) then place.point:ManuallySpawnNPCs(1, 1) end
            created = created + 1
        end
    end
    if created > 0 then log("people created nearby: " .. created .. ", still to come: " .. #places) end
end

-- In the tutorial soldiers only take aim. They still know whom they are after and the game still
-- refuses shots to the side, so here they only get the order to fire.
local function soldiersFire()
    if not started or ended then return end
    for _, soldier in ipairs(FindAllOf("TBP_NPC_C") or {}) do
        if valid(soldier) and valid(soldier.EntityCombatComponent) and not soldier:IsDead() then
            local target, mind = soldier.CurrentTarget:Get(), soldier:GetController()
            if valid(target) and valid(mind) and not target.bIsDowned and not target:IsDead()
                and mind:LineOfSightTo(target, { X = 0, Y = 0, Z = 0 }, false) then
                soldier:StartFireWeapon(target)
            end
        end
    end
end

-- The clock and the notices of the red gas ask the state of a real match for the time, which does
-- not exist here. The clock takes the gas itself; the notice needs its number written.
local function showGasTime()
    if not (cityGas and started) or ended then return end
    local gas = UEHelpers.GetWorld().GameState.HolyIncense:Get()
    if not valid(gas) then return end
    for _, counter in ipairs(FindAllOf("TBP_UI_GameStateTimer_C") or {}) do
        if valid(counter) and counter:IsInViewport() and not valid(counter.HolyIncense) then
            counter.HolyIncense = gas
            log("the clock of the red gas is on")
        end
    end
    for _, notice in ipairs(FindAllOf("TBP_UI_GasPrompt_C") or {}) do
        if valid(notice) and notice:IsVisible() and valid(notice.Sub_Text) then
            -- The notice writes its 00 again in every frame. It is given a text nobody sees to
            -- write on, and the one on the screen stays with the mod.
            local id = notice:GetAddress()
            local shown = noticeTexts[id]
            if not (shown and valid(shown.text)) then
                shown = { text = notice.Sub_Text, words = notice.Sub_Text:GetText():ToString() }
                noticeTexts[id] = shown
                notice.Sub_Text = StaticConstructObject(StaticFindObject("/Script/UMG.TextBlock"), notice)
            end
            local left = math.floor(math.max(0, gas:GetTimeSecondsUntilCurrentWaveBegins()))  -- as the clock does
            shown.text:SetText(FText((shown.words:gsub("%d+", ("%02d"):format(left), 1))))
        end
    end
end

-- The Blood Hunt gives everybody one more life, until the fourth wave of the red gas moves. The
-- ranked mode does not.
local function respawnsOpen()
    if chosenMode == RANKED then return false end
    local gas = cityGas and UEHelpers.GetWorld().GameState.HolyIncense:Get()
    if not (gas and valid(gas)) then return true end
    local shown = #gas.WaveComponent.RevealedWaves
    return shown < LAST_WAVE or shown == LAST_WAVE and gas:GetTimeSecondsUntilCurrentWaveBegins() > 0
end

local function comeBack(i, body)
    local free = safePlaces(body:K2_GetActorLocation())
    if #free < 2 then return end
    local place = free[math.random(2, #free)]
    if i == 1 then place = free[math.random(2, math.min(#free, 12))] end  -- away from who won, but not across the city
    body:Multicast_RespawnPlayerWithTransform({ X = place.X, Y = place.Y, Z = place.Z + 50 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    lives[i], fallen[i], still[i], inGas[i], taken[i] = (lives[i] or 0) + 1, nil, nil, nil, nil
    log("player " .. i .. " is back")
    if i == 1 then
        safeUntil = os.time() + SAFE_TIME
        landing = { at = { X = place.X, Y = place.Y, Z = place.Z + 50 }, since = os.time() }
        body.bCanBeDamaged = false  -- the game's own ghost mode does not turn on here
        guarded(armPlayer)
        guarded(unlockPowers)
    else
        guarded(giveWeapon, body, false)
        armed[i] = nil
    end
end

-- The streets of the new place take some seconds to load, and the body falls through them. So it
-- is held up there, then let go, and brought back for another try if there was no ground yet.
local function land()
    local body = landing and bodyOf(1)
    if not body then return end
    local walk, at, falling = body.CharacterMovement, body:K2_GetActorLocation(), 3
    if landing.free and not walk:IsFalling() and at.Z > landing.at.Z - LAND_DROP then
        landing = nil
        safeUntil = math.max(safeUntil or 0, os.time() + SAFE_TIME // 2)
        log("the player is on the street again")
    elseif not landing.free or at.Z <= landing.at.Z - LAND_DROP then
        if landing.free then landing.free, landing.since = false, os.time() end
        landing.free = os.time() - landing.since >= LAND_WAIT
        body:K2_TeleportTo(landing.at, { Pitch = 0, Yaw = 0, Roll = 0 })
        if landing.free then walk:SetMovementMode(falling, 0) else walk:DisableMovement() end
    end
end

-- The tutorial mode names everybody "Tutorial".
local function putName()
    local player = human()
    local state = player and player.PlayerState
    if not (state and valid(state)) or state:GetPlayerName():ToString() ~= "Tutorial" then return end
    local file = io.open((os.getenv("TEMP") or ".") .. "\\PragueAfterDark-name.txt", "r")
    local name = file and file:read("l")
    if file then file:close() end
    if not name or name == "" then return end
    state.PlayerNamePrivate = name
    state:OnRep_PlayerName()
    log("the player has a name again")
end

do
    -- The local server keeps the match left in the first file and answers in the second.
    local MATCH_FILE = (os.getenv("TEMP") or ".") .. "\\PragueAfterDark-match.txt"
    local SUMMARY_FILE = (os.getenv("TEMP") or ".") .. "\\PragueAfterDark-summary.txt"
    -- The cards of the summary, in the original order, with their ETigerSeasonMatchStatType.
    local CARDS = { { "kills", 2 }, { "assists", 3 }, { "place", 0 }, { "diableries", 4 }, { "damage", 5 } }
    local FILL_WAIT = 3      -- seconds the summary takes to open
    local TAB_TIME = 12      -- seconds before the summary goes on to the next tab by itself
    local assists, diableries, damage, drained, hurt = 0, 0, 0, {}, {}
    local summary = nil      -- what is left to do with the summary of the last match

    function recap.reset()
        assists, diableries, damage, drained, hurt = 0, 0, 0, {}, {}
        summary = summary and { id = summary.id }  -- the summary opens in a map of its own
    end

    -- Offline the game writes each hit in the recap of both sides, so the hits are added up here.
    function recap.hit(victim, amount, from)
        if not started or ended or not valid(from) then return end
        local player = human()
        local own = player and player.Pawn
        if not (own and valid(own)) or from:GetAddress() ~= own:GetAddress() or victim:GetAddress() == own:GetAddress() then return end
        damage = damage + amount
        local id = victim.PlayerState.PlayerId
        hurt[id] = (hurt[id] or 0) + amount
    end

    -- Who falls in the middle of a diablerie is only credited to who killed.
    function recap.watch()
        if not started or ended then return end
        local players = UEHelpers.GetGameInstance().LocalPlayers
        for i = 2, #players do
            local seat = players[i].PlayerController
            local body = valid(seat) and seat.Pawn
            if body and valid(body) and not fallen[i] then drained[i] = body.bIsDowned and body:IsGettingDiablerized() end
        end
    end

    function recap.credit(i, seat)
        local killer, player = seat.PlayerState.Killer, human()
        local own, victim = player.Pawn, seat.PlayerState.PlayerId
        if valid(killer) and valid(own) and killer:GetAddress() == own:GetAddress() then
            kills = kills + 1
            if drained[i] then diableries = diableries + 1 end
        elseif hurt[victim] then
            assists = assists + 1
        end
        hurt[victim], drained[i] = nil, nil  -- who comes back starts over
    end

    function recap.report(place)
        local player = human()
        local matchId = ("m%d-%d"):format(os.time(), math.random(1000000))
        summary = { id = matchId }
        recap.left = false
        os.remove(SUMMARY_FILE)
        local file = assert(io.open(MATCH_FILE .. ".tmp", "w"))
        for name, value in pairs({ id = matchId, seconds = os.time() - recap.beganAt, kills = kills, assists = assists, diableries = diableries,
            damage = damage, place = place, players = started, archetype = player.PlayerState.ArchetypeType }) do
            file:write(name, "=", type(value) == "number" and ("%d"):format(value // 1) or value, "\n")
        end
        file:close()
        os.remove(MATCH_FILE)
        assert(os.rename(MATCH_FILE .. ".tmp", MATCH_FILE))
        log(("the match counted %d kills, %d assists and %d diableries"):format(kills, assists, diableries))
    end

    local function readSummary()
        local file = io.open(SUMMARY_FILE, "r")
        if not file then return end
        local answer = {}
        for line in file:lines() do
            local name, value = line:match("^([%w_]+)=(.*)$")
            if name then answer[name] = value end
        end
        file:close()
        return answer.id == summary.id and answer or nil
    end

    -- The numbers go into the screen's own structure: one made here would arrive empty.
    local function fillSummary(screen, answer)
        local levels, game = {}, UEHelpers.GetGameInstance()
        for total in answer.levels:gmatch("%d+") do levels[#levels + 1] = tonumber(total) end
        for _, table in ipairs { game:GetPlayerExpRequirements(), game:GetArchetypeExpRequirements() } do
            table.ExpLevelRequirements.ExpRequirements = levels
        end
        local stats = screen.Tiger_Match_Stats
        local own, cards = stats.OwnPlayerStats, {}
        own.PlayerExpBeforeSession, own.PlayerExperienceAccumulated = tonumber(answer.before), tonumber(answer.gained)
        own.ArchetypeExpBeforeSession, own.ArchetypeExperienceAccumulated = tonumber(answer.archetype_before), tonumber(answer.gained)
        own.ArchetypeType = human().PlayerState.ArchetypeType
        for i, card in ipairs(CARDS) do
            local value, average, record = answer[card[1]]:match("^(%d+),([%d.]+),(%d)$")
            cards[i] = { MatchStatType = card[2], MatchStatValue = tonumber(value), SeasonAverage = tonumber(average), bIsNewSeasonBest = record == "1" }
            if card[1] == "place" then
                local place = stats.PlayerMatchStats.Placement
                place.MatchStatType, place.MatchStatValue, place.SeasonAverage, place.bIsNewSeasonBest = card[2], tonumber(value), tonumber(average), record == "1"
            end
        end
        stats.PlayerMatchStats.Stats = cards
        stats.InitialGroupCount = started or CITY_PLAYERS
        screen:StatsReceived(stats)
    end

    -- One press of a key arrives more than once. At the last tab the second one already means leaving.
    local function keepLastTab(screen)
        if summary and screen.CurrentScreenIndex ~= summary.tab then screen.bHasMoreScreensToShow = true end
    end

    -- The match is ready at once here too, with the count this screen has for it. A press in the
    -- meantime gives up.
    local function playAgain(screen)
        if not screen.bHasSkippedElysium then summary.queued, summary.found = nil, nil return end
        summary.queued = summary.queued or os.time()
        local waited = os.time() - summary.queued
        if waited >= QUEUE_WAIT and not summary.found then
            summary.found = true
            log("match found from the summary")
            screen:FoundSession()
        elseif waited >= 2 * QUEUE_WAIT + 1 and not recap.left then
            openMap("prague")
        end
    end

    -- The summary waits for numbers that came from the official servers, and then for somebody to turn its tabs.
    function recap.run()
        if not summary then return end
        local screen
        for _, one in ipairs(FindAllOf("TBP_UI_PostMatchScreen_C") or {}) do
            if valid(one) and one:IsInViewport() then screen = one end
        end
        if not screen then return end
        if not summary.filled then
            summary.seen = summary.seen or os.time()
            if os.time() - summary.seen < FILL_WAIT then return end  -- numbers that come while it opens show nothing
            local answer = readSummary()
            if not answer then return end
            summary.filled, summary.tab, summary.since = true, 0, os.time()
            fillSummary(screen, answer)
            local class = screen:GetClass():GetFullName():match(" (.*)$")
            RegisterHook(class .. ":OnInteractionPressed", function(pressed) guarded(keepLastTab, pressed:get()) end)
            RegisterHook(class .. ":OnClickRequeue", function(pressed)
                if summary and summary.queue == nil then summary.queue = pressed:get().bHasSkippedElysium end
            end)
            log("summary filled: " .. answer.gained .. " XP")
            return
        end
        -- The queue is turned on and off by each arrival; the first one tells what the player wants.
        if summary.queue ~= nil then
            if screen.bHasSkippedElysium ~= summary.queue then screen["Handle Instant Requeue"](screen) end
            summary.queue = nil
        end
        playAgain(screen)
        local last = {}
        screen:IsLastScreen(last)
        if screen.CurrentScreenIndex ~= summary.tab then
            summary.tab, summary.since = screen.CurrentScreenIndex, os.time()
        elseif not last.bIsLastScreen and os.time() - summary.since >= TAB_TIME then
            summary.since = os.time()
            screen:ShowNextSection()
        end
        -- Without this, the next key leaves for the hub right after the cards.
        screen.bHasMoreScreensToShow = not last.bIsLastScreen or os.time() - summary.since < 2
    end
end

-- Notes who fell, with the credit the game gives for it, and brings back who still has a life.
-- Returns whether the player is still in the match.
local function stillIn(i)
    if bodyOf(i) then
        fallen[i] = nil
        return true
    end
    local seat = UEHelpers.GetGameInstance().LocalPlayers[i].PlayerController
    local body = valid(seat) and seat.Pawn
    if not fallen[i] then
        fallen[i] = os.time()
        if i > 1 and valid(seat) and valid(seat.PlayerState) then guarded(recap.credit, i, seat) end
    end
    if not (body and valid(body)) then return false end
    if (lives[i] or 0) >= LIVES or not respawnsOpen() then
        if taken[i] and i > 1 then guarded(body.K2_DestroyActor, body) end  -- the game would let it go on fighting
        return false
    end
    if os.time() - fallen[i] >= RESPAWN_WAIT then guarded(comeBack, i, body) end
    return true
end

-- The tutorial mode has no winner. The counter and the two final screens are the game's own.
local function followMatch()
    if lostAt and os.time() - lostAt >= DEFEAT_WAIT then
        lostAt = nil
        UEHelpers.GetGameInstance():ShowPostMatchScreen(false)  -- the victory goes on by itself, the defeat does not
        log("summary of the match asked for")
    end
    if not (released and botsAdded and queued == 0 and firstBot) or ended then return end
    local player, players, alive = human(), UEHelpers.GetGameInstance().LocalPlayers, 0
    if not player then return end
    local playing = false
    for i = 1, #players do
        local is = started and stillIn(i) or bodyOf(i) ~= nil
        if i == 1 then playing = is end
        if is then alive = alive + 1 end
    end
    if safeUntil and not landing and os.time() >= safeUntil and bodyOf(1) then
        safeUntil = nil
        bodyOf(1).bCanBeDamaged = true
    end
    if not started then
        started, recap.beganAt = alive, os.time()
        log("the match begins with " .. started .. " players")
        guarded(startGas)
    end
    -- Without a real match the counter falls back to zero on its own, so it is told every time.
    for _, counter in ipairs(FindAllOf("TBP_UI_GameStateTimer_C") or {}) do
        if counter:IsInViewport() then
            counter:UpdatePlayerCount(alive, alive)
            counter:SetKillCount(kills)
        end
    end
    if not playing then
        ended, lostAt = true, os.time()
        local byPlayer = 1
        player:Client_ShowDeathScreen(alive + 1, started, 0, byPlayer, true)
        log("the player lost in place " .. alive + 1)
        guarded(recap.report, alive + 1)
    elseif alive == 1 and started > 1 then
        ended = true
        -- Client_ShowWinScreen gives up outside the game's own match mode. The screen itself does
        -- not, and it goes on to the summary of the match and back to the hub.
        local screen = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(UEHelpers.GetWorld(), StaticFindObject(WIN_SCREEN), player)
        screen:AddToViewport(50)
        log("the player won")
        guarded(recap.report, 1)
    end
end

local function changeDifficulty()
    difficulty = difficulty % #DIFFICULTIES + 1
    skills = {}  -- guideBots draws again
    log("bot difficulty: " .. DIFFICULTIES[difficulty].name)
end

local function startTutorial()
    local game = UEHelpers.GetGameInstance()
    if not valid(game) then return log("not ready to start the tutorial") end
    log("starting the tutorial")
    ownMap = nil
    guarded(chooseParts, "tutorial")
    guarded(leaveHub)
    game:LaunchTutorialNative()
end

-- The request stays in the file until the map can be opened.
local function travel()
    local file = io.open(TRAVEL_FILE, "r")
    if not file then return end
    local name, options = (file:read("l") or ""):match("^(%l+)([%w?=-]*)$")
    file:close()
    if MAPS[name] and options ~= "" then login = options end
    if not MAPS[name] or openMap(name) then os.remove(TRAVEL_FILE) end
end

local function step()
    local map = currentMap()
    if map ~= lastMap then
        lastMap, since, botsAdded = map, os.time(), false
        firstBot, placed, awake, armed, still = nil, {}, {}, {}, {}
        skills, queued, hunters, spared, clans, brawlers = {}, 0, {}, {}, {}, {}
        started, ended, places, lostAt, haven, inGas, taken = nil, false, nil, nil, nil, {}, {}
        lives, fallen, kills, safeUntil, landing = {}, {}, 0, nil, nil
        recap.reset()
        arrivedAt, released, ownGas, searching, hubDressed, queueTicks, readyHeard = nil, false, false, false, false, nil, false
        log("map: " .. map)
    end
    guarded(enterCity)
    local inArena = os.time() - since >= SPAWN_WAIT and map:find("gym_botarena", 1, true)
    if not botsAdded and (inArena or released) then
        botsAdded = true  -- even if it fails halfway, so bots do not pile up
        botsAdded = addBots(inArena and BOTS or CITY_PLAYERS - #UEHelpers.GetGameInstance().LocalPlayers)
        if botsAdded then
            guarded(armPlayer)
            guarded(unlockPowers)
            guarded(dressPlayer)
        end
    end
    if hubIncomplete and onOwnMap() then openMap("hub") end
    travel()
    guarded(hideObjectives)
    guarded(runHub)
    guarded(putName)
    guarded(spawnBots)
    guideBots()
    guarded(followMatch)
    guarded(drawWaves)
    guarded(gasToll)
    guarded(populate)
end

-- The timer runs on the game's own thread. LoopAsync does not: its thread shares the state of
-- Lua with the game's, which caused odd errors and, minutes later, closed the game.
local function every(interval, callback)
    LoopInGameThreadWithDelay(interval, function() guarded(callback) end)
end

RegisterHook("/Script/Tiger.TigerPlayer:Multicast_OnDamageTaken", function(victim, amount, from)
    guarded(recap.hit, victim:get(), amount:get(), from:get())
end)

RegisterHook(PICK_MODE, function(_, id)
    chosenMode = id:get():ToString()
    log("mode chosen: " .. chosenMode)
    modeToTell = true
    -- Choosing only chooses: the match starts with the ready key.
    for _, screen in ipairs(FindAllOf("TBP_UI_GameModeSelection_C") or {}) do
        if valid(screen) then screen.bShouldStartQueue = false end
    end
end)
every(INTERVAL_MS, step)
RegisterInitGameStatePreHook(function() guarded(chooseGas) end)
every(MOVIE_MS, skipMovie)
every(MOVIE_MS, lockModes)
every(HUNT_MS, finishDowned)
every(HUNT_MS, answerHunt)
every(NOTICE_MS, showGasTime)
every(NOTICE_MS, land)
every(NOTICE_MS, fixPauseMenu)
every(NOTICE_MS, tellMode)
every(NOTICE_MS, queueUp)
every(NOTICE_MS, recap.run)
every(HUNT_MS, recap.watch)
every(HUNT_MS, brawl)
every(SOLDIER_MS, soldiersFire)

local function bind(key, callback, ...)
    local args = { ... }
    RegisterKeyBind(key, function()
        ExecuteInGameThread(function() guarded(callback, table.unpack(args)) end)
    end)
end

bind(Key.F1, openMap, "arena")
bind(Key.F2, addBots, BOTS)
bind(Key.F3, function()
    if not hubState() then openMap("prague") end  -- in the hub, F3 is the game's friends menu
end)
bind(Key.F4, openMap, "hub")
bind(Key.F5, startTutorial)
bind(Key.F6, changeDifficulty)

log("loaded (F1 bot arena, F2 add bots, F3 Prague, F4 hub, F5 tutorial, F6 bot difficulty)")
