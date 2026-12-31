"""What the server answers to each request from the game.

Field names come from the strings in the game executable and in INTLCore.dll (login).
Requests without a rule get an empty "Ok" and show up in the log as NO RULE.
"""
import hashlib
import json
import time
from pathlib import Path
from urllib.parse import parse_qs

import texts
from profiles import level_from_xp

PLAYER = "local-player-1"  # until we learn how the game sends the SteamID
PLAYER_NAME = "Player"
TOKEN = "local-token"
ONE_YEAR = 365 * 24 * 3600
QOS_PORT = 3074
# Codes of the game's cosmetics that not everyone has. Perks, currencies and battle passes stay out.
COSMETICS = (Path(__file__).resolve().parent / "cosmetics.txt").read_text("ascii").split()
ASSETS = Path(__file__).resolve().parent / "assets"
# Nothing answers HTTPS here: this only keeps the login library away from the internet.
LOCAL_HTTPS = "https://127.0.0.1:8080"
STEAM_CHANNEL, SHARKMOB_CHANNEL = 21, 25

# ETigerPowerKitType, from 1 to 8. None is 0; 9 is the unreleased Epsilon01.
ARCHETYPES = ("Veteran", "Outlaw", "Siren", "Nightingale",
              "Animalist", "Technocrat", "Ventrue01", "Ventrue02")

LOCAL_IP = {"PublicIpv4": "127.0.0.1", "PublicIpv6": ""}


def ok(**fields):
    return {"Ok": True, "Retryable": False, "Error": "", **fields}


# ---- Player ----

def character(number, profile):
    saved = profile["characters"].get(number, {"data": None, "last_used": 0})
    # With an empty appearance, the game fills in the archetype's starter look.
    # PersistentAppearance must be there: the game crashes when it is missing.
    data = {"ArchetypeType": f"ETigerPowerKitType::{ARCHETYPES[number - 1]}",
            "CharacterAppearance": {"PersistentAppearance": {}}, "SelectedPerks": []}
    return {"CharacterId": number, "Data": saved["data"] or json.dumps(data), "LastUsedAt": saved["last_used"]}


def last_character(profile):
    """Number of the character used last; the first one in a new account."""
    used = {number: c["last_used"] for number, c in profile["characters"].items() if c["last_used"]}
    return max(used, key=used.get, default=1)


def _field(data, name):
    """The game writes "characterData" where its own structures say "CharacterData"."""
    if isinstance(data, dict):
        return next((v for k, v in data.items() if k.lower() == name.lower()), None)


def character_update(path, body):
    """Return (number, action, data) if the request changes a character. The action is "data" or "lastUse"."""
    parts = path.rstrip("/").split("/")[-4:]
    if len(parts) != 4 or parts[:2] != ["player", "characters"] or not parts[2].isdecimal():
        return None
    number, action = int(parts[2]), parts[3]
    if not 1 <= number <= len(ARCHETYPES):
        return None
    if action == "lastUse":
        return number, action, None
    try:
        data = _field(json.loads(body), "CharacterData")
    except ValueError:
        return None
    # A character without PersistentAppearance would crash the game at the next login.
    looks = _field(_field(data, "CharacterAppearance"), "PersistentAppearance")
    if action == "data" and isinstance(looks, dict) and _field(data, "ArchetypeType"):
        return number, action, data
    return None


def player(profile):
    return ok(
        Transactional={
            "Version": 1,
            "SeasonId": 0,
            "SeasonLevel": 1,
            "SeasonLevelExp": 0,
            "SeasonPlacementExpBonusPercentage": 0,
            # Assumption: Exp is the XP into the level, not the total, and these are the archetypes' names.
            "GenericExps": {
                "player": {"Level": profile["level"], "Exp": profile["level_xp"]},
                **{f"Arch_{number}": dict(zip(("Level", "Exp"), level_from_xp(xp)))
                   for number, xp in profile["archetype_xp"].items()}},
            "InventoryItems": dict.fromkeys(COSMETICS, 1),
            "CustomizationConfigs": {},
            "Rating": 0.0,
            "RankPoints": 0,
            "PremiumCurrencyBalance": profile["premium_currency"],
        },
        Data="{}",
        CardData="{}",  # must be JSON; without the card ids the game uses its defaults
        Banned=False, BanReason=0, BanEndsAt="",
        Muted=False, MutedReason=0, MutedEndsAt="",
    )


def characters(rest, profile):
    if not rest:
        return ok(Characters=[character(i + 1, profile) for i in range(len(ARCHETYPES))])
    number = rest.split("/")[0]
    if number.isdecimal() and 1 <= int(number) <= len(ARCHETYPES):
        return ok(Character=character(int(number), profile))
    return None


