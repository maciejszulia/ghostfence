<h1 align="center">Ghostfence</h1>

<p align="center">
  <b>Morrowind with Dark Messiah's melee, a living world in the style of S.T.A.L.K.E.R., and blight emissions behind the Ghostfence.</b><br>
  A fork of <a href="https://github.com/incident201/brutal-morrowind">Brutal Morrowind</a> on the <a href="https://openmw.org">OpenMW</a> engine (C++ and Lua).
</p>

<p align="center">
  <a href="https://github.com/maciejszulia/ghostfence/actions/workflows/push.yml"><img alt="Build" src="https://github.com/maciejszulia/ghostfence/actions/workflows/push.yml/badge.svg?branch=main"></a>
  <img alt="Ghostfence 0.1.0" src="https://img.shields.io/badge/Ghostfence-0.1.0-8b0000">
  <img alt="OpenMW 0.51.0" src="https://img.shields.io/badge/OpenMW-0.51.0-informational">
  <img alt="Linux and Windows" src="https://img.shields.io/badge/platform-Linux%20%7C%20Windows-lightgrey">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
</p>

<p align="center">
  <img alt="Ghostgate, the gate in the Ghostfence" src="docs/fork/img/screen-ghostgate.jpg" width="80%">
</p>

In Morrowind, the Ghostfence is the wall around Red Mountain. In Ghostfence, the land behind the wall is a
zone: blight emissions roll out of the mountain, the Sixth House spreads with the main quest, and groups of
Legionaries, Ashlanders, smugglers and bandits travel, fight and take places while you are elsewhere.
Everything from Brutal Morrowind stays: Dark Messiah's kicks, charged and directional attacks, parries,
slides, finishers, ragdolls and dismemberment. No game files are included; the game uses the copies of
Morrowind and Dark Messiah that you own.

## Highlights

| | |
|---|---|
| **A-Life on Vvardenfell** | 55 places, 13 factions and 16 group types are simulated hour by hour, also offline. Near you, groups become real actors. Towns and quest places never change hands. |
| **Red Mountain emission** | A warning, a 15-second blight pulse, then a choice: find a roof or be taken by the Dream and wake up at Ghostgate or in front of a Sixth House citadel. Modes `dream` (default), `lethal`, `mild`. |
| **Outlander's Ledger** | Press L: groups on the roads near you, where each faction stands with you, and rumours of fights and captured places. A HUD sign counts down to the next pulse. |
| **Two hands** | F acts with the left hand, R (or attack) with the right, X sheathes both. Shields block, daggers strike, spells cast from either hand. |
| **Twin-Hand Wheel** | Press Q: put any weapon, shield, torch, spell or scroll into either hand, keep 4 presets, open the full inventory. Keyboard, mouse and gamepad. |
| **Moving world** | Longboats on the sea lanes and the Odai river, gondolas in the Vivec canals. Routes come from the game data: 22 sea, 1 river, 8 gondola, 16 silt strider and 16 caravan routes. |
| **Throw the dead** | Grab an intact corpse with G and throw it with attack. A strong throw into a wall breaks the body apart and leaves blood on the wall. |
| **Stamina that matters** | Melee swings cost fatigue by weapon weight, charge and attack type: chops cost 15% more and thrusts 15% less than slashes. |

| Balmora and the Odai river | Red Mountain in blight weather |
|---|---|
| ![Balmora](docs/fork/img/screen-balmora.jpg) | ![Red Mountain in blight weather](docs/fork/img/screen-red-mountain-blight.jpg) |

## Quick start

