-- PragueAfterDark: conduz o jogo offline até o hub e as arenas (roda no UE4SS).
--   abertura -> tutorial -> hub (Elysium) -> F1 abre a arena com bots
-- As funções do jogo só são chamadas na thread dele, em cada passo do relógio.

local UEHelpers = require("UEHelpers")

local INTERVALO_MS = 2000
local ESPERA_MINIMA = 15    -- segundos na abertura antes de iniciar o tutorial
local ESPERA_MAXIMA = 60    -- segue mesmo que o filme ainda apareça como ativo
local OPCOES = "?game=Tutorial"
local MAPAS = {
    hub = "/Game/Maps/Elysium/ML_Elysium",
    arena = "/Game/Maps/BenchmarkLevels/Gym_BotArena",
}

local etapa = "abertura"    -- abertura -> tutorial -> livre
local segundos = 0
local viuPraga = false
local ultimoMapa = nil

local function log(texto) print("[PragueAfterDark] " .. texto .. "\n") end

local function valido(objeto) return objeto ~= nil and objeto:IsValid() end

local function mapaAtual()
    local mundo = UEHelpers.GetWorld()
    return valido(mundo) and mundo:GetFullName():lower() or ""
end

local function abrir(nome)
    local mundo, jogador = UEHelpers.GetWorld(), UEHelpers.GetPlayerController()
    local sistema = UEHelpers.GetKismetSystemLibrary()
    if not (valido(mundo) and valido(jogador) and valido(sistema)) then
        log("ainda não dá para abrir: " .. nome)
        return false
    end
    log("abrindo: " .. nome)
    sistema:ExecuteConsoleCommand(mundo, "open " .. MAPAS[nome] .. OPCOES, jogador)
    return true
end

local function iniciarTutorial()
    local jogo = UEHelpers.GetGameInstance()
    if not valido(jogo) then return false end
    log("iniciando o tutorial")
    jogo:LaunchTutorialNative()
    return true
end

local function passo()
    local mapa = mapaAtual()
    if mapa ~= ultimoMapa then
        ultimoMapa = mapa
        log("mapa: " .. mapa)
    end
    local naAbertura = mapa:find("ml_boot", 1, true) ~= nil

    if etapa == "abertura" and naAbertura then
        segundos = segundos + INTERVALO_MS / 1000
        local filme = valido(FindFirstOf("TBP_UI_MoviePlayer_C"))
        local pronto = segundos >= ESPERA_MINIMA and not filme
        if (pronto or segundos >= ESPERA_MAXIMA) and iniciarTutorial() then
            etapa = "tutorial"
        end
    elseif etapa == "tutorial" then
        viuPraga = viuPraga or mapa:find("ml_prague", 1, true) ~= nil
        -- O fim do tutorial devolve o jogo à abertura.
        if viuPraga and naAbertura and abrir("hub") then
            etapa = "livre"
        end
    end
end

local function protegido(funcao, ...)
    local ok, erro = pcall(funcao, ...)
    if not ok then log("erro: " .. tostring(erro)) end
end

LoopAsync(INTERVALO_MS, function()
    ExecuteInGameThread(function() protegido(passo) end)
    return etapa == "livre"  -- true encerra o relógio
end)

RegisterKeyBind(Key.F1, function()
    ExecuteInGameThread(function() protegido(abrir, "arena") end)
end)

log("carregado (F1 = arena com bots)")