# ---- Session and configuration ----

def regions():
    server = {"PingServerIpV4": "127.0.0.1", "PingServerPort": QOS_PORT}
    return ok(AvailableRegions=[
        {"RegionId": "local", "RegionName": "Local", "PingServers": [server]}])


# In the order of the screen. The game itself locks the ones that ask for a level nobody has.
GAME_MODES = (("br_solo", 1, True), ("br_solo_ranked", 1, True), ("br_trio", 3, False), ("br_duo", 2, False), ("tdm", 8, False))
UNREACHABLE_LEVEL = 1001
DEFAULT, RANKED = 0, 1  # ETigerMatchMode


def game_mode(name, group, ready):
    title, body = texts.mode_texts(name)
    level = {"Min": 0, "Max": 1000} if ready else {"Min": UNREACHABLE_LEVEL, "Max": UNREACHABLE_LEVEL}
    return {
        "Id": name,
        "Active": {"Start": "2024-01-01 00:00:00", "End": "2099-01-01 00:00:00"},
        "Hidden": False,
        "Name": title,
        "Body": body,
        "TileUrl": "",
        "PlayerCount": {"Min": 1, "Max": 1},
        "PlayerLevelRequirement": level,
        "GroupMode": 0,
        "GroupSize": group,  # with 0 the game locks the mode: "group too big"
        "MatchMode": RANKED if name.endswith("_ranked") else DEFAULT,
        "MatchmakingPlatform": 0,
        "DsSettings": {"Botfilling": {"AutofillEnabled": True, "RefillEnabled": True, "Difficulty": 1}},
    }


def game_modes():
    branch = {"SeasonId": 0, "Revision": 1, "IsDefault": True, "Name": "local",
              "GameModes": [game_mode(*mode) for mode in GAME_MODES]}
    return ok(AlreadyOnLatestRevision=False, Config=json.dumps(branch))


def season():
    start, end = "2024-01-01T00:00:00.000Z", "2099-01-01T00:00:00.000Z"
    config = {"Id": 0, "SeasonStartDate": start, "SeasonEndDate": end,
              "BattlepassStartDate": start, "BattlepassEndDate": end}  # no rewards yet
    now = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime())
    return ok(Config=json.dumps(config), CurrentDateTime=now, **LOCAL_IP)


# ---- Login (INTL SDK) ----

def account(channel, info="{}", bindings="[]"):
    expires = int(time.time()) + ONE_YEAR
    return {
        **dict.fromkeys(("openid", "open_id", "uid", "uuid", "sacc_uid",
                         "channel_uid", "channel_openid", "auth_channel_uid"), PLAYER),
        **dict.fromkeys(("token", "account_token", "sacc_token", "idtoken", "backuptoken"), TOKEN),
        **dict.fromkeys(("expire", "expire_time", "token_expire_time"), expires),
        **dict.fromkeys(("channelid", "channel_id", "channelID", "account_plat_type"), channel),
        **dict.fromkeys(("user_name", "nick_name"), PLAYER_NAME),
        **dict.fromkeys(("picture_url", "birthday", "pf", "pf_key", "legal_doc", "confirm_code"), ""),
        **dict.fromkeys(("gender", "del_account_status", "first_login", "is_receive_email",
                         "can_bind", "confirm_code_expire_time"), 0),
        **dict.fromkeys(("is_register", "isset_pwd", "username_available"), 1),
        **dict.fromkeys(("privacy_policy", "terms_of_service"), "-"),
        **dict.fromkeys(("privacy_update_time", "terms_update_time"), -1),
        "channel": "Steam" if channel == STEAM_CHANNEL else "Sharkmob",
        "reg_channel_dis": "Windows",
        "need_name_auth": False,
        "channel_info": info,
        "bind_list": bindings,
    }


def sdk_config():
    conf = {
        "ACCOUNT_APP_ID": "a4474e1348e38ae13ddee77123621ccd",
        "ACCOUNT_URL": LOCAL_HTTPS,
        "GAME_ID": "28000",
        "INTL_URL": LOCAL_HTTPS,
        "autoLoginFlags": "1",
        "sdk_auto_login": "1",
    }
    # The SDK rejects the config unless this MD5 of sorted key+value pairs matches.
    text = "".join(key + conf[key] for key in sorted(conf))
    return {"conf": conf, "conf_sig": hashlib.md5(text.encode()).hexdigest(),
            "conf_version": str(int(time.time()))}


