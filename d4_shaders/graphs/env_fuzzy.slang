// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_fuzzy` (and the props'): the world-dyed scene surface
// with EnvLayered1Fuzzy's velvet sheen, metal keeping its own colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneFuzzy : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
        float3 c = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);

        float ndv = dot(normalize(-i.viewPosition()), tangentToView(n, i));
        float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
        float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
        float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
        float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
        float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
        // The override's lerp, its difference taken from the lit colour first.
        float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
        float metal = sampleMap(metal, uv).x;
        color = saturate(lerp(color, c, metal) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metal);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
