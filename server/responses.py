"""What the server answers to each request from the game.

Field names come from the strings in the game executable and in INTLCore.dll (login).
Requests without a rule get an empty "Ok" and show up in the log as NO RULE.
"""
import hashlib
import json
import time
from urllib.parse import parse_qs

PLAYER = "local-player-1"  # until we learn how the game sends the SteamID
PLAYER_NAME = "Player"
TOKEN = "local-token"
ONE_YEAR = 365 * 24 * 3600
QOS_PORT = 3074
STEAM_CHANNEL, SHARKMOB_CHANNEL = 21, 25

# ETigerPowerKitType, without None, Count and the unreleased Epsilon01.
ARCHETYPES = ("Veteran", "Outlaw", "Siren", "Nightingale",
              "Animalist", "Technocrat", "Ventrue01", "Ventrue02")

APPEARANCE = {
    "PersistentAppearance": {"OutfitConfig": "", "OutfitId": 0, "HoodieIndex": 0},
    "BodyType": "Male",
    "EmoteIds": [],
    **dict.fromkeys((
        "HeadId", "SkinColorIndex", "HairId", "HairColorId", "EyeColorId", "TattooId",
        "FacePaintId", "HeadgearId", "EyewearId", "PiercingSetId", "EyebrowShapeId",
        "EyebrowColorId", "BeardId", "BeardColorId", "BodyTypeModifierId"), 0),
}

LEGAL_DOCUMENTS = ("Eula", "ExportGate", "ExportGateDenied", "PrivacyPolicy", "Newsletter",
                   "NewsletterKorea", *(f"KoreaSpecial{n}" for n in range(1, 6)))


def ok(**fields):
    return {"Ok": True, "Retryable": False, "Error": "", **fields}


# ---- Player ----

def character(slot):
    return {
        "UniqueCharacterID": {"SlotIndex": slot},
        "Data": {"ArchetypeType": ARCHETYPES[slot], "CharacterAppearance": APPEARANCE,
                 "SelectedPerks": []},
        "LastUsedAt": 0,
    }


def player(profile):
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
            "PremiumCurrencyBalance": profile["premium_currency"],
            "PlayerLevel": profile["level"],
            # Assumption: this is the XP into the level, not the total.
            "PlayerLevelExp": profile["level_xp"],
        },
        Data=json.dumps(character(0)),
        CardData="0 0 0",
        Banned=False, BanReason=0, BanEndsAt="",
        Muted=False, MutedReason=0, MutedEndsAt="",
    )


def characters(rest):
    if not rest:
        return ok(Characters=[character(i) for i in range(len(ARCHETYPES))])
    slot = rest.split("/")[0]
    if slot.isdecimal() and int(slot) < len(ARCHETYPES):
        return ok(Character=character(int(slot)))
    return None


# ---- Session and configuration ----

def regions():
    server = {"PingServerIpV4": "127.0.0.1", "PingServerPort": QOS_PORT}
    return ok(AvailableRegions=[
        {"RegionId": "local", "RegionName": "Local", "PingServers": [server]}])


def game_modes():
    return ok(Active=True, GameModes=[{
        "Id": "br_solo", "SessionType": "Match", "Active": True, "MapId": 3, "TeamSize": 1,
        "PlayerLevelRequirement": 0, "EnterDownedSetting": 0,
        "AutofillEnabled": True, "RefillEnabled": True, "Difficulty": 1,
    }])


def season():
    start, end = "2024-01-01T00:00:00.000Z", "2099-01-01T00:00:00.000Z"
    config = {
        "SeasonId": 0,
        "SeasonStartDate": start, "SeasonEndDate": end,
        "BattlepassStartDate": start, "BattlepassEndDate": end,
        "BattlePassItemId": "Battlepass:Season0", "BattlepassBannerTexture": "",
        "DefaultVendorSubLevelName": "SL_Elysium_Vendor",
        "SoftCurrencyMatchRewardItemId": "Currency:Soft",
        "SoftCurrencyMatchRewardMultiplier": 1.0,
        **{field: {} for field in ("SoftCurrencyPlacementBonus", "DailyChallengeExpReward",
                                   "PersistentDailyChallengeTokenReward")},
        **{field: [] for field in (
            "BattlepassRewards", "FreeRewards", "PlayerLevelRewards", "ArchetypeLevelRewards",
            "PlayerExpRequirements", "ArchetypeExpRequirements", "SeasonExpRequirements",
            "PlayerExperiences", "SeasonExperiences", "DailyRewards", "WeeklyChallenges",
            "SpecialItemPrices")},
    }
    # We do not know whether the game reads this at the root or inside SeasonConfig.
    return ok(SeasonConfig=config, **config)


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
        "ACCOUNT_URL": "https://lonelyfish-pass.intlgame.com",
        "GAME_ID": "28000",
        "INTL_URL": "https://lonelyfish.intlgame.com",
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
    """Return (response, known). Plain text is returned as str."""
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
            return json.dumps(dict.fromkeys(LEGAL_DOCUMENTS, "1"))
        return "Local document.\n"

    # Player data requests may come with or without the /playerdata prefix.
    c = path[len("/playerdata"):] if path.startswith("/playerdata/") else path
    c = c.rstrip("/")
    if c == "/health":
        return ok(Service="PragueAfterDark")
    if c == "/player":
        return player(profile)
    if c == "/player/characters" or c.startswith("/player/characters/"):
        return characters(c[len("/player/characters"):].strip("/"))
    if c == "/player/premiumcurrency/balance":
        return ok(Balance=profile["premium_currency"])
    if c.startswith("/tickets"):
        return ok(PlayerId=PLAYER, SharkmobUserId=PLAYER, PlayerName=PLAYER_NAME, Channel=0,
                  PlayerPlatform=0)
    if c.startswith("/gameClientVersion/"):
        return ok(VersionIsValid=True)
    if c.startswith("/seasonConfigs"):
        return season()
    if c.startswith("/loginqueue/"):
        return ok(Token=TOKEN, EstimatedTimeInSeconds=0)
    if c.startswith("/session/regions/"):
        return regions()
    if c.startswith("/config/configuration/gamemodes"):
        return game_modes()
    if c.startswith("/config/configuration/eventConfigs"):
        return ok(EventConfigs=[])
    if c.startswith("/friend/friends/getSharkmobAccountIds"):
        return ok(PlayerIds=[])
    if c.startswith("/friend/friends"):
        return ok(Friends=[])
    if c.startswith("/friend/invites"):
        return ok(Invites=[])
    if c.startswith(NO_DATA):
        return ok()
    return None
