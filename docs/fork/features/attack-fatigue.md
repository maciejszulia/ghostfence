# Melee swing fatigue by attack type

| | |
|---|---|
| Upstream issue | [incident201/brutal-morrowind#17](https://github.com/incident201/brutal-morrowind/issues/17) |
| Branch | `feat/attack-fatigue-scaling` |
| Commit | `18ad852e5a` "Scale player melee swing fatigue by attack type" (2026-11-30, 18:24 +0100) |
| State | Merged into `main` (`060aa21198`); 500 of 500 unit tests passed on the branch; not playtested |

## What changed

Issue #17 asks for swing fatigue that depends on the weapon's weight, the attack type and the charge.
Upstream already added the weight and charge parts on 2026-11-30 in commit `7dc1198621` "Spend modest
fatigue on player melee swings". Before that commit, `combat.cpp` stated that Dark Messiah's player swings
cost no stamina. This fork adds the missing part: the attack type.

| Attack type | Multiplier $t$ |
|---|---|
| Chop | 1.15 |
| Slash | 1.00 |
| Thrust | 0.85 |
| Hit key without a type | 1.00 (priced as a slash) |

## Formula

Each executed player melee stroke, including a miss, costs this fraction of the player's base maximum
fatigue $F_{\max}$:

$$\text{cost} = \min\left(0.045,\ \operatorname{clamp}(0.012 + 0.0006\,W,\ 0.015,\ 0.04)\cdot m \cdot t\right)\cdot F_{\max}$$

* $W$: weight of the striking weapon (0 for an empty hand).
* $m$: quick strokes 1 to 4 in a series cost $m = 1$; later quick strokes cost
  $m = \min(1.6,\ 1 + 0.08\,(n - 4))$; a charged stroke costs $m = 1 + 0.75\,s$ with charge
  $s \in [0, 1]$.
* $t$: attack type multiplier from the table above.

The cap 0.045 keeps every ordinary stroke below the cheapest guard contact (5 %). NPCs keep the vanilla
formula.

Code: `apps/openmw/mwmechanics/brutalstamina.hpp:14` (`AttackTypeCost`) and `:65`-`:87`
(`ordinarySwingFraction`). `Npc::hit` in `apps/openmw/mwclass/npc.cpp` passes the attack
type through `applyFatigueLoss` in `apps/openmw/mwmechanics/combat.cpp`.

![Fatigue cost by weapon weight and attack type](../img/fatigue-cost-by-weight.png)

The chart is computed from the formula above. The weapon weights come from `Morrowind.esm`. The cap
removes the effect of the attack type early: a full charge reaches 4.5 % from weight 17.3 (chop), 22.9
(slash) and 30.4 (thrust). Of the 376 melee weapon records in `Morrowind.esm`, 145 weigh at least 17.3,
106 at least 22.9 and 47 at least 30.4. For a full charge with these weapons, the attack type changes the
cost less or not at all; quick strokes still differ by attack type.

| Example | $W$ | $m$, $t$ | Cost |
|---|---|---|---|
| Iron Dagger, quick slash (stroke 1-4) | 3 | 1, 1 | 1.50 % |
| Iron Dagger, quick thrust | 3 | 1, 0.85 | 1.275 % |
| Iron Longsword, full-charge slash | 20 | 1.75, 1 | 4.20 % |
| Iron Longsword, full-charge thrust | 20 | 1.75, 0.85 | 3.57 % |
| Iron Longsword, full-charge chop | 20 | 1.75, 1.15 | 4.50 % (capped from 4.83 %) |
| Heavy hammer, full charge, any type | 60 | 1.75, any | 4.50 % (capped) |

## Tests

`openmw-tests --gtest_filter='MWMechanicsBrutalStaminaTest.*'`, file
`apps/openmw_tests/mwmechanics/testbrutalstamina.cpp`:

* `chopCostsMoreThanSlashAndThrustCostsLess`
* `untypedHitKeyCostsLikeASlash`
* `heavierWeaponAndFullChargeCostMore`
* `everyAttackTypeStaysBelowTheCheapestGuardContact`

Full suite on 2026-11-30: 500 of 500 tests pass.

## Known limits

* Player bows, crossbows and thrown weapons still cost no fatigue under Brutal stamina.
* Quick strokes take the type from the hit key of the clip that played. A mod whose quick clips always use
  one key name gives every quick stroke that type's price.
* Ground finishers pay with full charge and the thrust (blades, spears) or chop (other weapons) price.
* Not playtested in the game.
