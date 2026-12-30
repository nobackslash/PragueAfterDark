![PragueAfterDark: a red moon over the Prague skyline](assets/brand/github-banner.png)

**English** | [Português](README.pt-BR.md)

# PragueAfterDark

A fan project to play **Vampire: The Masquerade - Bloodhunt** offline with real progression: start from zero, earn XP, level up and complete the achievements by playing.

The official servers shut down on April 28, 2026. The idea is a local server that takes over their role.

> **Work in progress.** The game opens offline, and the tutorial, the hub and the arena load, and the arena and Prague have bots that fight. The hub has its original menus, and its play button opens a match in Prague. XP and saving do not work in the game yet.

## Status

| Part | Status |
|---|---|
| New account, XP, levels and saving | Done, not tested in the game |
| XP curve | Approximation based on player reports |
| Answers to the game (login, configuration, characters) | Partly tested: the game accepts the first ones |
| Mod that leads to the tutorial, the hub and the arena | Works in the game |
| Bots in the arena | Work: they walk, run and shoot at each other and at you |
| Hub menus | The original ones open; several still have no content (shop, season, challenges) |
| Matchmaking button | Works: the hub's Q opens Prague with bots |
| Game mode screen | Blood Hunt (solo, with one respawn) and Ranked (solo, no respawn, no ranking kept) can be played; trios, duos and team deathmatch are shown locked, as coming soon |
| Installer (UE4SS and game configuration) | Works; undo tested only on an install without playing |
| End-of-match report (mod) | To do |
| Cosmetics | The server gives all 2,031 of them (outfits, hair, tattoos, emotes, cards) and the game accepts them; your looks are saved, come back after a restart and show in the match (in the wardrobe, click a piece twice to equip it). Pieces are limited by clan and body type, as in the original |
| Season, battle pass and shop | To do |
| Steam achievements | Under investigation |
| Prague with bots | Opens on a random street with 39 bots of mixed skill, 40 players as in real matches, that fight and finish who they down, civilians to feed on and soldiers. The original red gas closes the city in five waves. The last one standing wins; then come the summary of the match and the hub. |
| Battle royale rules | Under investigation |

The plan and the findings are in [docs/PLAN.md](docs/PLAN.md).

## Requirements

- Windows 10 or 11
- Python 3.9 or newer, no extra packages
- Bloodhunt installed through Steam (only needed once the project connects to the game)

## How to use

For now you can run and test the server on its own.

1. Download this repository:

   ```powershell
   git clone https://github.com/nobackslash/PragueAfterDark
   ```

2. Inside the project folder, start the server. It only accepts connections from this computer:

   ```powershell
   python server/server.py
   ```

3. In another terminal, simulate a match and look at the profile:

   ```powershell
   Invoke-RestMethod http://127.0.0.1:8080/local/match -Method Post -ContentType application/json -Body '{"id":"test-1","seconds":600,"kills":3}'
   ```
   ```powershell
   Invoke-RestMethod http://127.0.0.1:8080/local/profile
   ```

Progress is saved in `server/data/progress.db`. To start over, stop the server and delete that file. Delete it after simulating matches too: do not use a simulated level with the game and Steam open, because that could unlock real achievements.

To move your progress to another computer, stop the server and copy that same file.

`server/data/requests.log` records the game's requests and may contain account data. Review it before sharing.

### Installer (experimental)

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