def login(path, query):
    action = path.rsplit("/", 1)[-1]
    if action in ("login", "loginwithcode", "register", "modify", "account_modify"):
        data = account(SHARKMOB_CHANNEL)
        data["account"] = dict(data)
    elif action in ("query_map", "build_map"):
        binding = {"channelid": STEAM_CHANNEL, "channel": "Steam", "openid": PLAYER}
        data = {"need_auth": False, **account(STEAM_CHANNEL, bindings=json.dumps([binding]))}
    elif action == "get_conf":
        data = sdk_config()
    elif action == "ip2country":
        data = {"country": "Brazil", "country_code": "BR", "city": "", "ip": "127.0.0.1"}
    elif action == "sendcode":
        data = {**dict.fromkeys(("verify_code", "confirm_code", "code"), "123456"),
                "code_type": 1, "confirm_code_expire_time": 3600}
    elif action == "usernamestatus":
        data = {"status": 1}
    elif action == "registerstatus":
        data = {"is_register": False}
    else:
        data = {}  # includes auto_login: with no account, the SDK should fall back to a normal login
    # The SDK checks that the response repeats the request's "seq".
    seq = parse_qs(query).get("seq")
    if seq:
        data["seq"] = seq[0]
    return {"ret": 0, "ret_code": 0, "ret_msg": "success", **data}


# ---- Routes ----

# Accepted without data: telemetry, presence, parties, store and feature switches.
NO_DATA = ("/telemetry", "/28000/", "/presence", "/party", "/friend", "/store",
           "/currency", "/featureswitch", "/config")


def respond(path, query, profile):
    """Return (response, known). Plain text is returned as str, a PNG image as bytes."""
    r = _route(path, query, profile)
    if r is not None:
        return r, True
    # Player updates we do not handle yet get the current state.
    if path.startswith(("/player/", "/playerdata/player/")):
        return player(profile), False
    return ok(), False


def _route(path, query, profile):
    if path.startswith(("/v2/", "/account")):
        return login(path, query)
    if path.startswith("/Legal/"):
        if path.startswith("/Legal/versions.json"):
            return json.dumps(dict.fromkeys(texts.LEGAL_DOCUMENTS, texts.LEGAL_VERSION))
        parts = path.split("/")  # /Legal/Eula/pt-BR.txt
        return texts.legal(parts[2], parts[-1])
    if path == "/promo/promo_config.json":
        return texts.popup()
    if path == "/promo/welcome.png":
        return (ASSETS / "welcome.png").read_bytes()

    # Player data requests may come with or without the /playerdata prefix.
    c = path[len("/playerdata"):] if path.startswith("/playerdata/") else path
    c = c.rstrip("/")
    if c == "/health":
        return ok(Service="PragueAfterDark")
    if c == "/player":
        return player(profile)
    if c == "/player/characters" or c.startswith("/player/characters/"):
        return characters(c[len("/player/characters"):].strip("/"), profile)
    if c == "/player/premiumcurrency/balance":
        return ok(Balance=profile["premium_currency"])
    if c == "/tickets/getPlayerInfo":
        return ok(PlayerId=PLAYER, SharkmobUserId=PLAYER, PlayerName=PLAYER_NAME, Channel=0)
    if c == "/tickets":  # the login itself; the game refuses it if any of these is empty or zero
        return ok(Ticket=TOKEN, PlayerId=PLAYER, SharkmobUserName=PLAYER_NAME,
                  DesiredRefreshIntervalMinutes=60.0)
    if c.startswith("/gameClientVersion/"):
        return ok(VersionIsValid=True, **LOCAL_IP)
    if c.startswith("/seasonConfigs"):
        return season()
    if c.startswith("/loginqueue/"):
        return ok(Token=TOKEN, EstimatedTimeInSeconds=0)
    if c == "/matchmakingData/token":
        return ok(MatchmakingDataToken=TOKEN)
    if c in ("/session/sessions/placements", "/session/sessions/placements/cancel"):
        return ok()  # server.py passes the request on to the mod
    if c.startswith("/session/regions/"):
        return regions()
    if c.startswith("/config/configuration/gamemodes"):
        return game_modes()
    if c.startswith("/config/configuration/eventConfigs"):
        return ok(UseLocal=False, LastChecksum=0, EventConfigs={})  # a map, not a list
    if c.startswith("/friend/friends/getSharkmobAccountIds"):
        return ok(PlayerIds=[])
    if c.startswith("/friend/friends"):
        return ok(Friends=[])
    if c.startswith("/friend/invites"):
        return ok(Invites=[])
    if c.startswith(NO_DATA):
        return ok()
    return None
