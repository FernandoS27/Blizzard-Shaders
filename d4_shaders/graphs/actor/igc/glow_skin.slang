// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' glowing skin drawn forward (V5 round 3, fork C), `IGC_glowSkin`: a rim from the
// vertex's facing, coloured from Color - Glow Color to Color, glowing by a noise. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// Where the glowing skin's vertex program leaves what its pixel program reads.
public struct ActorGlowSkinLayout
{
    /// The vertex's facing, 1 at the centre, 0 at the rim [inferred].
    [ForceInline] public static float facing(Interpolants i) { return i.texcoord7().x; }
    /// The noise's UV set.
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord8().xy; }
};

/// The rim's (and the alpha's) power, and its colour's scale.
static const float kGlowSkinRimPower = 6.0;
static const float kGlowSkinRimScale = 4.0;

/// `IGC_glowSkin`: the rim (1 - the facing, to the sixth) by 4, its colour from Color - Glow
/// Color toward Color by the rim to Edge Color Power, glowing by the noise (`97`) by Emissive
/// Multiplier; then the fog, whose view direction the program does not have (a zero position's
/// NaN, as the game's). Alpha: the rim.
public struct ActorGlowSkin : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float edge = 1.0 - ActorGlowSkinLayout.facing(i);
        float rim = powExp2(edge, kGlowSkinRimPower);
        float tint = clamp(powExp2(edge, mat(EdgeColorPower)), 0.0, 1.0);
        float scaled = rim * kGlowSkinRimScale;
        float glow = (sampleMap(actor::noiseMap, ActorGlowSkinLayout.uv(i)).x * scaled) * mat(EmissiveMultiplier);
        float3 color = ((mat(Color).xyz - mat(ColorGlowColor).xyz) * tint + mat(ColorGlowColor).xyz) * scaled;
        float3 lit = (scene::emissionScale() * glow) * color + color;
        return float4(forward::fogged(lit, i.fog().x, VfxForwardLayout.fogDensity(i), float3(0.0, 0.0, 0.0)), rim);
    }
};
