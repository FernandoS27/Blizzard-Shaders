// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' hair (`hair_pbr_igc`, `hair_pbr_igc_CNR_lerp`): the material's
// root, middle and tip colours along the strands' gradient times a colour map, the
// hair shading model's strand from a flow map and a noise, blood that only smooths,
// and coverage dithered against the blue noise.

#include "prelude.slangh"

/// Where an IGC hair program's maps sit, and its colour, normal and roughness mask:
/// one set of maps, or two lerped by IGC Color Lerp (`_CNR_lerp`).
public interface IEnvHairLayout
{
    static float2 roughnessUv(Interpolants i);
    static float2 albedoUv(Interpolants i);
    /// The second colour map's UV sets, picked by the colour switch (0 and 1).
    static float2 color1Uv0(Interpolants i);
    static float2 color1Uv1(Interpolants i);
    static float2 occlusionUv(Interpolants i);
    static float2 aoUv(Interpolants i);
    static float2 noiseUv(Interpolants i);
    static float2 flowUv(Interpolants i);
    /// The colour the switch's first set takes, from the albedo map's.
    static float3 color(float3 albedoMap, Interpolants i);
    /// The tangent-space normal.
    static float3 tangentNormal(Interpolants i);
    /// What the switch's second set multiplies the roughness by.
    static float roughnessMask(Interpolants i);
}

/// A normal map's tangent-space normal, z rebuilt.
float3 envHairNormal(float2 uv)
{
    return unpackNormal(sampleMap(normal, uv).xy);
}

/// `hair_pbr_igc`: one set of maps.
public struct EnvHairOneSetLayout : IEnvHairLayout
{
    public static float2 roughnessUv(Interpolants i) { return i.texcoord15().zw; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 color1Uv0(Interpolants i) { return i.texcoord14().zw; }
    public static float2 color1Uv1(Interpolants i) { return i.texcoord15().xy; }
    public static float2 occlusionUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord13().zw; }
    public static float3 color(float3 albedoMap, Interpolants i) { return albedoMap; }
    public static float3 tangentNormal(Interpolants i) { return envHairNormal(i.texcoord13().xy); }
    public static float roughnessMask(Interpolants i) { return sampleMap(actor::variantRoughnessMap, i.texcoord11().zw).x; }
};

/// `hair_pbr_igc_CNR_lerp`: colour, normal and roughness mask lerped from a second set
/// (13, 48, 113) to the first by IGC Color Lerp.
public struct EnvHairLerpedSetsLayout : IEnvHairLayout
{
    public static float2 roughnessUv(Interpolants i) { return i.texcoord17().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 color1Uv0(Interpolants i) { return i.texcoord15().zw; }
    public static float2 color1Uv1(Interpolants i) { return i.texcoord16().xy; }
    public static float2 occlusionUv(Interpolants i) { return i.texcoord15().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord14().zw; }
    public static float3 color(float3 albedoMap, Interpolants i)
    {
        return lerp(sampleMap(actor::albedo2Map, i.texcoord16().zw).xyz, albedoMap, mat(IGCColorLerp));
    }
    public static float3 tangentNormal(Interpolants i)
    {
        float3 n = unpackNormal(sampleMap(normal, i.texcoord14().xy).xy);
        float3 n2 = unpackNormal(sampleMap(actor::normal2Map, i.texcoord11().xy).xy);
        return lerp(n2, n, mat(IGCColorLerp));
    }
    public static float roughnessMask(Interpolants i)
    {
        return lerp(sampleMap(actor::roughness2Map, i.texcoord11().zw).x, sampleMap(actor::variantRoughnessMap, i.texcoord12().zw).x,
                    mat(IGCColorLerp));
    }
};

/// The IGC hair. "zSwitch UVsets Color 1" picks the colour set: 0 the layout's colour,
/// 1 the second colour map (on its own UV set) with the roughness masked, else black.
public struct EnvHairIgc<L : IEnvHairLayout> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        actor::Blood blood = actor::Blood(actor::bloodMap, ObjectLayout.objectPos(i), mat(BloodinessBias), mat(BloodColor).w);
        float grad = sampleMap(actor::hairGradientMap, actor::PixelLayout.uv0(i).xy).x;
        float3 viewDir = normalize(-viewPos);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float rough = wet.hairSmoothed(blood.roughness(hairRoughness(sampleMap(roughness, L.roughnessUv(i)).x)));
        float edge = saturate(abs(dot(viewDir, geomNormal)) / mat(HairEdgeMaskingAmount));
        float4 albedoMap = sampleMap(albedo, L.albedoUv(i));

        float sw = mat(ZSwitchUVsetsColor1);
        float2 color1Uv = sw == UvSet.First ? L.color1Uv0(i)
                        : sw == UvSet.Second ? L.color1Uv1(i)
                        : L.color1Uv0(i);
        float3 color1 = sampleMap(actor::variantAlbedoMap, color1Uv).xyz;
        float3 colorMap = sw == UvSet.First ? L.color(albedoMap.xyz, i)
                        : sw == UvSet.Second ? color1
                        : float3(0.0, 0.0, 0.0);
        float rough1 = L.roughnessMask(i) * rough;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 n = L.tangentNormal(i);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;

        actor::Hair h;
        h.surface.albedo = colorMap * hair;
        h.surface.roughness = sw == UvSet.First ? rough
                            : sw == UvSet.Second ? rough1
                            : 0.0;
        h.surface.metal = 0.0;
        h.surface.ao = sampleMap(ao, L.aoUv(i)).x * sampleMap(actor::cavityMap, L.occlusionUv(i)).x;
        h.surface.viewNormal = mul(n, float3x3(tangent.xyz, bitangent, geomNormal));
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither(((albedoMap.w * i.color0().x) * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(L.noiseUv(i), L.flowUv(i));
        h.strand = w.x * tangent.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
