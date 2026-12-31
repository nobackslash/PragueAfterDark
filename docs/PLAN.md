# Plan and findings

## Goal

Play Bloodhunt offline with real progression: a new account starts with nothing, and everything you earn is saved by the local server. An achievement may only unlock when its condition is met in the game.

**First version:** play in an arena with bots, earn XP, level up, close everything, reopen it, and still have the level.

The measure of success: somebody who does not know about the project should look at it and think the game is running again.

## Steps

- [x] Server with new accounts, XP, levels and SQLite storage
- [x] Approximate XP curve
- [x] Answers to the game and mod
- [x] Read the `.pak` files (names and configuration)
- [x] Installer that backs up what it changes and can undo it
- [x] First test with the game: tutorial, hub and arena load
- [x] Bots in the arena
- [x] Let the game finish its own login
- [x] Open the hub and matches when the game asks for them (matchmaking button)
- [ ] Check whether achievements unlock on their own
- [ ] Report the end of a match to the server
- [ ] Items, characters, archetypes and season
- [ ] Read the maps and blueprints that use Oodle compression
- [x] Prague with bots
- [x] Battle royale rules: survivor counter, victory, defeat, summary and return to the hub, civilians and soldiers. All seen in the game, including a player who really died: defeat, summary and the countdown back to the hub came by themselves
- [x] The closing red gas. The five waves were seen closing the whole city, with the clock of the gas three times faster in the test. Bots that stay in it for 30 seconds, and anybody who lies down in it for 10, are taken by the mod: the game turns off the regeneration of the downed inside the gas and nothing finishes them there, so the player would lie down forever. `Server_KillSelf`, used at first, is empty in the released executable (`0x140877720`)
- [ ] Bots should run from the gas. They fight on inside it when the player is there
- [x] 40 players in Prague, as in real matches: bots fill the places nobody took, three per step (first it was 20 bots, two per step), each with its own difficulty (0.3, 0.6 or 1). Measured on the owner's computer: about 60 to 70 frames per second with the 20 bots, 103 without any. In a muted test game: 40 right after the 40 players appear and 49 later with 28 alive, against 75 to 83 with 20 bots. Savings are still to be looked for
- [ ] Hush the downed and death notices of the bots, which also sounded for the player. The two notices kept by the player's controller were replaced by the game's own silent event, but the owner still heard the bots. The sounds of hitting somebody belong to the body of who shoots and play for any local player (`0x14129a62a`), so those of the bots were silenced too, but the owner still heard critical hits. A third source: the `TakeDamageAkComp` of each body plays the sounds of being hit for any local player. Its volume is now zero on the bots; still to hear in the game
- [x] Keep the loading screen until the player can move in Prague. The body hung in the air for some seconds, wearing the default clothes; the mod now asks for the game's own loading screen again (`CreateLoadingScreenForGameMode`) and fades it when the player is released. Seen in the game
- [x] Show the loading screen from the moment of Q, not after the map appears. The mod asks for it in the hub and pauses its fade-out until the player is released; seen in the game from Q to Prague without showing the map. The screen then did not leave, because the game forgets the first one when the map changes; the mod now hides every one. Seen in the game: from Q straight to the street
- [x] The player could not do anything in a match, neither keys nor mouse. The loading screens were only hidden, and a hidden one still takes all the input; the mod now removes them (`RemoveFromParent`). Reproduced and measured with real key presses: still before, walking right after the removal. Tests with an idle player do not catch this, so each test of a match must also walk
- [x] Let bots finish who they down. The match behavior has the diablerie, but the game asks whether the mode is `TigerTutorialGameMode` (`0x141437db0`): if it is, bots drop a downed target (`0x140fe4d00`) and their diablerie check fails (`0x140fff3a1`). Watched in the game: every bot turned away the moment its target fell. The mod now takes the closest standing bot there, calls `Server_StartDiablerize` and gives its behavior back; the player can be finished too. Seen in the game: seven bots finished in the first minute, and in the next match the log shows them feeding. Finishing the player is not seen yet
- [ ] Find why the game closed after about 6 minutes in Prague on 2026-12-30 (12:47), inside `UE4SS.dll`. Suspected, not proven: `LoopAsync` runs the mod on another thread, sharing Lua's state with the game's. The timers now run on the game's thread (`LoopInGameThreadWithDelay`); eight and a half minutes in Prague passed without closing, which is not proof yet
- [x] Open the hub already wearing the saved looks: after a restart the body kept the default ones, although matches showed the right ones. Fixed as in matches and seen in the game after a restart
- [x] Give each bot random looks, so they pass for players (`looks.lua` lists the pieces that fit each clan and body); the owner saw it in the game. The red shirt is the single look of the tutorial mode (`BotAppearance`)
- [x] Show the right options in the pause menu, and open it in matches. ESC did nothing there: the game refuses the menu while it still holds a loading screen (`CanOpenMainMenu`), so the mod lets go of it with `CloseLoadingScreen`. The buttons are now set on every menu the game creates. Seen in a match: back, settings, leave the session, leave the game
- [ ] Try "leave the session" in a match: it asks the server for the numbers of the match and waits for them
- [x] Fix heads and hair that did not equip in the customization screen
- [ ] Tell the player why a piece cannot be equipped (clan or body type), which the game does silently

