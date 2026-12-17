// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The pulsing glow the props, scenes and banners share: its wave, noise, colour and
// emission; and the scrolling noise the noise glows read.

#include "prelude.slangh"

namespace diablo4::env
{
/// How a pulse's seed (each instance's or actor's own) scales its speed.
static const float kPulseSeedRate = 1.5;
/// How far the scrolling noise's first read drifts per unit of its clock, and how
/// much the second read is tiled.
static const float2 kNoiseDrift = float2(0.9, 1.053);
static const float kNoiseSecondTiling = 1.1;

/// The wave a glow pulses on, Min..Max: @p seed sets its speed.
float pulseWave(float seed)
{
    float rate = scene::time() * (seed * kPulseSeedRate + 0.5) * mat(SpeedEmissivePulsing);
    return (mat(Max) - mat(Min)) * 0.5 * (cos(rate) + 1.0) + mat(Min);
}

/// The noise map read twice at @p uv, scrolling apart by Speed1, multiplied.
float scrollingNoise(float2 uv)
{
    float scroll = scene::time() * mat(Speed1);
    return sampleMap(noiseMap, uv - scroll * kNoiseDrift).x * 2.0 * sampleMap(noiseMap, scroll + uv * kNoiseSecondTiling).x;
}

/// The pulse's noise: scrollingNoise through the noise's UV transform, sharpened by Power.
float pulseNoise(float2 uv)
{
    float scroll = scene::time() * mat(Speed1);
    float2 uvFirst = uv - scroll * kNoiseDrift;
    float2 uvSecond = scroll + uv * kNoiseSecondTiling;
    float rawNoise = sampleMap(noiseMap, matTexTransform(D4_MATTEX_NOISE, uvFirst)).x * 2.0 *
                     sampleMap(noiseMap, matTexTransform(D4_MATTEX_NOISE, uvSecond)).x;
    return saturate(pow(rawNoise, mat(Power)));
}

/// The pulsing colour: the albedo towards `color` as the wave rises, then towards
/// the ramp's colour along @p glow as the glow does.
float3 pulseColor(float3 base, float wave, float glow)
{
    float3 color = lerp(base, mat(Color).xyz, mat(ColorLerp) * wave);
    float2 at = float2(glow, 0.0);
    float3 ramp = sampleMapWith(rampMap, gradientSampler, at).xyz;
    color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);
    color = saturate(color * mat(EnvAlbedoBrightness));
    return helltideDesaturate(color);
}

/// The glow, day or night, its faint values dithered, divided by the exposure.
float pulseEmission(float glow, float threshold)
{
    glow = dayNightEmissive() * glow;
    glow = ditheredGlow(glow, threshold);
    return inverseExposure() * glow;
}

/// The pulsing surface without the glow's colour and emission: its maps at @p uv,
/// the detail normal at @p detailUv.
Surface pulseSurface(Interpolants i, float2 uv, float2 detailUv, float threshold)
{
    Surface s;
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(sampleMap(metal, uv).x);
    s.ao = sampleMap(ao, uv).x;
    s.normal = detailNormal(unpackNormal(sampleMap(normal, uv).xy),
                              unpackNormal(sampleMap(detailNormalMap1, detailUv).xy));
    s.coverage = ditherVisible(i, threshold);
    return s;
}

/// The normal map with a detail normal (detailNormalMap1) laid over it.
float3 detailNormal(float3 normal, float3 detail)
{
    return normalize(float3(normal.xy * detail.z + normal.z * detail.xy, normal.z * detail.z));
}
} // namespace diablo4::env
