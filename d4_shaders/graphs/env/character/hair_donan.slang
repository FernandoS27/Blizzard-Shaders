// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_donan_hair_pbr` and its `_deathstage`: the cinematics' hair (graphs/env/character/hair.slang)
// without blood, wetness, edge masking or a roughness map. The death stage darkens it
// towards dried blood by the vertex colour, and takes its coverage from the second.

#include "prelude.slangh"
__include "graphs/env/character/hair";

/// Where the Donan hair's maps sit: the gradient (TEXCOORD7.xy), the noise and the occlusion (8),
/// the albedo and the normal (9), the flow and the cavity (10), the colour switch's two sets (11).
public struct DonanHairLayout
{
    [ForceInline] public static float2 gradient(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 noise(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 aoUv(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] public static float2 albedoUv(Interpolants i) { return i.texcoord9().xy; }
    [ForceInline] public static float2 normalUv(Interpolants i) { return i.texcoord9().zw; }
    [ForceInline] public static float2 flow(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] public static float2 cavity(Interpolants i) { return i.texcoord10().zw; }
    [ForceInline] public static float2 color1First(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public static float2 color1Second(Interpolants i) { return i.texcoord11().zw; }
};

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
    /// The death's gain on COLOR0.x, and the dried blood's red.
    static const float kDeathGain = 10.0, kDriedRed = 0.025371;

    static float death(Interpolants i) { return saturate(exp2(log2(i.color0().x)) * kDeathGain); }
    public static float coverageColor(Interpolants i) { return i.color1().x; }
    public static float3 albedo(float3 albedo, Interpolants i)
    {
        float d = death(i);
        return float3(d * (kDriedRed - albedo.x) + albedo.x, albedo.y - d * albedo.y, albedo.z - d * albedo.z);
    }
    public static float roughness(float rough, Interpolants i) { return rough - rough * death(i); }
};

public struct EnvHairDonan<S : IDonanHairStage> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        typealias L = DonanHairLayout;
        float grad = sampleMap(actor::hairGradientMap, L.gradient(i)).x;
        float4 albedoMap = sampleMap(albedo, L.albedoUv(i));

        float sw = mat(ZSwitchUVsetsColor1);
        float2 color1Uv = sw == UvSet.First ? L.color1First(i)
                        : sw == UvSet.Second ? L.color1Second(i)
                        : L.color1First(i);
        float3 color1 = sampleMap(actor::variantAlbedoMap, color1Uv).xyz;
        float3 colorMap = sw == UvSet.First ? albedoMap.xyz
                        : sw == UvSet.Second ? color1
                        : float3(0.0, 0.0, 0.0);
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 n = envHairNormal(L.normalUv(i));
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;

        actor::Hair h;
        h.surface.albedo = S.albedo(colorMap * hair, i);
        // The roughness source's map (1) is absent: 0.
        h.surface.roughness = S.roughness(hairRoughness(0.0), i);
        h.surface.metal = 0.0;
        h.surface.ao = sampleMap(ao, L.aoUv(i)).x * sampleMap(actor::cavityMap, L.cavity(i)).x;
        h.surface.viewNormal = mul(n, float3x3(tangent.xyz, bitangent, geomNormal));
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * S.coverageColor(i)) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(L.noise(i), L.flow(i));
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
