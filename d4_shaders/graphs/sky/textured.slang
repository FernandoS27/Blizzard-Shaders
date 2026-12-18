// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's textured cards (V5 round 4, fork K) under roots/sky/sky_ps.slang: the albedo at
// the card's UV, as each shader lights it.

#include "prelude.slangh"

/// `lighting_lookdev_SkyShader_test_01`: the albedo, opaque.
public struct SkyLookdev : ISkyGraph
{
    public static float4 evaluate(Interpolants i) { return float4(sampleMap(albedo, SkyLayout.uv(i)).xyz, 1.0); }
};

/// `sky_transparent`: the albedo by a share of the sun's strength, its alpha.
public struct SkyTransparent : ISkyGraph
{
    /// The share of the sun's strength the card takes.
    static const float kSunShare = 0.05;

    public static float4 evaluate(Interpolants i)
    {
        float4 t = sampleMap(albedo, SkyLayout.uv(i));
        return float4(t.xyz * (scene::sunStrength() * kSunShare), t.w);
    }
};

/// `sky_transparent_glow`: the albedo and twice it as glow, by the effects' emission scale.
public struct SkyTransparentGlow : ISkyGlowGraph
{
    public static float4 evaluate(Interpolants i, out float3 glow)
    {
        float4 t = sampleMap(albedo, SkyLayout.uv(i));
        glow = (t.xyz * 2.0) * scene::emissionScale();
        return float4(glow + t.xyz, t.w);
    }
};

/// `IGC_moon_sky_transparent_glow`: the albedo lifted toward blue, and it as glow by IGC
/// Emissive Multiplier.
public struct SkyMoon : ISkyGlowGraph
{
    /// What the albedo's green and blue are lifted by.
    static const float kGreenLift = 0.05;
    static const float kBlueLift = 0.15;
    /// The glow's scale over IGC Emissive Multiplier.
    static const float kGlowScale = 25.0;

    public static float4 evaluate(Interpolants i, out float3 glow)
    {
        float4 t = sampleMap(albedo, SkyLayout.uv(i));
        float3 base = float3(t.x, t.y + kGreenLift, t.z + kBlueLift);
        glow = ((mat(IGCEmissiveMultiplier) * kGlowScale) * base) * scene::emissionScale();
        return float4(glow + base, t.w);
    }
};
