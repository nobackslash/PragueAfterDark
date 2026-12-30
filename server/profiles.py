"""Player profiles, stored in SQLite. The level is always derived from total XP."""
import json
import sqlite3
import threading
import time
from contextlib import closing
from pathlib import Path

RULES = json.loads((Path(__file__).parent / "progression.json").read_text(encoding="utf-8"))


def xp_to_next(level, rules=RULES):
    """XP needed to go from `level` to the next one."""
    return round(rules["level_base_xp"] + rules["level_curve_xp"] * (level - 1) ** 2)


def level_from_xp(total, rules=RULES):
    """Return (level, XP into that level, XP needed for the next one)."""
    level = 1
    while total >= (needed := xp_to_next(level, rules)):
        total -= needed
        level += 1
    return level, total, needed


def match_xp(seconds, kills, rules=RULES):
    return (rules["xp_per_match"] + seconds * rules["xp_per_minute"] // 60
            + kills * rules["xp_per_kill"])


def _integer(value, name, maximum):
    if type(value) is not int or not 0 <= value <= maximum:
        raise ValueError(f"{name} must be an integer between 0 and {maximum}")
    return value


class Profiles:
    def __init__(self, path):
        self.path = str(path)
        self.lock = threading.Lock()
        with closing(self._open()) as db, db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS player (
                    id TEXT PRIMARY KEY,
                    xp INTEGER NOT NULL DEFAULT 0,
                    premium_currency INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP);
                CREATE TABLE IF NOT EXISTS game_match (
                    player TEXT NOT NULL REFERENCES player(id),
                    id TEXT NOT NULL,
                    seconds INTEGER NOT NULL,
                    kills INTEGER NOT NULL,
                    xp INTEGER NOT NULL,
                    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (player, id));
                CREATE TABLE IF NOT EXISTS character (
                    player TEXT NOT NULL REFERENCES player(id),
                    number INTEGER NOT NULL,
                    data TEXT,
                    last_used INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (player, number));
            """)

    def _open(self):
        db = sqlite3.connect(self.path)
        db.row_factory = sqlite3.Row
        return db

    @staticmethod
    def _read(db, player):
        db.execute("INSERT OR IGNORE INTO player (id) VALUES (?)", (player,))
        row = db.execute("SELECT * FROM player WHERE id = ?", (player,)).fetchone()
        totals = db.execute("SELECT COUNT(*) matches, COALESCE(SUM(kills), 0) kills, "
                            "COALESCE(SUM(seconds), 0) seconds FROM game_match WHERE player = ?",
                            (player,)).fetchone()
        level, level_xp, needed = level_from_xp(row["xp"])
        return {"id": player, "level": level, "level_xp": level_xp, "level_xp_needed": needed,
                "total_xp": row["xp"], "premium_currency": row["premium_currency"],
                **dict(totals),
                "characters": {c["number"]: {"data": c["data"], "last_used": c["last_used"]}
                               for c in db.execute("SELECT * FROM character WHERE player = ?", (player,))}}

    def get(self, player):
        """Read a profile; the first access creates an empty account."""
        with self.lock, closing(self._open()) as db, db:
            return self._read(db, player)

    def _change_character(self, player, number, column, value):
        with self.lock, closing(self._open()) as db, db:
            self._read(db, player)
            db.execute(f"INSERT INTO character (player, number, {column}) VALUES (?, ?, ?) "
                       f"ON CONFLICT (player, number) DO UPDATE SET {column} = excluded.{column}",
                       (player, number, value))

    def save_character(self, player, number, data):
        """Keep a character as the game sent it (looks and perks)."""
        self._change_character(player, number, "data", json.dumps(data))

    def use_character(self, player, number):
        self._change_character(player, number, "last_used", int(time.time()))

    def record_match(self, player, data):
        """Add the XP of one match. Sending the same id again adds nothing."""
        if not isinstance(data, dict):
            raise ValueError("the body must be a JSON object")
        match_id = data.get("id")
        if not isinstance(match_id, str) or not 0 < len(match_id) <= 100:
            raise ValueError("missing or invalid match id")
        seconds = _integer(data.get("seconds"), "seconds", 86400)
        kills = _integer(data.get("kills"), "kills", 1000)
        xp = match_xp(seconds, kills)
        with self.lock, closing(self._open()) as db, db:
            self._read(db, player)
            new = db.execute("INSERT OR IGNORE INTO game_match (player, id, seconds, kills, xp) "
                             "VALUES (?, ?, ?, ?, ?)", (player, match_id, seconds, kills, xp)).rowcount
            if new:
                db.execute("UPDATE player SET xp = xp + ? WHERE id = ?", (xp, player))
            return {"xp_gained": xp if new else 0, "profile": self._read(db, player)}
