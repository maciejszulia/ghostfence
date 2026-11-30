# Ghostfence

Ghostfence is a fork of [Brutal Morrowind](https://github.com/incident201/brutal-morrowind) that adds a
living world in the style of S.T.A.L.K.E.R.'s A-Life and blight emissions around Red Mountain. It is built on
the [OpenMW](https://openmw.org) engine (C++ and Lua).

The name comes from the game: the Ghostfence is the wall that surrounds Red Mountain in Morrowind. In this
fork, the land behind the wall is a zone with blight emissions, like the Zone in S.T.A.L.K.E.R.

| Ghostgate, the gate in the Ghostfence | Behind the wall: Red Mountain in Blight weather |
|---|---|
| ![Ghostgate](docs/fork/img/screen-ghostgate.jpg) | ![Red Mountain in blight weather](docs/fork/img/screen-red-mountain-blight.jpg) |

Brutal Morrowind, by [incident201](https://github.com/incident201), is Morrowind with the combat of Dark
Messiah of Might and Magic: kicks, directional and charged attacks, parries, sliding, adrenaline finishers,
ragdolls and dismemberment, with Dark Messiah's own first-person animations. It is a fork of OpenMW 0.51.0.
Ghostfence keeps all of it. No game files are included: the game uses the copies of Morrowind and Dark
Messiah that you own.

![Balmora and the Odai river, Brutal Morrowind 0.3.3 engine](docs/fork/img/screen-balmora.jpg)

## What Ghostfence adds

Ghostfence tracks the upstream `main` branch (Brutal Morrowind 0.3.4 in `CHANGELOG.md`) and adds work on
separate branches. Each branch is reviewed and then merged into Ghostfence's `main`.

### Merged into `main`

| Feature | Merge commit | Tests | Page |
|---|---|---|---|
| Melee swing fatigue scaled by attack type (upstream issue [#17](https://github.com/incident201/brutal-morrowind/issues/17)) | `060aa21198` | 4 unit tests (`MWMechanicsBrutalStaminaTest.*`) | [attack fatigue](docs/fork/features/attack-fatigue.md) |
| Grab and throw intact corpses; a hard hit on a static surface breaks them apart (upstream issue [#18](https://github.com/incident201/brutal-morrowind/issues/18)) | `d25132ffdd` | 6 unit tests (`CorpseThrow.*`) | [throwable corpses](docs/fork/features/throwable-corpses.md) |
| A-Life (a): offline simulation core in plain Lua (55 places, 13 factions, 16 group types) | `f20e2c661d` | 13 of 13 host tests pass (`luajit`) | [A-Life](docs/fork/alife.md) |
| A-Life (c): Red Mountain emission with the modes `dream` (default), `lethal` and `mild` | `596aea3053` | 21 of 21 host tests pass (`luajit`) | [A-Life](docs/fork/alife.md) |
| A-Life (d): "Outlander's Ledger" window (key L) and the "Red Mountain sign" HUD for the emission | `6992515706` | 14 of 14 host tests pass (`luajit`) | [A-Life](docs/fork/alife.md) |
| A-Life (b): online bridge: groups near the player become real actors and go back offline | `d0722f8da9` | in-game test suite `scripts/data/alife_game_tests` (not run here); 2 more core tests (15 of 15) | [A-Life](docs/fork/alife.md) |
| Movers: routes generated from `Morrowind.esm` (22 sea, 1 Odai river, 8 Vivec gondola, 16 silt strider and 16 caravan routes) and a pure Lua mover core | `53f944566b` | 9 of 9 host tests pass (`luajit`) | |
| Boats on sea lanes and on the Odai river, gondolas in the Vivec canals | `c01835f333` | 12 of 12 host tests pass (`luajit`) | |
| Two hands as in Skyrim (F left hand, R and attack right hand, X sheathes both) and the Twin-Hand Wheel on Q | `88c2e5549f` | 22 of 22 host tests pass (`luajit`) | |

None of the merged features has been playtested in the game yet.

### In progress

| Feature | Branch | State (2026-11-30, 22:55) | Page |
|---|---|---|---|
| Test rooms | `feat/test-rooms` | Started; no commit yet | |
| The player stays crouched after a slide ends | `fix/slide-crouch-exit` | No commit yet | [slide crouch fix](docs/fork/features/slide-crouch-fix.md) |

How the A-Life modules depend on each other (all four are merged):

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    A["(a) simulation core<br/>merged"] --> B["(b) online bridge<br/>merged"]
    C["(c) Red Mountain emission<br/>merged"] --> B
    A --> D["(d) Ledger and HUD<br/>merged"]
    C --> D
```

The change history, with dates and times, is in the [fork journal](docs/fork/JOURNAL.md). The full
documentation index is in [docs/fork](docs/fork/README.md).

## Results

| Check | Result | Source |
|---|---|---|
| Lua host tests: `luajit scripts/data/<suite>/run.lua` | `alife_tests` 15 of 15, `alife_ui_tests` 14 of 14, `emission_tests` 21 of 21, `hands_tests` 22 of 22, `movers_tests` 9 of 9, `movers_boats_tests` 12 of 12 | `main` at `88c2e5549f`, 2026-11-30 22:5x, LuaJIT on the build host |
| `openmw-tests` on `feat/attack-fatigue-scaling` | 500 of 500 pass | Ubuntu 24.04 container, 2026-11-30 |
| `openmw-tests` on `feat/throwable-corpses` (before the review fixes) | 501 of 501 pass | Ubuntu 24.04 container, 2026-11-30 |

![Fatigue cost of a melee swing by weapon weight](docs/fork/img/fatigue-cost-by-weight.png)

## Quick start

Ghostfence has no release yet. Every push to `main` builds a Linux package in GitHub Actions. To play the
newest green build of `main` (needs the [GitHub CLI](https://cli.github.com) and a GitHub login):

```sh
run=$(gh run list -R maciejszulia/ghostfence -b main -w Build -s success -L 1 --json databaseId -q '.[0].databaseId')
sha=$(gh run view "$run" -R maciejszulia/ghostfence --json headSha -q .headSha)
gh run download "$run" -R maciejszulia/ghostfence -n "brutalmorrowind-linux-$sha" -D ghostfence-package
tar -xzf ghostfence-package/*.tar.gz -C ghostfence-package
ghostfence-package/BrutalMorrowind-*-Linux-64Bit/brutalmorrowind-launcher
```

After the branch `feat/ghostfence-brand` is merged, the artifact is `ghostfence-linux-<sha>` and the
package folder is `Ghostfence-0.1.0-Linux-64Bit`.

In the launcher, choose your Morrowind folder, then your Dark Messiah folder, then press Play and choose
**Import and play**. The first import takes about a minute. Ghostfence shares its settings, saves and the
Dark Messiah import with Brutal Morrowind (see Requirements).

The upstream Brutal Morrowind release, without the Ghostfence features, is on the
[upstream Releases page](https://github.com/incident201/brutal-morrowind/releases).

### Build in Docker

The same container as the CI build (Docker or Podman):

```sh
git clone https://github.com/maciejszulia/ghostfence.git
cd ghostfence
docker build -t brutal-linux -f CI/brutal/linux.Containerfile CI/brutal
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/src" -w /src brutal-linux \
    bash CI/brutal/build-linux.sh /src/build-linux /src/dist
```

The package is written to `dist/`. The [build page](docs/fork/building.md) describes the faster
development build with unit tests.

### Tests

The Lua modules of Ghostfence run their tests on the host with LuaJIT, without the game:

```sh
for t in scripts/data/*_tests/run.lua; do luajit "$t" || echo "FAILED: $t"; done
```

The engine unit tests (`openmw-tests`) run in the development build, see the [build page](docs/fork/building.md).

### Goal: a standalone Linux package

Ghostfence aims to ship one self-contained Linux package, like the upstream releases. The workflow
`.github/workflows/push.yml` runs on every push and calls `.github/workflows/linux.yml`, which builds the
package in the Debian 13 container, starts it in Ubuntu 24.04 and Fedora 45 runtime containers, and stores
`dist/*.tar.gz` as a build artifact. No Ghostfence release has been published yet. The plan to show the
Ghostfence name in the package and the game window, while internal names stay as in Brutal Morrowind, is in
[REFACTOR_TO_GHOSTFENCE.md](docs/fork/REFACTOR_TO_GHOSTFENCE.md).

## Requirements

* Morrowind.
* Dark Messiah of Might and Magic, for its animations, sounds and effects. Without it the game runs with
  Morrowind's animations, and the features that need Dark Messiah's animations are turned off.
* Linux: Debian 13, Ubuntu 24.04 with updates, Fedora 45 or newer, x86-64.
* Windows: Windows 10 or newer, 64-bit.

Settings, saves and the imported data are kept apart from OpenMW's: in `~/.config/brutalmorrowind` and
`~/.local/share/brutalmorrowind` on Linux, in `Documents\My Games\Brutal Morrowind` on Windows.

## Controls

Brutal Morrowind adds these bindings on top of the OpenMW controls. You can reassign each binding.

| Action | Default | Where to change | Source |
|---|---|---|---|
| Kick | V | Options > Scripts > Brutal Morrowind | `files/data-brutal/scripts/brutal_morrowind/input_bindings.lua:30` |
| Grab, carry and drop an item or an intact corpse | G | Options > Scripts > Brutal Morrowind | `input_bindings.lua:31` |
| Sprint | Left Shift | Options > Scripts > Brutal Morrowind | `input_bindings.lua:32` |
| Throw the held item or corpse | Use (left mouse button) | Options > Controls | `files/data-brutal/scripts/brutal_morrowind/object_grab.lua:281` |
| Slide | Sneak while sprinting | Options > Controls (Sneak) | `files/data-brutal/scripts/brutal_morrowind/slide.lua:1` |
| Left hand action / right hand action | F / R and attack | Options > Scripts > Brutal Morrowind > Two hands | commit `0f20116245` |
| Sheathe both hands | X | Options > Scripts > Brutal Morrowind > Two hands | commit `0f20116245` |
| Twin-Hand Wheel (assign items and spells to each hand) | Q | Options > Scripts > Brutal Morrowind > Two hands | commit `0f20116245` |
| AutoMove (moved from Q) | Z | Options > Controls | commit `24b4d4093c` |
| Open the Outlander's Ledger (A-Life window) | L | Options > Scripts > Brutal Morrowind > A-Life UI | `files/data-brutal/scripts/brutal_morrowind/alife_ui/bindings.lua:19` |

Each Brutal Morrowind feature has its own switch in **Options > Scripts > Brutal Morrowind**. With every
switch off, the game plays like OpenMW.

## How it works

The combat runs in the engine (C++) and in bundled Lua scripts. The launcher imports Dark Messiah's
animations and sounds from your copy of the game. The [architecture page](docs/fork/architecture.md) lists
the files and classes with line numbers.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    DM["Your Dark Messiah install"] --> IMP["Importer<br/>tools/dm-import"]
    IMP --> ASSETS["Imported animations,<br/>sounds and effects"]
    ASSETS --> ENGINE["OpenMW engine with Brutal changes<br/>apps/openmw"]
    MW["Your Morrowind install"] --> ENGINE
    ENGINE --> LUA["Brutal Lua scripts<br/>files/data-brutal"]
    LUA --> ENGINE
```

## Limits

* Balance: the upstream author states that the alpha release makes the player character very strong.
  Morrowind's role-playing rules were not designed for action combat.
* Ghostfence's features are tested with unit tests only. Nobody has playtested them in the game yet.
* Magic is unchanged. The combat changes cover melee weapons, bows and thrown weapons.
* Mods that change physics, animations, camera, combat or controls can conflict with Brutal Morrowind.
* The upstream FAQ answers more questions: see the
  [upstream README](https://github.com/incident201/brutal-morrowind#faq).

## Roadmap

Order of work:

1. Playtest the merged features in the game; test rooms for checking features (branch `feat/test-rooms`).
2. Caravans that travel the roads and silt striders that walk, with passengers: the routes exist in the
   mover core; the moving actors do not exist yet.
3. Plans, not started:
   * Magic in the style of Skyrim, beyond the spell in one hand that the two-hand controls already allow.
   * Stealth based on light and noise, in the style of Thief, and environmental kills in the style of
     Dark Messiah (spikes, ropes, icy floors).
   * Melee animations from other games that the importer can read, after an importer test.

### TODO

* Evaluate a migration of the Ghostfence code to Rust or to [Goose](https://aardappel.github.io/goose/).

## Authors and license

* Brutal Morrowind: [incident201](https://github.com/incident201) and contributors, see the
  [original project](https://github.com/incident201/brutal-morrowind).
* OpenMW: the OpenMW team, see [AUTHORS.md](AUTHORS.md).
* Third-party code and libraries: see [CREDITS.md](CREDITS.md).
* Ghostfence changes: Maciej Szulia.

Ghostfence, like Brutal Morrowind and OpenMW, is licensed under the GNU General Public License version 3,
see [LICENSE](LICENSE).

Morrowind is a trademark of Bethesda Softworks. Dark Messiah of Might and Magic is a trademark of Ubisoft.
Brutal Morrowind is not affiliated with either.
