-- Simulates UE4SS to test the mod flow without the game. Usage: lua mod/test.lua
local folder = arg[0]:match("^(.*)[/\\]") or "."
local map, movie, controller, commands, tutorials = "World /Game/ML_Boot", true, false, {}, 0
local loop, key
local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local null = { IsValid = function() return false end }

package.preload.UEHelpers = function()
    return {
        GetWorld = function() return obj { GetFullName = function() return map end } end,
        GetPlayerController = function() return controller and obj() or null end,
        GetKismetSystemLibrary = function()
            return obj { ExecuteConsoleCommand = function(_, _, c) commands[#commands + 1] = c end }
        end,
        GetGameInstance = function()
            return obj { LaunchTutorialNative = function() tutorials = tutorials + 1 end }
        end,
    }
end
print = function() end
FindFirstOf = function() return movie and obj() or nil end
ExecuteInGameThread = function(f) f() end
LoopAsync = function(_, f) loop = f end
RegisterKeyBind = function(_, f) key = f end
Key = { F1 = 1 }
dofile(folder .. "/PragueAfterDark/Scripts/main.lua")

local function steps(n) local last; for _ = 1, n do last = loop() end; return last end
steps(20); assert(tutorials == 0, "must not start during the movie")
movie = false; steps(1); assert(tutorials == 1, "must start after the movie")
steps(5); assert(tutorials == 1 and #commands == 0, "must not repeat or skip the tutorial")
map = "World /Game/ML_Prague"; steps(2)
map = "World /Game/ML_Boot"; steps(2); assert(#commands == 0, "must wait for the player controller")
controller = true
assert(steps(1) == true, "must stop the timer once at the hub")
assert(#commands == 1 and commands[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial")
key(); assert(commands[2] == "open /Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial")
io.write("mod: ok\n")
