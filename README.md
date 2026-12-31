![PragueAfterDark: a red moon over the Prague skyline](assets/brand/github-banner.png)

**English** | [Português](README.pt-BR.md)

# PragueAfterDark

A fan project to play **Vampire: The Masquerade - Bloodhunt** offline with real progression: start from zero, earn XP, level up and complete the achievements by playing.

The official servers shut down on April 28, 2026. The idea is a local server that takes over their role.

> **Work in progress.** Matches in Prague can be played from start to finish against bots. Each match gives XP and levels that stay saved; the battle pass and the challenges are not connected yet.

## Status

✅ works, seen in the game · 🧪 done, tested only outside the game · 🚧 in development · 📋 planned

### What already works

| Part | Status | Details |
|---|:---:|---|
| Game opens offline | ✅ | Its own login, without anti-cheat or internet |
| Installer (`pad.py`) | ✅ | Installs with a backup; undoing was only tested on an install nobody played on |
| Tutorial, Elysium and arena | ✅ | All three load |
| Cosmetics | ✅ | Looks are saved and show in the match; pieces are limited by clan and body type, as in the original |
| Mode screen | ✅ | Blood Hunt (solo, one respawn) and Ranked (solo, no respawn, no ranking kept) |
| Match found countdown | ✅ | Q announces the match and counts 3, 2, 1; Q again gives up |
| Prague with 40 players | ✅ | You and 39 bots of mixed skill, civilians to feed on and soldiers |
| Red gas | ✅ | The original gas closes the city in five waves, with clock and notices |
| Clan powers | ✅ | Unlocked for you; each bot draws a clan, an archetype and an outfit |
| Bot fights | ✅ | They shoot, diablerize and answer the blood hunt; without bullets they use their fists (damage of the fists not confirmed yet) |
| Victory, defeat and return | ✅ | The original screens, then the Elysium |
| Pause menu in the match | ✅ | Opens with ESC; leaving the match through it was not tested |
| Kill counter | 🧪 | Only tested outside the game |
| Match summary | ✅ | The original cards with your real numbers, averages and new records, and the key to go straight to the next match. Seen after defeats; not yet after a victory |
| XP and levels at the end of the match | ✅ | Player and archetype, saved in the local server; the XP curve is an approximation |
| Your Steam name in the game | ✅ | |

### Roadmap

| Part | Status | Details |
|---|:---:|---|
| Archetype progression | 🚧 | The perks and rewards of each level, locked until you reach it |
| Launcher | 🚧 | Not released yet: one program to install, play and uninstall, without needing Python |
| Match opening | 📋 | Pick the area on the map and the archetype, then the original entrance and countdown |
| Battle passes | 📋 | One at a time, from first to last, unlocking cosmetics by playing |
| Challenges and rewards | 📋 | The Elysium panel and the new rewards screen |
| Elysium characters | 📋 | People to talk to and their missions |
| Spectator screen | 📋 | Watch the rest of the match |
| Bots that flee the gas | 📋 | Today they keep fighting inside it |
| Full match HUD | 📋 | Kill feed, blood resonance, chests and the most wanted player |
| Steam achievements | 📋 | Check that all 35 can be earned by playing offline |
| Trios, duos and team deathmatch | 📋 | Shown locked, as coming soon |
| Play with friends | 📋 | Over a local network, much later |

The plan and the findings are in [docs/PLAN.md](docs/PLAN.md).

## Requirements

- Windows 10 or 11
- Python 3.9 or newer, no extra packages
- Bloodhunt installed through Steam and closed while you install

## How to use

1. Download this repository:

   ```powershell
   git clone https://github.com/nobackslash/PragueAfterDark
   ```

2. Inside the project folder, install it into the game:

   ```powershell
   python pad.py install
   ```

3. Double-click `play.bat`. In the Elysium, press E to choose the mode and Q to play.

Progress is saved in `server/data/progress.db`. To start over, stop the server and delete that file. Delete it after simulating matches too: do not use a simulated level with the game and Steam open, because that could unlock real achievements.

To move your progress to another computer, stop the server and copy that same file.

`server/data/requests.log` records the game's requests and may contain account data. Review it before sharing.

### Installer

Close the game before using it.

| Command | What it does |
|---|---|
| `python pad.py status` | Shows what was found; changes nothing |
| `python pad.py install` | Downloads UE4SS 4.0.0 from its official repository, then adds it, the mod and the local addresses |
| `python pad.py play` | Starts the server and opens the game directly, without anti-cheat. Double-clicking `play.bat` does the same |
| `python pad.py uninstall` | Undoes everything `install` did and keeps your progress |

The game skips the account form, using its own option `-DisableSharkmobAccounts`. On the "development login" screen, press the login button (not confirmed to go through yet).

If the game asks for an account, do not use a real password: nothing checks it.

### Keys in the game

| Key | What it does |
|---|---|
| F1 | Opens the arena; 5 bots should appear after a few seconds |
| F2 | Adds 5 more bots |
| F3 | Opens Prague on a random street; 39 bots arrive over the first half minute. In the hub, F3 is the game's friends menu: use Q there |
| F4 | Opens the hub |
| F5 | Starts the tutorial |
| F6 | Changes how well the bots fight: mixed (default: each bot draws a level), easy, medium or the game's original level. Nothing shows on screen, and it goes back to mixed when the game closes |

### Tests

```powershell
python -m unittest discover -s server
```
```powershell
python -m unittest test_pad
```

The mod test simulates the game and needs Lua installed:

```powershell
lua mod/test.lua
```

## Folders

| Path | What it is |
|---|---|
| `pad.py` | Installs, runs and removes the project |
| `server/` | Local server and tests. The XP rules are in `progression.json` |
| `mod/` | Lua mod for [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) |
| `tools/` | Read-only readers for the `.pak` files and the Steam achievement schema |
| `docs/` | Plan and findings |

## Credits

Thanks to **[Bloodhunt Arena Revival](https://github.com/dimaxp4/bloodhunt-arena-revival)** by [dimaxp4](https://github.com/dimaxp4). Studying that project showed us the game could be opened offline and helped us understand what it expects from a server. The code in this repository is our own.

## License and rights

The code in this repository is under the [MIT license](LICENSE).

The license does not cover the game. Bloodhunt belongs to its owners, and this repository contains no game files. This is an unofficial project, not affiliated with Sharkmob, Paradox Interactive or the author of Arena Revival.
