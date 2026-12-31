import hashlib
import json
import os
import socket
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

import push
import qos
import texts
from profiles import level_from_xp, level_table, match_xp, MATCH_NUMBERS, xp_to_next
from responses import ARCHETYPES
from server import Server


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.start()
        self.addCleanup(lambda: self.stop())

    def start(self):
        self.travel = Path(self.tmp.name) / "travel.txt"
        self.match, self.summary = Path(self.tmp.name) / "match.txt", Path(self.tmp.name) / "summary.txt"
        self.srv = Server(0, self.tmp.name, self.travel, self.match, self.summary)
        threading.Thread(target=self.srv.serve_forever, args=(0.01,), daemon=True).start()

    def stop(self):
        self.srv.shutdown()
        self.srv.server_close()

    def request(self, path, data=None, kind="application/json"):
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.srv.server_port}{path}",
            None if data is None else json.dumps(data).encode(), {"Content-Type": kind})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.loads(e.read())

    def transactional(self):
        return self.request("/player")[1]["Transactional"]

    def test_new_account_is_empty(self):
        t = self.transactional()
        self.assertEqual((t["GenericExps"]["player"], t["PremiumCurrencyBalance"]), ({"Level": 1, "Exp": 0}, 0))
        owned = t["InventoryItems"]
        # Unfinished heads that the game lets go on the wrong body.
        for head in ("1265696628076842531", "9990886376241680722", "10552298112799207762", "17444858508411498787"):
            self.assertNotIn(head, owned)
        self.assertGreater(len(owned), 2000)
        self.assertTrue(all(code.isdecimal() and 0 < int(code) < 2 ** 64 and count == 1 for code, count in owned.items()))

    def test_levels_up_and_survives_restart(self):
        s, r = self.request("/local/match", {"id": "m1", "seconds": 1200, "kills": 14})
        self.assertEqual((s, r["xp_gained"], r["profile"]["level"]), (200, 240, 2))
        self.stop()
        self.start()
        t = self.transactional()
        self.assertEqual(t["GenericExps"]["player"], {"Level": 2, "Exp": 95})

    def test_repeated_match_adds_nothing(self):
        m = {"id": "m1", "seconds": 60, "kills": 1}
        self.request("/local/match", m)
        r = self.request("/local/match", m)[1]
        self.assertEqual((r["xp_gained"], r["profile"]["total_xp"], r["profile"]["kills"]), (0, 110, 1))

    def test_simultaneous_matches(self):
        threads = [threading.Thread(target=self.request, args=(
            "/local/match", {"id": f"m{i}", "seconds": 0, "kills": 1})) for i in range(20)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        self.assertEqual(self.request("/local/profile")[1]["total_xp"], 2200)

    def test_invalid_data(self):
        for d in ([], {}, {"id": "a", "seconds": -1, "kills": 0},
                  {"id": "a", "seconds": 1, "kills": True}, {"id": "a", "seconds": "1", "kills": 0}):
            self.assertEqual(self.request("/local/match", d)[0], 400, d)
        self.assertEqual(self.request("/local/match", {}, "text/plain")[0], 415)
        self.assertEqual(self.request("/local/profile")[1]["total_xp"], 0)

    def test_game_routes(self):
        for path, field in (("/health", "Service"), ("/playerdata/tickets/getPlayerInfo", "PlayerName"),
                            ("/playerdata/seasonConfigs/0", "Config"),
                            ("/playerdata/gameClientVersion/1", "VersionIsValid"),
                            ("/loginqueue/login/queue", "Token"),
                            ("/session/regions/1", "AvailableRegions"),
                            ("/config/configuration/gamemodes/0", "Config"),
                            ("/playerdata/player/premiumcurrency/balance", "Balance")):
            s, r = self.request(path)
            self.assertTrue(s == 200 and r["Ok"] and field in r, path)

    def test_game_modes(self):
        config = json.loads(self.request("/config/configuration/gamemodes/0")[1]["Config"])
        first, ranked, *others = config["GameModes"]
        self.assertEqual((first["Id"], first["Name"]["pt-BR"], first["Name"]["en"]),
                         ("br_solo", "Caçada de Sangue", "Blood Hunt"))
        self.assertEqual((ranked["Id"], ranked["MatchMode"], first["MatchMode"]), ("br_solo_ranked", 1, 0))
        for mode in (first, ranked):
            self.assertLessEqual(mode["PlayerLevelRequirement"]["Min"], 1)
        self.assertTrue(others)
        for mode in others:
            self.assertGreater(mode["PlayerLevelRequirement"]["Min"], 1000, "modes that are not ready stay locked")
            self.assertTrue(mode["Body"]["pt-BR"].startswith("Em breve") and mode["Body"]["en"].startswith("Coming soon"))

    def test_characters_with_and_without_prefix(self):
        for base in ("", "/playerdata"):
            r = self.request(base + "/player/characters")[1]
            self.assertEqual([c["CharacterId"] for c in r["Characters"]], list(range(1, len(ARCHETYPES) + 1)))
            r = self.request(base + "/player/characters/3")[1]
            self.assertEqual(r["Character"]["CharacterId"], 3)
        self.assertEqual(self.request("/player/characters/99")[0], 200)

    def test_character_looks_survive_restart(self):
        def found():
            return self.request("/player/characters")[1]["Characters"]
        before = found()
        looks = {"archetypeType": "Outlaw", "characterAppearance": {"persistentAppearance": {"x": 1}, "hairId": 7}}
        save = "/playerdata/player/characters/2/data"
        self.assertEqual(self.request(save, {"characterData": looks})[1]["Character"]["CharacterId"], 2)
        self.request("/playerdata/player/characters/2/lastUse", {})
        self.stop()
        self.start()
        after = found()
        self.assertEqual(json.loads(after[1]["Data"]), looks)
        self.assertGreater(after[1]["LastUsedAt"], 0)
        self.assertEqual(before[0], after[0])
        # Looks that would crash the game at the next login are refused.
        for bad in ({}, [], {"characterData": {"archetypeType": "x", "characterAppearance": {}}}):
            self.request(save, bad)
        self.request("/player/characters/99/data", {"characterData": looks})
        self.assertEqual(found(), after)

    def test_nested_json_can_be_read(self):
        r = self.request("/playerdata/player")[1]
        self.assertEqual((json.loads(r["Data"]), json.loads(r["CardData"])), ({}, {}))
        found = [json.loads(c["Data"])
                 for c in self.request("/playerdata/player/characters")[1]["Characters"]]
        self.assertEqual([c["ArchetypeType"] for c in found],
                         [f"ETigerPowerKitType::{name}" for name in ARCHETYPES])
        for c in found:  # the game crashes without it
            self.assertIsInstance(c["CharacterAppearance"]["PersistentAppearance"], dict)

    def test_push_channel(self):
        self.assertEqual(push.accept_key("dGhlIHNhbXBsZSBub25jZQ=="), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
        with socket.create_connection(("127.0.0.1", self.srv.server_port), 5) as c:
            stream = c.makefile("rb")
            self.addCleanup(stream.close)

            def send(kind, data):
                mask = os.urandom(4)
                c.sendall(bytes((0x80 | kind, 0x80 | len(data))) + mask
                          + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

            def receive():
                kind, size = stream.read(2)
                return kind & 15, stream.read(size)

            c.sendall(b"GET /push/ws HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                      b"Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n")
            self.assertIn(b" 101 ", stream.readline())
            while stream.readline() != b"\r\n":
                pass
            self.assertEqual(receive(), (1, b'{"MsgType": "Hello"}'))
            send(1, b'{"ticket":"x","msgType":"GameClientRegisterReq"}')
            self.assertEqual(receive(), (1, b'{"MsgType": "RegisterRsp"}'))
            send(1, b"not json")
            send(1, b'{"MsgType": "GameClientHeartbeatReq"}')
            self.assertEqual(receive(), (1, b'{"MsgType": "Heartbeat"}'))
            send(9, b"hi")
            self.assertEqual(receive(), (10, b"hi"))
            send(8, b"\x03\xe8")
            self.assertEqual(receive(), (8, b"\x03\xe8"))

    def test_matchmaking_asks_the_mod_to_travel(self):
        place = "/session/sessions/placements"
        for kind, expected in (("partysession", "hub"), ("gamesession", "prague")):
            self.assertTrue(self.request(place, {"sESSIONTYPE": kind, "matchRequestId": 1})[1]["Ok"])
            self.assertEqual(self.travel.read_text(), expected + "?Ticket=local-token?CharId=1")
        self.request("/playerdata/player/characters/3/lastUse", {})
        self.request(place, {"sessionType": "partysession"})
        self.assertEqual(self.travel.read_text(), "hub?Ticket=local-token?CharId=3")
        self.request(place + "/cancel", {"matchRequestId": 1})
        self.assertFalse(self.travel.exists())

    def test_ticket_is_complete(self):
        r = self.request("/playerdata/tickets", {"devPlayerName": "x"})[1]
        for field in ("Ticket", "PlayerId", "SharkmobUserName", "DesiredRefreshIntervalMinutes"):
            self.assertTrue(r[field], field)  # the game refuses empty or zero values

    def test_unknown_route_is_logged(self):
        self.assertTrue(self.request("/nothing-here")[1]["Ok"])
        self.assertIn("NO RULE: GET /nothing-here", self.srv.log.path.read_text(encoding="utf-8"))

    def test_our_texts(self):
        def get(path):
            with urllib.request.urlopen(f"http://127.0.0.1:{self.srv.server_port}{path}", timeout=5) as r:
                return r.headers["Content-Type"], r.read()

        self.assertIn("jogando offline", get("/Legal/Eula/pt-BR.txt")[1].decode())
        self.assertIn("playing offline", get("/Legal/Eula/de-DE.txt")[1].decode())
        for name in texts.LEGAL_DOCUMENTS:
            self.assertIn(name, json.loads(get("/Legal/versions.json")[1]))
            self.assertGreater(len(get(f"/Legal/{name}/en.txt")[1]), 50)
        popup = json.loads(get("/promo/promo_config.json")[1])
        self.assertIn("Bem-vindo", popup["PromoPopup_Title"]["pt-BR"])
        for image in popup["PromoPopup_BgImage"].values():
            kind, data = get(image)
            self.assertEqual((kind, data[:4]), ("image/png", b"\x89PNG"))

    def test_secrets_stay_out_of_the_log(self):
        self.request("/v2/account/login?token=SECRET1&x=1",
                     {"account": "SECRET2", "password": "SECRET3", "seq": "kept"})
        text = self.srv.log.path.read_text(encoding="utf-8")
        self.assertIn("kept", text)
        for n in range(1, 4):
            self.assertNotIn(f"SECRET{n}", text)

    def test_login(self):
        r = self.request("/v2/account/login?a=1&seq=x-9", {})[1]
        self.assertEqual((r["ret"], r["seq"], r["channelid"]), (0, "x-9", 25))
        self.assertGreater(r["token_expire_time"], time.time())
        r = self.request("/v2/conf/get_conf")[1]
        text = "".join(k + v for k, v in sorted(r["conf"].items()))
        self.assertEqual(r["conf_sig"], hashlib.md5(text.encode()).hexdigest())

    def test_qos(self):
        sock = qos.start(0, print)
        self.addCleanup(sock.close)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as c:
            c.settimeout(5)
            c.sendto(b"junk", sock.getsockname())
            c.sendto(bytes((0x59, 0x1F, 4)) + b"abc" + b"data", sock.getsockname())
            self.assertEqual(c.recv(100), b"\x95\x10data")
        for bad in (b"", b"\x59", b"\x59\x00\x00", b"\x59\x00\x09a", b"\x00\x00\x01"):
            self.assertIsNone(qos.answer(bad), bad)

    def test_level_boundaries(self):
        self.assertEqual(level_from_xp(144), (1, 144, 145))
        self.assertEqual(level_from_xp(145), (2, 0, 146))
        self.assertEqual(level_from_xp(291), (3, 0, 150))

    def test_pace_matches_player_reports(self):
        # 420 matches over 40 hours took one player to level 50.
        def match(**numbers):
            return match_xp({**dict.fromkeys(MATCH_NUMBERS, 0), **numbers})
        average = match(place=20, players=40, kills=1, assists=1, damage=600)
        self.assertIn(level_from_xp(420 * average)[0], (49, 50, 51))
        # Short matches per level, according to players.
        for level, matches in ((23, 8), (25, 10), (38, 20)):
            self.assertAlmostEqual(xp_to_next(level) / match(), matches, delta=1)

    def test_level_table_is_the_games(self):
        table = level_table(5)
        for xp in (0, 144, 145, 290, 291, 441):
            # The game answers with the position of the last total already reached.
            self.assertEqual(max(i for i, total in enumerate(table) if total <= xp), level_from_xp(xp)[0])

    def finish(self, **numbers):
        """End a match as the mod does and read the summary it gets."""
        self.summary.unlink(missing_ok=True)
        self.match.write_text("".join(f"{k}={v}\n" for k, v in numbers.items()), "ascii")
        limit = time.time() + 5
        while not self.summary.exists() and time.time() < limit:
            time.sleep(0.01)
        return dict(line.split("=", 1) for line in self.summary.read_text("ascii").splitlines())

    def test_match_from_the_mod(self):
        first = dict(id="a", seconds=300, kills=2, assists=1, diableries=1, damage=500, place=10, players=40, archetype=3)
        r = self.finish(**first)
        self.assertEqual((r["before"], r["gained"], r["archetype_before"]), ("0", "165", "0"))
        self.assertEqual((r["kills"], r["place"]), ("2,2.0,1", "10,10.0,1"))
        r = self.finish(**{**first, "id": "b", "kills": 1, "place": 4, "assists": 0})
        self.assertEqual((r["before"], r["archetype_before"]), ("165", "165"))
        self.assertEqual((r["kills"], r["place"], r["assists"]), ("1,1.5,0", "4,7.0,1", "0,0.5,0"))
        self.assertEqual(self.transactional()["GenericExps"]["Arch_3"]["Level"], 3)

    def test_broken_match_is_ignored(self):
        self.match.write_text("id=x\nkills=lots\n", "ascii")
        limit = time.time() + 5
        while self.match.exists() and time.time() < limit:
            time.sleep(0.01)
        self.assertEqual(self.request("/local/profile")[1]["matches"], 0)


if __name__ == "__main__":
    unittest.main()
