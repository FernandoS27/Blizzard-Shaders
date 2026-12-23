// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How the unique, trail and mesh decals cut their alpha (V7): the dissolve without a harshness, and
// the swipe the uber decals share (graphs/vfx/decal.slang).

#include "prelude.slangh"

namespace diablo4::decalcut
{
/// What the dissolve leaves: its amount @p amount (0..1) as -1..1, plus the map's @p value raised
/// to Alpha Dissolve Power Max.
public float dissolved(float amount, float value)
{
    return saturate(toSigned(amount) + saturate(powExp2(value, mat(AlphaDissolvePowerMax))));
}

/// What the swipe leaves: its strength @p strength (0..1) as -1..1, plus the map's @p value, eased
/// between the falloff's ends.
public float swiped(float strength, float value)
{
    float edge = saturate(toSigned(strength) + value) - mat(AlphaSwipeFalloffMin);
    return saturate(smoothCurve(saturate(edge / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)))));
}
} // namespace diablo4::decalcut
