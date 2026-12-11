// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Nodes the character graphs share. Only nodes whose float order is the same in
// every program that uses them live here; where the game's compiler reassociated
// a node differently from graph to graph, the graph spells it.

implementing d4_shaders;

/// The material fresnel: (1 - n·v), less |n·v| - n·v when two-sided, to a power
/// and a slope.
public float d4ActorFresnel(float nDotV, float twoSided, float power, float slope)
{
    return saturate(exp2(log2((1.0 - nDotV) - (abs(nDotV) - nDotV) * (twoSided < 0.5 ? 0.0 : 1.0)) * power) * slope);
}

/// The object position's place along one axis of the appearance's bounds.
public float d4BoundsAt(float4 objectPos, int axis)
{
    return (objectPos[axis] - d4BoundsMin()[axis]) / (d4BoundsMax()[axis] - d4BoundsMin()[axis]);
}

/// The angle around the bounds' vertical axis, 0..1.
public float d4BoundsAngle(float4 objectPos)
{
    float x = d4BoundsAt(objectPos, 0) * 2.0 - 1.0;
    float y = d4BoundsAt(objectPos, 1) * 2.0 - 1.0;
    return atan2(y, x) * 0.159154937 + 0.5;
}

/// The height in the bounds, its span kept above a millimetre.
public float d4BoundsHeight(float4 objectPos)
{
    return (objectPos.z - d4BoundsMin().z) / max(d4BoundsMax().z - d4BoundsMin().z, 0.00100000005);
}

/// Blood: the blood map laid around the bounds (angle, height), fading toward the
/// bounds' sides, scaled by the actor's bloodiness and the material's bias, times
/// the blood colour's alpha.
public float d4ActorBlood(Texture2D<float4> bloodMap, float4 objectPos, float bias, float colorAlpha)
{
    float bu = d4BoundsAt(objectPos, 0), bv = d4BoundsAt(objectPos, 1);
    float edge = saturate((sin(bu * 3.1400001) * sin(bv * 3.1400001) - 0.899999976) * 9.99999809);
    float angle = d4BoundsAngle(objectPos);
    float height = 1.0 - d4BoundsAt(objectPos, 2);
    // The gradient follows the angle folded at 0.25 and 0.75, so the seam at 0/1 has none.
    float folded = frac(angle);
    folded = (folded < 0.75 ? 0.0 : 1.0) * (folded * -2.0 + 1.5) + folded;
    folded = (folded > 0.25 ? 0.0 : 1.0) * (folded * -2.0 + 0.5) + folded;
    float2 grad = float2(folded, height);
    float blood = bloodMap.SampleGrad(d4Sampler0, float2(angle * 2.0, height * 2.0), d4DdxCoarse(grad), d4DdyCoarse(grad)).x;
    return colorAlpha * saturate((1.0 - edge * edge * (3.0 - edge * 2.0)) * (d4Bloodiness() + bias) * blood);
}

/// The rim glow on the bounds' upper part, by the glow strength in CBActor 61.w.
public float d4ActorRimGlow(float3 viewNormal, float height)
{
    float facing = exp2(log2(saturate(dot(viewNormal, float3(0.0, 0.89442718, -0.44721359)))) * 0.600000024);
    float rim = exp2(log2(max(facing * 0.400000006 * height * exp2(log2(1.0 - abs(viewNormal.z))), 1.1920929e-07)) * 1.5);
    return max(d4ActorSurfaceState().w + 0.150000006, 0.0) * (rim * 5.0 + height * height * 0.100000001);
}

/// A dead actor's darkening, 0..1 over the duration, unless @p held is set (row 59's y
/// where the program reads blood, its x where it does not).
public float d4DeathDarken(float duration, float held)
{
    float dying = saturate(d4AppearanceAge() / duration);
    return saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(held * 10000.0)));
}

/// The hit flash's proximity mask: 1 within the distance of the hit, off when unused.
public float d4HitProximity(float3 viewPosition, float use, float distance)
{
    float3 d = viewPosition - d4HitPosition();
    return use > 0.5 ? saturate(distance - sqrt(d.x * d.x + d.y * d.y + d.z * d.z)) : 1.0;
}

/// A hit flash fresnel by mode: 1 the fresnel, above 1 its inverse, else flat.
public float d4HitFlashByMode(float mode, float fresnel)
{
    return mode > 1.0 ? 1.0 - fresnel : (mode == 1.0 ? fresnel : 1.0);
}

/// The override colour CBActor 61.z holds as RGBA8.
public float4 d4ActorOverrideColor()
{
    uint c = asuint(d4ActorSurfaceState().z);
    return float4(float(c & 255u) * 0.00392156886, float((c >> 8) & 255u) * 0.00392156886,
                  float((c >> 16) & 255u) * 0.00392156886, float(c >> 24) * 0.00392156886);
}

/// The dye mask's channel at uv: 1..8 by the top three bits, 0 where the mask is empty.
public uint d4DyeChannel(float mask)
{
    return !(mask <= 0.0) ? (uint(mask * 255.0) >> 5) + 1u : 0u;
}

/// Cloth's fuzzy sheen: darker face on, lifted toward the silhouette, the more the
/// brighter the albedo.
public float3 d4ClothFuzz(float3 albedo, float3 viewDir, float3 normal, float effect, float power)
{
    float fuzz = exp2(log2(1.0 - abs(dot(viewDir, normal))) * power);
    float peak = albedo.y < albedo.z ? albedo.z : albedo.y;
    peak = exp2(log2(albedo.x < peak ? peak : albedo.x) * 1.5);
    float3 dark = (fuzz * (effect - 1.0) + 1.0) * albedo;
    return lerp(dark, (effect * 0.100000001) * fuzz + albedo, peak);
}

/// The engine's exposure, a 1x1 texture.
public float d4Exposure(Texture2D<float4> exposure, SamplerState s) { return exposure.Sample(s, float2(0.0, 0.0)).x; }

// The dissolve map's sampler (its register per slot, from the translator). The
// exposure's sampler is env_prop_basic's `exposureSampler`.
#ifndef D4_S_dissolveSampler
#define D4_S_dissolveSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_dissolveSampler, 2)]]
#endif
SamplerState dissolveSampler : register(D4_S_dissolveSampler);
// A second dissolve map's (the monsters' noise).
#ifndef D4_S_dissolveNoiseSampler
#define D4_S_dissolveNoiseSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_dissolveNoiseSampler, 2)]]
#endif
SamplerState dissolveNoiseSampler : register(D4_S_dissolveNoiseSampler);

/// A material texture read as d4Sample does, through sampler @p s.
public float4 d4SampleWith(Texture2D<float4> t, SamplerState s, float2 uv)
{
    float2 g = d4GradientScale();
    return t.SampleGrad(s, uv, d4DdxCoarse(uv) * g.x, d4DdyCoarse(uv) * g.y);
}
