// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_hsv_vertanim_banner_alphatest` and its two-sided
// variant: the banners with the HSV shift over the whole colour (no tint, no
// mask), no glow and no alpha map, their UV sets one lower; the light passing
// through takes the shifted colour.

#include "prelude.slangh"

namespace diablo4::env
{
/// The world-dyed colour, HSV-shifted: the albedo before its brightness, and
/// what the light passing through takes.
float3 bannerHsvColor(float4 base, float2 dyeMaskUv, Interpolants i)
{
    float3 color = dyedAlbedo(base.rgb, dyeMaskUv, i);
    return hsvToRgb(hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
}
} // namespace diablo4::env

public struct EnvBannerHsv : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = BannerLayout.blueNoise(i).own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::bannerHsvColor(base, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        // env::bannerTranslucency over the shifted colour.
        env::Uvs maps = BannerLayout.blueNoise(i).own.maps;
        float3 color = env::bannerHsvColor(sampleMap(albedo, maps.albedo), maps.dyeMask, i);
        float4 t = sampleMap(env::translucencyMap, maps.albedo);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
