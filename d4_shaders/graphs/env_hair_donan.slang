// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_donan_hair_pbr` and its `_deathstage`: the cinematics' hair (graphs/env_hair.slang)
// without blood, wetness, edge masking or a roughness map. The death stage darkens it
// towards dried blood by the vertex colour, and takes its coverage from the second.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public interface IDonanHairStage
{
    /// The vertex colour the coverage is scaled by.
    static float coverageColor(Interpolants i);
    static float3 albedo(float3 albedo, Interpolants i);
    static float roughness(float rough, Interpolants i);
}

public struct DonanHairAlive : IDonanHairStage
{
    public static float coverageColor(Interpolants i) { return i.color0().x; }
    public static float3 albedo(float3 albedo, Interpolants i) { return albedo; }
    public static float roughness(float rough, Interpolants i) { return rough; }
};

/// COLOR0.x (times 10) takes it to dark red and smooth.
public struct DonanHairDeathStage : IDonanHairStage
{
    static float death(Interpolants i) { return saturate(exp2(log2(i.color0().x)) * 10.0); }
    public static float coverageColor(Interpolants i) { return i.color1().x; }
    public static float3 albedo(float3 albedo, Interpolants i)
    {
        float d = death(i);
        return float3(d * (0.0253710002 - albedo.x) + albedo.x, albedo.y - d * albedo.y, albedo.z - d * albedo.z);
    }
    public static float roughness(float rough, Interpolants i) { return rough - rough * death(i); }
};

public struct EnvHairDonan<S : IDonanHairStage> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float grad = sampleMap(tex96, i.texcoord7().xy).x;
        float4 albedoMap = sampleMap(albedo, i.texcoord9().xy);

        float sw = mat(ZSwitchUVsetsColor1);
        float2 color1Uv = sw == UvSet.First ? i.texcoord11().xy
                        : sw == UvSet.Second ? i.texcoord11().zw
                        : i.texcoord11().xy;
        float3 color1 = sampleMap(tex11, color1Uv).xyz;
        float3 colorMap = sw == UvSet.First ? albedoMap.xyz
                        : sw == UvSet.Second ? color1
                        : float3(0.0, 0.0, 0.0);
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 n = envHairNormal(i.texcoord9().zw);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;

        actor::Hair h;
        h.surface.albedo = S.albedo(colorMap * hair, i);
        // The roughness source's map (1) is absent: 0.
        h.surface.roughness = S.roughness(hairRoughness(0.0), i);
        h.surface.metal = 0.0;
        h.surface.ao = sampleMap(ao, i.texcoord8().zw).x * sampleMap(tex120, i.texcoord10().zw).x;
        h.surface.viewNormal = mul(n, float3x3(tangent.xyz, bitangent, geomNormal));
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * S.coverageColor(i)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(i.texcoord8().xy, i.texcoord10().xy);
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
