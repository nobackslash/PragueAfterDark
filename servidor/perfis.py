"""Perfis dos jogadores, salvos em SQLite. O nível é sempre calculado do XP total."""
import json
import sqlite3
import threading
from contextlib import closing
from pathlib import Path

REGRAS = json.loads((Path(__file__).parent / "progressao.json").read_text(encoding="utf-8"))


def xp_para_subir(nivel, regras=REGRAS):
    """XP necessário para ir de `nivel` ao seguinte."""
    return round(regras["xp_nivel_base"] + regras["xp_nivel_curva"] * (nivel - 1) ** 2)


def nivel_do_xp(total, regras=REGRAS):
    """Devolve (nível, XP dentro do nível, XP necessário para o próximo)."""
    nivel = 1
    while total >= (falta := xp_para_subir(nivel, regras)):
        total -= falta
        nivel += 1
    return nivel, total, falta


def xp_da_partida(segundos, abates, regras=REGRAS):
    return (regras["xp_por_partida"] + segundos * regras["xp_por_minuto"] // 60
            + abates * regras["xp_por_abate"])


def _inteiro(valor, nome, maximo):
    if type(valor) is not int or not 0 <= valor <= maximo:
        raise ValueError(f"{nome} deve ser um inteiro entre 0 e {maximo}")
    return valor


class Perfis:
    def __init__(self, arquivo):
        self.arquivo = str(arquivo)
        self.trava = threading.Lock()
        with closing(self._abrir()) as db, db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS jogador (
                    id TEXT PRIMARY KEY,
                    xp INTEGER NOT NULL DEFAULT 0,
                    moeda_premium INTEGER NOT NULL DEFAULT 0,
                    criado_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP);
                CREATE TABLE IF NOT EXISTS partida (
                    jogador TEXT NOT NULL REFERENCES jogador(id),
                    id TEXT NOT NULL,
                    segundos INTEGER NOT NULL,
                    abates INTEGER NOT NULL,
                    xp INTEGER NOT NULL,
                    criada_em TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (jogador, id));
            """)

    def _abrir(self):
        db = sqlite3.connect(self.arquivo)
        db.row_factory = sqlite3.Row
        return db

    @staticmethod
    def _ler(db, jogador):
        db.execute("INSERT OR IGNORE INTO jogador (id) VALUES (?)", (jogador,))
        j = db.execute("SELECT * FROM jogador WHERE id = ?", (jogador,)).fetchone()
        soma = db.execute("SELECT COUNT(*) partidas, COALESCE(SUM(abates), 0) abates, "
                          "COALESCE(SUM(segundos), 0) segundos FROM partida WHERE jogador = ?",
                          (jogador,)).fetchone()
        nivel, xp_nivel, falta = nivel_do_xp(j["xp"])
        return {"id": jogador, "nivel": nivel, "xp_no_nivel": xp_nivel,
                "xp_para_o_proximo": falta, "xp_total": j["xp"],
                "moeda_premium": j["moeda_premium"], **dict(soma)}

    def obter(self, jogador):
        """Lê o perfil; cria uma conta vazia no primeiro acesso."""
        with self.trava, closing(self._abrir()) as db, db:
            return self._ler(db, jogador)

    def registrar_partida(self, jogador, dados):
        """Soma o XP de uma partida. Repetir o mesmo id não soma de novo."""
        if not isinstance(dados, dict):
            raise ValueError("o corpo deve ser um objeto JSON")
        pid = dados.get("id")
        if not isinstance(pid, str) or not 0 < len(pid) <= 100:
            raise ValueError("id da partida ausente ou inválido")
        segundos = _inteiro(dados.get("segundos"), "segundos", 86400)
        abates = _inteiro(dados.get("abates"), "abates", 1000)
        xp = xp_da_partida(segundos, abates)
        with self.trava, closing(self._abrir()) as db, db:
            self._ler(db, jogador)
            nova = db.execute("INSERT OR IGNORE INTO partida (jogador, id, segundos, abates, xp) "
                              "VALUES (?, ?, ?, ?, ?)", (jogador, pid, segundos, abates, xp)).rowcount
            if nova:
                db.execute("UPDATE jogador SET xp = xp + ? WHERE id = ?", (xp, jogador))
            return {"xp_ganho": xp if nova else 0, "perfil": self._ler(db, jogador)}
