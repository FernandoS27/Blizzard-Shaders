// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' dithered alphas (`hero_opaque_ditherBlur` and `hero_opaque_dithered`): the
// hero's surface, its alpha test passing every other pixel or against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The mapped emissive colour, the emissive term first in the sum.
public struct HeroEmissiveDithered : IHeroEmissive
{
    public static float inverse() { return HeroEmissiveMapped.inverse(); }
    public static float3 color(float2 uv, float4 obj, D4Interpolants i) { return HeroEmissiveMapped.color(uv, obj, i); }
    public static float sum(float emissive, float glow, float flash) { return (emissive + glow) + flash; }
    public static float term(float mask, float emMap, float4 uvE) { return HeroEmissiveMapped.term(mask, emMap, uvE); }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return HeroEmissiveMapped.lay(base, emColor, emLerp); }
};

/// `_ditherBlur`: every other pixel, in a checker.
public struct HeroOpacityChecker : IHeroDissolve
{
    public static float alpha(float albedoAlpha, float angle, D4Interpolants i)
    {
        return MountOpacityChecker.alpha(albedoAlpha, i);
    }
};

/// `_dithered`: the albedo's alpha against the frame's blue noise, scaled and offset.
public struct HeroOpacityDithered : IHeroDissolve
{
    public static float alpha(float albedoAlpha, float angle, D4Interpolants i)
    {
        float noise = blueNoise.SampleLevel(d4Sampler1, i.position().xy * 0.015625, 0.0).x;
        float threshold = mat(NoiseOffset) + frac(d4FrameCount() * 1.61802995 + noise) * mat(NoiseScale);
        return albedoAlpha > threshold ? 1.0 : 0.0;
    }
};
