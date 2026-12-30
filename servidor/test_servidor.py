import hashlib
import json
import socket
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request

import qos
from perfis import nivel_do_xp, xp_da_partida, xp_para_subir
from respostas import ARQUETIPOS
from servidor import Servidor


class TesteServidor(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.ligar()
        self.addCleanup(lambda: self.desligar())

    def ligar(self):
        self.srv = Servidor(0, self.tmp.name)
        threading.Thread(target=self.srv.serve_forever, args=(0.01,), daemon=True).start()

    def desligar(self):
        self.srv.shutdown()
        self.srv.server_close()

    def pedir(self, caminho, dados=None, tipo="application/json"):
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.srv.server_port}{caminho}",
            None if dados is None else json.dumps(dados).encode(), {"Content-Type": tipo})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.loads(e.read())

    def transacional(self):
        return self.pedir("/player")[1]["Transactional"]

    def test_conta_nova_vazia(self):
        t = self.transacional()
        self.assertEqual((t["PlayerLevel"], t["PlayerLevelExp"], t["PremiumCurrencyBalance"]), (1, 0, 0))
        self.assertEqual(t["InventoryItems"], [])

    def test_sobe_de_nivel_e_sobrevive_ao_reinicio(self):
        s, r = self.pedir("/local/partida", {"id": "p1", "segundos": 1200, "abates": 5})
        self.assertEqual((s, r["xp_ganho"], r["perfil"]["nivel"]), (200, 240, 2))
        self.desligar()
        self.ligar()
        t = self.transacional()
        self.assertEqual((t["PlayerLevel"], t["PlayerLevelExp"]), (2, 95))

    def test_partida_repetida_nao_soma(self):
        p = {"id": "p1", "segundos": 60, "abates": 1}
        self.pedir("/local/partida", p)
        s, r = self.pedir("/local/partida", p)
        self.assertEqual((r["xp_ganho"], r["perfil"]["xp_total"], r["perfil"]["abates"]), (0, 107, 1))

    def test_envios_simultaneos(self):
        ts = [threading.Thread(target=self.pedir, args=("/local/partida",
              {"id": f"p{i}", "segundos": 0, "abates": 1})) for i in range(20)]
        [t.start() for t in ts]
        [t.join() for t in ts]
        self.assertEqual(self.pedir("/local/perfil")[1]["xp_total"], 2000)

    def test_dados_invalidos(self):
        for d in ([], {}, {"id": "a", "segundos": -1, "abates": 0},
                  {"id": "a", "segundos": 1, "abates": True}, {"id": "a", "segundos": "1", "abates": 0}):
            self.assertEqual(self.pedir("/local/partida", d)[0], 400, d)
        self.assertEqual(self.pedir("/local/partida", {}, "text/plain")[0], 415)
        self.assertEqual(self.pedir("/local/perfil")[1]["xp_total"], 0)

    def test_rotas_do_jogo(self):
        for c, campo in (("/health", "Service"), ("/playerdata/tickets/getPlayerInfo", "PlayerName"),
                         ("/playerdata/seasonConfigs/0", "SeasonStartDate"),
                         ("/playerdata/gameClientVersion/1", "VersionIsValid"),
                         ("/loginqueue/login/queue", "Token"), ("/session/regions/1", "AvailableRegions"),
                         ("/config/configuration/gamemodes", "GameModes"),
                         ("/playerdata/player/premiumcurrency/balance", "Balance")):
            s, r = self.pedir(c)
            self.assertTrue(s == 200 and r["Ok"] and campo in r, c)

    def test_personagens_com_e_sem_prefixo(self):
        for base in ("", "/playerdata"):
            r = self.pedir(base + "/player/characters")[1]
            self.assertEqual([p["Data"]["ArchetypeType"] for p in r["Characters"]], list(ARQUETIPOS))
            r = self.pedir(base + "/player/characters/3")[1]
            self.assertEqual(r["Character"]["UniqueCharacterID"]["SlotIndex"], 3)
        self.assertEqual(self.pedir("/player/characters/99")[0], 200)

    def test_rota_desconhecida_vai_para_o_log(self):
        self.assertTrue(self.pedir("/inexistente")[1]["Ok"])
        self.assertIn("SEM REGRA: GET /inexistente",
                      self.srv.log.arquivo.read_text(encoding="utf-8"))

    def test_login(self):
        r = self.pedir("/v2/account/login?a=1&seq=x-9", {})[1]
        self.assertEqual((r["ret"], r["seq"], r["channelid"]), (0, "x-9", 25))
        self.assertGreater(r["token_expire_time"], time.time())
        r = self.pedir("/v2/conf/get_conf")[1]
        texto = "".join(k + v for k, v in sorted(r["conf"].items()))
        self.assertEqual(r["conf_sig"], hashlib.md5(texto.encode()).hexdigest())

    def test_qos(self):
        pedido = bytes((0x59, 0x1F, 4)) + b"abc" + b"dados"
        sock = qos.iniciar(0, print)
        self.addCleanup(sock.close)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as c:
            c.settimeout(5)
            c.sendto(b"lixo", sock.getsockname())
            c.sendto(pedido, sock.getsockname())
            self.assertEqual(c.recv(100), b"\x95\x10dados")
        for ruim in (b"", b"\x59", b"\x59\x00\x00", b"\x59\x00\x09a", b"\x00\x00\x01"):
            self.assertIsNone(qos.responder(ruim), ruim)

    def test_limites_de_nivel(self):
        self.assertEqual(nivel_do_xp(144), (1, 144, 145))
        self.assertEqual(nivel_do_xp(145), (2, 0, 146))
        self.assertEqual(nivel_do_xp(291), (3, 0, 150))

    def test_ritmo_dos_relatos(self):
        # 420 partidas em 40 horas levaram um jogador ao nível 50.
        media = xp_da_partida(40 * 3600 // 420, 0)
        self.assertIn(nivel_do_xp(420 * media)[0], (49, 50, 51))
        # Partidas curtas por nível, segundo os jogadores.
        for nivel, partidas in ((23, 8), (25, 10), (38, 20)):
            self.assertAlmostEqual(xp_para_subir(nivel) / xp_da_partida(0, 0), partidas, delta=1)


if __name__ == "__main__":
    unittest.main()
