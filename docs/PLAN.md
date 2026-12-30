# Plan and findings

## Goal

Play Bloodhunt offline with real progression: a new account starts with nothing, and everything you earn is saved by the local server. An achievement may only unlock when its condition is met in the game.

**First version:** play in an arena with bots, earn XP, level up, close everything, reopen it, and still have the level.

## Steps

- [x] Server with new accounts, XP, levels and SQLite storage
- [x] Approximate XP curve
- [x] Answers to the game and mod
- [x] Read the `.pak` files (names and configuration)
- [ ] Installer (UE4SS, mod and game configuration)
- [ ] Back up whatever gets changed and run the first test, recording the game's requests
- [ ] Check whether achievements unlock on their own
- [ ] Report the end of a match to the server
- [ ] Items, characters, archetypes and season
- [ ] Read the maps and blueprints that use Oodle compression
- [ ] Prague and battle royale with bots (may not be feasible)

## Findings

These come from reading the game files. They show what exists, not that it works. **Nothing has been tested in the game yet.**

**Achievements**
- There are 35, each tied to a `STAT_ACH_*` stat and set up for Steam in the game's own configuration.
- The executable has the functions that write them. The Steam schema has no permission flag, which suggests the client can unlock them.
- The level achievements (5, 25, 50) seem tied to the player data sent by the server. Never report a fake level with Steam open.
- The write log (`LogTigerAchievementWrite`) is off by default. Turning it on would help testing.

**Bots and modes**
- The game contains bots that play like players, with settings for difficulty, aim (20% to 85%), healing and powers.
- The whole Prague map is there: `/Game/Generated/WorldStreaming/ML_Prague_Streamed`. The tutorial uses it too.
- `TBP_MatchGameMode` is the default game mode, so opening Prague without `?game=Tutorial` should use the match mode.
- The minimum number of players is zero (`MinPlayersToStartMatch=0`). By default the win condition is off (`bEnableWinningCondition=False`) and respawning is on (`bRespawnPlayerOnDeath=True`).
- There is also a PvP arena map (`ML_PvPArena_2`), 14 Prague areas for smaller modes, and the team deathmatch rules.

**Progression**
- Player XP came from eliminations, diableries, assists, damage and placement, each with a multiplier and a cap.
- No player level XP table showed up in the executable or in the `.pak` file names. It probably only existed on the official server.

**Character selection**
- Arena Revival reports it as broken offline, which keeps battle royale from opening.
- The game only knows the archetypes `Ventrue01` and `Ventrue02`, not `Ventrue`, and its configuration sets `/playerdata` as the base address for player data. Our server follows both.
- **Hypothesis:** this may be enough to unlock the selection screen.

**`.pak` files**
- They are not encrypted and hold 236,537 files. Configuration files open directly; many maps and blueprints use Oodle compression and have not been read.

## XP curve

An approximation based on player reports in a [PSNProfiles thread](https://forum.psnprofiles.com/topic/125728-level-50-trophy/):

- level 50 after about 420 matches and 40 hours in matches;
- short matches needed per level: about 8 at level 23, 10 at 25 and 20 at 38.

XP per kill is set to zero and should be revisited, since the executable suggests eliminations gave XP.

## Rules

- Never change game files without a backup.
- Offline only, against the local server.
- Never commit game files.
- Keep what was tested separate from what is a guess.
