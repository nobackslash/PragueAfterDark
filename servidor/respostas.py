"""O que o servidor responde a cada pedido do jogo.

Os nomes de campos vêm dos textos do executável do jogo e da INTLCore.dll (login).
Pedido sem regra recebe um "Ok" vazio e aparece no log como SEM REGRA.
"""
import hashlib
import json
import time
from urllib.parse import parse_qs

JOGADOR = "local-player-1"  # até descobrirmos como o jogo envia o SteamID
NOME = "Jogador"
TOKEN = "token-local"
UM_ANO = 365 * 24 * 3600
PORTA_QOS = 3074
CANAL_STEAM, CANAL_SHARKMOB = 21, 25

# ETigerPowerKitType, sem None, Count e o não lançado Epsilon01.
ARQUETIPOS = ("Veteran", "Outlaw", "Siren", "Nightingale",
              "Animalist", "Technocrat", "Ventrue01", "Ventrue02")

APARENCIA = {
    "PersistentAppearance": {"OutfitConfig": "", "OutfitId": 0, "HoodieIndex": 0},
    "BodyType": "Male",
    "EmoteIds": [],
    **dict.fromkeys((
        "HeadId", "SkinColorIndex", "HairId", "HairColorId", "EyeColorId", "TattooId",
        "FacePaintId", "HeadgearId", "EyewearId", "PiercingSetId", "EyebrowShapeId",
        "EyebrowColorId", "BeardId", "BeardColorId", "BodyTypeModifierId"), 0),
}

DOCUMENTOS_LEGAIS = ("Eula", "ExportGate", "ExportGateDenied", "PrivacyPolicy", "Newsletter",
                     "NewsletterKorea", *(f"KoreaSpecial{n}" for n in range(1, 6)))


def ok(**campos):
    return {"Ok": True, "Retryable": False, "Error": "", **campos}


# ---- Jogador ----

def personagem(slot):
    return {
        "UniqueCharacterID": {"SlotIndex": slot},
        "Data": {"ArchetypeType": ARQUETIPOS[slot], "CharacterAppearance": APARENCIA,
                 "SelectedPerks": []},
        "LastUsedAt": 0,
    }


def jogador(perfil):
    return ok(
        Transactional={
            "SeasonId": 0,
            "SeasonLevel": 1,
            "SeasonLevelExp": 0,
            "SeasonPlacementExpBonusPercentage": 0,
            "InventoryItems": [],
            "Outfits": [],
            "ArchetypeData": [],
            "Rating": 0.0,
            "PremiumCurrencyBalance": perfil["moeda_premium"],
            "PlayerLevel": perfil["nivel"],
            # Hipótese: é o XP dentro do nível, não o total.
            "PlayerLevelExp": perfil["xp_no_nivel"],
        },
        Data=json.dumps(personagem(0)),
        CardData="0 0 0",
        Banned=False, BanReason=0, BanEndsAt="",
        Muted=False, MutedReason=0, MutedEndsAt="",
    )


def personagens(resto):
    if not resto:
        return ok(Characters=[personagem(i) for i in range(len(ARQUETIPOS))])
    slot = resto.split("/")[0]
    if slot.isdecimal() and int(slot) < len(ARQUETIPOS):
        return ok(Character=personagem(int(slot)))
    return None


# ---- Sessão e configurações ----

def regioes():
    servidor = {"PingServerIpV4": "127.0.0.1", "PingServerPort": PORTA_QOS}
    return ok(AvailableRegions=[
        {"RegionId": "local", "RegionName": "Local", "PingServers": [servidor]}])


def modos_de_jogo():
    return ok(Active=True, GameModes=[{
        "Id": "br_solo", "SessionType": "Match", "Active": True, "MapId": 3, "TeamSize": 1,
        "PlayerLevelRequirement": 0, "EnterDownedSetting": 0,
        "AutofillEnabled": True, "RefillEnabled": True, "Difficulty": 1,
    }])


def temporada():
    inicio, fim = "2024-01-01T00:00:00.000Z", "2099-01-01T00:00:00.000Z"
    config = {
        "SeasonId": 0,
        "SeasonStartDate": inicio, "SeasonEndDate": fim,
        "BattlepassStartDate": inicio, "BattlepassEndDate": fim,
        "BattlePassItemId": "Battlepass:Season0", "BattlepassBannerTexture": "",
        "DefaultVendorSubLevelName": "SL_Elysium_Vendor",
        "SoftCurrencyMatchRewardItemId": "Currency:Soft",
        "SoftCurrencyMatchRewardMultiplier": 1.0,
        **{campo: {} for campo in ("SoftCurrencyPlacementBonus", "DailyChallengeExpReward",
                                   "PersistentDailyChallengeTokenReward")},
        **{campo: [] for campo in (
            "BattlepassRewards", "FreeRewards", "PlayerLevelRewards", "ArchetypeLevelRewards",
            "PlayerExpRequirements", "ArchetypeExpRequirements", "SeasonExpRequirements",
            "PlayerExperiences", "SeasonExperiences", "DailyRewards", "WeeklyChallenges",
            "SpecialItemPrices")},
    }
    # Não sabemos se o jogo lê a configuração na raiz ou dentro de SeasonConfig.
    return ok(SeasonConfig=config, **config)


# ---- Login (INTL SDK) ----

