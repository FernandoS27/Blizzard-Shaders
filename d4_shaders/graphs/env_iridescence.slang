// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_iridescence`: the scene's world-dyed surface whose
// colour turns iridescent in a fresnel band: the hue turned and the
// saturation capped (or a gradient's colour laid on, IridescentColorType 1)
// by the band's strength where the dye's mask says.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The fresnel band the iridescence shows in, 0..1: the rim (inverted where
/// IridescentFresnelInverse says), between IridescenceCutoff and 1, its edges
/// softened by IridescenceCutoffContrast.
float iridescentBand(float3 normal, Interpolants i)
{
    float inv = asSwitch(mat(IridescentFresnelInverse));
    float power = lerp(mat(IridescentFresnelPower), 0.330000013 / mat(IridescentFresnelPower), inv);
    float3 rimNormal = lerp(tangentToView(normal, i), i.viewNormal(), mat(FresnelVertexNormalInfluence));
    float f = saturate(pow(1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(rimNormal)), power));
    f = invertBy(f, inv);

    float cut = 1.0 - mat(IridescenceCutoff);
    float soft = cut * 0.5 * mat(IridescenceCutoffContrast);
    float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
    float a = saturate(((-1.0 - soft) + f) / width);
    float b = saturate((((soft - 1.0) + width) + f) / width);
    return smoothCurve(b) - smoothCurve(a);
}
} // namespace diablo4::env

public struct EnvSceneIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float band = env::iridescentBand(n, i);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * band * sampleMap(worldDyeMask, uv23.zw).x;
        float3 hsv = rgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = hsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(g, g)).rgb;
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, ramp, k) : turned;
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
