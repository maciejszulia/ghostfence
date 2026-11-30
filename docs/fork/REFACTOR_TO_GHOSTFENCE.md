# Plan: rename "Brutal Morrowind" to "Ghostfence"

Status: line numbers refer to `main` at `6992515706` (2026-11-30); the cited lines are unchanged on `main` at `88c2e5549f`. The "now" part (categories 1 and 2, the
Linux package and the workflow artifacts) and a separate Ghostfence version (category 4) are implemented on
the branch `feat/ghostfence-brand`, not merged yet; see [Implemented on feat/ghostfence-brand](#implemented-on-featghostfence-brand).

## Decision rule

Ghostfence merges upstream ([incident201/brutal-morrowind](https://github.com/incident201/brutal-morrowind))
often, and upstream is under active development. Every renamed line in a file that upstream also edits can
cause a merge conflict on every later merge. A rename is therefore worth it only where the player sees the
name. Each category below gets one decision:

* **Now**: the player sees the name; the change is small and in few files.
* **Later**: useful, but it costs merge work or user data migration; do it when Ghostfence stops merging
  upstream, or at a planned release.
* **Keep**: internal name; renaming costs more than it gives the player, or breaks saved data.

Recommendation: the visible brand becomes Ghostfence (package, window title, desktop entry, README, start
script). Internal names stay as long as Ghostfence merges upstream.

## Summary

| # | Category | Decision | Main reason |
|---|---|---|---|
| 1 | Package name, CI artifact, desktop entry, installer names | Now | The player downloads and starts this |
| 2 | Game window title and launcher window title | Now | The player sees it on every start |
| 3 | Settings page titles of fork-only modules | Now | Fork-only files: no upstream conflict |
| 4 | Project version in CMake (`BRUTAL_VERSION_*`) | Later | Needs a Ghostfence version scheme first |
| 5 | Program names (`brutalmorrowind`, launcher, import, wizard) | Keep | Upstream CI, smoke tests and launcher code call them by name |
| 6 | User config and data directory (`brutalmorrowind`) | Later | Moves saves, settings and the Dark Messiah import; needs migration |
| 7 | Launcher texts about the Dark Messiah import | Keep | They describe Brutal Morrowind's import, which Ghostfence uses unchanged |
| 8 | l10n contexts, settings keys, storage sections | Keep | Renaming loses the player's settings and key bindings |
| 9 | Directory `files/data-brutal` | Keep | Upstream edits it in almost every release |
| 10 | Lua module paths `scripts/brutal_morrowind` | Keep | Saves store script paths; upstream edits these files |
| 11 | Lua interfaces `I.Brutal*` and input trigger keys | Keep | Other scripts and saved bindings use the names |

## 1. Package, CI artifact, desktop entry, installer: now

| File and line | Current | Proposed |
|---|---|---|
| `CI/brutal/package-linux.sh:10` | `NAME="BrutalMorrowind-$VERSION-Linux-64Bit"` | `NAME="Ghostfence-$VERSION-Linux-64Bit"` |
| `.github/workflows/linux.yml:55` | `-name 'BrutalMorrowind-*-Linux-64Bit'` | `-name 'Ghostfence-*-Linux-64Bit'` (same commit as the line above) |
| `.github/workflows/linux.yml:66` | artifact `brutalmorrowind-linux-${{ github.sha }}` | `ghostfence-linux-${{ github.sha }}` |
| `.github/workflows/release.yml:33`, `:38` | artifacts `brutalmorrowind-linux-…`, `brutalmorrowind-windows-2022-…` | `ghostfence-linux-…`, `ghostfence-windows-2022-…` |
| `.github/workflows/release.yml:47` | release title `Brutal Morrowind ${GITHUB_REF_NAME#v}` | `Ghostfence ${GITHUB_REF_NAME#v}` |
| `.github/workflows/windows.yml:203`, `:209` | artifacts `brutalmorrowind-windows-…` | `ghostfence-windows-…` |
| `CMakeLists.txt:791`-`:792` | `CPACK_PACKAGE_NAME "BrutalMorrowind"`, vendor `"Brutal Morrowind"` | `"Ghostfence"` |
| `CMakeLists.txt:1008`, `:1010`, `:1016` | Start menu labels `Brutal Morrowind`, `… Launcher`, `… Wizard` (executables unchanged) | `Ghostfence`, `Ghostfence Launcher`, `Ghostfence Wizard` |
| `CMakeLists.txt:1026`-`:1029` | NSIS display name, install directory, registry key `Brutal Morrowind` | `Ghostfence` (a separate install next to Brutal Morrowind) |
| `files/brutalmorrowind.desktop:3` | `Name=Brutal Morrowind` | `Name=Ghostfence` (file name and `Exec=` unchanged) |
| `files/brutalmorrowind.metainfo.xml:6`, `:10` | `<name>Brutal Morrowind</name>` and the description | `Ghostfence`; the description names Brutal Morrowind as the base |
| `CI/brutal/README.packagecontents.txt:3` | "binaries of Brutal Morrowind" | "binaries of Ghostfence, a fork of Brutal Morrowind" |

Dependency outside the repository: the owner's start script `ghostfence` downloads the artifact by the name
`brutalmorrowind-linux-<sha>`. It MUST accept the new name in the same change (for example, try
`ghostfence-linux-<sha>` first, then the old name).

Merge cost: about 20 lines in 7 files. Upstream edits the workflows and `CMakeLists.txt` now and then;
conflicts stay small and mechanical.

## 2. Window titles: now

| File and line | Current | Proposed |
|---|---|---|
| `apps/openmw/engine.cpp:607` | `SDL_CreateWindow("Brutal Morrowind", …)` | `"Ghostfence"` |
| `apps/launcher/ui/mainwindow.ui:20` | `Brutal Morrowind Launcher` | `Ghostfence Launcher` |

Merge cost: 2 lines in files that upstream rarely edits.

## 3. Settings page titles of fork-only modules: now

| File and line | Current | Proposed |
|---|---|---|
| `files/data-brutal/l10n/BrutalEmission/en.yaml:1` | `PageName: "Brutal Morrowind: Red Mountain Emission"` | `PageName: "Ghostfence: Red Mountain Emission"` |
| `files/data-brutal/l10n/BrutalMovers/en.yaml:1` (added in `53f944566b`) | `PageName: "Brutal Morrowind: Living World Movers"` | `PageName: "Ghostfence: Living World Movers"` |

The A-Life interface has no page of its own: its group "A-Life UI"
(`files/data-brutal/l10n/BrutalAlifeUI/en.yaml:8`) sits on the Brutal Morrowind page. Only the displayed
text changes; the l10n context names and storage keys stay (see 8). The upstream page
`files/data-brutal/l10n/BrutalMorrowind/en.yaml:1` (`PageName: Brutal Morrowind`) stays: it holds the
Brutal Morrowind combat switches.

## 4. Project version: later

`CMakeLists.txt:92`-`:96` defines `BRUTAL_VERSION_MAJOR`, `_MINOR`, `_RELEASE` (now 0.3.4); CPack uses them at
`CMakeLists.txt:787`-`:790`. Upstream raises this version with each release, so a separate Ghostfence
number in the same variables conflicts on every release.

Later step: keep the upstream variables and add a suffix only for the package name and window title, for
example `0.3.4-gf1` (`GHOSTFENCE_VERSION_SUFFIX` in a separate CMake file that upstream never edits).

## 5. Program names: keep

| File and line | Name |
|---|---|
| `apps/openmw/CMakeLists.txt:278` | `brutalmorrowind` |
| `apps/launcher/CMakeLists.txt:104` | `brutalmorrowind-launcher` |
| `apps/wizard/CMakeLists.txt:108` | `brutalmorrowind-wizard` |
| `apps/mwiniimporter/CMakeLists.txt:42` | `brutalmorrowind-iniimporter` |
| `apps/navmeshtool/CMakeLists.txt:40` | `brutalmorrowind-navmeshtool` |
| `tools/dm-import/CMakeLists.txt:50`-`:62` | `brutalmorrowind-import` |

Users of these names: `CI/brutal/package-linux.sh:18`-`:19`, `:50`-`:51`, `:65`-`:66`;
`CI/brutal/smoke-linux-package.py:54`-`:55`, `:74`, `:87`; `apps/launcher/darkmessiahpage.cpp:311`, `:313`
(the launcher starts the importer by name); `CMakeLists.txt:1032`-`:1033`, `:1092`-`:1094`; the owner's
start script. Renaming touches more than 20 lines in upstream files and gives the player nothing that the
package name and window title do not already give.

Optional later step: add a `ghostfence` wrapper script to the package that starts `brutalmorrowind`.

## 6. User config and data directory: later, with migration

| File and line | Effect |
|---|---|
| `components/files/configurationmanager.cpp:25` | Windows application name `Brutal Morrowind` |
| `components/files/configurationmanager.cpp:27` | Linux and macOS application name `brutalmorrowind` |
| `components/files/windowspath.cpp:96` | Windows user path `Documents\My Games\<name>` |
| `CMakeLists.txt:248`, `:250`, `:256` | system data, license and config directories `…/brutalmorrowind` |
| `components/misc/darkmessiahdata.hpp:29` | Dark Messiah import in `<user data>/dm-assets/<recipe>` |

The name decides where the game keeps settings (`openmw.cfg`, `settings.cfg`, `input_v3.xml`), Lua storage
(key bindings, Brutal settings), saves, screenshots, `navmesh.db` and the Dark Messiah import. Today
Ghostfence and Brutal Morrowind share these directories, so a player keeps saves and the import when moving
from one to the other.

If Ghostfence changes the name later, the change MUST come with this migration:

1. On start, if the Ghostfence config directory does not exist and the Brutal Morrowind one does, copy
   (never move) the old directories:
   * Linux: `~/.config/brutalmorrowind` to `~/.config/ghostfence`, `~/.local/share/brutalmorrowind` to
     `~/.local/share/ghostfence`.
   * Windows: `Documents\My Games\Brutal Morrowind` to `Documents\My Games\Ghostfence`.
2. Rewrite absolute paths in the copied `openmw.cfg` and `launcher.cfg` that point into the old data
   directory (`data=`, `user-data=`).
3. Keep `dm-assets/<recipe>` in the copy, so that the launcher does not ask for a new Dark Messiah import.
   Without the copy the player has to import again (about a minute).
4. Write a marker file in the new directory, so that the copy runs only once. Never delete the old
   directories: Brutal Morrowind still uses them.
5. Add a smoke test in `CI/brutal/smoke-linux-package.py` (it already creates `config/brutalmorrowind` at
   `:44`) that runs the migration on a temporary home and checks the copied files.

## 7. Launcher texts about the import: keep

`apps/launcher/darkmessiahpage.cpp:105`, `:353` and `apps/launcher/maindialog.cpp:641` name Brutal Morrowind
when they explain the Dark Messiah import and its version. Ghostfence uses this import unchanged, so the
texts stay correct. Revisit together with category 6.

## 8. l10n contexts, settings keys, storage sections: keep

* l10n contexts: `files/data-brutal/l10n/BrutalMorrowind`, `BrutalEmission`, `BrutalAlifeUI`, and since the
  22:45-22:50 merges `BrutalAlife`, `BrutalHands`, `BrutalMovers`.
* Engine settings: 43 `[Game] brutal *` keys in `components/settings/categories/game.hpp:27`-`:95` and in
  `files/settings-default.cfg`. A renamed key resets the player's value to the default.
* Lua storage sections: `BrutalMorrowindBindingDefaults`
  (`files/data-brutal/scripts/brutal_morrowind/input_bindings.lua:18`, also used by
  `alife_ui/bindings.lua:13`), `SettingsBrutalEmission` (`emission/player.lua:15`). A renamed section loses
  stored bindings and settings.
* Settings page key `BrutalMorrowind` (`files/data-brutal/scripts/brutal_morrowind/settings_menu.lua:27`).

## 9. Directory `files/data-brutal`: keep

Referenced from `files/CMakeLists.txt:4` and `files/data-mw/CMakeLists.txt:54`; it holds 39 Lua scripts.
Upstream edits it in almost every release; a renamed directory turns each upstream edit into a
rename conflict.

## 10. Lua module paths `scripts/brutal_morrowind`: keep

33 files contain 116 references to `brutal_morrowind` (`require` paths and the 25 lines of
`files/data-brutal/brutal-morrowind.omwscripts`). Saves store the path of every attached Lua script
(`components/esm/luascripts.hpp:31`, `mScriptPath`), so a renamed path drops the saved state of that script
in existing saves.

Fork-only modules (`alife/`, `emission/`, `alife_ui/`) could move to `scripts/ghostfence/` without upstream
conflicts. Recommendation: decide before the first Ghostfence release, because after it player saves contain
these paths.

## 11. Lua interfaces and input triggers: keep

12 interfaces named `Brutal*` (for example `BrutalMorrowind` at `files/data-brutal/scripts/brutal_morrowind/player.lua:338`,
`BrutalObjectGrab` at `object_grab.lua:364`, `BrutalEmission` at `emission/global.lua:20` and
`emission/player.lua:211`). Input triggers `BrutalKick`, `BrutalGrab`, `BrutalSprint`
(`input_bindings.lua:6`) and `BrutalAlifeLedger` (`alife_ui/bindings.lua:6`) are stored with the player's
key bindings. Renaming breaks other scripts and resets bindings.

## Order of work

1. One commit for categories 1, 2 and 3, together with the start script change for the new artifact name.
2. Before the first Ghostfence release: decide on the fork-only Lua paths (category 10) and the version
   suffix (category 4).
3. Only if Ghostfence stops merging upstream: categories 5 to 9 and 11, with the migration of category 6.

## Implemented on feat/ghostfence-brand

Commit `5a633b54cd` "Brand the fork as Ghostfence" (2026-11-30), not merged yet. Line numbers refer to that
commit.

| File and line | Change |
|---|---|
| `CMakeLists.txt:97`-`:98` | New `GHOSTFENCE_VERSION "0.1.0"`; `BRUTAL_VERSION_*` unchanged |
| `components/CMakeLists.txt:32` | Passes `GHOSTFENCE_VERSION` to the generated `version.cpp` |
| `components/version/version.hpp:11` | New `Version::getGhostfenceVersion()` |
| `components/version/version.cpp.in:33`-`:42` | `getGhostfenceVersion()`; the version text starts with `Ghostfence 0.1.0`, then `OpenMW version …`. The main menu, `--version` and the log show this text |
| `apps/openmw/engine.cpp:607` | Game window title `Ghostfence` |
| `apps/launcher/ui/mainwindow.ui:20` | Launcher window title `Ghostfence Launcher` |
| `CI/brutal/package-linux.sh:9`-`:11` | Package `Ghostfence-<GHOSTFENCE_VERSION>-Linux-64Bit`; fails when the version is missing |
| `.github/workflows/linux.yml:55`, `:66` | Finds `Ghostfence-*-Linux-64Bit`; artifact `ghostfence-linux-<sha>` |
| `.github/workflows/release.yml:33`, `:38`, `:47` | Reads `ghostfence-linux-<sha>` and `ghostfence-windows-2022-<sha>`; release title `Ghostfence <tag>` |
| `.github/workflows/windows.yml:203`, `:209` | Artifacts `ghostfence-windows-<msvc>-<sha>` and `…-logs-and-stuff-<sha>` |

Check on 2026-11-30 in the `bm-build:24.04` container: `cmake --build -j4 --target openmw openmw-tests`
exit code 0; `openmw-tests` 506 of 506 pass; `brutalmorrowind --version` prints `Ghostfence 0.1.0`,
`OpenMW version 0.51.0`. The launcher was not built in that container (`BUILD_LAUNCHER=OFF`), so the
launcher title change is not compiled yet. Not changed yet from category 1: the desktop entry, the
metainfo file, the Windows installer names in CPack and `README.packagecontents.txt`.