def conta(canal, info="{}", vinculos="[]"):
    validade = int(time.time()) + UM_ANO
    return {
        **dict.fromkeys(("openid", "open_id", "uid", "uuid", "sacc_uid",
                         "channel_uid", "channel_openid", "auth_channel_uid"), JOGADOR),
        **dict.fromkeys(("token", "account_token", "sacc_token", "idtoken", "backuptoken"), TOKEN),
        **dict.fromkeys(("expire", "expire_time", "token_expire_time"), validade),
        **dict.fromkeys(("channelid", "channel_id", "channelID", "account_plat_type"), canal),
        **dict.fromkeys(("user_name", "nick_name"), NOME),
        **dict.fromkeys(("picture_url", "birthday", "pf", "pf_key", "legal_doc", "confirm_code"), ""),
        **dict.fromkeys(("gender", "del_account_status", "first_login", "is_receive_email",
                         "can_bind", "confirm_code_expire_time"), 0),
        **dict.fromkeys(("is_register", "isset_pwd", "username_available"), 1),
        **dict.fromkeys(("privacy_policy", "terms_of_service"), "-"),
        **dict.fromkeys(("privacy_update_time", "terms_update_time"), -1),
        "channel": "Steam" if canal == CANAL_STEAM else "Sharkmob",
        "reg_channel_dis": "Windows",
        "need_name_auth": False,
        "channel_info": info,
        "bind_list": vinculos,
    }


def configuracao_sdk():
    conf = {
        "ACCOUNT_APP_ID": "a4474e1348e38ae13ddee77123621ccd",
        "ACCOUNT_URL": "https://lonelyfish-pass.intlgame.com",
        "GAME_ID": "28000",
        "INTL_URL": "https://lonelyfish.intlgame.com",
        "autoLoginFlags": "1",
        "sdk_auto_login": "1",
    }
    # O SDK recusa a configuração se o MD5 de chave+valor, em ordem, não bater.
    texto = "".join(chave + conf[chave] for chave in sorted(conf))
    return {"conf": conf, "conf_sig": hashlib.md5(texto.encode()).hexdigest(),
            "conf_version": str(int(time.time()))}


def login(caminho, query):
    acao = caminho.rsplit("/", 1)[-1]
    if acao in ("login", "loginwithcode", "register", "modify", "account_modify"):
        dados = conta(CANAL_SHARKMOB)
        dados["account"] = dict(dados)
    elif acao in ("query_map", "build_map"):
        vinculo = {"channelid": CANAL_STEAM, "channel": "Steam", "openid": JOGADOR}
        dados = {"need_auth": False, **conta(CANAL_STEAM, vinculos=json.dumps([vinculo]))}
    elif acao == "get_conf":
        dados = configuracao_sdk()
    elif acao == "ip2country":
        dados = {"country": "Brazil", "country_code": "BR", "city": "", "ip": "127.0.0.1"}
    elif acao == "sendcode":
        dados = {**dict.fromkeys(("verify_code", "confirm_code", "code"), "123456"),
                 "code_type": 1, "confirm_code_expire_time": 3600}
    elif acao == "usernamestatus":
        dados = {"status": 1}
    elif acao == "registerstatus":
        dados = {"is_register": False}
    else:
        dados = {}  # inclui auto_login: sem conta, o SDK deve seguir para o login normal
    # O SDK confere se a resposta repete o "seq" do pedido.
    seq = parse_qs(query).get("seq")
    if seq:
        dados["seq"] = seq[0]
    return {"ret": 0, "ret_code": 0, "ret_msg": "success", **dados}


# ---- Rotas ----

# Aceitas sem dados: telemetria, presença, grupos, loja e chaves de recursos.
SEM_DADOS = ("/telemetry", "/28000/", "/presence", "/party", "/friend", "/store",
             "/currency", "/featureswitch", "/config")


def responder(caminho, query, perfil):
    """Devolve (resposta, conhecida). Texto puro é devolvido como str."""
    r = _responder(caminho, query, perfil)
    if r is not None:
        return r, True
    # Gravações do jogador ainda não tratadas recebem o estado atual.
    if caminho.startswith(("/player/", "/playerdata/player/")):
        return jogador(perfil), False
    return ok(), False


def _responder(caminho, query, perfil):
    if caminho.startswith(("/v2/", "/account")):
        return login(caminho, query)
    if caminho.startswith("/Legal/"):
        if caminho.startswith("/Legal/versions.json"):
            return json.dumps(dict.fromkeys(DOCUMENTOS_LEGAIS, "1"))
        return "Documento local.\n"

    # O serviço de dados do jogador pode vir com ou sem o prefixo /playerdata.
    c = caminho[len("/playerdata"):] if caminho.startswith("/playerdata/") else caminho
    c = c.rstrip("/")
    if c == "/health":
        return ok(Service="PragueAfterDark")
    if c == "/player":
        return jogador(perfil)
    if c == "/player/characters" or c.startswith("/player/characters/"):
        return personagens(c[len("/player/characters"):].strip("/"))
    if c == "/player/premiumcurrency/balance":
        return ok(Balance=perfil["moeda_premium"])
    if c.startswith("/tickets"):
        return ok(PlayerId=JOGADOR, SharkmobUserId=JOGADOR, PlayerName=NOME, Channel=0,
                  PlayerPlatform=0)
    if c.startswith("/gameClientVersion/"):
        return ok(VersionIsValid=True)
    if c.startswith("/seasonConfigs"):
        return temporada()
    if c.startswith("/loginqueue/"):
        return ok(Token=TOKEN, EstimatedTimeInSeconds=0)
    if c.startswith("/session/regions/"):
        return regioes()
    if c.startswith("/config/configuration/gamemodes"):
        return modos_de_jogo()
    if c.startswith("/config/configuration/eventConfigs"):
        return ok(EventConfigs=[])
    if c.startswith("/friend/friends/getSharkmobAccountIds"):
        return ok(PlayerIds=[])
    if c.startswith("/friend/friends"):
        return ok(Friends=[])
    if c.startswith("/friend/invites"):
        return ok(Invites=[])
    if c.startswith(SEM_DADOS):
        return ok()
    return None
