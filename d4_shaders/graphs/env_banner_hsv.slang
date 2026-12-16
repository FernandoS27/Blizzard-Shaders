// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_hsv_vertanim_banner_alphatest` and its two-sided
// variant: the banners with the HSV shift over the whole colour (no tint, no
// mask), no glow and no alpha map, their UV sets one lower; the light passing
// through takes the shifted colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The world-dyed colour, HSV-shifted: the albedo before its brightness, and
/// what the light passing through takes.
float3 d4BannerHsvColor(float4 base, D4Interpolants i)
{
    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().zw);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    return d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
}

public struct EnvBannerHsv : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().zw;
        float4 base = d4Sample(albedo, uv);
        float3 color = saturate(d4BannerHsvColor(base, i) * mat(EnvAlbedoBrightness));
        color = d4HelltideDesaturate(color);

        float threshold = d4DitherThreshold(i.position().xy);
        float4 aoSets = i.texcoord10();

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord12().xy)).x, mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord8().zw), aoSets.xy, aoSets.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord11().xy)).xy);
        s.emission = threshold <= 0.0 ? kD4GlowFloor : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        // d4BannerTranslucency over the shifted colour.
        float2 uv = i.texcoord9().zw;
        float3 color = d4BannerHsvColor(d4Sample(albedo, uv), i);
        float4 t = d4Sample(tex104, uv);
        return d4ThinTranslucency(t, t.a * color * d4TranslucencyTint(t));
    }
};
