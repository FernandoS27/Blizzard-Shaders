// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_alphatest_hellcloth`: the props' world-dyed
// surface under a colour gradient that two distorted noises and a dissolve map
// pick from, cut away by them over the draw's height and glowing by day and
// night.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropHellcloth : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 d = sampleMapWith(tex105, uvNoiseSampler, i.texcoord13().zw).xy * 2.0 - 1.0;
        float vfx = actor::vfxValues().y;
        float2 shift = float2(((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength)) * vfx,
                              ((mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength)) * vfx);
        float noise2 = sampleMapWith(tex98, uvNoiseSampler, mat(UVDistortionNoise2Strength) * shift + i.texcoord10().xy).x;
        float noise1 = sampleMapWith(tex97, uvNoiseSampler, mat(UVDistortionNoise1Strength) * shift + i.texcoord9().xy).x;
        float map = sampleMapWith(tex94, uvNoiseSampler, mat(UVDistortionDissolveStrength) * shift + i.texcoord16().xy).x;
        float noise = saturate(max(noise1 * mat(Noise1AlphaMultiply), noise2 * mat(Noise2AlphaMultiply)));
        float dissolve = saturate(powExp2(map, mat(AlphaDissolvePowerMax)));
        float height = (i.texcoord7().z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z);
        float g = sampleMap(tex103, float2(0.5, min(1.0 - height, 0.99000001))).x;
        float2 at = float2(lerp(noise, dissolve, mat(ColorDissolveInfluence)) * (1.0 - g),
                           lerp(1.0 - mat(ColorGradientV) * actor::vfxValues().z, sampleMap(tex93, i.texcoord15().xy).x,
                                mat(ColorMaskAmountOnGradientV)));
        float4 gradient = sampleMapWith(tex11, gradientSampler, at);

        float4 base = sampleMap(albedo, i.texcoord9().zw);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord14().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float2 uv = mat(StandardTextureUVType) == UvSet.First ? i.texcoord9().zw : float2(0.0, 0.0);
        float fade = saturate(saturate(height - mat(DitheredAlphaNoiseRangeScale)) *
                              (1.0 / (1.0 - mat(DitheredAlphaNoiseRangeScale))));
        float cut = (((g * 1.5) * dissolve) * noise) * mat(AlphaDissolveHarshness);
        float shown = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + base.a);

        Surface s;
        s.albedo = lerp(gradient.rgb, color, g);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord11().xy, i.texcoord10().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = (mat(EmissiveMultiplier) * gradient.x) *
                     lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = shown * (cut * (1.0 - fade) + fade);
        return s;
    }
};
