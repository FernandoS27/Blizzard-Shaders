// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_alphatest_hellcloth`: the props' world-dyed
// surface under a colour gradient that two distorted noises and a dissolve map
// pick from, cut away by them over the draw's height and glowing by day and
// night.

#include "prelude.slangh"

/// The hellcloth's maps: its object position, the noises' and the dissolve's, the
/// gradient mask's and the distortion's, and the props' own.
struct HellclothUvs
{
    env::Uvs maps;
    float3 objectPos;
    float2 noise1, noise2, dissolve, gradientMask, distortion;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord9(), noise1, maps.albedo);
        split(i.texcoord10(), noise2, maps.aoSecond);
        maps.aoThird = i.texcoord11().xy;
        distortion = i.texcoord13().zw;
        maps.dyeMask = i.texcoord14().zw;
        gradientMask = i.texcoord15().xy;
        dissolve = i.texcoord16().xy;
    }
}

public struct EnvPropHellcloth : IGraph
{
    /// The height gradient is read at the middle of its u, and never past this v.
    static const float kHeightGradientMaxV = 0.99;
    /// What the gradient's share of the cut is scaled by.
    static const float kCutGradientScale = 1.5;

    public static Surface evaluate(Interpolants i)
    {
        HellclothUvs uv = HellclothUvs(i);
        float2 d = toSigned(sampleMapWith(env::distortionMap, uvNoiseSampler, uv.distortion).xy);
        float vfx = actor::vfxValues().y;
        float2 shift = float2(((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength)) * vfx,
                              ((mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength)) * vfx);
        float noise2 = sampleMapWith(env::noiseMap2, uvNoiseSampler, mat(UVDistortionNoise2Strength) * shift + uv.noise2).x;
        float noise1 = sampleMapWith(env::noiseMap1, uvNoiseSampler, mat(UVDistortionNoise1Strength) * shift + uv.noise1).x;
        float map = sampleMapWith(env::clothDissolveMap, uvNoiseSampler, mat(UVDistortionDissolveStrength) * shift + uv.dissolve).x;
        float noise = saturate(max(noise1 * mat(Noise1AlphaMultiply), noise2 * mat(Noise2AlphaMultiply)));
        float dissolve = saturate(powExp2(map, mat(AlphaDissolvePowerMax)));
        float height = boundsUvw(uv.objectPos).z;
        float g = sampleMap(env::heightGradientMap, float2(0.5, min(1.0 - height, kHeightGradientMaxV))).x;
        float2 at = float2(lerp(noise, dissolve, mat(ColorDissolveInfluence)) * (1.0 - g),
                           lerp(1.0 - mat(ColorGradientV) * actor::vfxValues().z, sampleMap(env::gradientMaskMap, uv.gradientMask).x,
                                mat(ColorMaskAmountOnGradientV)));
        float4 gradient = sampleMapWith(env::colorGradientMap, gradientSampler, at);

        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv.maps, i, threshold);
        float fade = saturate(saturate(height - mat(DitheredAlphaNoiseRangeScale)) *
                              (1.0 / (1.0 - mat(DitheredAlphaNoiseRangeScale))));
        float cut = (((g * kCutGradientScale) * dissolve) * noise) * mat(AlphaDissolveHarshness);
        float shown = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);

        s.albedo = lerp(gradient.rgb, s.albedo, g);
        s.emission = (mat(EmissiveMultiplier) * gradient.x) * dayNightEmissive();
        s.alpha = shown * (cut * (1.0 - fade) + fade);
        return s;
    }
};
