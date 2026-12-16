// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_iridescence`: the scene's world-dyed surface whose
// colour turns iridescent in a fresnel band: the hue turned and the
// saturation capped (or a gradient's colour laid on, IridescentColorType 1)
// by the band's strength where the dye's mask says.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The fresnel band the iridescence shows in, 0..1: the rim (inverted where
/// IridescentFresnelInverse says), between IridescenceCutoff and 1, its edges
/// softened by IridescenceCutoffContrast.
float d4IridescentBand(float3 normal, D4Interpolants i)
{
    float inv = d4Switch(mat(IridescentFresnelInverse));
    float power = lerp(mat(IridescentFresnelPower), 0.330000013 / mat(IridescentFresnelPower), inv);
    float3 rimNormal = lerp(d4TangentToView(normal, i), i.viewNormal(), mat(FresnelVertexNormalInfluence));
    float f = saturate(pow(1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(rimNormal)), power));
    f = d4InvertBy(f, inv);

    float cut = 1.0 - mat(IridescenceCutoff);
    float soft = cut * 0.5 * mat(IridescenceCutoffContrast);
    float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
    float a = saturate(((-1.0 - soft) + f) / width);
    float b = saturate((((soft - 1.0) + width) + f) / width);
    return d4SmoothCurve(b) - d4SmoothCurve(a);
}

public struct EnvSceneIridescence : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float band = d4IridescentBand(n, i);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * band * d4Sample(worldDyeMask, uv23.zw).x;
        float3 hsv = d4RgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = d4HsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = d4SampleWith(tex89, gradientSampler, float2(g, g)).rgb;
        color = mat(IridescentColorType) == 1.0 ? lerp(color, ramp, k) : turned;
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        float visible = d4DitherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = d4HelltideDesaturate(color);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(d4Sample(metal, uv).x);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kD4GlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
