// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_fuzzy` (and the props'): the world-dyed scene surface
// with EnvLayered1Fuzzy's velvet sheen, metal keeping its own colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneFuzzy : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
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
        // The override's lerp, its difference taken from the lit colour first.
        float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
        float metal = d4Sample(metal, uv).x;
        color = saturate(lerp(color, c, metal) * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        float visible = d4DitherVisible(i, threshold);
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
};
