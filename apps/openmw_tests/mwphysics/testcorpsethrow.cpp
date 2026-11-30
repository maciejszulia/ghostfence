#include <gtest/gtest.h>

#include <limits>

#include <apps/openmw/mwphysics/corpsethrow.hpp>

namespace
{
    using namespace MWPhysics::CorpseThrow;

    TEST(CorpseThrow, SpeedGrowsWithStrengthWithinBounds)
    {
        EXPECT_FLOAT_EQ(throwSpeed(0.f), 300.f);
        EXPECT_FLOAT_EQ(throwSpeed(50.f), 600.f);
        EXPECT_FLOAT_EQ(throwSpeed(100.f), 900.f);
        EXPECT_LT(throwSpeed(40.f), throwSpeed(41.f));
    }

    TEST(CorpseThrow, SpeedClampsFortifiedDrainedAndInvalidStrength)
    {
        EXPECT_FLOAT_EQ(throwSpeed(250.f), 900.f);
        EXPECT_FLOAT_EQ(throwSpeed(-20.f), 300.f);
        EXPECT_FLOAT_EQ(throwSpeed(std::numeric_limits<float>::quiet_NaN()), 300.f);
        EXPECT_FLOAT_EQ(throwSpeed(std::numeric_limits<float>::infinity()), 300.f);
    }

    TEST(CorpseThrow, ImpactSpeedUsesOnlyTheComponentIntoTheSurface)
    {
        const osg::Vec3f wall(-1.f, 0.f, 0.f); // wall facing the thrower on the -X side
        EXPECT_FLOAT_EQ(impactSpeed(osg::Vec3f(800.f, 0.f, 0.f), wall), 800.f);
        EXPECT_FLOAT_EQ(impactSpeed(osg::Vec3f(800.f, 0.f, 0.f), wall * 5.f), 800.f);
        EXPECT_NEAR(impactSpeed(osg::Vec3f(600.f, 800.f, 0.f), wall), 600.f, 1e-3f);
        EXPECT_FLOAT_EQ(impactSpeed(osg::Vec3f(-800.f, 0.f, 0.f), wall), 0.f);
        EXPECT_FLOAT_EQ(impactSpeed(osg::Vec3f(800.f, 0.f, 0.f), osg::Vec3f()), 0.f);
    }

    TEST(CorpseThrow, GibsOnlyAtOrAboveThreshold)
    {
        EXPECT_FALSE(gibs(599.f));
        EXPECT_TRUE(gibs(600.f));
        EXPECT_TRUE(gibs(throwSpeed(100.f)));
        EXPECT_FALSE(gibs(throwSpeed(49.f)));
    }

    TEST(CorpseThrow, FallFromCarryHeightDoesNotGib)
    {
        // Morrowind gravity is about 627 units/s^2; a 150 unit fall lands at about 434 units/s.
        const osg::Vec3f landing(0.f, 0.f, -std::sqrt(2.f * 627.f * 150.f));
        EXPECT_FALSE(gibs(impactSpeed(landing, osg::Vec3f(0.f, 0.f, 1.f))));
    }
}
