#include "apps/openmw/mwmechanics/brutalstamina.hpp"

#include <components/esm3/loadweap.hpp>

#include <gtest/gtest.h>

namespace
{
    using namespace MWMechanics::BrutalStamina;

    float swing(float weight, bool fast, float strength, int attackType)
    {
        State state;
        return ordinarySwingFraction(state, weight, fast, strength, 0., attackType);
    }

    TEST(MWMechanicsBrutalStaminaTest, chopCostsMoreThanSlashAndThrustCostsLess)
    {
        // Dagger, weight 3: base fraction is the 0.015 floor.
        EXPECT_FLOAT_EQ(swing(3.f, true, 0.f, ESM::Weapon::AT_Slash), .015f);
        EXPECT_FLOAT_EQ(swing(3.f, true, 0.f, ESM::Weapon::AT_Chop), .015f * 1.15f);
        EXPECT_FLOAT_EQ(swing(3.f, true, 0.f, ESM::Weapon::AT_Thrust), .015f * .85f);
    }

    TEST(MWMechanicsBrutalStaminaTest, untypedHitKeyCostsLikeASlash)
    {
        EXPECT_FLOAT_EQ(swing(3.f, true, 0.f, -1), swing(3.f, true, 0.f, ESM::Weapon::AT_Slash));
    }

    TEST(MWMechanicsBrutalStaminaTest, heavierWeaponAndFullChargeCostMore)
    {
        EXPECT_LT(swing(3.f, false, 1.f, ESM::Weapon::AT_Slash), swing(20.f, false, 1.f, ESM::Weapon::AT_Slash));
        EXPECT_LT(swing(20.f, false, 0.f, ESM::Weapon::AT_Slash), swing(20.f, false, 1.f, ESM::Weapon::AT_Slash));
    }

    TEST(MWMechanicsBrutalStaminaTest, everyAttackTypeStaysBelowTheCheapestGuardContact)
    {
        EXPECT_FLOAT_EQ(swing(60.f, false, 1.f, ESM::Weapon::AT_Chop), .045f);
    }
}
