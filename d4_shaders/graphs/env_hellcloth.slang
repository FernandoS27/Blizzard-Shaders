// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_alphatest_hellcloth`: the props' world-dyed
// surface under a colour gradient that two distorted noises and a dissolve map
// pick from, cut away by them over the draw's height and glowing by day and
// night.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropHellcloth : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 d = d4SampleWith(tex105, uvNoiseSampler, i.texcoord13().zw).xy * 2.0 - 1.0;
        float vfx = d4ActorVfxValues().y;
        float2 shift = float2(((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength)) * vfx,
                              ((mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength)) * vfx);
        float noise2 = d4SampleWith(tex98, uvNoiseSampler, mat(UVDistortionNoise2Strength) * shift + i.texcoord10().xy).x;
        float noise1 = d4SampleWith(tex97, uvNoiseSampler, mat(UVDistortionNoise1Strength) * shift + i.texcoord9().xy).x;
        float map = d4SampleWith(tex94, uvNoiseSampler, mat(UVDistortionDissolveStrength) * shift + i.texcoord16().xy).x;
        float noise = saturate(max(noise1 * mat(Noise1AlphaMultiply), noise2 * mat(Noise2AlphaMultiply)));
        float dissolve = saturate(exp2(log2(map) * mat(AlphaDissolvePowerMax)));
        float height = (i.texcoord7().z - d4BoundsMin().z) / (d4BoundsMax().z - d4BoundsMin().z);
        float g = d4Sample(tex103, float2(0.5, min(1.0 - height, 0.99000001))).x;
        float2 at = float2(lerp(noise, dissolve, mat(ColorDissolveInfluence)) * (1.0 - g),
                           lerp(1.0 - mat(ColorGradientV) * d4ActorVfxValues().z, d4Sample(tex93, i.texcoord15().xy).x,
                                mat(ColorMaskAmountOnGradientV)));
        float4 gradient = d4SampleWith(tex11, gradientSampler, at);

        float4 base = d4Sample(albedo, i.texcoord9().zw);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord14().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float2 uv = mat(StandardTextureUVType) == 0.0 ? i.texcoord9().zw : float2(0.0, 0.0);
        float fade = saturate(saturate(height - mat(DitheredAlphaNoiseRangeScale)) *
                              (1.0 / (1.0 - mat(DitheredAlphaNoiseRangeScale))));
        float cut = (((g * 1.5) * dissolve) * noise) * mat(AlphaDissolveHarshness);
        float shown = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + base.a);

        D4Surface s;
        s.albedo = lerp(gradient.rgb, color, g);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord11().xy, i.texcoord10().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = (mat(EmissiveMultiplier) * gradient.x) *
                     lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = shown * (cut * (1.0 - fade) + fade);
        return s;
    }
};
