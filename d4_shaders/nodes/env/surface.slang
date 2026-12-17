// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The env graphs' standard surface and the pieces of it that most env graphs read:
// the world dye, the occlusion's set and the emissive map's glow.

#include "prelude.slangh"

namespace diablo4::env
{
/// The emissive map's glow, its faint texels dithered against @p threshold.
float propGlow(float2 uv, float threshold)
{
    return ditheredGlow(sampleMap(emissiveMaskMap, uv).x * mat(EmissiveMultiplier), threshold);
}

/// The occlusion map's UV: OverrideAOUVSet 1 or 2 picks another set.
float2 occlusionUv(float2 uv, float2 set1, float2 set2)
{
    if (mat(OverrideAOUVSet) == AoUvSet.Third)
        return set1;
    if (mat(OverrideAOUVSet) == AoUvSet.Second)
        return set2;
    return uv;
}

/// @p base world-dyed where EnvWorldDyeActive says (worldDyed, its mask at @p maskUv).
public float3 dyedAlbedo(float3 base, float2 maskUv, Interpolants i)
{
    float3 dyed = worldDyed(base, worldPosition(i), viewToWorld(i.viewNormal()), maskUv);
    return matOn(EnvWorldDyeActive) ? dyed : base;
}

/// The standard maps at @p mapsUv (Uvs.standard(), or a graph's own): the roughness
/// lerp, the boosted metal, the occlusion on its set and the normal map. The caller
/// sets the albedo, emission, coverage and alpha.
public Surface standardMaps(Uvs uv, float2 mapsUv)
{
    Surface s;
    s.roughness = roughnessLerp(sampleMap(roughness, mapsUv).x, mat(EnvRoughnessLerp));
    s.metal = boostedMetal(sampleMap(metal, mapsUv).x);
    s.ao = sampleMap(ao, uv.occlusion(mapsUv)).x;
    s.normal = unpackNormal(sampleMap(normal, mapsUv).xy);
    return s;
}

/// The standard surface on @p uv's maps: the albedo world-dyed, brightened and greyed
/// by Helltide, the standard maps, coverage by the vertex fade against @p threshold
/// and the albedo's alpha. No emission: a graph sets what it adds and returns it.
public Surface standardSurface(Uvs uv, Interpolants i, float threshold)
{
    float4 base = sampleMap(albedo, uv.albedo);
    float3 color = saturate(dyedAlbedo(base.rgb, uv.dyeMask, i) * mat(EnvAlbedoBrightness));
    Surface s = standardMaps(uv, uv.standard());
    s.albedo = helltideDesaturate(color);
    s.emission = 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}

/// The vertex-animated props' surface, each map on its own interpolant where
/// StandardTextureUVType says: world-dyed, its maps raw, no brightness and no glow.
Surface vaSubSurface(Interpolants i, OwnUvs uv)
{
    float4 base = sampleMap(albedo, uv.maps.albedo);
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv.maps.dyeMask);
    float threshold = ditherThreshold(i.position().xy);

    Surface s;
    s.albedo = matOn(EnvWorldDyeActive) ? dyed : base.rgb;
    s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
    s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
    s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
    s.metal = sampleMap(metal, uv.pick(uv.metal)).x;
    s.emission = 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}

/// EnvSceneFuzzy's surface on @p maps, @p visible its vertex fade.
Surface sceneFuzzyOn(Uvs maps, Interpolants i, float threshold, float visible)
{
    float4 base = sampleMap(albedo, maps.albedo);
    float3 c = dyedAlbedo(base.rgb, maps.dyeMask, i);
    float2 uv = mat(StandardTextureUVType) == UvSet.First ? maps.albedo : float2(0.0, 0.0);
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
    s.ao = sampleMap(ao, maps.occlusion(uv)).x;
    s.normal = n;
    s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
    s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
    s.alpha = alpha;
    return s;
}
} // namespace diablo4::env
