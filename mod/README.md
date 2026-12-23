# Roboquest Archipelago mod

The in-game half of Roboquest Archipelago. It is a [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) mod in
two parts that load together from `ue4ss/Mods/RoboquestAP`:

- **`dlls/main.dll`** (C++, `src/`): the connection to the Archipelago server through
  [APCpp](https://github.com/N00byKing/APCpp), the AP profile (which checks were sent, which seed this
  save belongs to), and the separate save. It gives the Lua scripts a small API, the `RQAP` table.
- **`Scripts/`** (Lua, `game/RoboquestAP/Scripts`): hooks on the game's unlock functions that turn
  unlocks into checks, and the calls that hand out received items.

> **Status: early test builds.** The connection, profile, separate save and the rules are tested here
> (including a full seed against a real Archipelago server). A first play session confirmed the
> connection, stage entry, boss, class spot and basecamp purchase checks, and keys, gadgets and classes
> arriving. The third confirmed the save guard restoring the normal save after a quit, skipping the
> tutorial, the starting class, taking back classes and keys, and wrench grants (`OnGrantWrench`). The
> rest is listed under [Not confirmed yet](#not-confirmed-yet).

## What it does

| Game event | Check sent |
|---|---|
| Entering a stage | `Enter <stage>` |
| Beating a stage boss | `Defeat the <stage> Boss` |
| Finding a power crystal | `<stage> Power Crystal` |
| Picking up a key, the Grappling Hook or the Fire Boots | `Find <key>`, `Find Gadget: ...` |
| Unlocking a class in a level | `Class Unlock Spot: <class>` |
| Finishing an NPC quest, or finding Buddy Bot, the Shovel or Captain Mc Slice | `Quest: <quest>` |
| Buying a basecamp upgrade | `Basecamp Purchase: ...` |
| Reading a data log | `Data Log: ...` |
| Steam achievements (the enabled groups) | `Achievement: ...` |
| New weapon / enemy compendium cards | `Weapon Card N`, `Enemy Card N` |

Unlocks are read from the save, not just from the hooks: the game replays every saved unlock each time
it loads a profile, so the mod compares the save with what it saw before and only new entries count. The
first time a profile is seen, whatever it already holds is the baseline.

Received items: Power Crystals, gadgets, classes, Buddy Bot, the Shovel, Captain Mc Slice, the
Collector and Endless Mode are unlocked in the game once each. A received key opens its door (the
door's `EPermanentReward`) instead of putting the key in the save. The game stops spawning a key's
pickup once the player has its door (tests 5 and 6): each `DT_Collectables` key row lists its door in
`OtherRewardsToCheck`. The mod empties those lists, so the pickup still spawns and is still the check;
if they can't be emptied, a received key sends its `Find <key>` check itself. Basecamp upgrades are applied to the
player at the start of every stage (and at once when one arrives during a stage). Filler is applied
once, during a run: 3 to 10 Wrenches, 3 to 10 Power Cells, or a random item (`DT_Items`, rolled by
rarity within `pickup_min_rarity`..`pickup_max_rarity`, lower rarities more likely, rerolled if the
player has it and not corrupted, a lower rarity if none is left) added straight to the inventory
(`Character_Player:OnPickItem`); if no item can be given for about 10 seconds of a run, Wrenches come
instead. A Data Log unlocks a log the player doesn't have yet (its pickup stays in the world and stays a
check; a replay of the log at the basecamp is not a find); with every log unlocked it is Wrenches.
Filler waits for the start of the next stage, so what arrives at the basecamp is given at the start of
the next run.

Things the game unlocks on its own that are Archipelago items (keys, gadgets, classes, Power Crystals,
the special weapons, the Collector, Endless Mode) are taken back, so they only come from Archipelago. A
gadget picked up in a level is also taken off the player. A special weapon found in a level is only
taken back at the basecamp: the game re-grants Buddy Bot on every weapon swap (test 6). Buying a basecamp upgrade is a check; the
game's own application of an upgrade that hasn't been received (`CreateMetaReward`) is turned into a
no-op, so its effect only comes with the Archipelago item.

Messages from the multiworld (items received and sent, DeathLink, connection) appear for 10 seconds
in the top-left corner of the screen, at most 4 at a time, and in the log.

**Quality of life** (seed options): a new save skips the tutorial (`skip_tutorial`, on by default);
finishing a stage with an S rank gives 10 bonus Wrenches and an A rank 5 (`s_rank_wrenches`,
`a_rank_wrenches`), doubled on a stage with a boss; the wrenches you collect can also be multiplied
(`wrench_multiplier`, off by default; the mod watches the total and adds the extra); each stage boss can
give bonus wrenches (`boss_wrench_bonus`). `starting_class: random` picks a random starting class
(Superbot can't start: much of the class relies on gadgets); the mod unlocks and selects it and takes
the default Guardian away when it isn't the starting class.
Compendium cards come faster (`card_multiplier`, 300% by default, so a third of the kills): enemies drop
their card more often (`CompendiumCardLootChance` in `DT_Enemy`, capped at 100%) and each weapon kill
counts for more (`CompendiumProgressionMultiplier` in `DT_Weapons`). With `card_filler` (off by default)
Weapon Cards and Enemy Cards are also filler items: each unlocks a random card the compendium is missing
(`GetMissingWeaponCards` / `GetMissingEnemyCards`, then `OnLootCompendiumCard`), never a boss's card, and
shows the game's card notification; Wrenches when every card is unlocked. Found and received cards both
count for the card checks, which are only sent when `card_checks` is on. A boss's enemy card (the game
drops it the first time the boss is beaten) sends the boss check of the stage it drops in; the boss's
death (`ABossTile:OnBossDeath`) still sends it too. The log says "Boss card X looted in Y".

The game's own "unlocked" splash appears when an item arrives from Archipelago: in a level or the
basecamp, keys, gadgets and crystals are given through the player the way the game's pickups are, and
the mod asks for the splash itself when the game didn't show one. A received gadget is equipped. When
the game unlocks something itself that the mod then takes back, its splash is stopped before the game
broadcasts it (the delegate the splash widgets listen to is cleared for that call); one that reaches the
text widget anyway is ended through the widget itself. The check shows in the corner.

The basecamp board says what each upgrade holds: after connecting, the mod asks the server what every
basecamp purchase holds and sets that upgrade's description to "[Player]'s [item]". A Roboquest
basecamp upgrade keeps the game's description of it under that line. The answers are kept in the
profile, so the board stays labelled when playing offline. Board images are unchanged.

The locked classes in the class area say where they are: "Unlocked by the Archipelago location X" (with
"in [Player]'s world" when it is in another world), from the seed's `class_locations`; the starting
class says "Your starting class". The text is written into `PlayerClass.UnlockDescription` in
`DT_PlayerClasses` (each row keeps its data in one `PlayerClass` member; `DT_Enemy` and `DT_Weapons`
rows do the same with `Enemy` and `Weapon`).

**Goal** (`goal`): with Power Crystals (the default), beat the final boss while holding the required
number of Power Crystals received from Archipelago (`required_power_crystals`, 6 by default); beating it
with fewer tells you how many are missing. With Classes, beat the final boss with the required number of
different classes (`required_classes`, 3 by default, the starting class included); the mod remembers
each class that won. Either way, only a win on `required_difficulty` or harder counts (Discovery by
default, so any win).

**DeathLink** works both ways when the seed has it on.

## Installing (Windows)

1. Download `RoboquestAP-<version>.zip` (from the CI run's artifacts until there are releases).
2. Unzip it into `RoboQuest\RoboQuest\Binaries\Win64` of the game install
   (Steam: `C:\Program Files (x86)\Steam\steamapps\common\RoboQuest\RoboQuest\Binaries\Win64`).
   It contains UE4SS itself (`dwmapi.dll` and `ue4ss/`) and the mod; the two must come from the same build.
3. Start the game. The connection screen opens on the title screen: type the server address, your slot name
   and the room's password (if any) and press Connect or Enter. It is saved in `config.json`, and the mod
   connects on its own the next time (`auto_connect`). Press F7 to open the screen again (to change the slot,
   or see whether you're connected). The console (below) or editing `config.json` works too.

To uninstall, delete `dwmapi.dll` and the `ue4ss` folder. Your normal save is untouched (see below).

### Console commands

Open the console with `~` (UE4SS enables it).

| Command | |
|---|---|
| `ap_connect <server:port> <slot> [password]` | Saves the connection in `config.json` and connects |
| `ap_connect` | Reconnects with the saved settings |
| `ap_status` | Connection, items received, crystals held, goal |
| `ap_say <text>` | Chat to the multiworld |
| `ap_disconnect` | |
| `ap_resync` | Grants every received item again (e.g. after the save was reset) |
| `ap_menu` | Opens or closes the connection screen (same as F7) |

The mod logs to `ue4ss/Mods/RoboquestAP/RoboquestAP.log` and the UE4SS console.

### config.json

| Key | Default | |
|---|---|---|
| `server` | `archipelago.gg:38281` | `host:port`; `ws://` / `wss://` prefixes are fine |
| `slot`, `password` | | |
| `profile` | `archipelago` | Names the AP profile. One profile belongs to one seed; the mod picks a new one by itself for a new seed (below) |
| `auto_connect` | `true` | |
| `separate_save` | `true` | Use the profile's own save files instead of the normal ones |
| `save_games_dir` | | Empty means `%LOCALAPPDATA%\RoboQuest\Saved\SaveGames` |
| `shared_save_patterns` | `*Controls*`, `*Graphics*`, `*Settings*`, `steam_autocloud.vdf` | Files that stay shared (settings, key bindings, Steam's cloud marker) |

### Separate save

A randomizer run must not touch your normal progress. When the game starts, the mod moves the game's
save files aside and puts the profile's in their place (a fresh save the first time). Settings files
stay shared. Before the first swap it also keeps a one-time copy of the original folder in
`profiles/_save_swap/save_before_archipelago`.

The game doesn't let mods run anything reliably while it exits, so the normal save is put back by a
small helper, `dlls/RoboquestAP-SaveGuard.exe`: the mod starts it with the game, it waits until the game
process has ended (a normal quit or a crash) and then restores, logging to `SaveGuard.log`. If even
that doesn't happen (the helper was killed or is missing), the next start of the game with the mod
notices the swap was still active and recovers before swapping again.

Files live in `ue4ss/Mods/RoboquestAP/profiles/<profile>/` (`ap_state.json` and `SaveGames/`).

**A new seed** gets its own profile, so it starts on a fresh save. When the mod connects to a seed other
than the one its profile belongs to, it disconnects, writes a new profile name (`<slot>-<seed>`) into
`config.json` and asks you to restart the game: the save was already swapped in at startup, so the new
profile's fresh save takes over at the next start. The old profile and its save stay as they were, and
setting `profile` back in `config.json` returns to that seed.

**Resetting progress** in the game's settings starts the profile's save over (the normal save isn't
touched while the mod runs). The mod notices (the tutorial is no longer done, or the save lost almost
every unlock at once, right after the game's `CreateSaveFiles`) and sets the fresh save up as at the
start of a seed: the tutorial skipped (if the seed skips it), classes the seed hasn't given taken back,
the starting class selected, and every received unlock given again without its splash. Checks stay sent,
and one-time items (Wrenches, Power Cells, random items) are not given twice. Log: "The game's progress
was reset (...)".

**Steam Cloud** syncs the SaveGames folder (`RQProfile.sav` and friends) when the game starts and after
it exits. The mod swaps the profile's files in after Steam's download at startup. The save guard is
started by the game, so Steam should count it as part of the game and upload only after it has put the
normal save back. **Not confirmed yet**: until it is, keep Steam Cloud off for Roboquest while playing
with the mod. Don't uninstall the mod while the swap is active (`profiles/_save_swap/swap_active.txt`
exists) without starting the game once; the one-time copy in `profiles/_save_swap/save_before_archipelago`
is the fallback.

## Building

The C++ core builds anywhere with CMake 3.28+ and a C++23 compiler; APCpp and its dependencies are
fetched by CMake.

```sh
cmake -S mod -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/rqap_tests                                  # native tests
lua5.4 mod/tests/lua/run.lua                        # rules tests (fake game)
./build/rqap_lua_host /tmp/host mod/tests/lua/host_main.lua mod/game/RoboquestAP/Scripts
python mod/tests/integration/run.py --archipelago <Archipelago checkout> --harness build/rqap_harness
```

The integration test generates a seed with `apworld/roboquest`, hosts it with Archipelago's MultiServer,
and plays it with the mod's real connection code: every location checked, every item received, DeathLink
and goal sent, then a reconnect.

### The mod DLL

`main.dll` is built together with UE4SS on Windows (MSVC), against the RE-UE4SS commit pinned in
`.github/workflows/mod.yml`:

```powershell
cmake -S mod -B build-dll -G Ninja -DCMAKE_BUILD_TYPE=Game__Shipping__Win64 -DRQAP_UE4SS_DIR=<RE-UE4SS checkout> -DRQAP_BUILD_TESTS=OFF
cmake --build build-dll --target RoboquestAP RoboquestAP-SaveGuard UE4SS proxy
python mod/tools/package.py --ue4ss-src <RE-UE4SS checkout> --build-dir build-dll --out dist   # dist/RoboquestAP-<version>.zip
```

RE-UE4SS needs its private `UEPseudo` submodule, which only GitHub accounts linked to an Epic Games
account can read ([UE4SS docs](https://docs.ue4ss.com)). For CI, add a
GitHub token from such an account (classic, `repo` scope) as the repository secret `UEPSEUDO_PAT`; the
`mod-dll` job builds and packages the zip when it is set and is skipped otherwise.

### Names and IDs

`Scripts/rqap_ids.lua` is generated from `apworld/roboquest/data.py` and the slot data keys in
`world.py`; CI fails if it is stale. After changing the world, run:

```sh
python mod/tools/gen_lua_data.py
```

`Scripts/rqap_names.lua` maps the game's own names (data table rows, `EPermanentReward`) to the
apworld's; `tests/lua/test_names.lua` checks the two agree.

## Not confirmed yet

These need a play session with UE4SS (and its object dump) to confirm or correct. The mod logs every
unlock it sees, so one session's `RoboquestAP.log` answers most of them.

- The end-of-run hooks (none fired in the first session) and the start of a run (the level generator's
  `IsFirstLevelOfRun`, with the Canyon as fallback).
- Taking back gadgets with `ResetUnlockedArtefacts`, and crystals by removing them from the save
  (keys and classes are confirmed).
- Basecamp descriptions: writing `Description` in `DT_MetaRewards` rows at runtime, and whether the
  board reads it when shown (the board may need the basecamp to be re-entered).
- Basecamp upgrades through `CreateMetaReward(row, false)`, and whether a bought upgrade still applies
  on its own (it should come from Archipelago instead).
- Showing or hiding the game's unlock splash (`UnlockTextWidget`, from
  `Character_Player:OnBlueprintGetUnlockTextWidget`; the log names every splash shown if
  `DisplayNotify` can be hooked), granting through `Character_Player` (`UnlockNewArtefact`,
  `UnlockPermanentReward`, `AddCrystalFound`) and equipping with `AddCurrentArtefact`.
- Blocking the splash by swapping the handler's row for `None`, and taking a key back from the
  player's own `PermanentRewards` during the level (both changed after test 4).
- Class area text: test 6 wrote `PlayerClass.UnlockDescription` but the class area still showed the
  game's text, so on-screen `TextBlock`s holding a class's original text are now replaced at the
  basecamp. If that misses, the log lists on-screen texts containing "unlock".
- Faster cards: whether the card tables are read after the mod changes them, and whether the card
  notification is `CurrentWeaponWatcher:OnUpgradeCompendiumEntry` (the log says "No card splash" if not).
- Buddy Bot as `EPermanentReward` KeyBot (the Shovel and Sword rewards are named after them), and which
  DT_Collectables row gives which key reward.
- `GetCurrentDifficulty` returning the DT_Difficulty row name.
- Stage ranks: `APlayerController:OnClientEndLevel` never fired in test 6, so a stage's rank is also
  looked up when the next stage of the run starts (and for the last stage, at the basecamp), from
  `GetRunRecapRankByLevels` or `GetLastRank` (the log says which, or lists the recap's keys).
- Blocking upgrade effects through `CreateMetaReward` (whether the basecamp NPCs come from it), and
  whether NPC upgrades received from Archipelago show up at the basecamp.
- Key pickups with the door open: whether emptying `OtherRewardsToCheck` (log: "Key pickups now stay
  with their door open") makes the pickup spawn. The log also lists every `AInteractiveKey` 8 seconds
  into each stage ("Key pickup ... at x, y, z"); if the lists don't help, a stand-in (the key's own
  `BP_Interactive_*Key`) can be spawned at those positions.
- Random items: `GetRandomItemRowFromRarity(SeedID, Rarity, ...)` (test 6 passed the rarity first and
  dropped an empty box) and `Character_Player:OnPickItem` (test 7 spawned them; some missed the player),
  and that `GetItemRow` shows an item's rarity so corrupted ones are skipped.
- Data logs given as filler: that the pickup still spawns for an unlocked log and calling it counts
  (`UnlockStory`; the log says "Found the pickup of a data log that was already awarded").
- Data log pickups: the pickup is a check only; the game's unlock of the log is taken back
  (`remove_story`: the log lists the save properties it tries) and its splash (`UnlockTextWidget:OnUnlockedStory`)
  is hidden, unless the log was awarded as filler. The log line "Data log pickup X (already unlocked: ...)" shows
  whether pickups of awarded logs spawn.
- The Collector is granted without the mod's own splash (test 8 crashed in `OnUnlockedPermanentReward` for it).
- A special weapon (Buddy Bot, Shovel, Captain Mc Slice) received while the same weapon is in use in a run (found in the level, kept until the basecamp) gets no splash of the mod's own: test 9 crashed in it (same access violation as test 8).
- Data log pickups (tests 9 and 10): the profile has no data log property (they live in the compendium data), so the only way back is ResetStoryUnlocked followed by unlocking the awarded logs again. Test 10 crashed 18 s after such a reset in a stage, so it is done at the basecamp only (hidden splashes for the re-unlocked logs). The late splash is WGT_StoryCapsule_Entry_C, hidden by a class-name lookup that runs at most every 0.3 s for 20 s after a log pickup.
- Test 11 crashed returning to the basecamp after a death: the data log reset and the first `UnlockStory` came in the basecamp's first frame (player and HUD still loading; access violation in the game). The reset now waits 12 s (48 ticks) of settled basecamp.
- Test 11 feedback: hiding the splashes of a taken-back log (and of the Ranger spot) after the fact did not work. For data logs the signal is now stopped at the source: the `APlayerController:UnlockStory` pre-hook records the check and replaces the row with "None" (in a run, for logs not awarded), so nothing is unlocked and nothing is broadcast to the splash widgets; the story capsule widget's `OnUnlockedStory`/`DisplayStory` get "None" too for 20 s. If the game adds the real row to the compendium anyway (`AddEntryToCompendium`), the old route (reset at the basecamp) takes over. UNCONFIRMED in game. Classes, gadgets and crystals are still detected from the save and hidden afterwards; the same trick needs the checks sent from the hooks.
- Test 12: the data log unlock was stopped (row None, nothing logged afterwards) but the splash and its sound still came: the splash widget's handler shows a generic popup for a missing row (the same for the Ranger spot: "class unlocked" without the picture), and the hide logic did not recognise the row "None". The row "None" is now hidden too, and EXPERIMENTAL: the delegates the splash widgets listen to (`DelegateOnUnlockStory`, `DelegateOnUnlockClass`, `DelegateUnlockArtefact`, `DelegateOnUnlockCrystal`, `DelegateOnUnlockPermanentReward`) are cleared with `:Clear()` just before the game's own unlock call of something the mod takes back (the mod's own splashes call the widget directly). The log says whether Lua can do that ("Delegate story (...): type", "Cleared the listeners" or "Could not clear"). For testing, `test_log_rows.txt` next to the Scripts folder (one data log row per line) makes Data Log items unlock those rows first; each item logs "Data Log item unlocks <row>".
- Test 13: clearing the delegates worked ("Cleared the listeners of the X delegate", no failures) and the unwanted splashes were gone for good, but so were the wanted ones (the Recon class received from a data log showed nothing even though the mod's own splash call was logged) and the data log pickups were silent. The listeners are now given back after each of the game's own unlock calls: `suppress_delegate` clears the delegate in the pre-hook, `restore_delegate` re-adds the widgets (`UnlockTextWidget`, `StoryCapsuleEntryWidget`) half a second later with `Add(object, FName(function))` (then `Add(object, name)` and `AddUnique`), or at once when the next unlock is one the mod grants itself. EXPERIMENTAL: whether the delegate userdata has `Add` is not confirmed; the log lists its methods ("Delegate X methods: ..."), its listeners ("Delegate X bindings: ...") and "Put the X listeners back (n)" or "Could not put the X listeners back (...); that delegate stays cleared" (it is then never cleared again). A stopped data log unlock plays the pickup actor's own sound (`InteractSoundLoaded`, then `InteractSound`, through `GameplayStatics:PlaySound2D`; log "Played the pickup sound from ..." or "Could not play ..."). After the mod's own splash call the log shows the splash widget's state ("Splash widget ... visibility, visible, in viewport, opacity") to find out why such a splash did not show.
- Test 14 (4467204): `delegate:GetBindings()` works (entries with `Object` and `FunctionName`; the story delegate had 3 listeners, the reward delegate 2) and `Add` exists, but the mod put back only the two widgets it guessed, so one listener of each was lost, and walking into the Oasis secret area (a permanent reward broadcast) then crashed the game in its own splash handler. The bindings are now read before the clear and every one is added again with `Add(Object, FName(name))`; a delegate whose bindings can't be read is never cleared, and the log shows the bindings, "Put the X listeners back (n of n): ..." and a count check after the restore. The mod's own splashes went to a widget that was not on screen (class Recon, Engineer and the Road Key door showed nothing): a class or crystal splash is now broadcast through the game's delegate, other kinds are sent to the widget the delegate calls, and the widget's state is logged a second after the call. The pickup sound looks for the pickup actor by row and uses any data log pickup if that fails.
- Test 15 (4bf8db1): no crash, all listeners put back (3 of 3, 2 of 2, 1 of 1, 2 of 2), the Ruins and Fields key pickups stayed with their doors open and counted. Still wrong: the mod's own class splashes (Engineer, Recon) never showed although the class delegate was broadcast (the log now shows the widget's state 0.3 s and 2.5 s after a broadcast, and anything the hiding left on the bound widget is undone first); the Buddy Bot "secret found" splash showed several seconds late (the reward broadcast comes BEFORE the game instance's UnlockPermanentReward hook runs, so the delegate can't be cleared in time for rewards; the widget is hidden for 15 s instead of 7); a data log gave 3 wrenches at the pickup and 3 more when the log arrived as an item (the pickup's are taken back with UpdateWrenchAmount(-3) in the 5 s after a stopped unlock, log "Took back the 3 wrenches of a data log pickup"); no pickup sound (InteractSound is not a loaded object; the sound now also tries Get(), a blocking load, and the unlock splash widget's own UnlockedSound).
- Test 16 (7895403): the game crashed at the first data log pickup (wild pointer read, Lua frames in the stack) right after the pickup sound code logged "InteractSound not loaded"; the next step was the splash widget's own sound properties, and a blocking load of an unloaded asset. All of that is removed: the pickup sound is now a game sound found by its asset path (`SC_Pickup_Card`, then `SC_Pickup_Wrench`; `StaticFindObject`, then `LoadAsset`), played with `PlaySound2D`. Log: "Played the pickup sound ...", "Pickup sound: ... is not available". It stands in for the real pickup sound, which can't be reached from Lua. Still untested in game: the take-back of a pickup's wrenches and the class splash widget states.
- Test 17 (a6eaa15): no crash; the data log pickup chime (`SC_Pickup_Card`) plays; the 3 wrenches of each stopped pickup are taken back ("Wrenches taken back", "Took back the 3 wrenches ..."). Still missing: the class splashes. The class delegate has one listener, `WGT_UnlockText_C:OnUnlockedClass`, and after a broadcast for Recon, Magus and SuperBot that widget stayed `visibility 1` (collapsed), so the class screen the game shows for a class pickup must come from somewhere else; `Character_Player.OnBlueprintUnlockClass(RowName)` (a Blueprint event) is now called for every class the mod unlocks, and the controller's class unlock screen (`OnBlueprintGetUnlockClassWidget`) is released from anything the hiding left on it and its state logged ("Called the class unlock event", "Splash widget ... after class screen ..."). Gadget splashes at a check (Quest: Johnny, "Powercellhealth", which Dominic calls the burger) showed a broken popup: the gadget is announced before the delegate can be cleared and the widget handler had been given the row None, so artefact splashes are no longer blocked with None, only hidden.
- A picked-up log's pickup is taken out of the level (`AInteractiveStory`; hidden, no collision, moved 100000 units up, never destroyed since test 19) once its check is done and the log was not sent from Archipelago; a log sent as filler keeps its pickup until the pickup is found. The row comes from the `SetStoryRowName` / `OnBlueprintSetStoryRowName` hooks, with a scan of `InteractiveStory` actors as a fallback (property name not confirmed; the log says which one worked). UNCONFIRMED in game. Test 11: the setter hook only caught some pickups and `FindAllOf("InteractiveStory")` found none, so the scan now looks up `BP_Interactive_Story_C` and logs the class's property names once.
- Test 9 lost Captain Mc Slice: the game crashed 25 s after the grant and the save never had it while the mod had it marked granted. Grants are now checked against the save whenever it is scanned and made again once per session if missing.
- Power cells are "tickets" in the game (Character_Player.CurrentTicket, per run). OnGrantPowerCell only plays the pickup feedback, so test 9's power cells showed a message and left the count alone. They are given with AddTicket(amount, false) and logged as `Power cells (N): CurrentTicket a -> b`; if the count did not grow it is written directly. A filler item that fails 120 times in a row is dropped so the queue never stalls.
- A class or data log splash starts a search for widgets with "Unlock" in the class name that runs for 12 s (20 s for data logs) on its own clock; the visible widgets are logged again 1 s (class) or 4 s (log) later.
- Key and special-weapon pickups that are already found: removed through the `AInteractiveKey:SetupKey`
  hook and a scan (log: "Key pickup ... removed"); the scan also lists every interactive actor class so
  the Buddy Bot, Shovel and Sword pickups can be told apart.
- Stage ranks: the log now prints the recap map and the game's last rank for every lookup ("Rank lookup
  for ..."), since test 7 paid a stage's rank for its neighbour.
- Test 18 review (no play session; read from the game's code): every splash goes through the text widget's
  native `DisplayNotify`, which shows one splash at a time, queues the rest in `QueuedText` and ends a splash
  in `HideMe`, bound to the end of its `Popup` / `PopupBig` animation. Hiding the widget froze the animation,
  so hidden splashes came back late and a widget collapsed mid-splash stayed busy, queueing every later one
  (the missing class splashes of tests 13-17). The mod no longer changes the visibility or opacity of any
  widget: unwanted splashes are stopped before the broadcast (also at `Character_Player:OnMulticastUnlockPermanentReward`
  and `UnlockNewArtefact`), a splash that still starts is ended with `StopAnimation` (which calls `HideMe`), and
  a queued one as soon as it starts. Only crystal and key splashes still get the row None (their handlers skip
  it). A widget with splashes waiting and nothing playing, or one playing for over 15 s, is freed. The mod's
  own class splash calls `OnBlueprintUnlockClass`, then broadcasts only if no splash handler ran. Log lines:
  "Splash for X shown / queued / nothing new shown", "Ended the splash for X (...)", "Splash widget had N
  waiting". An unwanted splash that reaches the widget still plays its sound (it starts with the splash).
- Test 19 (7275391): the game crashed walking through an Act 1 safe-zone door, inside the game's own
  `AATile::SetEnableLootSpawnedOfLocation`, which calls `SetTickEnabled` on every actor the stage tile spawned
  at its loot spots; one entry pointed at freed memory. The likely cause is a pickup the mod destroyed with
  `K2_DestroyActor` (keys, data logs). Pickups are now put away instead (`Game.put_away`: hidden, no
  collision, moved far up; done again on every scan). Card notifications: `AGameInstance:OnLootCompendiumCard`
  broadcasts `DelegateOnUpgradeCompendiumEntry` (read from the game's code); with the card checks on, that
  delegate is cleared for a card found in the game, and a card from Archipelago goes through the same call
  with its listeners in place. Buddy Bot picked up before Archipelago sent him is swapped for a random weapon
  of his level (`OnEquipWeaponFromSpecificPool`, then `OnThrowWeapon` without a pickup; log "Swapped BuddyBot
  for ..."), UNCONFIRMED in game, and his pickup (`BP_Interactive_Weapon_BuddyBot_C`) is put away once his
  check is done. With Ranger as the starting class the game recorded the Sentinel reward on its own and the
  lost javelin was gone, so the Sentinel and Magus rewards now also send their class spot check. The log says
  whether the game asks `IsPlayerClassUnlocked` in a stage ("The game asked whether the class ...").
- Test 21 (46e8182): the Dual Machine Gun that replaced Buddy Bot never reloaded by itself and jammed after
  its right click. `OnEquipWeaponFromSpecificPool` also copies the held weapon's first affix onto the new one
  (read from the game's code), so the gun got Buddy Bot's. The swap now takes a pickup from the weapon pool
  (`AGameState:GetSpecificWeaponPickupFromPool`) and equips its `SpawnedWeapon` with
  `Character_Player:EquipWeapon(weapon, pickup, true, true)`, as a weapon pickup does (with `false` for the last
  argument), only while Buddy Bot is the weapon in hand. The game also felt choppy: the save scan ran every
  2 s, read the save twice and rewrote the whole state file each time. Now the scan runs every 5 s (the unlock
  hooks still ask for one at once), one save read serves the tick, a stored value is only written when it
  changed, whether a run is going is asked once per tick, and the `IsPlayerClassUnlocked` and
  `IncreaseCompendiumWeaponCompletion` hooks are gone. The log has "Slow tick: X ms (parts)" for ticks over
  12 ms and "Mod time in the last 60 s: ..." with the hooks' share.
- Test 22 (d81148f): the timing log found the choppiness. Every tick took 25-34 ms, outside every timed part:
  `register_pending_hooks` retried `BP_GameState_Generator_C:OnBlueprintLevelGenerationEnd` (it never registers,
  "no UFunction with the specified name", tests 13-22) every tick for the whole session. That hook is gone (the
  HUD and AGameState level start hooks cover it), and pending hooks are tried every tick for the first minute,
  then every 2 s. "Slow tick" lines now include the hook registration time. The save scan was about 1 ms.
- Test 22 feedback: the swapped-in weapon only worked after switching weapons, so after a swap the mod
  switches to the other weapon and back (`OnServerSwitch`, log "Swapped weapon refresh"). Basecamp purchases
  are progressive checks: any tier bought sends the upgrade's lowest unsent tier. Data Logs and cards are given at the basecamp when their splash can show there
  (`A.splash_ready`: the unlock text widget is on screen); otherwise they wait for the run, logged once per visit
  ("... waits for the run: at the basecamp ...").
- Test 24 (f91fcbd, 2026-11-30): no repeated checks (70 sent, 70 distinct, the server agrees); every trap fired
  once and HaveStatus was true for Stun, Blind and Hack. Fixed after it: filler that can't be given yet (an
  Enemy Card at a run's start: `GetMissingEnemyCards` was empty for a minute, likely only enemies already met)
  no longer holds up the items behind it; it is retried every 5 s in a stage and becomes Wrenches (cards) or is
  dropped after 120 tries. Traps have their own queue (`pending_traps`), so their spacing holds nothing else up.
  A put-away pickup's map marker (`GetMapLocator():UnregisterFromController(true)`) is removed too: checked data
  logs still showed on the map with the Story Detector.
- Test 25 (d7d3e9c, 2026-12-01): 22 checks, each sent once; the queue no longer blocks; Blind and Stun Traps
  fired. Received Enemy Cards were all held back: `GetMissingEnemyCards` listed 5 cards on a new profile, so
  it seems to hold only the current level's enemies. Missing cards are now every row of
  `Get{Weapon,Enemy}RowNamesForCompendium` whose `IsCompendiumEntryUpgraded` is false (UNCONFIRMED meaning; the
  counts are logged once as "Cards of category N: ..."). Traps wait while the game is paused
  (`GameplayStatics:IsGamePaused`; a Blind Trap during a data log popup only showed once it closed). A received
  card's log line says whether its notification can show.
- Test 26 (84c941c, 2026-12-02): 13 checks, each sent once; traps fired once each. No found weapon card was
  ever logged in any test: weapon cards are earned by kills (`IncreaseCompendiumWeaponCompletion`,
  `UpgradeCompendiumEntry`, called inside the game's code) and never go through `OnLootCompendiumCard`, which
  only enemy card pickups use. Found weapon cards are now seen two ways: a hook on
  `CurrentWeaponWatcher:OnUpgradeCompendiumEntry` (a listener of the game instance's dynamic delegate, so it
  goes through ProcessEvent; unconfirmed that it fires), and the save scan comparing `IsCompendiumEntryUpgraded`
  over the weapon rows with the last scan (`seen_weapon_cards`; more than 10 new at once is a new baseline).
  Cards the mod gives are kept in `received_weapon_cards` and don't count. A received weapon card that is still
  missing after `OnLootCompendiumCard` gets `AddEntryToCompendium` + `UpgradeCompendiumEntry` (logged).
- Dominic after test 27 (2026-12-02): the Buddy Bot swap gives an Epic weapon (`A.SWAP_WEAPON_LEVEL = 3`, assumed to
  follow EWeaponColor; the held level is logged). Traps fire at once in a stage, also while the game is paused by a
  popup; a trap received at the basecamp is ignored (`ignored_traps`, by item index, set when the item arrives).
  Basecamp popups: at the basecamp the mod creates its own WGT_UnlockText, WGT_CardDisplayer and WGT_StoryDisplayer
  (`WidgetBlueprintLibrary:Create`, `AddToViewport(60)`), removed at the next stage start. A card is given there only
  if the card displayer copy shows up among the card listeners; a Data Log is given and the unlock text copy's
  `OnUnlockedStory` is called directly. Logged as "Basecamp popups: ...". UNCONFIRMED in game.
- Named cards and Data Logs (Dominic, 2026-12-02, "items and checks"): every card and Data Log is its own item
  ("Hornet Bow Card", "Data Log: The Punisher") and every card its own check with the same name (Buddy Bot's weapon
  card has none: his pickup is swapped). Names from DT_Weapons / DT_Enemy / DT_StoryCapsule, in
  `apworld/roboquest/compendium.py`. A received card is given with `grant_card` and sends its own check, since it
  can't be found any more; one the player already has only sends the check. Weapon cards of LootLevel 2 weapons are
  Act 2 checks; an enemy card needs a stage from its DT_EnemyBoard lists (Road_1 needs both Road and Ruins until it
  is known which). This replaces the counted card checks and the "received cards don't count" rule below.
- Cards (Dominic, 2026-11-30): only cards found in the game count for the card checks (`record_card` is called
  from `on_card` only); a received card is logged "not counted for the card checks". A received card can't be
  found any more, so with Card Filler on the seed has 40 + 40 card checks (slot data `weapon_card_checks`,
  `enemy_card_checks`), the apworld caps the card items (84 weapon and 85 non-boss enemy cards in the game), and
  the mod holds a received card back while it would leave fewer missing cards than open card checks.
- Traps (Dominic, 2026-11-30; test 24: all fired, statuses confirmed by HaveStatus): Stun, Blind and Hack Traps call `OnApplyStatus(status,
  trap_duration, player)` on the player (EStatus Stun 7, Blind 16, Confused 14, which the game's text calls
  "hack"; BP_APlayer overrides the interface function). The log has "Trap status N ... HaveStatus right after"
  and "1 s later", and every status the HUD is told about ("Status N start/end", from
  `HUDIngameWidget:OnDispatchStatus`, at most 300 lines). A Corrupted Item Trap rolls rarity 4 through the Random
  Item path (`OnPickItem`); 40 failed tries make it a Stun Trap. Traps wait for a stage, 8 s after it starts,
  and 10 s apart; one at the basecamp waits for the next run.
- Board upgrades only (Dominic, 2026-11-29): the basecamp board (`DT_MetaRewardBoard`) sells 47 upgrades;
  21 `DT_MetaRewards` rows are off it (the Gadget Bundles, Speed, Ticket Level Up, Ticket Converter, the Casino
  merchant, the item merchant price cut, and extra tiers such as Healbot 3 or Starting Weapon 1-2). Only the 47 are
  items and purchase checks now, each upgrade's tiers counted along the board (`WeaponStart3` is Starting
  Weapon's one tier, so its check is "Basecamp Purchase: Starting Weapon"). An off-board row a save still holds
  is never applied in a randomizer run. IDs are unchanged; the dropped tiers' IDs stay reserved. Whether the
  off-board upgrades still work in the game is untested (a candidate for later).
- Quest items (2026-11-28, read from the game files): DT_Collectables has 8 keys and 5 quest items. Swim Trunks
  (`JonnhyPanties`, Oasis), Randy's Nose (`RandyNose`, Electrical Corrupted) and the Brush (`LeonardoBrush`,
  apparently sold by an item merchant) are now items, and picking one up is a "Find" check. Each NPC's quest
  Blueprint asks `HavePermanentReward` for its item and doesn't take it away; the quests end with
  JohnnyWaterfall, Randy and Leonardo (the Leonardo quest check was wrongly the Brush before). The pickups are
  `AInteractiveKey`s and are put away like keys once checked. A received quest item whose pickup wasn't found
  sends the pickup's check, as a collectable in the save doesn't spawn (UNCONFIRMED for quest items). The Act 3
  keys are tickets in the game (Art Gallery, Stadium, Cinema), renamed; item IDs unchanged. The Battery Bowtie
  (AlfredCore) and Heroic Core (SuperbotCore) are quest items too, not randomized.
- Older notes on hiding (tests 6-17; the hiding is gone): the class unlock splash: test 6 still showed an empty screen. Now every visible widget with "Unlock"
  in its class name is hidden while the splash plays and stays hidden until a splash that should be
  seen; the log names each one ("Also hid ...").
- Steam Cloud waiting for the save guard.
- Which `EPermanentReward` marks the end of each quest (Burger Bill: ShootingRange, read from BP_BurgerBill); Smithing Ted has no
  reward value, and how to unlock Burger Bill at the basecamp.
- Level row names for Museum, Stadium and Cinema; the Iron Maiden achievement ID and the tier format of
  counter achievements.
- Random-item rarity ranges, and wrench / power cell amounts.

### Logic review answers (Dominic, 2026-12-03)

- Data logs: the 3 Harmony Square logs are out of logic. With Data Log Filler and Data Log Checks both on, all 51
  logs are items and checks; with either off they stay vanilla. Papy Pawn has two quests (5 and 35 logs), sent
  when the game hands out his gadget (the Roller, the Metal Detector) before Archipelago sent it.
- Quest regions, stage keys, Superbot (Hero Cape, Grappling Hook or Jetpack, all six Power Crystals), the Shovel
  and Buddy Bot gates follow the logic map review. Still to confirm in the level data: the Road/Ruins key door,
  the Electrical chain, gadget on-screen names, basecamp parent upgrades.

### Level data corrections (logic_verify, 2026-12-03)

- One Ruins Key (row RuinsKey, reward RoadKey, keeps the old "Road Key" ID); the old Ruins Key (SecretRuinsKey)
  and the Road stage are retired. Road_1 is the Ruins. Hidden Gulch (Canyon_Corrupt) is Endless only.
- Keys and gadgets use their on-screen names (Tech Room, Tech Lab and Fusion Core Keys; Explorer Slippers,
  Hero Cape, Metal Detector, ...), and stage checks use the stage names the game shows. IDs unchanged.
- The stage graph follows DT_Levels: Aqua Station needs the Quarry or Doom Gardens; Waste Station needs the
  Quarry Key and the Fusion Core Key; Energy Center is open; the Tech Lab Key (Aqua Station after Doom Gardens)
  opens the room holding the Fusion Core Key. Haven City has no boss; District XIII and Harmony Square do.

### After test 29 (2026-12-04)

- A trap that arrives before the first run since the game started (the start inventory, at the connect) is
  ignored like one received at the basecamp; before, it fired when the run began.
- Filler that has to wait for a stage at the basecamp (cards, Power Cells, ...) goes to its own list instead
  of holding up every item behind it; a Data Log behind a card is now given at the basecamp if its popup can
  show there. Cards still wait: the basecamp card displayer the mod creates doesn't listen for cards.
- Map markers: GetMapLocator returned nothing on BP_Interactive_Story_C, so the Metal Detector's markers come
  from somewhere else (being researched).
- Received items never send checks (Dominic, test 29). A received card shows the game's card notification
  (the compendium delegate's listeners are called directly, unconfirmed) but is not put in the compendium, so
  it can still drop or be earned, which is its check ("Notify until found"; Card Filler off = no card items).
- Map markers: data logs keep their marker in the Blueprint variable BP_AMapLocator (GetMapLocator is null);
  it is unregistered on every scan, since the pickup registers it again while the Metal Detector is equipped.
- Keys: after a picked-up key's reward is taken back, the run's key display (WGT_CollectableDisplayer) gets
  RemoveCollectable(row) and UpdateCollectablePermanentRewards().
- Buddy Bot swap: the pool's level is stars, not quality (back to 1). (Test 29 thought Fantastic came from an
  Elite affix; wrong, see the test 30 note below.)
- Basecamp: no card displayer copy any more (it sat top right and never went away); the other copies are
  removed after 15 s.
- Data logs (Dominic, test 29: "Judged!" vanished): a pickup set up after its log was unlocked hides itself, so
  a received log's pickup is shown and activated again (unhidden, collision on, ActivateInteractive) until its
  check is done. UNCONFIRMED which of these the pickup needs; its state before is logged. If it doesn't work,
  the fallback is to not unlock received logs until found (as with cards).
- The Weirdos (IRIS_Fields_02) is in a digging hole: needs the Shovel in logic.
- Test 30: "on screen" checks walk up the widget's outers (widget tree, then the widget it is part of) to one
  that IsInViewport; IsInViewport alone is false for anything inside the HUD, so received cards found no
  notification on screen. The card listener's own visibility is ignored (it may be collapsed between cards).
  in_view is defined before its first use (the basecamp data log popup called it as a nil global).
- Key display (test 30): RemoveCollectable takes its row by reference, which UE4SS's Lua won't pass. Its
  Blueprint only removes the WGT_Collectable_Entry_C (CollectableRowName) from the screen and from WidgetRefs,
  so the mod finds the entry and calls RemoveFromParent; it stays in WidgetRefs, so it isn't added again.
- Buddy Bot swap quality (test 30 research): quality is CurrentAffixBundle.Color, the bundle picked from
  DA_CommonWeaponData.AffixBundleByLevel by AffixAmount (6-9 Epic, 10-11 Fantastic; Fantastic bundles have
  no Elite affix). The swap sets AffixAmount to 6 on the weapon and pickup and calls RerollRandomAffixes(false)
  unless the color is already Epic (3). UNCONFIRMED that the reroll uses AffixAmount; if not, the fallback is
  SpawnPickupWeapon with AffixAmount 6. Logged as "Swap weapon quality".
- Connection screen (Dominic, 2026-12-04; rqap_connect.lua): a runtime UMG panel (EditableTextBox fields,
  Buttons) opened with F7, `ap_menu`, on start when no slot is set and when the server refuses the slot. Lua
  can't bind button clicks, so the buttons are polled every 40 ms while it is open; Enter also connects.
  It sets UI-only input with the mouse shown and puts the game's input back when closed. A new seed still
  needs a new `profile` in config.json (the native part binds a profile to one seed); the screen says so.
  UNCONFIRMED in game.
- Test 32: a received weapon card's notification calls CurrentWeaponWatcher:OnUpgradeCompendiumEntry, which the
  mod watches for earned weapon cards, so each one sent its own check (chains). While the notification is
  shown (Logic.card_notice) that row is not taken as earned.
- Test 32 feedback:
  - Class texts read "Unlocked by <player>'s <location>".
  - The starting class's unlock splash is skipped.
  - Splashes that had no widget (title screen, basecamp) now show at the basecamp through the mod's copy of the unlock widget, not only in a run.
  - Card speed: DT_Enemy drop chances are written again at every stage, and one row is read back into the log ("Enemy cards drop ..."). If the read-back shows a copy, AddRow is tried.
  - Weapon cards: the multiplier of IncreaseCompendiumWeaponCompletion is scaled in a hook. The DT_Weapons multiplier is 1 everywhere and is no longer touched. Unconfirmed that the hook fires; the first calls are logged.
- Test 33:
  - The IncreaseCompendiumWeaponCompletion hook never fired (the game calls it natively). The weapon widget's CurrentWeaponWatcher:OnIncreaseCompendiumWeaponCompletion is hooked instead, and the mod calls IncreaseCompendiumWeaponCompletion(row, percent/100 - 1) once per increase it hears. A guard stops the call from coming back.
  - show_card_notice puts the card listeners back first: a received card arriving with a found card had found them cleared.
  - DT_Enemy reads back 40 (from 2) at 2000%, yet drops felt unchanged; where the game reads the chance is being researched.
- Card speed is two options since Dominic's test 33 request:
  - `enemy_card_drop_rate` (100-10000%): sets the DT_Enemy chances, each capped at 100.
  - `weapon_card_progression` (100-2000%): drives the weapon widget's progress hook.
  - Older seeds fall back to `card_multiplier`.
- Weapon cards are checks only (Dominic, test 34). Their item IDs stay reserved and old seeds still apply them. Card Filler now only adds enemy cards.
- Cards (both kinds) are checks only; data logs stay items and checks (Dominic, test 34). The Card Filler option is gone (slot data `card_items` 0; older seeds lack it and keep the item behaviour). A received Data Log no longer unlocks its log: the game never places the pickup of an unlocked log (The Oracle, test 33), so `show_story_notice` calls the story popup listeners (at the basecamp, the unlock text copy) and the log joins the compendium when its pickup is found, which also pays its 3 wrenches (nothing is blocked or taken back). Papy Pawn therefore counts pickups: his 35-log quest needs every stage that holds logs, and the log items are filler. UNCONFIRMED that the popup shows without the unlock.
- DT_Enemy chances are checked every 2 s (one row read back) and written again when the game has put its own values back ("Enemy card chances were back to the game's own"). In test 34 the first stage of a run dropped no cards.
- Test 35 follow-up (Dominic): the double weapon card notification was two of the same card. The extra weapon progress is added on the next tick (c409b01); a second broadcast is logged ("heard a second time"). Card Filler is back with both kinds (notify until found; slot `card_items` = Card Filler). Canyons dropped no enemy cards in 3 of 4 first stages: the chances now go into the game state's own `DT_Enemy` and every loaded copy, as soon as the game state's copy changes, and the read-back check works (its `card_sample` was a global by mistake).
- Test 36 follow-up (Dominic):
  - Class splashes the game shows on its own are always hidden; classes only come from Archipelago and the mod shows their splash while granting (Ranger's lost javelin showed the class splash with Ranger owned).
  - Power Crystals come in a per-seed order (slot `power_crystal_order`, a shuffle of the six corrupted stages); older seeds keep the fixed order.
  - A received crystal's splash plays the class unlock sound (`SC_Feedback_BlueprintUnlock`, the class layout's sound in WGT_UnlockText's defaults), also when it waited in the widget's queue. Log: "Played the class unlock sound with the splash for crystal ...".
  - The basecamp copy of the unlock text is placed as in HUD_Main (an overlay slot, centered, full height, its content's width, 396 down): anchors (0.5,0)-(0.5,1), alignment (0.5,0), width from GetDesiredSize every tick. Log: "Basecamp popups: unlock widget placed like the HUD's".
  - A received card or Data Log waits 6 s after the game's own card notification or log popup in a run (an earned card and the card its check gave showed in the same second). Log: "... waits N s: the game showed its own notification a moment ago".
- Test 37 follow-up (Dominic):
  - Notifications only for items received: while logs are items (slot `data_log_checks`), a picked-up log unlocks with its story delegate cleared for the broadcast (no popup; the pickup sound stands in; log "Data log X unlocks without its popup"). While cards are items and checks (`hides_found_cards`), the card delegate is cleared in the weapon widget's increase listener, which the game calls right before it completes a card natively, and around the mod's extra progress; the save scan finds the earned card.
  - Buddy Bot's reward stayed after the game was closed in the run that picked him up (the basecamp take-back list lives in memory). Once the basecamp settles, each special weapon's reward in the save is taken back unless its item was received ("... is in the save but the item wasn't received").
  - Boss checks are one per boss (slot `boss_by_card`): "Defeat Diggy Mole" etc. (DT_Acts pools: Act 1 = Mole, Tower, BoomBoss for the Oasis, Quarry and Ruins tiles; Act 2 = Caterpillar, DiscoBall; Act 3 = Beetle, Printer for District XIII and Harmony Square; Moskito in the Pit, Duke in Fusion Core). Sent when the boss card is new in the compendium (save scan, baseline per profile) or looted. With boss checks on, boss cards are not card checks. Old seeds keep the per-stage checks.
- Test 38 (first multiworld, Dominic):
  - A received DeathLink did nothing. `ACharacter:OnServerApplyDamage` only passes the damage to `OnMulticastApplyDamage`, which skips the locally controlled player (that player applies its own damage in `IDamageable::OnApplyDamage`). The mod now does what the game does when a hit empties the health: `MinimiseStat(Health)` on the player's `AStatManager` component, then `ACharacter:OnMulticastDeath` (the death with the last hit's damage info, or a default one 0.15 s later). Two seconds later it reads `bIsDead`; if the player still lives and a player blueprint overrides `OnApplyDamage`, that is called once with the player as instigator. Log lines start with "DeathLink:". A death in the 30 s after a received DeathLink isn't sent back.
  - Earned weapon cards held back from their notification reached the check through the periodic save scan (up to 5 s); the increase listener now asks for a scan on the next tick.
- After test 38 (Dominic, 2026-12-07):
  - Generation failed on Archipelago 0.6.7: the manifest asked for 0.6.9, so 0.6.7 read the world as version 0.0.0 and the template's `requires` block never matched. `minimum_ap_version` is now 0.6.7 and the world version 0.2.0 (the options changed).
  - The starting class's Class Unlock Spot is no location any more (slot `starting_class_spot` = 0); older seeds still send it at the start.
  - Options merged: Data Logs (on) replaces Data Log Filler + Data Log Checks; Weapon Cards and Enemy Cards (off) each make that kind items and checks, replacing Card Filler + Card Checks. The mod reads `weapon_cards`/`enemy_cards` per kind and falls back to the old keys for older seeds.
- Saves (Dominic, 2026-12-09):
  - A new seed picks a new profile by itself (`<slot>-<seed>`, written into `config.json`) and asks for a restart, instead of refusing the seed until `profile` was changed by hand. Needs a new `main.dll`.
  - A progress reset from the game's settings sets the fresh save up again (tutorial skip, starting class, received unlocks given again quietly). Lua only.
- Late game logic removed (Dominic, 2026-12-13): the Late Game Logic and Late Game Gadgets options are gone. Burger Bill needs nothing; the Dead Cell Collector's quest needs all six Power Crystals. The three Basecamp NPCs and the gadgets are no longer progression because of it (Grappling Hook, Jetpack, Hero Cape, Shovel and Buddy Bot still are). World version 0.3.0; no mod change.
- Release prep (Dominic, 2026-12-13): MIT `LICENSE` and `THIRD_PARTY_NOTICES.md` at the repo root; `package.py` puts them and every bundled library's license (UE4SS, APCpp LGPL-2.1, IXWebSocket, JsonCpp, zlib, Mbed TLS) into `RoboquestAP/licenses/` and stops if one is missing. Mod version 0.3.0 (matches the world); CI names the zip `RoboquestAP-<version>.zip`.
- On-screen messages (Dominic, 2026-12-14, after the 0.3.0 test): only items this slot received or sent to another player and hints (the server's lines; other players' trades, chat and joins go to the log), the connection notices, the mod's Wrench and Power Cell amounts (also rank bonuses), the goal and DeathLink. Trap, random item, card, data log, weapon swap, progress reset and new-seed notices are log only; the connection screen still opens and explains a new seed. The server filter is in `main.dll` (`shows_on_screen`).
- Mod version 1.1.0 (Dominic, 2026-12-23), to match the GitHub release v1.1; the release v1.0 still called itself 0.3.0. The world keeps its own version, 0.3.0, until the apworld changes. New since v1.0: the Fanny Pack's key 3 and gadget area entry (`rqap_fannypack.lua`).
- F7 while connected kept closing the connection screen after 2 s; only a connection made from the screen closes it now.
