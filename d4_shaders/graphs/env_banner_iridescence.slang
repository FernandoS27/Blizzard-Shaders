// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_banner_alphatest_iridescence`: the banner
// (EnvBanner, no glow, no HSV shift) whose colour turns iridescent in the
// fresnel band, after Helltide's desaturation rather than before it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvBannerIridescence : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord10().zw;
        float4 base = sampleMap(albedo, uv);
        float3 color = saturate(env::bannerColor<BannerGlowNone>(base, 0.0, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float3 n = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord12().xy)).xy);
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * env::iridescentBand(n, i) *
                  sampleMap(worldDyeMask, i.texcoord12().zw).x;
        float3 hsv = rgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = hsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float m = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord9().xy)).x);
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(g, g)).rgb;
        // Here type 1 lays the gradient on; the metal holds the turned hue back.
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, ramp, k)
                                                : lerp(color, turned, lerp(1.0, m, mat(IridescentMetalFactor)));

        float threshold = ditherThreshold(i.position().xy);
        float a = lerp(base.a, sampleMap(tex19, i.texcoord7().xy).x, mat(AlphaTextureInfluence));
        float4 aoSets = i.texcoord11();

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord13().xy)).x, mat(EnvRoughnessLerp));
        s.metal = m;
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord9().zw), aoSets.zw, aoSets.xy)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord10().zw, i.texcoord12().zw);
    }
};
