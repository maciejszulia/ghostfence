# Architecture: where Brutal Morrowind lives in OpenMW

This page shows where the Brutal Morrowind combat sits in the OpenMW 0.51.0 source tree. Line numbers refer
to the fork's `main` at `f20e2c661d` (2026-11-30) unless a row names a branch.

## Layers

Brutal Morrowind has four layers. The launcher and the importer prepare the data. The engine runs the
physics, animation and combat rules. The Lua scripts run the player-facing features and the settings menu.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart TB
    subgraph PREP["Data preparation"]
        LAUNCH["Launcher: DarkMessiahPage<br/>apps/launcher/darkmessiahpage.hpp:31"]
        IMP["Importer: Importer<br/>tools/dm-import/dm_import.py:72"]
    end
    subgraph ENGINE["Engine (C++)"]
        MECH["Combat rules<br/>apps/openmw/mwmechanics"]
        PHYS["Ragdolls and props<br/>apps/openmw/mwphysics"]
        REND["Blood, cuts, first-person body<br/>apps/openmw/mwrender"]
        SET["Settings [Game] brutal *<br/>components/settings/categories/game.hpp"]
    end
    subgraph BIND["Lua bindings (C++)"]
        LBIND["types.Actor and world API<br/>apps/openmw/mwlua"]
    end
    subgraph SCRIPTS["Lua scripts"]
        LUA["files/data-brutal/scripts/brutal_morrowind"]
    end
    LAUNCH --> IMP
    IMP --> MECH
    SET --> MECH
    MECH --> PHYS
    MECH --> REND
    MECH --> LBIND
    PHYS --> LBIND
    LBIND --> LUA
```

## Engine files

| Area | File and line | What it does |
|---|---|---|
| Feature switches | `components/settings/categories/game.hpp:28` | `brutal enabled`; the other `[Game] brutal *` switches follow on lines `:27`-`:95` |
| Option helpers | `apps/openmw/mwmechanics/brutaloptions.hpp:22` | `brutalDmFirstPerson()`, `brutalDualWield()`, weapon class helpers |
| Stamina | `apps/openmw/mwmechanics/brutalstamina.hpp:65` | `BrutalStamina::ordinarySwingFraction`: player swing fatigue (see [attack fatigue](features/attack-fatigue.md)) |
| Fatigue spending | `apps/openmw/mwmechanics/combat.cpp:1296` | `applyFatigueLoss`: calls the stamina rules for each swing |
| Blocking | `apps/openmw/mwmechanics/combat.cpp:492` | `blockMeleeAttack`: guard contact, guard break (`brutalGuardBreakingAttack`, `:294`) |
| Counters, hit reactions, missile guard | `apps/openmw/mwmechanics/brutalcounter.hpp`, `brutalhitreaction.hpp`, `brutalmissileguard.hpp` | NPC replies to exhausted players, stun limits, shields against aimed missiles |
| Character controller | `apps/openmw/mwmechanics/character.hpp:131` | `CharacterController`: animation states; slide state at `:281`-`:285`, `updateBrutalSlide` at `:503` |
| Slide | `apps/openmw/mwmechanics/character.cpp:5309` | `CharacterController::updateBrutalSlide`: slide motion, low hull, return to standing |
| Weapon clinch | `apps/openmw/mwmechanics/swordclinch.cpp` | Blade lock between two fighters |
| Ragdoll | `apps/openmw/mwphysics/ragdoll.hpp:27` | `Ragdoll`: physical body of a dead or knocked-down actor (derived from Morrowind Modern Physics, see `CREDITS.md`) |
| Blood | `apps/openmw/mwrender/brutalblood.hpp:43` | `BrutalBlood`: blood particles and world splatters; `hit` at `:159` |
| Limb severing | `apps/openmw/mwworld/worldimp.hpp:421` | `World::startNpcLimbSevering`: cuts limbs and stores the cut in the save |
| Grab target | `apps/openmw/mwphysics/physicssystem.hpp:274`-`:275` | `canHoldObject`, `findDetachedGrabFragment`: what the player can pick up |

## Lua bindings

| Binding | File and line | Used by |
|---|---|---|
| `types.Actor.canHoldObject`, `findDetachedGrabFragment` | `apps/openmw/mwlua/types/actor.cpp:651`, `:655` | `object_grab.lua` |
| `types.Actor.requestKineticSlide`, `getKineticSlide` | `apps/openmw/mwlua/types/actor.cpp:862`, `:910` | `slide.lua` |
| `types.Actor.getBrutalOption` | `apps/openmw/mwlua/types/actor.cpp:520` (option table at `:477`) | `slide.lua` and other scripts |
| `world.spawnBrutalImpact` | `apps/openmw/mwlua/worldbindings.cpp:191` | `effects_global.lua:57` |

## Lua scripts

`files/data-brutal/brutal-morrowind.omwscripts` registers 33 scripts (`main` at `88c2e5549f`). The table lists the scripts that the
fork's work touches.

| Script | Attached to | What it does |
|---|---|---|
| `settings.lua` | shared | Defaults and dependencies between switches, for example ragdoll off turns dismemberment off |
| `settings_menu.lua`, `settings_player.lua` | MENU, PLAYER | Options > Scripts > Brutal Morrowind page; copies switches to the engine settings |
| `input_bindings.lua` | MENU, PLAYER | Registers Kick (V), Grab (G) and Sprint (Left Shift) at `:30`-`:32` |
| `object_grab.lua` | PLAYER | Grab, carry, drop and throw: `startGrab` at `:225`, `startThrow` at `:207`, Use handler at `:281` |
| `slide.lua` | PLAYER | Starts a slide on Sneak while sprinting: `start` at `:40`, `update` at `:81` |
| `stamina.lua` | PLAYER | Dark Messiah stamina and sprint |
| `ragdoll_global.lua`, `ragdoll_local.lua` | GLOBAL, NPC and CREATURE | Ragdoll entry and exit |
| `combat_effects.lua` | PLAYER, NPC, CREATURE | Blood, cuts and impact effects; restores cut state on load |
| `alife/sim/data.lua`, `rng.lua`, `sim.lua` | not registered yet (plain modules) | Ghostfence A-Life simulation core; see [A-Life](alife.md) |

## Data flow of one melee swing

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    KEY["Attack input"] --> CC["CharacterController<br/>character.cpp"]
    CC --> HIT["Npc::hit<br/>mwclass/npc.cpp"]
    HIT --> FAT["applyFatigueLoss<br/>combat.cpp:1296"]
    FAT --> ST["ordinarySwingFraction<br/>brutalstamina.hpp:65"]
    HIT --> BLK["blockMeleeAttack<br/>combat.cpp:492"]
    BLK --> FX["BrutalBlood, ragdoll, severing"]
```
