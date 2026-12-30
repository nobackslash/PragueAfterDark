-- Simulates UE4SS to test the mod flow without the game. Usage: lua mod/test.lua
local folder = arg[0]:match("^(.*)[/\\]") or "."
local map, commands, tutorials, bots = "World /Game/ML_Boot", {}, 0, 0
local now, loop, keys, queue, logs = 1000, nil, {}, {}, {}
local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local null = { IsValid = function() return false end }
local viewport = obj { MaxSplitscreenPlayers = 4 }
local controller = obj { Pawn = null }
local game = obj { LaunchTutorialNative = function() tutorials = tutorials + 1 end, LocalPlayers = {} }

local moved, removed, minds = 0, 0, {}
local tutorialMode = true
local fight = obj { GetFullName = function() return "B_AIPlayer" end }
local function newMind()
    local mind = obj { BehaviorTree = fight, RunBehaviorTree = function(self, tree) self.running = tree; return true end }
    minds[#minds + 1] = mind
    return mind
end
local pistol, weapons, equipped, gases = obj(), 0, 0, 0
local state = { HolyIncense = null }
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
        return obj { SetActorHiddenInGame = function(self, hidden) self.hidden = hidden end, SetActorEnableCollision = function() end }
    end,
}
local mode = obj {
    IsA = function() return tutorialMode end,
    SpawnTutorialBot = function()
        bots = bots + 1
        local combat = obj { GetDefaultRangedItem = function() return pistol end, GetDefaultRangedStartingAmmo = function() return 36 end }
        local inventory = obj { AddToInventory = function(_, item, _, count) assert(item == pistol and count == 36); weapons = weapons + 1 end }
        local pawn = obj { CombatComponent = combat, InventoryComponent = inventory, K2_TeleportTo = function(_, spot) assert(spot.X and spot.Z == 100); moved = moved + 1; return true end }
        game.LocalPlayers[#game.LocalPlayers + 1] = obj { PlayerController = obj {
            Pawn = pawn, LocalAIController = newMind(),
            EquipWeaponForSlot = function() equipped = equipped + 1; return true end,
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
LoopAsync = function(_, f) loop = f end
StaticFindObject = function() return obj() end
RegisterKeyBind = function(k, f) keys[k] = f end
Key = { F1 = 1, F2 = 2, F3 = 3, F4 = 4, F5 = 5 }
local travel = nil  -- contents of the request file
io.open = function() return travel and { read = function() return travel end, close = function() end } end
os.remove = function() travel = nil end
dofile(folder .. "/PragueAfterDark/Scripts/main.lua")

local function flush() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
local function steps(n) for _ = 1, n do now = now + 2; assert(loop() == false); flush() end end
local function press(k) keys[k](); flush() end

for _ = 1, 20 do now = now + 2; loop() end
assert(#queue == 1, "must not pile up steps while loading"); flush()
steps(60); assert(tutorials == 0 and #commands == 0, "must leave the login alone")
press(4); assert(#commands == 0, "must wait for the player")
game.LocalPlayers[1] = obj { PlayerController = controller, ViewportClient = viewport }
press(5); assert(tutorials == 1)
press(4); assert(commands[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial")
press(1); assert(commands[2] == "open /Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial")
map = "World /Game/ML_Prague"
game.LocalPlayers[2] = obj { PlayerController = obj { Pawn = obj(), LocalAIController = newMind() } }
steps(3); assert(not minds[1].running and moved == 0, "must leave the tutorial's own bots alone")
game.LocalPlayers[2] = nil; minds = {}
map = "World /Game/Gym_BotArena"; steps(5); assert(bots == 0, "must wait for the pawn")
controller.Pawn = obj { K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end }; steps(9); assert(bots == 5, "must add bots once")
assert(viewport.MaxSplitscreenPlayers == 32, "must make room for the bots")
assert(moved == 5, "must place each bot once")
for _, m in ipairs(minds) do assert(m.running == fight, "must give each bot the fighting behavior") end
assert(weapons == 5 and equipped == 5, "must arm each bot once")
assert(gases == 1 and state.HolyIncense.hidden, "must create the hidden red gas")
press(2); steps(2); assert(bots == 10 and weapons == 10)
assert(gases == 1, "must keep the red gas that exists")
tutorialMode = false; press(2); assert(bots == 10, "other game modes cannot add bots"); tutorialMode = true
press(3); assert(commands[3] == "open /Game/Generated/WorldStreaming/ML_Prague_Streamed?game=Tutorial")
assert(removed == 10 and #game.LocalPlayers == 1, "bots must leave before the map changes")
game.LocalPlayers[1] = nil; travel = "hub"; steps(2)
assert(travel and #commands == 3, "must keep the request until the player exists")
game.LocalPlayers[1] = obj { PlayerController = controller }; steps(3)
assert(not travel and #commands == 4 and commands[4] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial", "must travel once")
travel = "quit"; steps(1); assert(not travel and #commands == 4, "must ignore unknown maps")
for _, l in ipairs(logs) do assert(not l:find("error"), l) end
io.write("mod: ok\n")
