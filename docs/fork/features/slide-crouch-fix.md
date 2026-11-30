# Fix: the player stays crouched after a slide

| | |
|---|---|
| Branch | `fix/slide-crouch-exit` |
| State | In progress (2026-11-30); no commit yet |

## Symptom

The player starts a slide with Sneak while sprinting. When the slide ends, the character stays in the
crouched (sneak) stance instead of standing up and running on.

## Where the slide lives

| Part | File and line (`main`, `f20e2c661d`) |
|---|---|
| Slide start on Sneak while sprinting | `files/data-brutal/scripts/brutal_morrowind/slide.lua:40` (`start`), `:59` (`processInput`) |
| Slide contact and trip of NPCs | `files/data-brutal/scripts/brutal_morrowind/slide.lua:81` (`update`) |
| Slide motion, low hull, exit phase | `apps/openmw/mwmechanics/character.cpp:5309` (`CharacterController::updateBrutalSlide`) |
| Slide reset | `apps/openmw/mwmechanics/character.cpp:5294` (`CharacterController::cancelBrutalSlide`) |
| Slide state fields | `apps/openmw/mwmechanics/character.hpp:281`-`:285` |
| Lua bindings | `types.Actor.requestKineticSlide`, `getKineticSlide` (`apps/openmw/mwlua/types/actor.cpp:862`, `:910`) |

The comment at `slide.lua:1`-`:2` states that the native controller owns the animation, the momentum, the
shortened collision hull and the return to standing.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart LR
    SPRINT["Sprint"] --> SNEAK["Sneak pressed"]
    SNEAK --> REQ["slide.lua start()<br/>requestKineticSlide"]
    REQ --> SLIDE["updateBrutalSlide<br/>slide phases, low hull"]
    SLIDE --> EXIT["Exit phase<br/>return to standing"]
    EXIT --> STATE["Stance after the slide<br/>expected: standing; observed: crouched"]
```

## Cause and fix

Not yet determined. This page gets the cause, the fix and the test when the branch has a commit.
