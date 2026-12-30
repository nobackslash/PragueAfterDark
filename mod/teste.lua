-- Simula o UE4SS para testar o roteiro do mod sem o jogo. Uso: lua mod/teste.lua
local pasta = arg[0]:match("^(.*)[/\\]") or "."
local mapa, filme, controle, comandos, tutoriais = "World /Game/ML_Boot", true, false, {}, 0
local laco, tecla
local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local nulo = { IsValid = function() return false end }

package.preload.UEHelpers = function()
    return {
        GetWorld = function() return obj { GetFullName = function() return mapa end } end,
        GetPlayerController = function() return controle and obj() or nulo end,
        GetKismetSystemLibrary = function()
            return obj { ExecuteConsoleCommand = function(_, _, c) comandos[#comandos + 1] = c end }
        end,
        GetGameInstance = function()
            return obj { LaunchTutorialNative = function() tutoriais = tutoriais + 1 end }
        end,
    }
end
print = function() end
FindFirstOf = function() return filme and obj() or nil end
ExecuteInGameThread = function(f) f() end
LoopAsync = function(_, f) laco = f end
RegisterKeyBind = function(_, f) tecla = f end
Key = { F1 = 1 }
dofile(pasta .. "/PragueAfterDark/Scripts/main.lua")

local function passos(n) local fim; for _ = 1, n do fim = laco() end; return fim end
passos(20); assert(tutoriais == 0, "não iniciar durante o filme")
filme = false; passos(1); assert(tutoriais == 1, "iniciar após o filme")
passos(5); assert(tutoriais == 1 and #comandos == 0, "não repetir nem pular o tutorial")
mapa = "World /Game/ML_Prague"; passos(2)
mapa = "World /Game/ML_Boot"; passos(2); assert(#comandos == 0, "esperar o controle do jogador")
controle = true
assert(passos(1) == true, "encerrar o relógio ao chegar ao hub")
assert(#comandos == 1 and comandos[1] == "open /Game/Maps/Elysium/ML_Elysium?game=Tutorial")
tecla(); assert(comandos[2] == "open /Game/Maps/BenchmarkLevels/Gym_BotArena?game=Tutorial")
io.write("mod: ok\n")
