// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// EnvSceneFuzzy on other UV sets: `scene_def_gbuff_basic_fuzzy_vertanim_banner`,
// and `scene_def_gbuff_basic_fuzzy_masking_boundingBox`, which a sphere's
// height (TEXCOORD7) dithers out.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// EnvSceneFuzzy's surface on @p S's sets, @p visible its vertex fade.
D4Surface d4SceneFuzzyOn<S : IPropSets>(D4Interpolants i, float threshold, float visible)
{
    float4 uv01 = S.set0(i), uv23 = S.set1(i);
    float4 base = d4Sample(albedo, uv01.xy);
    float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
    float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
    float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);

    float ndv = dot(normalize(-i.viewPosition()), d4TangentToView(n, i));
    float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
    float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
    float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
    float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
    float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
    float metal = d4Sample(metal, uv).x;
    color = saturate(lerp(color, c, metal) * mat(EnvAlbedoBrightness));
    float alpha = saturate(mat(AlphaScalar) * base.a);

    D4Surface s;
    s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
    s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
    s.metal = saturate(metal * 1.20000005);
    s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
    s.normal = n;
    s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
    s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
    s.alpha = alpha;
    return s;
}

public struct EnvSceneFuzzySets<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float threshold = d4DitherThreshold(i.position().xy);
        return d4SceneFuzzyOn<S>(i, threshold, d4DitherVisible(i, threshold));
    }
};

/// Kept where the smoothstepped height above the sphere's base (its centre
/// z less its radius, up to EnvBoundingBoxMaskCenterBias), raised to a power,
/// outruns the dither; the alpha test takes the kept coverage times the alpha.
public struct EnvSceneFuzzyBoxMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 sphere = i.texcoord7();
        float4x4 m = d4InverseView();
        float height = ((-sphere.z - sphere.w) + m[2].w) + mul((float3x3)m, i.viewPosition()).z;
        float t = saturate(height / (mat(EnvBoundingBoxMaskCenterBias) - sphere.w));
        float mask = pow(t * t * (3.0 - t * 2.0), mat(EnvBoundingBoxMaskPower));
        float keep = mask < d4DitherNoise(i.position().xy) ? 0.0 : 1.0;

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s = d4SceneFuzzyOn<PropSetsAt8>(i, threshold, d4DitherVisible(i, threshold) * keep);
        s.alpha = s.coverage * s.alpha;
        s.coverage = 1.0;
        return s;
    }
};
