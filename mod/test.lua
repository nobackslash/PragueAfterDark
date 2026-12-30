-- Simulates UE4SS to test the mod flow without the game. Usage: lua mod/test.lua
local folder = arg[0]:match("^(.*)[/\\]") or "."
local map, movie, commands, tutorials, bots = "World /Game/ML_Boot", true, {}, 0, 0
local now, loop, keys, queue, logs = 1000, nil, {}, {}, {}
local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local null = { IsValid = function() return false end }
local controller = obj { Server_SpawnBots = function(_, n) bots = bots + n end, Pawn = null }
local game = obj { LaunchTutorialNative = function() tutorials = tutorials + 1 end, LocalPlayers = {} }

package.preload.UEHelpers = function()
    return {
        GetWorld = function() return obj { GetFullName = function() return map end } end,
        GetKismetSystemLibrary = function()
            return obj { ExecuteConsoleCommand = function(_, _, c) commands[#commands + 1] = c end }
        end,
        GetGameInstance = function() return game end,
    }
end
print = function(s) logs[#logs + 1] = s end
os.time = function() return now end
FindFirstOf = function() return movie and obj() or nil end
ExecuteInGameThread = function(f) queue[#queue + 1] = f end
LoopAsync = function(_, f) loop = f end
RegisterKeyBind = function(k, f) keys[k] = f end
Key = { F1 = 1, F2 = 2, F3 = 3, F4 = 4 }
dofile(folder .. "/PragueAfterDark/Scripts/main.lua")

local function flush() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
local function steps(n) for _ = 1, n do now = now + 2; assert(loop() == false); flush() end end
local function press(k) keys[k](); flush() end

for _ = 1, 20 do now = now + 2; loop() end
assert(#queue == 1, "must not pile up steps while loading"); flush()
steps(20); assert(tutorials == 0, "must not start during the movie")
movie = false; steps(1); assert(tutorials == 1, "must start after the movie")
steps(5); assert(tutorials == 1 and #commands == 0, "must not repeat or skip the tutorial")
map = "World /Game/ML_Prague"; steps(2)
map = "World /Game/ML_Boot"; steps(15); assert(#commands == 0, "must let the game log in")
steps(15); assert(#commands == 0, "must wait for the player")
game.LocalPlayers[1] = obj { PlayerController = controller }
steps(5); assert(#commands == 1 and commands[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial")
map = "World /Game/ML_Elysium"; steps(10); assert(#commands == 1 and bots == 0)
press(1); assert(commands[2] == "open /Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial")
map = "World /Game/Gym_BotArena"; steps(5); assert(bots == 0, "must wait for the pawn")
controller.Pawn = obj(); steps(5); assert(bots == 5, "must add bots once")
press(2); assert(bots == 10)
press(3); assert(commands[3] == "open /Game/Generated/WorldStreaming/ML_Prague_Streamed")
for _, l in ipairs(logs) do assert(not l:find("error"), l) end
io.write("mod: ok\n")
