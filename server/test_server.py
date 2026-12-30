import hashlib
import json
import socket
import ssl
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

import certificate
import qos
from profiles import level_from_xp, match_xp, xp_to_next
from responses import ARCHETYPES
from server import Server


CERTIFICATE = certificate.create()  # slow, so shared by all tests


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        for name, text in zip(("local_cert.pem", "local_key.pem"), CERTIFICATE):
            (Path(self.tmp.name) / name).write_text(text)
        self.start()
        self.addCleanup(lambda: self.stop())

    def start(self):
        self.srv = Server(0, self.tmp.name)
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
        self.assertEqual((t["PlayerLevel"], t["PlayerLevelExp"], t["PremiumCurrencyBalance"]), (1, 0, 0))
        self.assertEqual(t["InventoryItems"], [])

    def test_levels_up_and_survives_restart(self):
        s, r = self.request("/local/match", {"id": "m1", "seconds": 1200, "kills": 5})
        self.assertEqual((s, r["xp_gained"], r["profile"]["level"]), (200, 240, 2))
        self.stop()
        self.start()
        t = self.transactional()
        self.assertEqual((t["PlayerLevel"], t["PlayerLevelExp"]), (2, 95))

    def test_repeated_match_adds_nothing(self):
        m = {"id": "m1", "seconds": 60, "kills": 1}
        self.request("/local/match", m)
        r = self.request("/local/match", m)[1]
        self.assertEqual((r["xp_gained"], r["profile"]["total_xp"], r["profile"]["kills"]), (0, 107, 1))

    def test_simultaneous_matches(self):
        threads = [threading.Thread(target=self.request, args=(
            "/local/match", {"id": f"m{i}", "seconds": 0, "kills": 1})) for i in range(20)]
        [t.start() for t in threads]
        [t.join() for t in threads]
        self.assertEqual(self.request("/local/profile")[1]["total_xp"], 2000)

    def test_invalid_data(self):
        for d in ([], {}, {"id": "a", "seconds": -1, "kills": 0},
                  {"id": "a", "seconds": 1, "kills": True}, {"id": "a", "seconds": "1", "kills": 0}):
            self.assertEqual(self.request("/local/match", d)[0], 400, d)
        self.assertEqual(self.request("/local/match", {}, "text/plain")[0], 415)
        self.assertEqual(self.request("/local/profile")[1]["total_xp"], 0)

    def test_game_routes(self):
        for path, field in (("/health", "Service"), ("/playerdata/tickets/getPlayerInfo", "PlayerName"),
                            ("/playerdata/seasonConfigs/0", "SeasonStartDate"),
                            ("/playerdata/gameClientVersion/1", "VersionIsValid"),
                            ("/loginqueue/login/queue", "Token"),
                            ("/session/regions/1", "AvailableRegions"),
                            ("/config/configuration/gamemodes", "GameModes"),
                            ("/playerdata/player/premiumcurrency/balance", "Balance")):
            s, r = self.request(path)
            self.assertTrue(s == 200 and r["Ok"] and field in r, path)

    def test_characters_with_and_without_prefix(self):
        for base in ("", "/playerdata"):
            r = self.request(base + "/player/characters")[1]
            self.assertEqual([c["Data"]["ArchetypeType"] for c in r["Characters"]], list(ARCHETYPES))
            r = self.request(base + "/player/characters/3")[1]
            self.assertEqual(r["Character"]["UniqueCharacterID"]["SlotIndex"], 3)
        self.assertEqual(self.request("/player/characters/99")[0], 200)

    def test_unknown_route_is_logged(self):
        self.assertTrue(self.request("/nothing-here")[1]["Ok"])
        self.assertIn("NO RULE: GET /nothing-here", self.srv.log.path.read_text(encoding="utf-8"))

    def test_https_on_the_same_port(self):
        context = ssl.create_default_context(cafile=str(self.srv.log.path.parent / "local_cert.pem"))
        url = f"https://127.0.0.1:{self.srv.server_port}/health"
        with urllib.request.urlopen(url, timeout=5, context=context) as r:
            self.assertTrue(json.loads(r.read())["Ok"])
        with self.assertRaises(urllib.error.URLError):  # not trusted by anything else
            urllib.request.urlopen(url, timeout=5, context=ssl.create_default_context())
        self.assertEqual(self.request("/health")[0], 200)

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
        average = match_xp(40 * 3600 // 420, 0)
        self.assertIn(level_from_xp(420 * average)[0], (49, 50, 51))
        # Short matches per level, according to players.
        for level, matches in ((23, 8), (25, 10), (38, 20)):
            self.assertAlmostEqual(xp_to_next(level) / match_xp(0, 0), matches, delta=1)


if __name__ == "__main__":
    unittest.main()
