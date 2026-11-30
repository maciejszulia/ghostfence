# A-Life and the Red Mountain emission

> Status on 2026-11-30, 22:55: all four modules are merged into `main`: (a) offline simulation core
> (`f20e2c661d`), (c) Red Mountain emission (`596aea3053`), (d) in-game interface (`6992515706`) and (b)
> online bridge (`d0722f8da9`). Nothing is playtested yet. Values marked "tuning" are design guesses until a playtest confirms them.

## Goal

A living Vvardenfell in the style of the A-Life system of S.T.A.L.K.E.R., built from Morrowind's own
factions, creatures and places. The specification sets four design pillars:

1. **The island lives without the player.** Caravans arrive, patrols come back short of men, a bandit camp
   changes hands while the player is elsewhere.
2. **Morrowind, not the Zone.** Every group is a Vvardenfell faction doing a Vvardenfell job: guar caravans,
   Legion and Ordinator patrols, Ashlander hunts, smugglers, slavers, herds, the Sixth House.
3. **Quests are safe.** A-Life never kills a quest NPC, never takes a quest location and never changes a town.
4. **The Mountain is the only Zone.** Emissions and forced blight exist only in the Red Mountain region.

Out of scope for version 0.1: anomalies and artifacts, A-Life in interiors, Solstheim, Mournhold and mod
landmasses, new quests or dialogue, faction reputation changes, new C++ code.

## Owner decisions (2026-11-30, 18:36)

* The Sixth House grows with the main quest (story levels 0 to 3, see below).
* The hostility of each A-Life group towards the player depends on the player's faction memberships
  (a full matrix).
* The emission is meant to be interesting, not deadly. The default mode is `dream`: the pulse does not kill.
  A player caught outdoors with low health wakes up some hours later at Ghostgate or in front of a Sixth
  House citadel, with the effect "Dreamer's Mark". The settings also offer `lethal` and `mild`.

These decisions take precedence over the damage values of specification 0.1.

## Map: places and the emission zone

![Planned A-Life places and the emission zone](img/vvardenfell-regions.png)

The map shows every exterior cell that `Morrowind.esm` assigns to a region, and the 55 A-Life places
(nodes) of the simulation core (`alife/sim/data.lua`), at their anchor positions. The emission module (c)
checks the same region. A filled marker is a protected node: its
owner never changes and it is never attacked. The map is drawn by [tools/charts.py](tools/charts.py).

