# Fork journal

Newest entries first. Times are local time of the fork (+0100) unless a time zone is given.

## 2026-11-30

* **22:50** Merge of `feat/hands-qwheel` (`88c2e5549f`): two hands as in Skyrim (F, R, X) and the Twin-Hand
  Wheel on Q; AutoMove moves from Q to Z.
* **22:45** Merges of `feat/alife-bridge` (`d0722f8da9`, A-Life online bridge), `feat/movers-core`
  (`53f944566b`, routes from `Morrowind.esm` and the mover core) and `feat/movers-boats` (`c01835f333`,
  boats and Vivec gondolas).
* **22:4x** Branch `feat/ghostfence-brand`: commit `5a633b54cd` "Brand the fork as Ghostfence": window titles,
  `GHOSTFENCE_VERSION` 0.1.0, package and CI artifact names. `openmw-tests` 506 of 506 pass. Not merged.
* **22:0x** Screenshots: Balmora, Seyda Neen, Ghostgate and Red Mountain in Blight weather, see
  [screenshots.md](screenshots.md).
* **22:0x** Documentation: plan for showing the Ghostfence name, see
  [REFACTOR_TO_GHOSTFENCE.md](REFACTOR_TO_GHOSTFENCE.md).
* **22:0x** A-Life interface host tests on `main`: `luajit scripts/data/alife_ui_tests/run.lua`, 14 of 14 pass.
* **21:5x** Merge of `feat/alife-ui` (commit `aa7feac6df` "Add Outlander's Ledger and Red Mountain sign for
  A-Life"): `6992515706`.
* **21:5x** Documentation: README and `docs/fork` describe `main` at `596aea3053`: merged features, work in
  progress, plans, the standalone Linux package goal and the Rust or Goose evaluation.
* **21:5x** Emission host tests on `main`: `luajit scripts/data/emission_tests/run.lua`, 21 of 21 pass.
* **21:49** Merge of `feat/red-mountain-emission` (commit `63a4bf1fc1` "Add Red Mountain emission", 21:47):
  `596aea3053`. Modes `dream` (default), `lethal`, `mild`.
* **21:4x** A-Life core host tests on `main`: `luajit scripts/data/alife_tests/run.lua`, 13 of 13 pass.
* **21:39** Merges into `main`: #17 (`060aa21198`), #18 with review fixes (`d25132ffdd`), A-Life core
  (`f20e2c661d`). `main` also carries upstream's latest code, with the 0.3.4 notes in `CHANGELOG.md`.
* **18:57** A-Life (a): commit `ed6337771b` "Add offline A-Life simulation core" on `feat/alife-core`:
  55 nodes, 13 factions, 16 group types, plain Lua with host tests.
* **18:55** #18 review fixes: commit `7b1a799c46` "Keep corpse throws at the documented speed and gib only
  on static surfaces".
* **18:3x** Documentation: first version of the fork README and `docs/fork` (architecture, build, A-Life
  study, one page per feature in progress, charts and screenshots). Branch `docs/fork-docs`.
* **18:45** The fork is renamed **Ghostfence**: https://github.com/maciejszulia/ghostfence. The Ghostfence
  is the wall around Red Mountain; in this fork the land behind it is the emission zone.
* **18:45** A-Life specification 0.1 is ready: 55 nodes (36 protected), 13 factions, emission zone of 37
  Red Mountain cells. See [A-Life](alife.md).
* **18:40** A-Life modules started: (a) simulation core on `feat/alife-core`, (c) Red Mountain emission on
  `feat/red-mountain-emission`, (d) emission HUD and A-Life window on `feat/alife-ui`.
* **18:37** `main` synchronized with upstream: `5428e2397b` "Keep melee flanking steps and pose
  transitions continuous".
* **18:36** Owner decisions for A-Life: the Sixth House grows with the main quest (levels 0-3); hostility
  towards the player follows the player's faction memberships; the default emission mode `dream` does not
  kill (modes `lethal` and `mild` in the settings).
* **18:36** A-Life: the Lua API study is finished. Result: A-Life and the Red Mountain emission need no
  C++ change; six optional C++ changes (C1-C6) remove workarounds. See [A-Life](alife.md).
* **18:27** #18 corpses: commit `5f94695792` (on the merged branch: `20e600241d`) "Throw intact corpses and gib them on hard surface impacts" on
  `feat/throwable-corpses`. 20 files, +355, -19. 501 of 501 unit tests pass. See
  [throwable corpses](features/throwable-corpses.md).
* **18:25** Documentation: branch `docs/fork-docs` created from `b6a39612d4`.
* **18:24** #17 fatigue: commit `18ad852e5a` "Scale player melee swing fatigue by attack type" on
  `feat/attack-fatigue-scaling`. 500 of 500 unit tests pass. See [attack fatigue](features/attack-fatigue.md).
* **18:00** Fork created on GitHub from
  [incident201/brutal-morrowind](https://github.com/incident201/brutal-morrowind) (GitHub `created_at`
  2026-11-30T17:00:13Z). Base: `b6a39612d4` (upstream commit of 2026-11-30, 19:25 +0300). Order of work:
  A-Life first.
* **17:29** Slide fix: branch `fix/slide-crouch-exit` created from `b6a39612d4` in the local clone. See
  [slide crouch fix](features/slide-crouch-fix.md).
* **12:27 +0300** Upstream commit `7dc1198621` "Spend modest fatigue on player melee swings" adds the
  weight and charge parts of the swing fatigue that issue #17 asked for.
