// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How much of a surface the game lays over the opaque G-buffer covers it (the soft
// surfaces of layer 22, the water of layer 18): roots/blend/gbuffer_blend_ps.slang writes
// it into every target's w, which the pass's states add into RT0.w and lerp RT1..RT3 by.

#include "prelude.slangh"

public interface IBlendAlpha
{
    static float alpha(Surface s, Interpolants i);
}

/// The environment's soft edge: 0 where the surface meets the G-buffer's depth behind it,
/// 1 from Env Soft Alpha Distance on, raised to Env Soft Alpha Power.
public struct BlendSoftEdge : IBlendAlpha
{
    public static float alpha(Surface s, Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        return powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistance)), mat(EnvSoftAlphaPower));
    }
};
