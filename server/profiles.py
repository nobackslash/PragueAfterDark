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


def level_table(levels, rules=RULES):
    """Total XP at which each level starts, as the game keeps it. Its table counts from level 0."""
    totals = [0, 0]
    for level in range(1, levels):
        totals.append(totals[-1] + xp_to_next(level, rules))
    return totals


# What one match is made of, with the most each number can be.
MATCH_NUMBERS = {"seconds": 86400, "kills": 1000, "assists": 1000, "diableries": 1000, "damage": 10 ** 7,
                 "place": 100, "players": 100, "archetype": 9}


def match_xp(match, rules=RULES):
    place, players = match["place"], match["players"]
    bonus = rules["xp_for_first_place"] * (players - place) // (players - 1) if 0 < place <= players > 1 else 0
    return (rules["xp_per_match"] + bonus + match["kills"] * rules["xp_per_kill"]
            + match["assists"] * rules["xp_per_assist"] + match["diableries"] * rules["xp_per_diablerie"]
            + match["damage"] * rules["xp_per_100_damage"] // 100)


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
            known = {column["name"] for column in db.execute("PRAGMA table_info(game_match)")}
            for name in MATCH_NUMBERS:
                if name not in known:
                    db.execute(f"ALTER TABLE game_match ADD COLUMN {name} INTEGER NOT NULL DEFAULT 0")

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
                "archetype_xp": {row["archetype"]: row["xp"] for row in db.execute(
                    "SELECT archetype, SUM(xp) xp FROM game_match WHERE player = ? AND archetype > 0 "
                    "GROUP BY archetype", (player,))},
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
        optional = {"seconds": None, "kills": None}
        match = {name: _integer(data.get(name, optional.get(name, 0)), name, maximum)
                 for name, maximum in MATCH_NUMBERS.items()}
        xp = match_xp(match)
        names = ", ".join(MATCH_NUMBERS)
        with self.lock, closing(self._open()) as db, db:
            before = self._read(db, player)
            new = db.execute(f"INSERT OR IGNORE INTO game_match (player, id, xp, {names}) "
                             f"VALUES (?, ?, ?{', ?' * len(match)})", (player, match_id, xp, *match.values())).rowcount
            if new:
                db.execute("UPDATE player SET xp = xp + ? WHERE id = ?", (xp, player))
            return {"xp_gained": xp if new else 0, "profile": self._read(db, player), "before": before,
                    "highlights": self._highlights(db, player, match_id, match)}

    @staticmethod
    def _highlights(db, player, match_id, match):
        """Each number of the match with its average over all of them and whether it is a new record."""
        found = {}
        for name in ("kills", "assists", "place", "diableries", "damage"):
            others = "FROM game_match WHERE player = ? AND id <> ?" + (" AND place > 0" if name == "place" else "")
            best = "MIN" if name == "place" else "MAX"
            row = db.execute(f"SELECT COUNT(*) many, SUM({name}) total, {best}({name}) best {others}",
                             (player, match_id)).fetchone()
            value = match[name]
            average = ((row["total"] or 0) + value) / (row["many"] + 1)
            better = not row["many"] or (value < row["best"] if name == "place" else value > row["best"])
            found[name] = {"value": value, "average": round(average, 1), "record": value > 0 and better}
        return found
