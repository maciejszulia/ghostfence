# Grab, throw and break corpses

| | |
|---|---|
| Upstream issue | [incident201/brutal-morrowind#18](https://github.com/incident201/brutal-morrowind/issues/18) |
| Branch | `feat/throwable-corpses` |
| Commits | `20e600241d` "Throw intact corpses and gib them on hard surface impacts"; `7b1a799c46` "Keep corpse throws at the documented speed and gib only on static surfaces" (review fixes) |
| State | Merged into `main` (`d25132ffdd`); 6 unit tests; not playtested |

## What the player does

1. Aim at an intact NPC corpse that lies in ragdoll physics.
2. Press **Grab** (default G) to pick it up. The corpse keeps its pose and is held with both hands.
3. Press **Use** (attack, default left mouse button) to throw it, or press **Grab** again to drop it.
4. A corpse that hits a wall, floor, door or terrain hard enough loses all four limbs, sprays blood at the
   contact and leaves blood splatters on the surface and a pool below. Loose props and dropped equipment do
   not count as surfaces.
5. A corpse that first hits a living NPC deals the ordinary thrown-object damage instead (6 to 30 health,
   1.75 times on a head hit) and does not break apart afterwards.

| Action | Binding | Default | Where to change |
|---|---|---|---|
| Grab and drop | `BrutalGrab` (Lua trigger) | G | Options > Scripts > Brutal Morrowind > Grab |
| Throw | `Use` | Left mouse button | Options > Controls > Use |

No new binding is added: corpses use the existing grab and throw controller of `object_grab.lua`.

```mermaid
%%{init: {"flowchart": {"curve": "step"}}}%%
flowchart TB
    AIM["Aim at an intact NPC corpse in ragdoll"] --> GRAB["Grab (G)<br/>findDetachedGrabFragment returns<br/>Ragdoll::WholeBodyFragment"]
    GRAB --> HOLD["Hold<br/>all ragdoll bodies kinematic, pose kept"]
    HOLD --> DROP["Grab (G) again: drop"]
    HOLD --> THROW["Use (attack): throw<br/>v = 300 + 6 * Strength"]
    THROW --> TEST["Contact test each physics substep<br/>world, doors, terrain"]
    TEST --> GIB["Impact speed >= 600:<br/>sever 4 limbs, blood burst,<br/>wall splatters and pool"]
    TEST --> BOUNCE["Impact speed < 600:<br/>corpse stays intact"]
```

## Numbers

Launch speed along the aim in game units per second, from the thrower's modified Strength:

$$v = 300 + 6 \cdot \operatorname{clamp}(\mathrm{Strength}, 0, 100)$$

The corpse also gets the fixed upward lift of an item throw, 55 units/s. Hand and player motion are not
added, so the launch velocity is $v \cdot \hat a + (0, 0, 55)$ for the aim direction $\hat a$.

Impact speed: the approach velocity of the touching body in the previous physics step, projected on the
surface normal $\hat n$:

$$v_n = \max\left(0,\ -\vec v_{\text{prev}} \cdot \hat n\right)$$

The corpse breaks apart once, at the first contact with $v_n \ge 600$ units/s. A head-on hit needs
$300 + 6 \cdot 50 = 600$, so Strength 50 or more. A body dropped from carrying height (150 units) lands at
$\sqrt{2 \cdot 627 \cdot 150} \approx 434$ units/s and stays intact.

![Throw speed by Strength](../img/corpse-throw-speed.png)

The constants are design values, not measured in play: `apps/openmw/mwphysics/corpsethrow.hpp:13`-`:18`
(`sMinSpeed`, `sSpeedPerStrength`, `sMaxStrength`, `sGibSpeed`), `throwSpeed` at `:21`, `sLift` and
`launchVelocity` at `:30`-`:31`, `impactSpeed` at `:39`, `gibs` at `:47`.

## Settings

| Setting | Where | Default | Needs |
|---|---|---|---|
| Grab and throw bodies (`corpseThrowEnabled`) | Options > Scripts > Brutal Morrowind | on | Ragdoll and Grab and throw items |
| `[Game] brutal corpse throw` | `settings.cfg` | `true` | mirrored from the option above |

Breaking apart also needs Dismemberment. Blood follows the Blood effects and World blood options.

## How it connects to existing systems

| System | Existing code that the feature reuses |
|---|---|
| Ragdoll | `apps/openmw/mwphysics/ragdoll.hpp`: `Ragdoll::isIntact`, new fragment id `WholeBodyFragment` |
| Grab target | `PhysicsSystem::findDetachedGrabFragment`, `canHoldObject` (`apps/openmw/mwphysics/physicssystem.hpp:274`-`:275` on `main`) |
| Limb severing | `World::startNpcLimbSevering` (`apps/openmw/mwworld/worldimp.hpp:421` on `main`), stored in the save |
| Blood | `BrutalBlood::hit` (`apps/openmw/mwrender/brutalblood.hpp:159` on `main`) |
| Grab and throw controller | `files/data-brutal/scripts/brutal_morrowind/object_grab.lua` |

Scripts can start the same sequence without input:
`I.BrutalObjectGrab.grab(corpse)`, then `I.BrutalObjectGrab.throwStart()` and
`I.BrutalObjectGrab.throwRelease()`.

## Tests

`openmw-tests --gtest_filter='CorpseThrow.*'`, file `apps/openmw_tests/mwphysics/testcorpsethrow.cpp`, 6 tests:

* `SpeedGrowsWithStrengthWithinBounds`
* `SpeedClampsFortifiedDrainedAndInvalidStrength`
* `LaunchVelocityIsTheStrengthSpeedAlongTheAimPlusFixedLift`
* `ImpactSpeedUsesOnlyTheComponentIntoTheSurface`
* `GibsOnlyAtOrAboveThreshold`
* `FallFromCarryHeightDoesNotGib`

The full suite passed 501 of 501 on the first commit (before the review fixes, which added the launch
velocity test).

## Known limits

* The corpse is held as one rigid pose, without a carry animation or limb sway.
* Breaking apart cuts the four limbs only. Head and waist cuts exclude limb cuts in the saved corpse state.
* Creatures, already cut corpses and living ragdolls cannot be grabbed whole.
* A corpse thrown at 900 units/s can pass through thin collision meshes without a detected contact.
* Doors count as surfaces, so a hard throw into a door breaks the corpse.
* Saving while holding a corpse drops it at its last pose; cell changes while carrying are not tested.
* Not playtested in the game.
