// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_hsv_vertanim_banner_alphatest` and its two-sided
// variant: the banners with the HSV shift over the whole colour (no tint, no
// mask), no glow and no alpha map, their UV sets one lower; the light passing
// through takes the shifted colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The world-dyed colour, HSV-shifted: the albedo before its brightness, and
/// what the light passing through takes.
float3 bannerHsvColor(float4 base, Interpolants i)
{
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    return hsvToRgb(hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
}
} // namespace diablo4::env

public struct EnvBannerHsv : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = sampleMap(albedo, uv);
        float3 color = saturate(env::bannerHsvColor(base, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);
        float4 aoSets = i.texcoord10();

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord12().xy)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord8().zw), aoSets.xy, aoSets.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord11().xy)).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        // env::bannerTranslucency over the shifted colour.
        float2 uv = i.texcoord9().zw;
        float3 color = env::bannerHsvColor(sampleMap(albedo, uv), i);
        float4 t = sampleMap(tex104, uv);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