| Node type | Count | Protected |
|---|---|---|
| town | 21 | all |
| stronghold (ruin, shrine, Dwemer ruin) | 14 | 2 (Kogoruhn, Uvirith's Grave) |
| wild (unnamed waypoint) | 7 | none |
| fort (Legion forts, Ghostgate) | 4 | all |
| camp (Ashlander camps) | 4 | all |
| blight (Sixth House citadels: Dagoth Ur, Odrosal, Tureynulal, Vemynal) | 4 | all |
| plantation (Arvel Plantation) | 1 | yes |
| **Total** | **55** | **36** |

Each node has a capacity (the number of groups that can stay there) and a starting owner. Nodes are joined
by edges to their 3 nearest nodes within 7 cells (96 edges). Edges that cross the Ghostfence are "fence
edges": only Ordinator patrols (through Ghostgate) and, from story level 1, the Sixth House may use them.

| Ghostgate, the safe edge of the zone | Inside the Ghostfence in Blight weather |
|---|---|
| ![Ghostgate](img/screen-ghostgate.jpg) | ![Red Mountain in blight weather](img/screen-red-mountain-blight.jpg) |

## Factions

A-Life factions are internal keys. They are not the faction records of `Morrowind.esm`.

| Key | Faction | Job on Vvardenfell |
|---|---|---|
| LEG | Imperial Legion | road patrols between forts and Imperial towns |
| RED | House Redoran | Ashlands patrols, hunts of blighted beasts |
| HLA | House Hlaalu | trade caravans, hired guards |
| TEL | House Telvanni | sorcerer escorts, slave trade partner |
| TMP | Tribunal Temple | pilgrim escorts, Ghostgate patrols |
| ASH | Ashlanders | hunting parties that follow herds |
| CAM | Camonna Tong | ambushes on caravans without a Hlaalu escort |
| SMG | Smugglers | runs between Bitter Coast coves |
| SLV | Slavers | slave convoys between plantations and Telvanni towns |
| BAN | Bandits | ambushes on any road traffic |
| SIX | Sixth House | Red Mountain garrison; grows with the main quest |
| WLD | Wildlife herds | migrating nix-hounds, kagouti, cliff racers, alit |
| CAR | Caravans | guar caravans between towns, escorted by Hlaalu or the Legion |

Relations between factions, row attacks column: $-2$ attack on sight, $-1$ ambush only, $0$ neutral,
$+1$ allied (fights on the same side).

| | LEG | RED | HLA | TEL | TMP | ASH | CAM | SMG | SLV | BAN | SIX | WLD | CAR |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **LEG** | +1 | 0 | +1 | 0 | 0 | 0 | -1 | -2 | 0 | -2 | -2 | -1 | +1 |
| **RED** | 0 | +1 | 0 | 0 | +1 | 0 | -1 | -1 | 0 | -2 | -2 | -1 | +1 |
| **HLA** | +1 | 0 | +1 | 0 | 0 | 0 | 0 | 0 | 0 | -2 | -2 | -1 | +1 |
| **TEL** | 0 | 0 | 0 | +1 | 0 | 0 | 0 | 0 | +1 | -2 | -2 | -1 | 0 |
| **TMP** | 0 | +1 | 0 | 0 | +1 | 0 | -1 | -1 | -1 | -2 | -2 | -1 | +1 |
| **ASH** | 0 | 0 | 0 | 0 | 0 | +1 | 0 | 0 | -1 | -2 | -2 | -1 | 0 |
| **CAM** | -1 | -1 | 0 | 0 | -1 | 0 | +1 | 0 | 0 | 0 | -2 | -2 | -1 |
| **SMG** | -2 | -1 | 0 | 0 | -1 | 0 | 0 | +1 | 0 | 0 | -2 | -2 | 0 |
| **SLV** | 0 | 0 | 0 | +1 | -1 | -1 | 0 | 0 | +1 | -2 | -2 | -2 | 0 |
| **BAN** | -2 | -2 | -2 | -2 | -2 | -2 | 0 | 0 | -2 | +1 | -2 | -2 | -1 |
| **SIX** | -2 | -2 | -2 | -2 | -2 | -2 | -2 | -2 | -2 | -2 | +1 | 0 | -2 |
| **WLD** | -1 | -1 | -1 | -1 | -1 | -1 | -2 | -2 | -2 | -2 | 0 | 0 | -2 |
| **CAR** | +1 | +1 | +1 | 0 | +1 | 0 | 0 | 0 | 0 | 0 | -2 | 0 | +1 |

Groups are built from existing `Morrowind.esm` records without scripts and without the essential flag,
for example a Legion patrol of 2 or 3 `imperial guard` and 1 `imperial archer`, or a Sixth House host of
`ash_zombie`, `ash_slave`, `ash_ghoul` and `dreamer guard`.

## Offline simulation

When the player is far away, each group exists only as data. One simulation step is 1 game hour (tuning).
After a long rest or a jail term, at most 72 steps run; later hours only advance respawn timers.

Order inside one step: respawn, goal choice for idle groups, movement, encounters, combat, ownership,
events.

**Goal choice.** An idle group scores every goal node $g$ that its type allows and picks the highest score:

$$U(g) = B_{\text{goal}} - w_d \cdot \text{hops}(g) + w_o \cdot \text{ownerBonus}(g) + \epsilon,\quad \epsilon \sim U(0, 1)$$

with $w_d = 0.5$ and $w_o = 1.5$ (tuning). The path is the shortest path over the allowed edges.

**Combat.** Two hostile groups at the same node, or close on the same edge, fight. The power of a group is
$P = \sum_{\text{alive } m} \text{level}_m \cdot k$ with $k = 1$ for NPCs and $k = 0.8$ for creatures. Side A wins
with probability

$$p_A = \frac{P_A^{\gamma}}{P_A^{\gamma} + P_B^{\gamma}},\quad \gamma = 1.5$$

Caravans, grazing herds and slave convoys try to flee when $p < 0.35$. A group that is near the player
(online) is never resolved this way: the real fight in the game decides.

**Ownership.** A node that is not protected changes owner after 12 game hours in which only one faction and
its allies stay there, with a goal to capture or expand.

Life cycle of one group. The offline part is in `alife/sim/sim.lua`; the online step is module (b).

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart TB
    SPAWN["Spawn at an owned node"] --> IDLE["Idle at a node"]
    IDLE --> GOAL["Choose goal node<br/>highest U(g)"]
    GOAL --> MOVE["Travel along edges<br/>1 game hour per cell"]
    MOVE --> ARRIVE["Arrive and dwell"]
    ARRIVE --> IDLE
    MOVE --> FIGHT["Encounter with a hostile group"]
    IDLE --> FIGHT
    FIGHT --> WIN["Win: continue with losses"]
    WIN --> IDLE
    FIGHT --> FLEE["Flee: back to the previous node"]
    FLEE --> IDLE
    FIGHT --> DEAD["No member alive: group removed"]
    MOVE --> ONLINE["Near the player: real actors<br/>module (b)"]
    ONLINE --> MOVE
```

## Story level: the Sixth House grows with the main quest

| Level | Condition (quest ID from `Morrowind.esm`) | Sixth House |
|---|---|---|
| 0 | default | holds the 4 citadels, Kogoruhn and Telasero; does not cross the Ghostfence |
| 1 | `A2_2_6thHouse` started | crosses the Ghostfence; blighted herds appear; may expand to nodes within 2 hops |
| 2 | `A2_6_Incarnate` started | 50 % more groups; raids up to 4 hops |
| 3 | `C3_DestroyDagoth` finished | no new Sixth House groups; emissions stop |

## Red Mountain emission

**Zone.** Every exterior cell of the region `Red Mountain Region`: 37 cells. The specification checked
this against the Ghostfence itself: the 66 `ex_gg_pylon_*` references form a closed ring that contains 36 of
the 37 cells. Ghostgate (cell 2, 4) belongs to the Ashlands region, so the fortress is the safe edge of the
zone. A shelter is any interior cell.

**Schedule.** One emission every 36 to 96 game hours (random, tuning). Phase timers use simulation time,
so menus and time scale do not shorten them. Emissions stop when Dagoth Ur is destroyed.

Emission phases, as merged in `596aea3053` (commit `63a4bf1fc1`). The effect of the pulse follows the
emission mode.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    CALM["Calm<br/>36-96 game hours"] --> WARN["Warning, 120 s<br/>message, rumble, blight weather"]
    WARN --> PULSE["Pulse, 15 s<br/>effect by emission mode"]
    PULSE --> AFTER["Aftermath, 60 s<br/>message, normal weather cycle"]
    AFTER --> CALM
```

| Emission mode | Pulse on a player outdoors in the zone |
|---|---|
| `dream` (default) | Health never drops below 1. A player left outdoors below 25 % health wakes up hours later at Ghostgate or in front of the nearest Sixth House citadel, with a temporary "Dreamer's Mark" |
| `lethal` | Damage every second of the pulse; a wounded player can die |
| `mild` | Disease only, no damage |

A helmet and Resist Blight Disease reduce the damage and the disease chance. The module exposes the
interface `I.BrutalEmission` and the events `BrutalEmission_Phase` and `BrutalEmission_Impulse`; the pure
rules are in `emission/logic.lua` with host tests in `scripts/data/emission_tests`.

**Blight disease.** At the end of the pulse, a player outdoors in the zone rolls for one of the four blight
diseases of `Morrowind.esm` (`ash woe blight`, `black-heart blight`, `chanthrax blight`, `ash-chancre`;
corprus is excluded). With Resist Blight Disease magnitude $r$, the chance is

$$c = c_{\text{base}} \cdot \left(1 - \frac{r}{100}\right)$$

**Effect on A-Life.** Vanilla NPCs and creatures are not affected. Each pulse costs groups at Red Mountain
nodes or on fence edges half of their members, except the Sixth House, and each citadel gets one extra
Sixth House group.

## Quest safety

| Rule | Content |
|---|---|
| Q1 | Protected nodes never change owner and are never attacked |
| Q2 | While some quests run (for example the Ashlander camp quests of the Nerevarine line), hostile groups do not appear at their places |
| Q3 | A-Life actors fight only other A-Life actors or the player |
| Q4 | Group members never use essential, scripted or unique named NPCs |
| Q5 | While A-Life groups are near the player, essential and scripted NPCs ignore hits from A-Life actors |
| Q6 | The emission never affects vanilla actors |

## Engine study: no C++ change is required

The Lua API study covered OpenMW 0.51.0 with Lua API revision 129 (`CMakeLists.txt:85`). Every A-Life
function works in Lua, either directly or with a workaround.

| Need | Lua API | Note |
|---|---|---|
| Spawn and remove an actor | `world.createObject`, `GameObject:teleport`, `GameObject:remove` | Takes effect on the next frame |
| Move, follow, fight | `StartAIPackage` event (Travel, Wander, Follow, Escort, Combat) | Travel targets farther than 7168 units do not move the actor: routes need shorter legs |
| Active actors, player cell | `world.activeActors`, `cell.region`, `cell.gridX`, `cell.gridY` | No list of active cells (see C2) |
| Game time and timers | `core.getGameTime`, `async:newGameTimer` | Offline simulation uses the game time difference |
| Save and load | `onSave`, `onLoad` | Tables, numbers, strings, vectors and game objects serialize |
| Blight weather | `core.weather.changeWeather(regionId, record)` | The script repeats the call during an emission |
| Shelter test | `cell.isExterior`, `nearby.castRay` | Physics exists only in active cells |
| Blight disease | `types.Actor.spells(actor):add(id)` | Skips resistance: the script checks it |
| Screen effects | `postprocessing.load` with an `.omwfx` shader | Same pattern as `adrenaline_fx.lua` |

Optional C++ changes that remove workarounds:

| ID | Change | Workaround without it |
|---|---|---|
| C1 | Lua binding for persistent regional weather chances (`modRegion`) | repeat `changeWeather` |
| C2 | `world.activeCells` | compute the cell grid around the player |
| C3 | Event when an AI package finishes | poll `I.AI.getActivePackage` |
| C4 | AI fields (fight, hello, alarm, flee) in NPC and creature record drafts | a local script sets `stats.ai` |
| C5 | `joinFaction` for NPCs (now `apps/openmw/mwlua/types/npc.cpp:414` throws "Only player can join factions") | A-Life factions as Lua data |
| C6 | `onActorInactive` for global scripts | local `onInactive` sends a global event |

## Modules

| Module | Branch | Content | Test |
|---|---|---|---|
| (a) simulation core | merged (`f20e2c661d`) | Plain Lua in `files/data-brutal/scripts/brutal_morrowind/alife/sim/`: `data.lua` (55 nodes, edges, 13 factions, relations, 16 group types), `rng.lua` (seeded random source), `sim.lua` (simulation step, paths, combat, ownership, story level, save state) | `luajit scripts/data/alife_tests/run.lua`: 15 of 15 pass |
| (b) online bridge | merged (`d0722f8da9`) | Groups near the player become real actors and go back offline: spawn and despawn, Travel and Wander orders, online fights between A-Life groups, death reports, corpse cleanup after 72 game hours, save and load, story level and quest locks from the journal, `guard.lua` for quest safety, interface `I.BrutalAlife` | `scripts/data/alife_game_tests` |
| (c) Red Mountain emission | merged (`596aea3053`) | `files/data-brutal/scripts/brutal_morrowind/emission/`: `global.lua`, `player.lua`, `logic.lua`, `settings_menu.lua` | `luajit scripts/data/emission_tests/run.lua`: 21 of 21 pass |
| (d) user interface | merged (`6992515706`) | `files/data-brutal/scripts/brutal_morrowind/alife_ui/`: "Red Mountain sign" HUD (zone, emission phase, countdown, shelter hint) and the "Outlander's Ledger" window on key L (nearby groups, standing with the 13 factions, rumours, emission state) | `luajit scripts/data/alife_ui_tests/run.lua`: 14 of 14 pass |

Data flow between the scripts, as designed in the specification. The interface (d) reads
`I.BrutalAlife` and `I.BrutalEmission` through its global relay (commit `aa7feac6df`).

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart TB
    SIM["Simulation core (a)<br/>plain Lua"] --> GLOBAL["A-Life global script (b)<br/>state, spawn, save"]
    GLOBAL -- "sendEvent: AI package" --> ACTOR["Actor script (b, CUSTOM)"]
    ACTOR -- "sendGlobalEvent: died, inactive" --> GLOBAL
    EMIS["Emission global script (c)<br/>schedule, weather"] -- "emission pulse event" --> GLOBAL
    EMIS -- "sendEvent: phase" --> PLAYER["Player scripts (b, c)<br/>shelter test, messages, effects"]
    GLOBAL -- "I.BrutalAlife" --> UI["HUD and A-Life window (d)<br/>global relay, player view"]
    EMIS -- "I.BrutalEmission" --> UI
```