Every push to `main` builds a self-contained Linux package in GitHub Actions. To play the newest green build
(needs the [GitHub CLI](https://cli.github.com) and a GitHub login):

```sh
run=$(gh run list -R maciejszulia/ghostfence -b main -w Build -s success -L 1 --json databaseId -q '.[0].databaseId')
sha=$(gh run view "$run" -R maciejszulia/ghostfence --json headSha -q .headSha)
gh run download "$run" -R maciejszulia/ghostfence -n "ghostfence-linux-$sha" -D ghostfence-package
tar -xzf ghostfence-package/*.tar.gz -C ghostfence-package
ghostfence-package/Ghostfence-*-Linux-64Bit/brutalmorrowind-launcher
```

Builds made before the Ghostfence brand (0.1.0) name the artifact `brutalmorrowind-linux-<sha>` and the
folder `BrutalMorrowind-*-Linux-64Bit`.

In the launcher, choose your Morrowind folder and your Dark Messiah folder, press Play and choose **Import
and play**. The first import takes about a minute. Settings, saves and the Dark Messiah import are shared
with Brutal Morrowind (see Requirements).

## Controls

Every binding can be reassigned. Each feature has its own switch in **Options > Scripts > Brutal Morrowind**;
with every switch off, the game plays like OpenMW.

| Action | Default | Where to change |
|---|---|---|
| Left hand / right hand | F / R or attack | Options > Scripts > Brutal Morrowind > Two hands |
| Sheathe both hands | X | Options > Scripts > Brutal Morrowind > Two hands |
| Twin-Hand Wheel | Q | Options > Scripts > Brutal Morrowind > Two hands |
| AutoMove (moved from Q in new control profiles) | Z | Options > Controls |
| Outlander's Ledger | L | Options > Scripts > Brutal Morrowind > A-Life UI |
| Grab, carry and drop an item or a corpse | G | Options > Scripts > Brutal Morrowind |
| Throw the held item or corpse | attack (left mouse button) | Options > Controls |
| Kick | V | Options > Scripts > Brutal Morrowind |
| Sprint / slide | Left Shift / Sneak while sprinting | Options > Scripts > Brutal Morrowind / Options > Controls |

## How it works

The combat runs in the engine (C++) and in bundled Lua scripts. Ghostfence's systems are Lua modules in
`files/data-brutal/scripts/brutal_morrowind/` with their pure logic split out, so it is tested without the game.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    DM["Your Dark Messiah install"] --> IMP["Importer"]
    IMP --> ENGINE["OpenMW engine with Brutal combat"]
    MW["Your Morrowind install"] --> ENGINE
    ENGINE --> SIM["A-Life simulation core"]
    SIM --> BRIDGE["A-Life online bridge"]
    BRIDGE --> ENGINE
    EMI["Red Mountain emission"] --> BRIDGE
    SIM --> UI["Ledger and HUD"]
    EMI --> UI
    ROUTES["Routes from Morrowind.esm"] --> MOVERS["Boats and gondolas"]
    MOVERS --> ENGINE
```

More: [architecture](docs/fork/architecture.md), [A-Life design](docs/fork/alife.md),
[build](docs/fork/building.md), [journal](docs/fork/JOURNAL.md), [all fork docs](docs/fork/README.md).

## Status

Measured on `main` on 2026-11-30 with LuaJIT on the build host and in the Ubuntu 24.04 build container.

| Part | Tests |
|---|---|
| A-Life simulation core and online bridge | 15 of 15 (`scripts/data/alife_tests`); in-game suite `scripts/data/alife_game_tests` |
| Red Mountain emission | 21 of 21 (`scripts/data/emission_tests`) |
| Outlander's Ledger and HUD | 14 of 14 (`scripts/data/alife_ui_tests`) |
| Two hands and Twin-Hand Wheel | 22 of 22 (`scripts/data/hands_tests`) |
| Mover core and boats | 9 of 9 and 12 of 12 (`scripts/data/movers_tests`, `scripts/data/movers_boats_tests`) |
| Engine unit tests (`openmw-tests`), with the fatigue and corpse changes | 506 of 506 |

| In progress | Branch |
|---|---|
| Test rooms: a menu (F9) that sets up each feature in a room for checking and bug hunting | `feat/test-rooms` |
| Fix: the player stays crouched after a slide ends | `fix/slide-crouch-exit` |

![Fatigue cost of a melee swing by weapon weight](docs/fork/img/fatigue-cost-by-weight.png)

## Build and test

The same container as the CI build (Docker or Podman):

```sh
git clone https://github.com/maciejszulia/ghostfence.git && cd ghostfence
docker build -t brutal-linux -f CI/brutal/linux.Containerfile CI/brutal
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/src" -w /src brutal-linux \
    bash CI/brutal/build-linux.sh /src/build-linux /src/dist
```

The package is written to `dist/`. The Lua modules test on the host without the game:

```sh
for t in scripts/data/*_tests/run.lua; do luajit "$t" || echo "FAILED: $t"; done
```

## Requirements

* Morrowind.
* Dark Messiah of Might and Magic, for its animations, sounds and effects. Without it the game runs with
  Morrowind's animations, and the features that need Dark Messiah's animations are off.
* Linux: Debian 13, Ubuntu 24.04 or Fedora 45 or newer, x86-64. Windows 10 or newer, 64-bit.

Settings, saves and imported data live in `~/.config/brutalmorrowind` and `~/.local/share/brutalmorrowind`
on Linux, in `Documents\My Games\Brutal Morrowind` on Windows. The
[rename plan](docs/fork/REFACTOR_TO_GHOSTFENCE.md) explains why these names stay.

## Limits

* The merged features pass their tests, but most have not been playtested in the game yet.
* A-Life groups that meet near you start fighting, but some fights stop early; the cause is under study.
* Casting with a weapon in the other hand works through a stance swap, so it is slower than in Skyrim.
  Dual casting and one-hand cast animations need engine changes (planned).
* Mods that change physics, animations, camera, combat or controls can conflict with Brutal Morrowind.
* Balance follows upstream: the player character is very strong in the alpha.

## Roadmap

1. Test rooms and a playtest of every merged feature.
2. Caravans on the roads and walking silt striders with passengers (routes exist; the walk cycle and riding
   need an animation and engine work).
3. Hand magic in the engine: dual casting from School skill 50, casting with a weapon in the other hand,
   charged and concentration spells.
4. Later: stealth by light and noise, environmental kills in the style of Dark Messiah.

TODO: evaluate a migration of the Ghostfence code to Rust or to [Goose](https://aardappel.github.io/goose/).

## Authors and license

* Brutal Morrowind: [incident201](https://github.com/incident201) and contributors.
* OpenMW: the OpenMW team, see [AUTHORS.md](AUTHORS.md); third-party code: [CREDITS.md](CREDITS.md).
* Ghostfence: Maciej Szulia.

Licensed under the GNU General Public License version 3, see [LICENSE](LICENSE). Morrowind is a trademark
of Bethesda Softworks. Dark Messiah of Might and Magic is a trademark of Ubisoft. Ghostfence is not
affiliated with either.
