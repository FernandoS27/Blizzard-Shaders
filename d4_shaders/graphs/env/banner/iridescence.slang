// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_banner_alphatest_iridescence`: the banner
// (EnvBanner, no glow, no HSV shift) whose colour turns iridescent in the
// fresnel band, after Helltide's desaturation rather than before it.

#include "prelude.slangh"
__include "graphs/env/banner/banner";
__include "graphs/env/scene/iridescence";

public struct EnvBannerIridescence : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BannerLayout at = BannerLayout.plain(i);
        env::OwnUvs uv = at.own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::bannerColor(base, 0.0, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * env::iridescentBand(n, i) *
                  sampleMap(worldDyeMask, uv.maps.dyeMask).x;
        float3 hsv = rgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = hsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float m = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = sampleMapWith(env::gradientMap, gradientSampler, float2(g, g)).rgb;
        // Here type 1 lays the gradient on; the metal holds the turned hue back.
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, ramp, k)
                                                : lerp(color, turned, lerp(1.0, m, mat(IridescentMetalFactor)));

        float threshold = ditherThreshold(i.position().xy);
        float a = lerp(base.a, sampleMap(env::alphaTestMap, at.alphaMap).x, mat(AlphaTextureInfluence));

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = m;
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = BannerLayout.plain(i).own.maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};
