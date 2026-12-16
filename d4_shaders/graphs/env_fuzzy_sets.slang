// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// EnvSceneFuzzy on other UV sets: `scene_def_gbuff_basic_fuzzy_vertanim_banner`,
// and `scene_def_gbuff_basic_fuzzy_masking_boundingBox`, which a sphere's
// height (TEXCOORD7) dithers out.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// EnvSceneFuzzy's surface on @p S's sets, @p visible its vertex fade.
Surface sceneFuzzyOn<S : IPropSets>(Interpolants i, float threshold, float visible)
{
    float4 uv01 = S.set0(i), uv23 = S.set1(i);
    float4 base = sampleMap(albedo, uv01.xy);
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
    float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
    float3 n = unpackNormal(sampleMap(normal, uv).xy);

    float ndv = dot(normalize(-i.viewPosition()), tangentToView(n, i));
    float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
    float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
    float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
    float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
    float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
    float metal = sampleMap(metal, uv).x;
    color = saturate(lerp(color, c, metal) * mat(EnvAlbedoBrightness));
    float alpha = saturate(mat(AlphaScalar) * base.a);

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(metal);
    s.ao = sampleMap(ao, occlusionUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = n;
    s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
    s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
    s.alpha = alpha;
    return s;
}
} // namespace diablo4::env

public struct EnvSceneFuzzySets<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        return env::sceneFuzzyOn<S>(i, threshold, ditherVisible(i, threshold));
    }
};

/// Kept where the smoothstepped height above the sphere's base (its centre
/// z less its radius, up to EnvBoundingBoxMaskCenterBias), raised to a power,
/// outruns the dither; the alpha test takes the kept coverage times the alpha.
public struct EnvSceneFuzzyBoxMask : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 sphere = i.texcoord7();
        float4x4 m = scene::inverseView();
        float height = ((-sphere.z - sphere.w) + m[2].w) + mul((float3x3)m, i.viewPosition()).z;
        float t = saturate(height / (mat(EnvBoundingBoxMaskCenterBias) - sphere.w));
        float mask = pow(smoothCurve(t), mat(EnvBoundingBoxMaskPower));
        float keep = mask < ditherNoise(i.position().xy) ? 0.0 : 1.0;

        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::sceneFuzzyOn<PropSetsAt8>(i, threshold, ditherVisible(i, threshold) * keep);
        s.alpha = s.coverage * s.alpha;
        s.coverage = 1.0;
        return s;
    }
};
