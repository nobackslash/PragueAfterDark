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
local CITY_BOTS = 20     -- how many a match in Prague has
local BATCH = 2          -- bots created per step, so the game does not freeze
local MAX_PLAYERS = 64   -- the game allows 8 local players, and bots count
local GAS_SIZE = 1000000 -- circumference of the safe area, in centimeters
local STUCK_WAIT = 14    -- seconds a bot may stay in one place in the city
local FAR = 4000         -- bots closer to the player than this are never moved, in centimeters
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
local GAME_MODE, GAME_MODE_INDEX = "br_solo", 0  -- the one the server offers
local HUB_MODE = "/Game/GameBlueprints/Elysium/TBP_ElysiumGameMode.Default__TBP_ElysiumGameMode_C"
local PARTS = { "HUDClass", "PlayerControllerClass", "PlayerStateClass", "GameStateClass", "DefaultPawnClass" }
local PAUSE_MENU = "/Game/UI/Widgets/Match/TBP_UI_MatchMenu.TBP_UI_MatchMenu_C:Set Button Visibility and Usability"
-- Kept by the body of who shoots and played only for them.
local HIT_SOUNDS = { "HitEnemyAudioEvent", "HitEnemyHeadAudioEvent", "ExtraHealthHitAudioEvent", "VentrueClanBuffHitAudioEvent", "HalfHealthBreakAudioEvent" }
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
local armed = {}         -- bots that already got their weapon
local ownMap = nil       -- last map this mod opened; the real tutorial is not one
local movieSkipped = false
local arrivedAt = nil    -- when the player was taken to a street in Prague
local ownGas = false     -- this map already has our red gas
local covered = nil      -- when our loading screen was asked for, to hide the arrival in Prague
local released = false   -- the player can move in Prague
local difficulty = 1       -- position in DIFFICULTIES
local skills = {}          -- the difficulty each bot drew
local queued = 0           -- bots still to be created
local videoPending = false -- the training video was still to be shown
local login = ""           -- map options that tell the game who is playing; the server gives them
local searching = false   -- a match was asked for since the player became ready
local hubDressed = false   -- the body in the hub already wears the saved looks
local menuHooked = false   -- the pause menu already shows the right options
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

local function openMap(name)
    local world, player = UEHelpers.GetWorld(), human()
    local system = UEHelpers.GetKismetSystemLibrary()
    if not (valid(world) and player and valid(system)) then
        log("not ready to open: " .. name)
        return false
    end
    log("opening: " .. name)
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
-- Whenever the menu picks its buttons, this puts back the ones for the place the player is in.
local function fixPauseMenu()
    if menuHooked or not valid(StaticFindObject(PAUSE_MENU)) then return end
    menuHooked = true
    local visible, collapsed = 0, 1
    local function choose(context)
        guarded(function()
            local menu = context:get()
            if not (onOwnMap() and valid(menu)) then return end
            menu.ButtonLeaveTutorial:SetVisibility(collapsed)
            menu.LeaveSessionButton:SetVisibility(ownMap:find("ml_elysium", 1, true) and collapsed or visible)
        end)
    end
    RegisterHook(PAUSE_MENU, choose, choose)
    log("pause menu ready")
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

