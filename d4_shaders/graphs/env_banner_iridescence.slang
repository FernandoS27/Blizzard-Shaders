// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_banner_alphatest_iridescence`: the banner
// (EnvBanner, no glow, no HSV shift) whose colour turns iridescent in the
// fresnel band, after Helltide's desaturation rather than before it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvBannerIridescence : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord10().zw;
        float4 base = d4Sample(albedo, uv);
        float3 color = saturate(d4BannerColor<BannerGlowNone>(base, 0.0, i) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float3 n = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord12().xy)).xy);
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * d4IridescentBand(n, i) *
                  d4Sample(worldDyeMask, i.texcoord12().zw).x;
        float3 hsv = d4RgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = d4HsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float m = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord9().xy)).x * 1.20000005);
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = d4SampleWith(tex89, gradientSampler, float2(g, g)).rgb;
        // Here type 1 lays the gradient on; the metal holds the turned hue back.
        color = mat(IridescentColorType) == 1.0 ? lerp(color, ramp, k)
                                                : lerp(color, turned, lerp(1.0, m, mat(IridescentMetalFactor)));

        float threshold = d4DitherThreshold(i.position().xy);
        float a = lerp(base.a, d4Sample(tex19, i.texcoord7().xy).x, mat(AlphaTextureInfluence));
        float4 aoSets = i.texcoord11();

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord13().xy)).x, mat(EnvRoughnessLerp));
        s.metal = m;
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord9().zw), aoSets.zw, aoSets.xy)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = saturate(mat(AlphaScalar) * a) * mat(AlphaScalar);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord10().zw, i.texcoord12().zw);
    }
};
