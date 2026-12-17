// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_hatred_dissolve_world_sine`: EnvHatredDissolveWorld unexposed,
// its run swinging between the variation's bounds on a sine at the instance's own speed.

#include "prelude.slangh"
__include "graphs/env/hatred/world";

/// A sine at a speed between SineWithVarianceSpeedMin and Max, its first half
/// scaled by SineWithVarianceModifier, across the variation's bounds; or the
/// appearance's age.
public struct HatredRunSine : IHatredRun
{
    static float run(float4 set)
    {
        float a = lerp(mat(SineWithVarianceSpeedMin), mat(SineWithVarianceSpeedMax), set.x) *
                  (scene::time() + mat(EnvWorldSpaceVariationMultiplier) * set.x);
        float wave = sin(a);
        wave = lerp(wave, wave * mat(SineWithVarianceModifier), sin(a * 0.5) < 0.0 ? 0.0 : 1.0);
        return mat(DissolveAnimationMethod) == DissolveDriver.Value
                   ? lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), wave * 0.5 + 0.5)
                   : saturate(appearance::age() * mat(Speed));
    }

    static float emission(float glow) { return glow; }
}

public struct EnvHatredDissolveWorldSine<L : IHatredVariant, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::hatredWorld<L, W, HatredRunSine>(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