-- In the hub, the button that says the player is ready only tells the server, whose hub mode
-- would start the search. Here the mod starts it; the game then asks our server for a match.
-- The tutorial mode also brings the counter of players and kills, which belongs to matches.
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
    local ready = state.bIsReadyForMatchmaking
    if ready and not searching then
        log("looking for a match")
        UEHelpers.GetGameInstance():FindMatch(GAME_MODE, GAME_MODE_INDEX)
    end
    searching = ready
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
-- Prague comes with the tutorial's gas, which leaves only the streets around the sewer free;
-- ours replaces it.
local function addGas()
    local world = UEHelpers.GetWorld()
    local state = valid(world) and world.GameState
    if ownGas or not valid(state) then return end
    local old = state.HolyIncense:Get()
    if valid(old) and not onOwnMap() then return end  -- the real tutorial needs its gas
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
-- The game takes its loading screen away long before the player can move in Prague, so
-- another one stays over the sewer, the fall and the default clothes until then.
local function coverArrival()
    if not onOwnMap() or not ownMap:find("prague", 1, true) or currentMap() ~= lastMap then return end
    local game = UEHelpers.GetGameInstance()
    local screen = game:GetCurrentLoadingScreen()
    if released or os.time() - since > COVER_LIMIT then
        if covered and valid(screen) then screen:FadeOut() end
        covered = nil
    elseif not valid(screen) and os.time() - (covered or 0) >= 2 then  -- it takes a moment to appear
        local mode
        game:GetLoadingScreenAssets().LoadingScreenAssets:ForEach(function(key) mode = mode or key:get() end)
        log("loading screen kept")
        covered = os.time()
        game:CreateLoadingScreenForGameMode(mode, 0)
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
    local character, state = any(looks.characters), bot.PlayerState
    if not valid(state) then return end
    local appearance = state.CharacterAppearance
    for field, item in pairs(character.base) do appearance[field] = item end
    appearance.BodyType, appearance.SkinColorIndex = character.body, character.skin
    appearance.HeadId, appearance.HairId = any(character.heads), any(character.hair)
    appearance.HairColorId = any(looks.hairColors)
    local own, shared = character.outfits, character.shared
    local pick = math.random(#own + #shared)
    appearance.PersistentAppearance.OutfitId = own[pick] or shared[pick - #own]
    state:OnRep_CharacterAppearance()
    log(string.format("bot %d dressed: outfit %016X", i, appearance.PersistentAppearance.OutfitId))
end

-- What a player hears when they hit or down somebody, or when they die, sounds for every local
-- player, so that of the bots was heard here too. The game's own silent event takes its place.
local function hushBot(bot)
    local silence = bot.PlayerDownedAudioEvent
    if not (valid(silence) and silence:GetFullName():find("test_silence", 1, true)) then return end
    bot.TargetDownedAudioEvent, bot.DeathNotifierAkAudioEvent = silence, silence
    for _, sound in ipairs(HIT_SOUNDS) do bot.Pawn[sound] = silence end
end

-- Bots also draw it: unarmed bots only run away.
local function arm(i, bot)
    local slot = 0
    giveWeapon(bot.Pawn, false)
    bot:EquipWeaponForSlot(slot, true, true)
    log("bot " .. i .. " armed: " .. tostring(bot:HasRangedWeaponCurrentlyEquipped()))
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
        local place = places[(i - firstBot) % (#places - 1) + 2]
        return { X = place.X, Y = place.Y, Z = place.Z + 50 }
    end
    local angle = i * 2 * math.pi / BOTS
    return { X = center.X + DISTANCE * math.cos(angle), Y = center.Y + DISTANCE * math.sin(angle), Z = center.Z + 100 }
end

local function apart(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) end

-- A bot can be born where the city has not loaded, or get caught on something. If it stays
-- in one place, out of the player's sight, it tries another of the ten closest birthplaces.
local function unstick(i, bot, center)
    if not released or bot.Pawn:IsDead() then return end
    local at, rest = bot.Pawn:K2_GetActorLocation(), still[i]
    if not rest or apart(at, rest) > 100 then
        still[i] = { X = at.X, Y = at.Y, since = os.time() }
    elseif os.time() - rest.since >= STUCK_WAIT and apart(at, center) > FAR then
        local places = birthplaces(center)
        if #places < 2 then return end
        local place = places[math.random(2, math.min(#places, 11))]
        bot.Pawn:K2_TeleportTo({ X = place.X, Y = place.Y, Z = place.Z + 50 }, { Pitch = 0, Yaw = 0, Roll = 0 })
        still[i] = nil
        log("bot " .. i .. " was stuck and moved")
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
    for i = firstBot, #game.LocalPlayers do
        local bot = game.LocalPlayers[i].PlayerController
        if valid(bot) and valid(bot.Pawn) then
            if not placed[i] then
                bot.Pawn:K2_TeleportTo(botSpot(i, player.Pawn:K2_GetActorLocation()), { Pitch = 0, Yaw = 0, Roll = 0 })
                placed[i] = true
            end
            guarded(unstick, i, bot, player.Pawn:K2_GetActorLocation())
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
                guarded(hushBot, bot)
            end
            local mind = bot.LocalAIController
            if valid(mind) and valid(mind.BehaviorTree) then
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
        skills, queued = {}, 0
        arrivedAt, released, ownGas, searching, hubDressed = nil, false, false, false, false
        log("map: " .. map)
    end
    guarded(enterCity)
    local inArena = os.time() - since >= SPAWN_WAIT and map:find("gym_botarena", 1, true)
    if not botsAdded and (inArena or released) then
        botsAdded = true  -- even if it fails halfway, so bots do not pile up
        botsAdded = addBots(inArena and BOTS or CITY_BOTS)
        if botsAdded then
            guarded(armPlayer)
            guarded(dressPlayer)
        end
    end
    if hubIncomplete and onOwnMap() then openMap("hub") end
    travel()
    guarded(fixPauseMenu)
    guarded(hideObjectives)
    guarded(runHub)
    guarded(spawnBots)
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
bind(Key.F2, addBots, BOTS)
bind(Key.F3, function()
    if not hubState() then openMap("prague") end  -- in the hub, F3 is the game's friends menu
end)
bind(Key.F4, openMap, "hub")
bind(Key.F5, startTutorial)
bind(Key.F6, changeDifficulty)

log("loaded (F1 bot arena, F2 add bots, F3 Prague, F4 hub, F5 tutorial, F6 bot difficulty)")
