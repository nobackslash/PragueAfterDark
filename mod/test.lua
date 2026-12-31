-- Simulates UE4SS to test the mod flow without the game. Usage: lua mod/test.lua
math.randomseed(1)  -- the same draws every time
local folder = arg[0]:match("^(.*)[/\\]") or "."
local map, commands, tutorials, bots = "World /Game/ML_Boot", {}, 0, 0
local now, loops, keys, queue, logs = 1000, {}, {}, {}, {}
local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local null = { IsValid = function() return false end }
local covers, screen, goodbye, shown = 0, null, nil, {}  -- the game's loading screen and the moment it starts to leave
local viewport = obj { MaxSplitscreenPlayers = 4 }
local controller = obj { Pawn = null }
local game = obj { LaunchTutorialNative = function() tutorials = tutorials + 1 end, LocalPlayers = {} }

local moved, removed, minds, places = 0, 0, {}, {}
local tutorialMode = true
local fight = obj { GetFullName = function() return "B_AIPlayer" end }
local function newMind()
    local mind = obj { BehaviorTree = fight, walks = 0, stops = 0, bites = 0,
        RunBehaviorTree = function(self, tree) self.running = tree; return true end,
        MoveToActor = function(self) assert(not self.running, "must stop fighting to finish"); self.walks = self.walks + 1 end,
        K2_SetFocus = function(self, foe) self.focus = foe end,
        StopMovement = function(self) self.stops = self.stops + 1 end }
    mind.Blackboard = obj { GetValueAsBool = function() return mind.sees == true end, GetValueAsObject = function() return obj { bIsDowned = false } end }
    mind.BrainComponent = obj { StopLogic = function() mind.running = nil end }
    mind.InteractionControllerComponent = obj { Server_StartDiablerize = function(_, prey) mind.bites = mind.bites + 1; prey.fed = true end }
    minds[#minds + 1] = mind
    return mind
end
local silence = obj { GetFullName = function() return "AkAudioEvent test_silence" end }
local outfits = {}  -- looks given to the bots
local pistol, weapons, equipped, gases = obj(), 0, 0, 0
local state = { HolyIncense = null }
local initGame = nil
RegisterInitGameStatePreHook = function(f) initGame = f end
local gasAt = nil  -- a place the gas will reach
local cityWaves = obj {
    Settings = {}, Waves = {}, RevealedWaves = {}, starts = 0, drawn = 0,
    OnRep_RevealedWaves = function(self) self.drawn = self.drawn + 1 end,
    OnRep_Settings = function(self) if self.Settings.BalanceMode == 0 then self.Waves = { 1, 2, 3, 4, 5 } end end,
    Multicast_BeginAssaults = function(self, at) assert(at == 77 and #self.Waves == 5); self.starts = self.starts + 1 end,
}
local cityGas = obj { GetFullName = function() return "TBP_HolyIncense_C GL_Gameplay.x" end, ValidForGameType = 1, WaveComponent = cityWaves, GetTimeSecondsUntilCurrentWaveBegins = function() return 17.2 end,
    InitialVertices = { { X = 0, Y = 0 }, { X = 1000, Y = 0 }, { X = 0, Y = 1000 } },
    IsLocationInsideHolyIncense = function(_, at, next) return gasAt ~= nil and at.X == gasAt end, K2_DestroyActor = function() error("must keep the gas of the city") end }
local sewerGas = obj { GetFullName = function() return "TBP_HolyIncense_C GL_HannesTutorial_02.x" end, ValidForGameType = 2 }
local function weak(object) return { Get = function() return object end } end
local gameState = setmetatable({ IsValid = function() return true end }, {
    __index = function(_, k) return weak(state[k]) end,
    __newindex = function(_, k, v) state[k] = v end,
})
local world = obj {
    GetFullName = function() return map end,
    GameState = gameState,
    SpawnActor = function()
        gases = gases + 1
        return obj { WaveComponent = obj { CurrentCircumference = -1 }, SetActorHiddenInGame = function(self, hidden) self.hidden = hidden end, SetActorEnableCollision = function() end }
    end,
}
local hidden = 0
local objectives = obj {
    GetVisibility = function(self) return self.visibility or 0 end,
    SetVisibility = function(self, v) self.visibility = v; hidden = hidden + 1 end,
}
local listening, unlocked = true, 0
local hazes = 0
local blows = 0  -- of the bots
local bullets, refills, reloads, powers, iconSetups = obj(), 0, 0, {}, 0
local mode; mode = obj {
    UnlockPlayer = function() unlocked = unlocked + 1 end,
    OnTutorialStart = { Clear = function() listening = false end },
    ObjectiveTracker = objectives,
    IsA = function() return tutorialMode end,
    SpawnTutorialBot = function()
        bots = bots + 1
        local combat = obj { DefaultRangedItemAsset = pistol, GetDefaultRangedItem = function() return pistol end, GetDefaultRangedStartingAmmo = function() return 36 end }
        local pawn
        local inventory = obj { HasItemInCategory = function() return false end, AddToInventory = function(_, item, _, count) assert(count == 36); if item == bullets then refills = refills + 1; pawn.bag = 36 else assert(item == pistol); weapons = weapons + 1 end end,
            GetAmmoAssetOfSlot = function(_, slot) return slot == 1 and bullets or null end }
        pawn = obj { K2_DestroyActor = function() pawn.dead = true end, Multicast_RespawnPlayerWithTransform = function(_, at) pawn.dead, pawn.at = false, at end, GetCurrentHealth = function() return pawn.health or 200 end, MeleeWeaponComponent = { EquippedWeaponType = obj() }, RangedWeaponComponent = obj { HasAmmo = function() return not pawn.dry end, IsInReload = function() return pawn.reloading end, GetInventoryAmmo = function() return pawn.bag or 0 end }, TakeDamageAkComp = { SetOutputBusVolume = function(self, volume) self.volume = volume end }, CombatComponent = combat, InventoryComponent = inventory, at = { X = 0, Y = 0 }, IsDead = function(self) return self.dead end, IsGettingDiablerized = function(self) return self.fed end,
            CharacterMovement = obj { IsFalling = function() return false end }, K2_GetActorLocation = function(self) return self.at end, K2_TeleportTo = function(_, spot) pawn.at = spot; assert(spot.X and spot.Z == 100); moved = moved + 1; places[spot.X] = true; return true end }
        game.LocalPlayers[#game.LocalPlayers + 1] = obj { PlayerController = obj {
            PlayerDownedAudioEvent = silence, TargetDownedAudioEvent = obj(), DeathNotifierAkAudioEvent = obj(),
            Pawn = pawn, LocalAIController = newMind(), DamageFeedbackComponent = obj(),
            PlayerState = obj { PlayerId = 0, CharacterAppearance = { PersistentAppearance = {}, kit = mode.TutorialBotArchetype }, OnRep_CharacterAppearance = function(self) outfits[#outfits + 1] = self.CharacterAppearance end },
            GetDisciplineComponenet = function() return { UnlockDisciplineSlot = function() end } end,
            AttackRelease = function() end, StartAttackMouse = function() blows = blows + 1 end,
            TryReload = function() reloads = reloads + 1; pawn.dry = false end,
            EquipWeaponForSlot = function(_, slot) equipped = equipped + 1; assert(slot == (equipped % 2 == 1 and 3 or 0)); return true end,
            HasRangedWeaponCurrentlyEquipped = function() return true end,
        } }
    end,
}
local statics = obj { RemovePlayer = function() removed = removed + 1; table.remove(game.LocalPlayers) end }

package.preload.UEHelpers = function()
    return {
        GetWorld = function() return world end,
        GetKismetSystemLibrary = function()
            return obj { ExecuteConsoleCommand = function(_, _, c) commands[#commands + 1] = c end }
        end,
        GetGameInstance = function() return game end,
        GetGameModeBase = function() return mode end,
        GetGameplayStatics = function() return statics end,
    }
end
print = function(s) logs[#logs + 1] = s end
os.time = function() return now end
ExecuteInGameThread = function(f) queue[#queue + 1] = f end
local quick = {}  -- the loops that run several times a second
LoopInGameThreadWithDelay = function(interval, f) loops[#loops + 1] = f; if interval == 200 then quick[#quick + 1] = f end end
local custom
RegisterCustomProperty = function(p) custom = p end
PropertyTypes = { FloatProperty = {} }
local playing, skipped, movieName = false, 0, "FileMediaSource V_TUTORIAL_INTRO_01_EN"
local movies = {
    obj { IsInViewport = function() return false end, CancelPlayback = function() error("closed movie") end },
    obj {
        IsInViewport = function() return true end,
        MovieFile = obj { GetFullName = function() return movieName end },
        AnimaticPlayer = obj { IsPlaying = function() return playing end },
        CancelPlayback = function() assert(not listening, "must silence the tutorial before the movie ends"); skipped = skipped + 1; playing = false end,
    },
}
local starts = {}
local here = 0  -- where the player is
local streets, guards, people = {}, {}, 0
local far = 50000  -- where the points beyond the player's reach are
local function point(group, i)
    local used, where = false, { K2_GetActorLocation = function() return { X = i % 2 == 0 and here or here + far, Y = 0, Z = 0 } end }
    return obj { K2_GetActorLocation = where.K2_GetActorLocation, OwningSpawningCap = obj(where), SpawningGroup = { ToString = function() return group end }, ManuallySpawnNPCs = function(_, budget, amount)
        assert(budget == 1 and amount == 1 and group ~= "Temp" and not used, "must create one person per point"); used = true; people = people + 1
    end }
end
local function fill()  -- a map just opened
for i = 1, 400 do streets[i] = point(i > 390 and "Temp" or i > 350 and "CIV_HIGH" or "CIV", i) end
for i = 1, 20 do guards[i] = point(i > 10 and "entity_barge" or "entity_cityhall", i) end
end
fill()
local shots, aim = 0, nil
local function soldier(eyes) return obj { EntityCombatComponent = obj(), IsDead = function() return false end, CurrentTarget = { Get = function() return aim or null end },
    GetController = function() return obj { LineOfSightTo = function() return eyes end } end, StartFireWeapon = function(_, at) assert(at == aim); shots = shots + 1; return true end } end
local soldiers = { soldier(true), soldier(false), obj { EntityCombatComponent = null } }  -- the last one is a civilian
local notice = obj { words = "00 SECONDS LEFT", GetAddress = function() return 1 end, IsVisible = function() return true end }
notice.Sub_Text = obj { GetText = function() return { ToString = function() return notice.words end } end, SetText = function(_, text) notice.words = text end }; local shownText = notice.Sub_Text
local counter = obj { HolyIncense = null, visible = 0, UpdatePlayerCount = function(self, _, n) self.alive = n end, SetKillCount = function(self, n) self.kills = n end, IsInViewport = function() return true end, GetVisibility = function(self) return self.visible end, SetVisibility = function(self, v) self.visible = v end }
local searches, cards = {}, {}
local selection = obj { bShouldStartQueue = true }
local counts, countOpen = 0, false
game.CreateJoinGameMenu = function(self)
    local part = { SetVisibility = function() end, SetText = function() end }
    self.JoinGameMenuWB = obj { IsInViewport = function() return false end, AddToViewport = function() countOpen = true end, RootWidget = obj(part), PopupRoot = obj(part),
        Countdown = obj(part), BackButton = obj(part), TriggerCountdownAnimation = function(window, n) counts = counts + 1; window.CountdownValueLeft = n end }
end
game.CloseJoinGameMenu = function(self) self.JoinGameMenuWB, countOpen = null, false end
for i, level in ipairs({ 0, 1001 }) do
    cards[i] = obj { GameMode = { PlayerLevelMin = level, Body = { ToString = function() return "Em breve. Outro modo." end } },
        SetWarning = function(self, disabled, text, padlock) assert(disabled and padlock); self.warning = text end }
end
FText = function(text) return text end
FName = function(name) return name end
local wins, losses, summaries = 0, 0, 0
local levelTables = { { ExpLevelRequirements = {} }, { ExpLevelRequirements = {} } }
game.GetPlayerExpRequirements = function() return levelTables[1] end
game.GetArchetypeExpRequirements = function() return levelTables[2] end
local summaryScreen
game.ShowPostMatchScreen = function() summaries = summaries + 1 end
game.GetCurrentLoadingScreen = function() return screen end
local letGo = 0
game.CloseLoadingScreen = function() letGo = letGo + 1 end
game.GetArchetypeData = function(_, kind) assert(kind >= 1 and kind <= 9); return kind end
game.GetLoadingScreenAssets = function()
    return { LoadingScreenAssets = { ForEach = function(_, f) f({ get = function() return "tutorial mode" end }) end } }
end
game.CreateLoadingScreenForGameMode = function(_, name, fade)
    assert(name == "tutorial mode" and fade == 0); covers = covers + 1
    screen = obj { SetVisibility = function(self, v) self.hidden = v == 1 end, PauseAnimation = function(self) self.paused = true end,
        RaiseFadeOutComplete = function() screen = null end, RemoveFromParent = function(self) self.gone = true end }
    shown[#shown + 1] = screen
end
game.FindMatch = function(_, id, index) searches[#searches + 1] = id .. index end
for i, x in ipairs({ 9000, 1000, 5000 }) do
    starts[i] = obj { K2_GetActorLocation = function() return { X = x, Y = 0, Z = 50 } end }
end
FindAllOf = function(class)
    if class == "TBP_NPC_C" then return soldiers end
    if class == "TBP_UI_GasPrompt_C" then return { notice } end
    if class == "TBP_TigerHaven_C" then return { obj { K2_GetActorLocation = function() return { X = 500, Y = 500, Z = 0 } end } } end
    if class == "TBP_HolyIncense_C" then return { sewerGas, cityGas } end
    if class == "TBP_PlayerStart_C" then return starts end
    if class == "TBP_UI_LoadingScreen_Simple_C" then return shown end
    if class == "TigerNpcCapSpawner" then return streets end
    if class == "TBP_AISpawner_C" then return guards end
    if class == "TBP_UI_GameModeCard_C" then return cards end
    if class == "TBP_UI_GameModeSelection_C" then return { selection } end
    if class == "TBP_UI_Disciplines_C" then return { obj { OnInitializeDisciplineUi = function() assert(#powers > 0 and #powers % 2 == 0); iconSetups = iconSetups + 1 end, Tutorial_Toggle_Silence_VFX = function(_, silence) assert(silence == false); hazes = hazes + 1 end } } end
    if class == "TBP_UI_GameStateTimer_C" then return { counter } end
    if class == "TBP_UI_PostMatchScreen_C" then return summaryScreen and { summaryScreen } or nil end
    assert(class == "TBP_UI_MoviePlayer_C"); return movies
end
local function class(n) return obj { GetFullName = function() return n end } end
local function parts(n)
    return obj { HUDClass = class(n), PlayerControllerClass = class(n), PlayerStateClass = class(n), GameStateClass = class(n), DefaultPawnClass = class(n) }
end
local tutorialClass, hubClass = parts("match"), parts("TBP_ElysiumHUD")
local loaded = false
local botSettings = obj { BotCombatTransitionDelayMax = 3, AttackedResponsePriorityDifficultyThresholdMin = 0.5, AttackedResponsePriorityDifficultyThresholdMax = 1 }
StaticConstructObject = function(_, outer) return obj { outer = outer } end
StaticFindObject = function(path)
    if path:find("BotSubsystemSettings") then return botSettings end
    if path:find("InternationalizationLibrary") then return obj { GetCurrentLanguage = function() return { ToString = function() return "pt-BR" end } end } end
    if path:find("Default__GameplayStatics") then return obj { GetTimeSeconds = function() return 77 end } end
    if path:find("WidgetBlueprintLibrary") then
        return obj { SetInputMode_GameOnly = function(_, who) assert(who == controller) end, Create = function(_, w, class, owner)
            assert(w == world and class == "victory" and owner == controller)
            return obj { AddToViewport = function() wins = wins + 1 end }
        end }
    end
    if path:find("TBP_UI_WinScreen") then return "victory" end
    if path:find("Default__TBP") and not loaded then return null end
    return path:find("Default__TBP_Tutorial") and tutorialClass or path:find("Default__TBP_Elysium") and hubClass or obj()
end
local function interface()
    local now, other = tutorialClass.HUDClass.GetFullName(), hubClass.HUDClass.GetFullName()
    assert(now ~= other, "each part needs an owner")
    return now == "match" and now or "hub"
end
local pick  -- the game tells the server which mode was chosen
local answered  -- what the interface was told about the mode
local function choose(mode) pick(nil, { get = function() return { ToString = function() return mode end } end }) end

local pressReady
FindFirstOf = function(name) assert(name == "TBP_UI_Elysium_InGameQueueIndicator_C")
    return obj { GetClass = function() return { GetFullName = function() return "Class /Game/Corner_C" end } end } end
local hitHook, summaryKey, againKey
RegisterHook = function(name, f)
    if name == "/Game/Summary_C:OnInteractionPressed" then summaryKey = f; return end
    if name == "/Game/Summary_C:OnClickRequeue" then againKey = f; return end
    if name:find("OnDamageTaken") then hitHook = f; return end
    if name == "/Game/Corner_C:OnReadyInput" then assert(not pressReady, "must listen to the ready key once per map"); pressReady = f; return end
    if name:find("StartFadeOut") then assert(not goodbye, "must hold the loading screen once"); goodbye = f; return end
    if name:find("Server_SetSelectedGameMode") then pick = f; return end
    error("unexpected hook " .. name)
end
RegisterKeyBind = function(k, f) keys[k] = f end
Key = { F1 = 1, F2 = 2, F3 = 3, F4 = 4, F5 = 5, F6 = 6 }
local travel = nil  -- contents of the request file
local videoSeen = false
local report, answer  -- the files shared with the server
io.open = function(path, mode)
    if path:find("name") then return { read = function() return "Somebody" end, close = function() end } end
    if path:find("match") then report = ""; return { write = function(_, ...) report = report .. table.concat({ ... }) end, close = function() end } end
    if path:find("summary") then return answer and { lines = function() return answer:gmatch("[^\n]+") end, close = function() end } end
    if path:find("video") then
        if mode == "w" then return { write = function() videoSeen = true end, close = function() end } end
        return videoSeen and { close = function() end } or nil
    end
    return travel and { read = function() return travel end, close = function() end }
end
os.remove = function(path) if path:find("travel") then travel = nil elseif path:find("summary") then answer = nil end end
os.rename = function(from, to) assert(from == to .. ".tmp"); return true end
package.path = folder .. "/PragueAfterDark/Scripts/?.lua"
dofile(folder .. "/PragueAfterDark/Scripts/main.lua")

local function flush() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
local function steps(n) for _ = 1, n do now = now + 2; for _, f in ipairs(loops) do f() end; flush() end end
-- what the pause menu shows after the game chose its buttons: leave the tutorial, leave the match
local function pause()
    local function button(v) return { v = v, GetVisibility = function(self) return self.v end, SetVisibility = function(self, x) self.v = x end } end
    local menu = obj { ButtonLeaveTutorial = button(0), LeaveSessionButton = button(1) }
    game.MatchMenuWB = menu; for _, f in ipairs(quick) do f() end; game.MatchMenuWB = nil
    return (menu.ButtonLeaveTutorial.v == 0 and "tutorial" or "") .. (menu.LeaveSessionButton.v == 0 and "match" or "")
end
local function press(k) keys[k](); flush() end

assert(custom.Name == "CurrentCircumference" and custom.Type == PropertyTypes.FloatProperty)
for _ = 1, 20 do now = now + 2; for _, f in ipairs(loops) do f() end end
flush()
steps(60); assert(tutorials == 0 and #commands == 0, "must leave the login alone")
press(4); assert(#commands == 0, "must wait for the player")
game.LocalPlayers[1] = obj { PlayerController = controller, ViewportClient = viewport }
press(4); assert(commands[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial"); steps(3); assert(#commands == 1, "must wait for the hub")
map, loaded = "World /Game/Maps/Elysium/ML_Elysium.ML_Elysium", true
steps(3); assert(#commands == 2 and commands[2] == commands[1], "must open the hub again, once, with its own interface")
local cleared, dressed = 0, 0
local named, renamed = "Tutorial", 0
controller.PlayerState = obj { GetPlayerName = function(self) return { ToString = function() return self.PlayerNamePrivate or named end } end, OnRep_PlayerName = function() renamed = renamed + 1 end, Client_OnSelectedGameModeChanged = function(_, mode) answered = mode end, OnRep_CharacterAppearance = function() dressed = dressed + 1 end, OnGroupReadyStateChanged = { Clear = function() cleared = cleared + 1 end }, IsA = function() return map:find("ML_Elysium") ~= nil end, bIsReadyForMatchmaking = false, TrainingVideoGrimoireEntry = obj() }
steps(2); assert(controller.PlayerState.TrainingVideoGrimoireEntry and not videoSeen, "must show the video the first time")
assert(controller.PlayerState.PlayerNamePrivate == "Somebody" and renamed == 1, "must give the player a name once")
controller.PlayerState.TrainingVideoGrimoireEntry = nil; steps(1); assert(videoSeen, "must remember the video")
controller.PlayerState.TrainingVideoGrimoireEntry = obj(); steps(1); assert(not controller.PlayerState.TrainingVideoGrimoireEntry, "must not repeat the video")
assert(counter.visible == 1 and #searches == 0, "must hide the counter of matches and wait")
assert(dressed == 0, "must wait for the looks and the body in the hub")
controller.PlayerState.bHasLoadedAppearance = true; steps(2); assert(dressed == 0)
controller.Pawn = obj(); steps(3); assert(dressed == 1, "must dress the player once in the hub")
assert(cards[1].warning == nil and cards[2].warning == "Em breve", "must lock only the modes that are not ready"); dressed = 0; controller.Pawn = null
choose("br_solo"); assert(not answered, "an answer during the click counts as a second click"); assert(not selection.bShouldStartQueue, "choosing a mode must not start a match"); steps(1); assert(answered == "br_solo", "the menu must hear which mode was chosen")
local ready = controller.PlayerState
ready.bIsReadyForMatchmaking = true; steps(1); assert(countOpen and #searches == 0, "must announce the match before entering")
game.JoinGameMenuWB.CountdownValueLeft = 1; steps(1); assert(game.JoinGameMenuWB.CountdownValueLeft == 2, "the window must never look for a server")
ready.SetReadyState = function(_, value) ready.bIsReadyForMatchmaking = value end
pressReady(); steps(1); steps(1); assert(not ready.bIsReadyForMatchmaking and not countOpen, "giving up must close the count"); steps(20); assert(#searches == 0)
ready.bIsReadyForMatchmaking = true; steps(20); assert(#searches == 1 and searches[1] == "br_solo0" and not countOpen, "must look for a match once")
ready.bIsReadyForMatchmaking = false; steps(1); ready.bIsReadyForMatchmaking = true; steps(20); assert(#searches == 2 and counts == 3)
counter.visible = 0
assert(pause() == "", "nothing to leave in the hub")
assert(interface() == "hub"); local before = #commands
press(3); assert(cleared == 0 and #commands == before, "F3 belongs to the friends menu in the hub")
press(5); assert(cleared == 1, "must silence the hub before leaving"); assert(tutorials == 1 and interface() == "match")
assert(pause() == "tutorial", "must keep the menu of the real tutorial")
map, commands, hidden, listening, skipped = "World /Game/ML_Boot", {}, 0, true, 0; objectives.visibility = 0; steps(1)
press(4); assert(commands[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial"); assert(interface() == "hub", "the hub needs its own interface")
press(1); assert(interface() == "match", "other maps need the original interface"); assert(commands[2] == "open /Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial")
map = "World /Game/ML_Prague"
game.LocalPlayers[2] = obj { PlayerController = obj { Pawn = obj(), LocalAIController = newMind() } }
steps(3); assert(not minds[1].running and moved == 0, "must leave the tutorial's own bots alone")
game.LocalPlayers[2] = nil; minds = {}
controller.GetDisciplineComponenet = function() return obj { UnlockDisciplineSlot = function(_, slot) powers[#powers + 1] = slot end } end
playing = true; steps(2); assert(skipped == 0, "must not skip a movie on another map")
assert(hidden == 0, "must keep the objectives of the real tutorial"); assert(listening, "must keep the missions of the real tutorial")
map = "World /Game/Maps/BenchmarkLevels/Gym_BotArena.Gym_BotArena"; playing = false; steps(1); assert(skipped == 0, "must wait for the movie to start")
playing = true; steps(4); assert(skipped == 1, "must skip the opening movie once"); assert(hidden == 1 and objectives.visibility == 1, "must hide the empty objectives once"); assert(bots == 0, "must wait for the pawn")
movieName = "FileMediaSource V_TUTORIAL_TRAINING_01_EN"; playing = true; steps(1); assert(skipped == 1, "must leave other movies alone"); playing = false; movieName = "FileMediaSource V_TUTORIAL_INTRO_01_EN"
local gun, gifts = false, 0
local function carrier(body)
    body.CombatComponent = obj { GetDefaultRangedItem = function() return pistol end, GetDefaultRangedStartingAmmo = function() return 36 end }
    body.InventoryComponent = obj { HasItemInCategory = function() return gun end, AddToInventory = function(_, item, source, count) assert(item == pistol and source == 2 and count == 36); gifts = gifts + 1 end }
    body.IsDead = function(self) return self.dead end
    body.IsGettingDiablerized = function(self) return self.fed end
    return obj(body)
end
controller.Pawn = carrier { K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end }; steps(9); assert(bots == 5, "must add bots once")
assert(viewport.MaxSplitscreenPlayers == 64, "must make room for the bots")
assert(moved == 5, "must place each bot once")
for _, m in ipairs(minds) do assert(m.running == fight, "must give each bot the fighting behavior") end
local function levels()
    local seen = {}
    for _, m in ipairs(minds) do seen[m.BotDifficulty] = true end
    return (seen[0.3] and "easy " or "") .. (seen[0.6] and "medium " or "") .. (seen[1] and "hard" or "")
end
for _, m in ipairs(minds) do assert(m.BotDifficulty == 0.3 or m.BotDifficulty == 0.6 or m.BotDifficulty == 1, "each bot must draw a difficulty") end
local drawn = minds[1].BotDifficulty; steps(5); assert(minds[1].BotDifficulty == drawn, "must keep what each bot drew")
press(6); steps(1); assert(levels() == "easy "); press(6); steps(1); assert(levels() == "medium "); press(6); steps(1); assert(levels() == "hard"); press(6)
assert(counter.visible == 0 and #searches == 2, "must leave matches alone")
assert(weapons == 5 and equipped == 10, "must arm each bot once, fists first")
assert(pause() == "match", "must offer to leave the match")
assert(#outfits == 5, "must dress each bot once")
for i = 2, 6 do
    local bot = game.LocalPlayers[i].PlayerController
    assert(bot.TargetDownedAudioEvent == silence and bot.DeathNotifierAkAudioEvent == silence, "must hush the notices of the bots")
    assert(bot.Pawn.HitEnemyAudioEvent == silence and bot.Pawn.HalfHealthBreakAudioEvent == silence, "must hush the hits of the bots")
    assert(bot.Pawn.TakeDamageAkComp.volume == 0, "must hush the pain of the bots")
end
local looks = require("looks")
local kinds = { Brujah = { true, true }, Toreador = { [3] = true, [4] = true }, Nosferatu = { [5] = true, [6] = true }, Ventrue = { [7] = true, [8] = true }, Epsilon = { [9] = true } }
for _, look in ipairs(outfits) do
    local owner
    for _, c in ipairs(looks.characters) do if c.base.BodyTypeModifierId == look.BodyTypeModifierId then owner = c end end
    local function has(list, id) for _, x in ipairs(list) do if x == id then return true end end end
    assert(look.BodyType == owner.body and has(owner.heads, look.HeadId) and has(owner.hair, look.HairId), "pieces must fit the clan and the body")
    assert(kinds[owner.clan][look.kit], "the archetype must belong to the clan of the looks")
    local outfit = look.PersistentAppearance.OutfitId
    assert(has(owner.outfits, outfit) or has(owner.shared, outfit), "the outfit must fit the clan and the body")
end
for _, c in ipairs(looks.characters) do for _, list in ipairs({ c.heads, c.hair, c.outfits, c.shared, looks.hairColors }) do
    for _, id in ipairs(list) do assert(math.type(id) == "integer", "item numbers must keep their 64 bits") end
end end
assert(gifts == 1, "must give the player the starting weapon once"); gun = true
assert(dressed == 1, "must put the looks on the player once")
for i = 2, 6 do
    local feedback = game.LocalPlayers[i].PlayerController.DamageFeedbackComponent
    -- none at all closes the game, and so does one without a world
    assert(feedback and feedback.outer == world, "bots need a damage component that belongs to the world")
end
assert(gases == 1 and state.HolyIncense.hidden, "must create the hidden red gas")
assert(state.HolyIncense.WaveComponent.CurrentCircumference == 1000000, "must give the gas a size")
assert(botSettings.BotCombatTransitionDelayMax == 1 and botSettings.AttackedResponsePriorityDifficultyThresholdMin == 1 and botSettings.MidHealFightOrFlightThreshold == 0, "bots must react soon")
press(2); steps(1); assert(bots == 8, "must create the bots little by little"); steps(3); assert(bots == 10 and weapons == 10)
assert(gases == 1, "must keep the red gas that exists")
tutorialMode = false; press(2); assert(bots == 10, "other game modes cannot add bots"); tutorialMode = true
covers = 0; press(3); assert(commands[3] == "open /Game/Generated/WorldStreaming/ML_Prague_Streamed?game=Tutorial")
assert(removed == 10 and #game.LocalPlayers == 1, "bots must leave before the map changes")
playing = false; map = "World /Game/Generated/WorldStreaming/ML_Prague_Streamed.ML_Prague_Streamed"
here = 0
controller.Pawn = carrier {
    K2_GetActorLocation = function() return { X = here, Y = 0, Z = 50 } end,
    K2_TeleportTo = function(_, spot) here = spot.X; return true end,
}
steps(3); assert(here == 0 and unlocked == 0, "must wait for the movie in Prague"); assert(covers == 1 and screen ~= null, "must keep the loading screen in Prague")
initGame(); assert(cityGas.ValidForGameType == 2 and sewerGas.ValidForGameType == 1, "the game must keep the gas of the city")
state.HolyIncense = cityGas
playing, places = true, {}; steps(1); assert(skipped == 2)
choose("br_solo_ranked")  -- whoever falls stays out
steps(2); assert(here >= 1000 and unlocked == 0 and bots == 10, "must reach the city before the release"); assert(screen ~= null, "must not show the fall")
goodbye({ get = function() return screen end }); assert(screen.paused, "must hold the goodbye of the loading screen")
powers, iconSetups = {}, 0  -- the arena unlocks them too
controller.Client_ShowDeathScreen = function(_, place, total) assert(place > 30 and place <= 40 and total == 40); losses = losses + 1 end
repeat steps(1) until bots > 20
assert(bots < 49 and not minds[#minds].running, "nobody may fight before everybody arrives")
steps(20); assert(minds[#minds].running == fight and unlocked == 1 and bots == 49, "must release the player once and then add bots"); assert(screen == null and covers == 1, "must take the loading screen away")
for _, s in ipairs(shown) do assert(s.gone, "a loading screen left behind takes every key") end
assert(people > 0 and people < 328, "must create the people little by little, only where the streets are loaded")
assert(counter.alive == 40 and wins == 0 and losses == 0, "must count the survivors")
assert(levels() == "easy medium hard", "bots must differ in difficulty")
assert(gifts == 1, "must not give a gun to who has one")
assert(not places[here] and next(places), "bots must take other birthplaces")
moved = 0; local stuck = game.LocalPlayers[2].PlayerController.Pawn
for i = 2, 40 do game.LocalPlayers[i].PlayerController.Pawn.dead = true end
steps(12); assert(moved == 0 and refills == 0, "must not move dead bots")
steps(20); assert(people > 100 and people < 250, "must wait for the player to get close")
here = here + far; steps(20); here = here - far
assert(people == 280 + 40 + 8, "must respect the numbers of the real match")
assert(wins == 1 and losses == 0 and counter.alive == 1, "must show the victory once, when only the player is left")
stuck.dead = false; stuck.at = { X = here + 1000, Y = 0 }
steps(12); assert(moved == 0, "must not move a bot the player can see")
stuck.at = { X = here + 90000, Y = 0 }; steps(9)
assert(moved == 1, "must move a stuck bot once")
local near = {}
for i = 3, 16 do local p = game.LocalPlayers[i].PlayerController.Pawn; near[p] = p.at or false; p.dead, p.at = false, { X = here + 500, Y = 0 } end
stuck.at = { X = here + 90000, Y = 0 }; steps(12); assert(moved == 1, "distant bots must wait while there is a crowd near the player")
gasAt = here + 90000; steps(9); assert(moved == 2, "must take a distant bot away from the gas, crowd or not"); gasAt, moved = nil, 1
for p, at in pairs(near) do p.dead, p.at = true, at or nil end
stuck.at = { X = here + 80000, Y = 0 }; steps(9); assert(moved == 2, "must bring a distant bot when there is room"); moved = 1
assert(gases == 1 and state.HolyIncense == cityGas, "must keep the gas of the city")
assert(letGo > 0, "the game must let go of the loading screen, or the pause menu stays shut")
cityWaves.RevealedWaves[1] = { Index = 1, Positions = {}, TotalVerts = -1 }; steps(3)
assert(cityWaves.drawn == 1 and cityWaves.RevealedWaves[1].TotalVerts == 3, "must draw each wave once")
local corner = cityWaves.RevealedWaves[1].Positions[2]
assert(corner.VertexIndex == 1 and math.abs(corner.FinalPosition.X - 746.5) < 0.1 and math.abs(corner.FinalPosition.Y - 253.5) < 0.1, "must shrink towards the haven")
assert(cityWaves.starts == 1, "the gas must start once, with the match")
stuck.dry, stuck.bIsDowned = true, true; steps(1); assert(refills == 0, "the downed need no bullets"); stuck.bIsDowned = false
steps(1); assert(refills == 1 and reloads == 0, "must give bullets to who has none")
stuck.reloading = true; steps(2); assert(reloads == 0, "must not interrupt a reload"); stuck.reloading = false
steps(3); assert(refills == 1 and reloads == 1, "must make a bot that has bullets reload")
assert(stuck.CombatComponent.DefaultRangedItemAsset == nil, "bots must trust the starting gun")
assert(table.concat(powers, " ") == "0 2" and iconSetups == 1 and hazes > 0, "must unlock the player's powers once")
-- finishing the downed
local function pawnOf(i) return game.LocalPlayers[i].PlayerController.Pawn end
local function mindOf(i) return game.LocalPlayers[i].PlayerController.LocalAIController end
for i = 2, 40 do local p = pawnOf(i); p.dead, p.at = true, { X = i * 100000, Y = 0, Z = 0 } end
local hunter, other, prey = pawnOf(2), pawnOf(3), pawnOf(4)
hunter.dead, other.dead, prey.dead = false, false, false
prey.at = { X = 0, Y = 50000, Z = 0 }; hunter.at = { X = 1000, Y = 50000, Z = 0 }; other.at = { X = 2000, Y = 50000, Z = 0 }
steps(1); assert(mindOf(2).walks == 0, "must leave standing players alone")
prey.bIsDowned = true; mindOf(2).sees, mindOf(3).sees = true, true; steps(2)
assert(mindOf(2).walks == 0 and mindOf(3).walks == 0, "whoever is fighting must not stop for the downed")
mindOf(2).sees, mindOf(3).sees = false, false; steps(2)
hunter.health = 150; steps(2); assert(mindOf(2).running == fight, "whoever is shot on the way must go back to fighting"); hunter.health, prey.bIsDowned = nil, false; steps(26); prey.bIsDowned = true; mindOf(3).walks = 0; prey.at = { X = 0, Y = 50000, Z = 0 }; hunter.at = { X = 1000, Y = 50000, Z = 0 }; other.at = { X = 2000, Y = 50000, Z = 0 }; steps(2)
assert(mindOf(2).walks > 0 and mindOf(3).walks == 0, "only the closest bot must go")
assert(not mindOf(2).running and mindOf(3).running, "the others must keep fighting")
hunter.at = { X = 100, Y = 50000, Z = 0 }; steps(2); assert(mindOf(2).bites == 1, "must start the diablerie once it gets there")
steps(20); assert(mindOf(2).bites == 1 and not mindOf(2).running, "must not interrupt the diablerie")
prey.dead = true; steps(2); assert(mindOf(2).running == fight, "must go back to fighting afterwards")
prey.dead, prey.fed = false, false
hunter.at, other.at = { X = 1000, Y = 50000, Z = 0 }, { X = 1, Y = 1, Z = 0 }
local walks, back = mindOf(2).walks, false
for _ = 1, 14 do
    hunter.at.X = hunter.at.X == 1000 and 1200 or 1000; steps(1)
    if mindOf(2).walks > walks and mindOf(2).running then back = true end
end
assert(prey.at.Y == 50000, "must not move the downed")
assert(back, "must give up when it cannot get there")
prey.dead = true; steps(2); other.at = { X = 2000, Y = 50000, Z = 0 }
hunter.bIsDowned = true; local walked = mindOf(3).walks; steps(2); assert(mindOf(3).walks > walked, "a downed bot must be finished by another")
hunter.dead = true; steps(2); other.dead = true
other.dead, other.at = false, { X = 0, Y = 0, Z = 0 }; controller.Pawn.bIsDowned = true; here = 100; other.at.Z = 1000; steps(1); assert(mindOf(3).bites == 0, "height counts too"); other.at.Z = 0; steps(2)
assert(mindOf(3).bites == 1 and controller.Pawn.fed, "must finish the player too")
controller.Pawn.dead = true; steps(2); assert(mindOf(3).running == fight, "must fight again after finishing the player")
prey.dead, prey.fed, prey.bIsDowned, prey.at = false, false, true, { X = 0, Y = 50000, Z = 0 }
other.at = { X = 2000, Y = 50000, Z = 0 }; steps(20); assert(not mindOf(3).running, "must go for the downed")
prey.fed = true; steps(2); assert(mindOf(3).running == fight, "must not wait beside somebody else's meal"); prey.dead = true
map = "World /Game/ML_Boot"; steps(1)
-- losing: a new match in which the player dies first
do
    local lone = game.LocalPlayers[1]; controller.Pawn.dead, controller.Pawn.bIsDowned = false, false
    game.LocalPlayers = { lone }; press(3); map = "World /Game/Generated/WorldStreaming/ML_Prague_Streamed.ML_Prague_Streamed"
    state.HolyIncense = cityGas; fill()
    playing = false; steps(1); playing = true; steps(24); assert(counter.alive == 40)
    local victim = game.LocalPlayers[5].PlayerController.Pawn
    victim.at, gasAt = { X = here + 300, Y = 0, Z = 0 }, here + 300; steps(10); assert(not victim.dead, "the gas takes its time")
    steps(25); assert(victim.dead and counter.alive == 39, "whoever stays in the gas must die"); gasAt = nil
    local seat = game.LocalPlayers[8].PlayerController; victim = seat.Pawn
    -- fists, only without bullets and with somebody close
    do
        local fighter, foe = game.LocalPlayers[9].PlayerController, game.LocalPlayers[10].PlayerController.Pawn
        local mind, body = fighter.LocalAIController, fighter.Pawn; foe.bIsDowned = false
        body.at, foe.at = { X = here + 300, Y = 9000, Z = 0 }, { X = here + 400, Y = 9000, Z = 0 }
        mind.Blackboard.GetValueAsObject = function() return foe end
        steps(2); assert(blows == 0 and mind.running == fight, "whoever has bullets must shoot")
        foe.at.Y = 90000; body.dry = true; steps(1); assert(blows == 0, "nobody close, nobody to hit")
        foe.at.Y = 9000; body.dry, body.bag = true, 0; steps(1); assert(blows == 1 and mind.focus == foe, "must fight with its fists")
        steps(2); assert(blows == 3 and body.dry, "must not reload in the middle of the fight")
        foe.at.Y = 90000; steps(3); assert(blows == 3 and not body.dry and mind.running == fight, "must go back to the gun and reload it")
        mind.Blackboard.GetValueAsObject = function() return obj { bIsDowned = false } end
    end
    -- kills
    seat.PlayerState.Killer = obj { GetAddress = function() return 7 end }; controller.Pawn.GetAddress = function() return 7 end
    seat.PlayerState.PlayerId = 77; victim.PlayerState = seat.PlayerState; victim.GetAddress = function() return 8 end
    local function hit(who, amount, from) local function box(v) return { get = function() return v end } end; hitHook(box(who), box(amount), box(from)) end
    hit(victim, 300, controller.Pawn); hit(controller.Pawn, 50, victim); hit(controller.Pawn, 20, controller.Pawn); hit(victim, 40, null)
    controller.PlayerState.ArchetypeType = 5
    -- respawn
    controller.PlayerState.Killer = nil; victim.dead = false; steps(2); assert(counter.kills == 0)
    choose("br_solo"); steps(8); assert(counter.alive == 40, "who the gas took comes back too"); local before = counter.alive; victim.dead = true
    steps(2); assert(counter.kills == 1 and counter.alive == before, "must count who the player killed, and wait for who comes back")
    now = now + 9; steps(2); assert(not victim.dead and counter.kills == 1, "everybody has one more life"); seat.PlayerState.Killer = null; hit(victim, 150, controller.Pawn)
    victim.dead = true; now = now + 9; steps(2); assert(victim.dead and counter.alive == before - 1, "and only one"); victim.dead = false
    local me, came = controller.Pawn, 0
    me.Multicast_RespawnPlayerWithTransform = function() came, me.bIsDowned = came + 1, false end;
    local held, drops, spot = false, 1, me.K2_GetActorLocation
    me.K2_TeleportTo = function(_, at) spot = function() return at end end
    me.K2_GetActorLocation = function() local at = spot(); return { X = here, Y = 0, Z = at.Z } end
    me.CharacterMovement = obj { IsFalling = function() return drops > 0 end, DisableMovement = function() held = true end, SetMovementMode = function()
        held = false
        if drops > 0 then drops = drops - 1; if drops == 0 then spot = function() return { Z = -9000 } end; end end end }
    gasAt = here; steps(20); assert(came == 0, "the gas must leave the standing player to the game")
    me.bIsDowned = true; steps(4); assert(came == 0 and losses == 0); steps(8); assert(came == 1 and losses == 0 and me.bCanBeDamaged == false, "the player must come back from the gas")
    gasAt = nil; steps(16); assert(me.bCanBeDamaged and not held and drops == 0 and spot().Z > 0, "and be back in reach soon after")
    choose("br_solo_ranked")
    assert(counter.HolyIncense == cityGas and notice.words == "17 SECONDS LEFT", "must tell the time of the red gas"); assert(notice.Sub_Text ~= shownText, "the 00 of the game must go where nobody sees it")
    assert(shots == 0, "soldiers without a target must not shoot"); aim = controller.Pawn; steps(6); assert(shots > 0, "soldiers must shoot who they see")
    local fired = shots; aim.bIsDowned = true; steps(6); assert(shots == fired, "must spare the downed"); aim.bIsDowned = false; aim = nil
    -- blood hunt
    local called = mindOf(6); pawnOf(6).at = { X = here + 9000, Y = 0, Z = 0 }; local steps0 = called.walks; for i = 7, 40 do pawnOf(i).at = { X = here + 90000 + i, Y = 0, Z = 0 } end; for i = 2, 5 do pawnOf(i).at = { X = here + 90000 + i, Y = 0, Z = 0 } end; victim.at = { X = here + 90000, Y = 0, Z = 0 }
    controller.PlayerState.PlayerMasqueradeComponent = obj { IsBloodHunted = function() return controller.hunted end }; controller.hunted = false
    steps(2); assert(called.walks == steps0, "nobody comes without a blood hunt")
    controller.hunted = true; steps(2); assert(called.walks > steps0, "the blood hunt must call the bots nearby")
    pawnOf(6).at.X = here + 1500; steps(3); assert(called.running == fight, "must fight once it gets there"); controller.hunted = false
    controller.Pawn.dead = true; local city = map; steps(4); assert(losses == 1 and summaries == 0, "must show the defeat once"); steps(4); assert(summaries == 1, "must go on to the summary once"); table.remove(commands)
    -- summary
    local id = report:match("id=(m[%d-]+)\n"); for _, line in ipairs { "kills=1", "assists=1", "diableries=0", "damage=450", "place=%d+", "players=40", "archetype=5", "seconds=%d+" } do
        assert(("\n" .. report):find("\n" .. line .. "\n"), "must tell the server " .. line .. " in " .. report) end
    local received, turned = nil, 0
    summaryScreen = obj { GetClass = function() return obj { GetFullName = function() return "WidgetBlueprintGeneratedClass /Game/Summary_C" end } end, CurrentScreenIndex = -1, IsInViewport = function() return true end, IsLastScreen = function(self, out) out.bIsLastScreen = self.CurrentScreenIndex == 2 end,
        Tiger_Match_Stats = { OwnPlayerStats = {}, PlayerMatchStats = { Placement = {} } }, StatsReceived = function(self, stats) received = stats; self.CurrentScreenIndex = 0 end,
        ShowNextSection = function(self) turned = turned + 1; self.CurrentScreenIndex = self.CurrentScreenIndex + 1 end }
    map = "World /Game/Maps/ML_Transfer"; steps(1)
    answer = "id=older\n"; steps(3); assert(not received, "must wait for the answer about this match")
    answer = "id=" .. id .. "\ngained=120\nbefore=200\narchetype_before=50\nlevels=0,0,145,291\nkills=1,0.5,1\nassists=1,1.0,0\nplace=9,12.5,1\ndiableries=0,0.0,0\ndamage=450,300.2,1\n"
    steps(1); local own, shownCards = received.OwnPlayerStats, received.PlayerMatchStats.Stats
    assert(own.PlayerExpBeforeSession == 200 and own.ArchetypeExperienceAccumulated == 120 and own.ArchetypeType == 5 and levelTables[2].ExpLevelRequirements.ExpRequirements[4] == 291)
    assert(#shownCards == 5 and shownCards[3].MatchStatType == 0 and shownCards[3].SeasonAverage == 12.5 and shownCards[1].bIsNewSeasonBest and not shownCards[2].bIsNewSeasonBest)
    steps(1); assert(summaryScreen.bHasMoreScreensToShow and turned == 0); steps(16); assert(turned == 2 and not summaryScreen.bHasMoreScreensToShow, "must show each tab and stop at the last")
    summaryKey({ get = function() return summaryScreen end }); assert(not summaryScreen.bHasMoreScreensToShow, "the next press must leave")
    summaryScreen.CurrentScreenIndex = 1; summaryKey({ get = function() return summaryScreen end }); assert(summaryScreen.bHasMoreScreensToShow, "one press must not count as two")
    local screen = summaryScreen; screen.bHasSkippedElysium = false
    screen["Handle Instant Requeue"] = function(self) self.bHasSkippedElysium = not self.bHasSkippedElysium end
    for _, arrivals in ipairs { 2, 3 } do
        local wanted = not screen.bHasSkippedElysium
        for _ = 1, arrivals do screen["Handle Instant Requeue"](screen); againKey({ get = function() return screen end }) end
        steps(1); assert(screen.bHasSkippedElysium == wanted, "one press must turn the queue once")
    end
    local found = 0; screen.FoundSession = function() found = found + 1 end
    screen.bHasSkippedElysium = true; steps(1); screen.bHasSkippedElysium = false; steps(8); assert(found == 0, "must be able to give up")
    local opened = #commands; screen.bHasSkippedElysium = true; steps(10)
    assert(found == 1 and #commands == opened + 1 and commands[#commands]:find("ML_Prague"), "must go to the next match once"); table.remove(commands)
    summaryScreen, map = nil, city
end
map = "World /Game/ML_Boot"; steps(1); game.LocalPlayers = {}; travel = "hub"; steps(2)
assert(travel and #commands == 3, "must keep the request until the player exists")
game.LocalPlayers[1] = obj { PlayerController = controller }; steps(3)
assert(not travel and #commands == 4 and commands[4] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial", "must travel once")
wins = 0; travel = "prague?Ticket=a-b?CharId=3"; steps(3); assert(commands[5] == "open /Game/Generated/WorldStreaming/ML_Prague_Streamed?game=Tutorial?Ticket=a-b?CharId=3", "must say who is playing")
travel = "hub?Ticket=a;quit"; steps(1); assert(not travel and #commands == 5, "must refuse strange options"); table.remove(commands)
travel = "quit"; steps(1); assert(not travel and #commands == 4, "must ignore unknown maps")
for _, l in ipairs(logs) do assert(not l:find("error"), l) end
io.write("mod: ok\n")
