// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_donan_hair_pbr` and its `_deathstage`: the cinematics' hair (graphs/env_hair.slang)
// without blood, wetness, edge masking or a roughness map. The death stage darkens it
// towards dried blood by the vertex colour, and takes its coverage from the second.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public interface IDonanHairStage
{
    /// The vertex colour the coverage is scaled by.
    static float coverageColor(D4Interpolants i);
    static float3 albedo(float3 albedo, D4Interpolants i);
    static float roughness(float rough, D4Interpolants i);
}

public struct DonanHairAlive : IDonanHairStage
{
    public static float coverageColor(D4Interpolants i) { return i.color0().x; }
    public static float3 albedo(float3 albedo, D4Interpolants i) { return albedo; }
    public static float roughness(float rough, D4Interpolants i) { return rough; }
};

/// COLOR0.x (times 10) takes it to dark red and smooth.
public struct DonanHairDeathStage : IDonanHairStage
{
    static float death(D4Interpolants i) { return saturate(exp2(log2(i.color0().x)) * 10.0); }
    public static float coverageColor(D4Interpolants i) { return i.color1().x; }
    public static float3 albedo(float3 albedo, D4Interpolants i)
    {
        float d = death(i);
        return float3(d * (0.0253710002 - albedo.x) + albedo.x, albedo.y - d * albedo.y, albedo.z - d * albedo.z);
    }
    public static float roughness(float rough, D4Interpolants i) { return rough - rough * death(i); }
};

public struct EnvHairDonan<S : IDonanHairStage> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 g = i.viewNormal();
        float4 t = i.viewTangent();
        float grad = d4Sample(tex96, i.texcoord7().xy).x;
        float4 albedoMap = d4Sample(albedo, i.texcoord9().xy);

        float sw = mat(ZSwitchUVsetsColor1);
        float2 color1Uv = sw == 0.0 ? i.texcoord11().xy : (sw == 1.0 ? i.texcoord11().zw : i.texcoord11().xy);
        float3 color1 = d4Sample(tex11, color1Uv).xyz;
        float3 colorMap = sw == 0.0 ? albedoMap.xyz : (sw == 1.0 ? color1 : float3(0.0, 0.0, 0.0));
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float3 n = envHairNormal(i.texcoord9().zw);
        float3 bitangent = cross(g, t.xyz) * t.w;

        D4ActorHair h;
        h.surface.albedo = S.albedo(colorMap * hair, i);
        // The roughness source's map (1) is absent: 0.
        h.surface.roughness = S.roughness(hairRoughness(0.0), i);
        h.surface.metal = 0.0;
        h.surface.ao = d4Sample(ao, i.texcoord8().zw).x * d4Sample(tex120, i.texcoord10().zw).x;
        h.surface.viewNormal = mul(n, float3x3(t.xyz, bitangent, g));
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * S.coverageColor(i)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(i.texcoord8().xy, i.texcoord10().xy);
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
