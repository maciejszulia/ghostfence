#ifndef OPENMW_MWPHYSICS_CORPSETHROW_H
#define OPENMW_MWPHYSICS_CORPSETHROW_H

#include <algorithm>
#include <cmath>

#include <osg/Vec3f>

namespace MWPhysics::CorpseThrow
{
    // Tuning values are design hypotheses, not playtested data.
    // A weak character (Strength 0) still moves a body; Strength 100 throws it about three times as fast.
    constexpr float sMinSpeed = 300.f;
    constexpr float sSpeedPerStrength = 6.f;
    constexpr float sMaxStrength = 100.f;
    // Head-on, Strength 50 reaches the threshold. A fall from carrying height stays far below it,
    // so landing on the floor after a throw arc does not gib the body.
    constexpr float sGibSpeed = 600.f;

    // Launch speed in units/s from the holder's modified Strength.
    inline float throwSpeed(float strength)
    {
        if (!std::isfinite(strength))
            strength = 0.f;
        return sMinSpeed + sSpeedPerStrength * std::clamp(strength, 0.f, sMaxStrength);
    }

    // Speed into the surface; the normal points from the surface towards the body.
    inline float impactSpeed(const osg::Vec3f& velocity, osg::Vec3f surfaceNormal)
    {
        if (surfaceNormal.normalize() < 1e-4f)
            return 0.f;
        const float speed = -(velocity * surfaceNormal);
        return std::isfinite(speed) ? std::max(0.f, speed) : 0.f;
    }

    inline bool gibs(float impactSpeed)
    {
        return impactSpeed >= sGibSpeed;
    }
}

#endif