- [x] Make bots fight like players. Three causes, all measured in the game. (1) They ran out of bullets: 9 of 14 had none after some minutes, and a bot without bullets only flees. They now get more when the bag is empty and are told to reload when only the magazine is. (2) A bot whose only gun is the default one of its body (`CombatComponent.DefaultRangedItemAsset`) flees with full health and bullets, looking for something better (`0x141010450`, `0x14100cef0`). In a real match it finds another in seconds; here it had nothing else. Clearing the default took the fleeing from 58% to about 21% of the samples and the combat from 11% to about 35%; who still flees is mostly hurt. (3) The game makes weak bots wait longer before shooting (`BotCombatTransitionDelayMax`), care less about who shoots them (`AttackedResponsePriorityDifficultyThresholdMin`) and never fight back when shot while healing (`MidHealFightOrFlightThreshold`); all three were changed in `TigerPlayerBotSubsystemSettings`
- [ ] Stop the game from closing when a bot looks at another whose gun is not in its hands (`0x14101d55d`, seen at 12:31 and 15:57 on 2026-12-30). To choose a target, the game reads the weapon the other fights with up close (`MeleeWeaponComponent.EquippedWeaponType`), which was empty. The mod now makes every bot draw its fists once before the pistol, and nobody fights before everybody has arrived. Being watched in long matches
- [x] Unlock the clan and archetype powers, which the tutorial keeps locked until its lessons (`UnlockDisciplineSlot`). Used in the game, and the icons are clear now
- [x] The mode screen: Blood Hunt open, trios, duos and team deathmatch with the padlock of the game and "coming soon" (`SetWarning` on the cards). Seen in the game
- [ ] Find why the test game closed at 15:34 on 2026-12-30 after 5 minutes in Prague: the garbage collection reached an object already freed from the variables of a blueprint (`0x142c87ff2`, offset 0xe0). Which blueprint is unknown
- [x] The clock and the notice of the gas showed 00. Both ask the match game state for the time, which is empty here (the match runs on the tutorial's). The clock (`TBP_UI_GameStateTimer_C`) takes the gas in its `HolyIncense` and works by itself; the number of the notice (`TBP_UI_GasPrompt_C`) is written by the mod. Seen in the game
- [x] Soldiers only aimed. They had a target and saw it, but `TargetToShoot` stayed empty. The mod now gives the order (`StartFireWeapon`), which the game still refuses when they point elsewhere. Seen in the game: 200 of health gone in about five seconds, with four soldiers a few meters away
- [x] Faster gas (`TimeScale` 0.6, the owner's request): about 9 and a half minutes for the five waves instead of 16
- [x] Bots fight before they feed: only who has nobody standing in sight goes after a downed one, and gives up when shot. `IsInCombat` was no good for this, because it lasts long after the fight
- [x] The blood hunt calls up to three bots within 150 m to whoever broke the Masquerade
- [x] Respawn in the Blood Hunt, none in Ranked, which has its own card. Seen in the game, both: in Ranked nobody came back and the gas ended the match of the player, with the defeat and the summary. In the Blood Hunt a player taken by the gas came back 10 seconds later on another street, walking. The new streets take some seconds to load and the body fell through them, so the mod holds the player up and tries again until the feet touch the ground. The game's ghost mode does not turn on in the tutorial mode; the mod keeps the player unhurt instead
- [ ] The count of kills beside the survivors (`PlayerState.Killer`): tested outside the game only
- [x] The number in the notice of the gas flickered: the game kept writing 00 over it. The notice now writes into a text nobody sees, and the mod into the one on the screen. Seen counting without a flicker
- [x] Nobody comes back inside the gas: the place must be outside the current circle and the next one (`IsLocationInsideHolyIncense`). Seen in the game: 13 came back, none of them in either
- [x] A bot gives up at once when another is already drinking the same prey, instead of standing around
- [ ] Bots use their fists when the magazine is dry and somebody is near, then go back to the gun. Seen switching in the game; still to confirm that the punches hurt
- [x] Each bot draws a clan and an archetype, with the powers and an outfit of that clan (`GetArchetypeData` into `TutorialBotArchetype`). Seen in the game
- [x] The mode screen marks a single mode and the corner of the Elysium shows it. The choice is confirmed just after the click: during it, the game takes the answer as a second click and starts a match
- [x] A match found is announced with the game's own window (`JoinGameMenu`) and counted 3, 2, 1; Q gives up. The window is closed before it looks for a server that is gone

**Next, once the match works** (asked for by the owner)
- [ ] The opening of the match, as in the owner's pictures: pick the area on the map (a random one without a choice), pick the archetype, wait for the players, then the picture dissolves into the street, the character walks in and everybody stands still during "match starts in"
- [x] Records and averages of the summary, kept by the local server. Seen in the game
- [ ] Battle passes one at a time, in order, from the first to the last. Finishing one starts the next, and the cosmetics come from them instead of being all there at the start
- [ ] The panel of the Elysium with the tier of the pass and the tracked challenges
- [ ] The "new rewards" screen when coming back to the Elysium
- [ ] The spectator screen, after losing
- [x] Fill in the summary of the match: cards, player level, archetype level, and the key that queues again. Seen in the game after defeats, not yet after a victory
- [x] The Steam name in place of "Tutorial", the name the tutorial mode gives to everybody. Seen in the game
- [x] XP reported at the end of a match, for the player and the archetype
- [ ] Tie every system to the progression: what each player and archetype level unlocks, locked until then
- [ ] Tie the challenges to the game, with the XP they give
- [ ] Go through every Steam achievement and check that it can still be earned offline by playing. Where the original condition became impossible (killing other players, for example), adapt the condition so that bots count. Never unlock one that was not earned
- [ ] The characters of the Elysium: people to talk to and their missions. The menu says "talk to Custos, caretaker of the Elysium" to start them. Everything seems to be in the game, loaded in the hub but with nobody created: `TBP_NPC_Primogen_C` and one class for each primogen (Brujah, Nosferatu, Toreador, Ventrue), the dialogue lists `DA_NPC_Dialogue_*` (Custos is the `Keeper`), their animations, voices and the quest conditions
- [ ] Every tab of the menu working, with a way to unlock the missions: battle pass, archetypes, challenges, missions, mastery, journal, social and inbox, showing the real progression. The shop is the exception: it sold for real money
- [ ] The whole HUD of the original match
- [ ] Blood resonance of the civilians, with its bonus when feeding
- [ ] Breaking the Masquerade: using powers in front of humans marks the player on the map
- [ ] The most wanted player
- [ ] The kill feed. The game has it (`SetDisableKillFeed` in its options), but nothing shows in our matches
- [ ] Chests with weapons and armor around Prague
- [ ] Trios, with bots as teammates who can revive the player
- [ ] A launcher anyone can download: it finds the game on Steam (or asks for its folder), backs up and installs, starts the game, and on uninstall puts everything back and removes itself. `pad.py` already does the finding, the backup, the install and the undoing; what is missing is a window and a single program that does not need Python. It must not carry game files

**Roadmap, much later**
- [ ] Play with friends over a local network (Hamachi, Radmin and the like): one player hosts, the others enter that network and use the host's server, everybody lands in the same hub and then goes to matches together. The game already asks the server for a place and receives an address in the `Matched` push, so the host's server can always answer with the host's own address. The first thing to find out is whether the released game can host other players at all, since it was made for dedicated servers

## Findings

**Tested in the game (2026-12-30)**
- The game opens without anti-cheat, plays the tutorial, and loads the hub and the arena.
- It asks our server for the regions, the client version and the login queue. Then the mod opened the hub, which may have cut the login short. No player data was requested, so the level does not reach the game yet.
- The arena opens empty: bots are extra local players and must be created by a separate call. `Server_SpawnBots` cannot be used: in the released executable its validation always refuses. `SpawnTutorialBot`, on the tutorial game mode the arena already uses, reaches the same code without that check. The mod now calls it, moves the bots near the player and removes them before changing maps. This works in the game: 5 bots appear.
- The bots stood still. In the game's memory, bots of the tutorial mode run the behavior `B_Tutorial_AIPlayer_Dumb`, while their AI controller keeps the match behavior, `B_AIPlayer`, in `BehaviorTree`. The mod now starts that one with `RunBehaviorTree`; confirmed in the game's memory, but the bots still did not move.
- Two more things held the bots, both seen in the game's memory. They were unarmed, so their state was `Fleeing`. And the task that picks where to walk always fails when the game state has no `HolyIncense` (the red gas), which the arena lacks. The mod now creates a hidden gas with no waves and gives each bot the game's default pistol through `AddToInventory`, as the game does when a player is born (not tested in the game yet).
- With the gas and the pistol the bots still stood still. The radius in which they search for a place is the smaller of 2000 cm and the gas circumference divided by 2 pi, and that circumference is -1 until the first wave, so the radius was -0.16 cm. The value is not a named property (it is at 0x230 of `TigerHolyIncenseWaveComponent`); the mod reaches it with `RegisterCustomProperty` and sets it once. Confirmed in the game: the bots walk, run and shoot at each other and at the player.
- The movie on every map change is the tutorial mode's opening: `TBP_TutorialGameMode` creates `TBP_UI_MoviePlayer` with `V_TUTORIAL_INTRO_01`. The mod calls its `CancelPlayback`, which closes the movie and tells the mode it ended, as the skip key does. The real tutorial (F5) keeps it. The mod log shows the movie skipped in the hub and in the arena.
- The empty survival guide beside the screen is the tutorial mode's list of objectives (`ObjectiveTracker`), created on every map. The mod hides it on the maps it opens and leaves it in the real tutorial (confirmed in the game).
- Prague (F3) closed the game with the same "Couldn't spawn player" as the hub. With `?game=Tutorial` it opens, and the game starts its own tutorial there. The missions are part of the Prague map and should be waiting for the mode's `OnTutorialStart`, so the mod clears that event before it ends the opening movie.
- Without the missions, the player stays locked in the tutorial's sewer, because a mission is what calls `UnlockPlayer`. The mod moves the player to one of the 149 birthplaces of real matches (`TBP_PlayerStart`), waits for the streets to load and calls `UnlockPlayer` itself. Prague's red gas is the tutorial's too and leaves only about 100 m around the sewer free, which held the bots; the mod replaces it with its own. A bot that stays in one place far from the player is moved to another birthplace. Checked in the running game: the player stands in the street with full health and all 5 bots walk 65 to 139 m in 30 seconds. Playing there with the keyboard is not tested yet.
- The game also has the options `EnableBotsAsClients=N`, `BotsIgnorePlayer=` and `OnlyBotsAliveEndsMatch=`, read by its battle royale game mode.
- After the login the game now goes to the hub by itself. This works in the game.

- With `steam_appid.txt` next to it, the executable enters a developer mode and leaves Steam off, so the login stops with a "Steam is not running" message. Its own option `-SetPlatformOSS=steam` turns Steam on and the login goes further.
- The account screen fails with a network error (curl 35): its login library requires HTTPS with a trusted certificate. Adding ours to the game's `cacert.pem` does not work, because the game checks that file and closes with "cacert.pem contents has been changed". We leave the file alone.
- The game has an option, `-DisableSharkmobAccounts`, that turns that account off. With it, the game skips the account form and shows a "development login" screen with one button. That button asks for `/playerdata/tickets`.
- The button first failed with "Internal error" because our ticket had the wrong fields. The replies for ticket, player, characters, season and game modes now follow the formats in the executable. The ticket is now accepted.
- The next request, `/playerdata/player`, still gave "Internal error": `CardData` must be JSON text. Fixed and accepted by the game.
- The game then crashed reading the characters: `CharacterAppearance` must hold a `PersistentAppearance` object, because the game uses an unset pointer when it is missing. Fixed: the login now completes.
- The game then opens a WebSocket at `/push/ws`. When refused, it shows a network error (`SRV:00000000`). It sends `GameClientRegisterReq` and expects `RegisterRsp`, then sends `GameClientHeartbeatReq` (`server/push.py`). The game now accepts the channel.
- At the same time it asks for a place with `/session/sessions/placements`. `partysession` is the hub. The real answer is a `Matched` push with the address of a match server, which does not exist offline, so our server leaves the map's name in a temporary file and the mod opens it. This works in the game.
- The hub with its own game mode closes the game with "Couldn't spawn player" (`SRV`, id 1). Its `Login` only accepts players registered by the network step before it (`PreLogin`), which a local player never goes through, so no server reply can fix it. A `?GameSessionToken=` made no difference. The hub is opened with `?game=Tutorial` instead, and the mod swaps the interface, controller, player state, game state and pawn classes between the two modes' default objects. This brings the hub's original menus. The classes are swapped, not copied: the game deletes a class that no mode holds, and that closed the game on the next map.
- The hub's classes are only in memory after its first load, so the mod opens the hub twice at the first visit.
- Q in the hub only marks the player as ready; the mod then calls the game's own `FindMatch`, and the request, `Matched` push and map change follow as usual. Tested in the game: hub, Prague, hub and Prague again.
- Leaving the hub closed the game: it announces that the player is no longer ready, and the menu answers by asking for the keys of a controller without input (`GetKeysForAction`). The mod clears the listeners of `OnGroupReadyStateChanged` before leaving.
- The first Q shows the game's two-minute rules video. The game forgets it was shown, so the mod keeps a file next to the game's saved files and the video plays only once.
- The mode card was locked as "group too large" because the group size field is `GroupSize`, not `GroupingMode`.
- The tutorial's bots have difficulty 0; the game's setting is 1. The mod uses 1 (F6 changes it). At 0.6 they downed a player standing still in the arena within seconds, but were easy to beat in Prague.
- Everyone in a real match is born with a common pistol and 36 bullets, unless they already carry a gun (modes with respawn can turn this off). The tutorial mode skips that, so the mod does it. Seen in the game: Prague's bots carry the pistol and pick up better weapons on their own. The player gets it too, confirmed in the game.
- Bots are local players, so the numbers of the damage they caused appeared on the player's screen, even from far away. Removing their `DamageFeedbackComponent` closed the game: `0x141286f78` uses it without checking that it exists. The class's default object is no good either, because `0x14126bf10` needs a world. The mod now gives each bot a component created in the world itself, which has a world but no owner, and the game draws nothing for it. Seen in the game: three and a half minutes in Prague, seven hits on the player measured in memory, no crash. The missing numbers were only seen in one screenshot, not during a long fight.
- The game's item catalogue (`TBP_ItemDatabase`) has 3,073 entries, each with a numeric code; 177 are free for everyone. `InventoryItems` in `/playerdata/player` lists what the player owns: a map from code, as text, to amount. The server sends the 2,031 locked cosmetics (`server/cosmetics.txt`). Perks, currencies, XP rewards and the four battle passes (seasons 0 to 3) are left out, to be earned. Confirmed in the game: all 2,035 codes became real items, and locked hairstyles show up in the customization screen.
- The game saves the character's looks by itself (`POST /player/characters/N/data`) when the customization screen closes, but only for a character it got from the server. It decides that from two options in the map's address: `Ticket` (who is playing) and `CharId` (which character). Without them the player is an offline account with a temporary character, number 254, that always starts over. The server now writes both in the travel file, with the character used last, and the mod adds them when it opens a map. Seen in the game: face, hair and outfit kept after restarting (all 15 parts as saved).
- In a match the looks also reach the player's state, but the body keeps the default clothes: in a network game their arrival (`OnRep_CharacterAppearance`) dresses it, and a local player gets no such call. The mod makes that call once the player is on the street. Seen in the game: the chosen outfit appears in Prague.
- Every piece lists the clans and the body type it fits (`+0xE0` of `TigerInventoryItemBase`, three bytes each; an empty list means any). Four unnamed Epsilon heads have that list empty, though each is made for one body. The server used to give them, so a male head could go on a female body: the neck did not match the clothes, and outfits for the other body were previewed but refused without a message. They are no longer given. With a normal head, hair equips again and the body type changes in both the menu and the saved character; the owner confirmed it in the game. The menu already filters outfits by body type, but a refused piece gives no message.
- In the wardrobe the first click on a piece only previews it; the second one equips it and shows a check mark. That is how the game was made.
- Closing the game's window in the hub crashes it (seen twice, same place): the player's controls are destroyed first, then the player's state announces the change and the menu asks for the keys of an action (`0x1414069d0` reads the missing `PlayerInput`). A hook on the end of actors runs too late to prevent it. Looks saved when the customization screen closed are not lost. Leaving for a match does not crash. Not solved yet.

Everything below comes from reading the game files. It shows what exists, not that it works.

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
- The gas of the real matches is a `TBP_HolyIncense_C` kept in the level `GL_Gameplay`, with the outline of the whole city (331 points). When a match starts, the game keeps only the gas whose `ValidForGameType` is its own kind of match, and this one is made for 1 (battle royale) while the game thinks it is in 2 (tutorial). The mod swaps the two kinds in `RegisterInitGameStatePreHook`, just before that choice. Then `Settings.BalanceMode = 0` with `OnRep_Settings` prepares the five original waves and `Multicast_BeginAssaults(time)` starts the clock
- The five waves are shown at 30, 245, 415, 580 and 765 seconds and the last one ends at 945. They take 43, 76, 92, 100 and 100% of the city (`DT_HolyIncenseWaves`). Where each one ends was drawn by the servers, by a function that refuses other game modes, so the waves came without a shape and nothing moved. The mod fills it in (`RevealedWaves[n].Positions`, one final position per point of the outline) by shrinking the outline towards one of the city's 56 havens, and calls `OnRep_RevealedWaves`. The wall, the damage, the red screen, the map and the warning are the game's own. Seen in the game: 48 of the 148 birthplaces were in the gas after 160 seconds, 63 after 188
- The haze over the icons of the powers is the tutorial's: `Tutorial_Toggle_Silence_VFX(false)` takes it away. Seen in the game
- Only the streets within some 120 m of the player are loaded. A bot farther away hangs in the air until they load, so the distant ones wait there, still counted as alive, and come a few at a time
- The mod must never ask for `LocalPlayers[i]` beyond the end: it creates an empty place, and the game closes
- The red gas, the civilians and soldiers (`TigerNPCSpawningCoordinator`) and the win conditions all have functions that follow the state of the match (`MatchStateChanged`), and the game has a `SetMatchState`.  Starting the match by hand does not help: the coordinator only starts the clock of the judge, an enemy that comes after 10 minutes.
- The points of the map are already in Prague: 1,187 for civilians and 100 for soldiers. The original numbers are in `DT_NpcSpawnBudget` (280 civilians, 50 more in busy places, about 4 soldiers in each guarded place); the tutorial has its own table with zeros. Creating everybody at once is not reachable from the mod, but each point has `ManuallySpawnNPCs`. Seen in the game: 24 civilians on the streets, the prompt to feed on them, and the notice of the blood hunt when bots broke the Masquerade in front of them.
- `Client_ShowWinScreen` gives up without the match game state, but its screen, `TBP_UI_WinScreen`, can be created directly. Seen in the game: the victory, then the summary of the match with its countdown, then the hub, all by the game itself. `Client_ShowDeathScreen` does not have that check.
- The survivor counter shows "?" until `UpdatePlayerCount` is called; with the number given, it shows it. Calling it on the copy that belongs to the spectator screen's template closes the game.
- Respawn is a feature of the original mode (`TBP_RespawnFeature`): one extra life, back after 8 seconds, 8 seconds out of reach, off from the fourth wave of the gas on, full health. The game's own text says it is turned off in Ranked. The original server drove it, so the mod follows the same numbers and calls the game's `Multicast_RespawnPlayerWithTransform`. Feeding on some civilians gave a life back in the original; not done yet
- `TigerMatchRecapComponent`, in the state of each player, adds up the damage of the match, but offline each hit goes into `OutgoingDamage` of both sides. `TigerPlayer:Multicast_OnDamageTaken` tells each hit once, with who gave it
- The summary (`TBP_UI_PostMatchScreen_C`) opens in a map of its own, `ML_Transfer`. The numbers go into `Tiger_Match_Stats` some seconds later, followed by `StatsReceived`: earlier they show nothing. Each call after the first also turns a tab. Its level tables start empty and hold the total XP of each level, counting from level 0
- Keys arrive more than once at the summary, so one press can count as two
- There is also a PvP arena map (`ML_PvPArena_2`), 14 Prague areas for smaller modes, and the team deathmatch rules.

**Progression**
- Player XP came from eliminations, diableries, assists, damage and placement, each with a multiplier and a cap.
- No player level XP table showed up in the executable or in the `.pak` file names. It probably only existed on the official server.

**Reply formats**
- The player level is read from `GenericExps["player"]`, with `Level` and `Exp`. Archetypes use `Arch_1` to `Arch_8`.
- Season and game mode settings travel as JSON text inside a `Config` field.
- A character needs `ArchetypeType` inside its `Data` text, or the game ignores it. When it has no valid appearance, the game uses the archetype's starter look.

**Character selection**
- Arena Revival reports it as broken offline, which keeps battle royale from opening.
- The game only knows the archetypes `Ventrue01` and `Ventrue02`, not `Ventrue`, and its configuration sets `/playerdata` as the base address for player data. Our server follows both.
- **Hypothesis:** this may be enough to unlock the selection screen.

**Places that show text or images from the server**

| Place | Request | Status |
|---|---|---|
| Legal screens (agreement, privacy, newsletter, export, Korea) | `/Legal/<document>/<language>.txt` | Seen in the game; now shows our texts |
| Popup after the title screen: title, paragraph, image | `/promo/promo_config.json` | Ours is ready; not seen in the game yet |
| Events: title, description, banner, dates, challenges, rewards | `/config/configuration/eventConfigs` | Format known; empty for now |
| Inbox: header, paragraphs, images, rewards | address unknown | Format known; not done |
| Admin messages | `/adminMessages` | Message format unknown |
| Store: names, descriptions, images | `/store/storeentries/v2` | Format known; not done |
| Season banner | `/playerdata/seasonConfigs/` | Points to an image in the game files; empty for now |
| Region name | `/session/regions/` | Shows "Local" |
| Login queue, party maintenance, bans and mutes | several | Not needed offline |
| Account service errors, such as the nickname check | login library | Turned off with the account |

The texts are in `server/texts.py`. The news menu has images in the game files; whether its text comes from the server is unknown.

**`.pak` files**
- They are not encrypted and hold 236,537 files. Configuration files open directly; many maps and blueprints use Oodle compression and have not been read.

## XP curve

An approximation based on player reports in a [PSNProfiles thread](https://forum.psnprofiles.com/topic/125728-level-50-trophy/):

- level 50 after about 420 matches and 40 hours in matches;
- short matches needed per level: about 8 at level 23, 10 at 25 and 20 at 38.

Eliminations, assists, diableries, damage and place now add to the XP of a match, so that an average match still gives what those reports suggest.

## Visual identity

Red moon over a dark Prague skyline, with a few lit windows. Every image is our own drawing: no game art or logos.

| Use | Color |
|---|---|
| Night | `#0E0814` |
| Moon and highlights | `#CE3432` |
| Secondary text | `#D67870` |
| Lit windows | `#C4803C` |
| Main text | `#F0E4E0` |

Titles use bold Garamond. `python tools/make_banner.py` draws the whole kit into `assets/brand/`:

| File | Size | Use |
|---|---|---|
| `game-banner.png` | 1720x880 | The game's popup, the size of its own image; copied to `server/assets/welcome.png` |
| `github-banner.png` | 1720x720 | Top of the READMEs |
| `github-social.png` | 1280x640 | Social preview in the GitHub repository settings |
| `thumbnail.png` | 1280x720 | Thumbnail |
| `icon.ico`, `icon.png` | 16 to 256, 512 | Launcher |
| `background.png` | 1720x880 | The art without the title, for the launcher window |

## Rules

- Never change game files without a backup.
- Offline only, against the local server.
- Never commit game files.
- Keep what was tested separate from what is a guess.
