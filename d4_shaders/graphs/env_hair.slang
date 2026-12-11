// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' hair (`hair_pbr_igc`, `hair_pbr_igc_CNR_lerp`): the material's
// root, middle and tip colours along the strands' gradient times a colour map, the
// hair shading model's strand from a flow map and a noise, blood that only smooths,
// and coverage dithered against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where an IGC hair program's maps sit, and its colour, normal and roughness mask:
/// one set of maps, or two lerped by IGC Color Lerp (`_CNR_lerp`).
public interface IEnvHairLayout
{
    static float2 roughnessUv(D4Interpolants i);
    static float2 albedoUv(D4Interpolants i);
    /// The second colour map's UV sets, picked by the colour switch (0 and 1).
    static float2 color1Uv0(D4Interpolants i);
    static float2 color1Uv1(D4Interpolants i);
    static float2 occlusionUv(D4Interpolants i);
    static float2 aoUv(D4Interpolants i);
    static float2 noiseUv(D4Interpolants i);
    static float2 flowUv(D4Interpolants i);
    /// The colour the switch's first set takes, from the albedo map's.
    static float3 color(float3 albedoMap, D4Interpolants i);
    /// The tangent-space normal.
    static float3 tangentNormal(D4Interpolants i);
    /// What the switch's second set multiplies the roughness by.
    static float roughnessMask(D4Interpolants i);
}

/// A normal map's tangent-space normal, z rebuilt.
float3 envHairNormal(float2 uv)
{
    float2 nb = d4Sample(normal, uv).xy * 2.0 - 1.0;
    return float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
}

/// `hair_pbr_igc`: one set of maps.
public struct EnvHairOneSet : IEnvHairLayout
{
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord15().zw; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 color1Uv0(D4Interpolants i) { return i.texcoord14().zw; }
    public static float2 color1Uv1(D4Interpolants i) { return i.texcoord15().xy; }
    public static float2 occlusionUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float3 color(float3 albedoMap, D4Interpolants i) { return albedoMap; }
    public static float3 tangentNormal(D4Interpolants i) { return envHairNormal(i.texcoord13().xy); }
    public static float roughnessMask(D4Interpolants i) { return d4Sample(tex112, i.texcoord11().zw).x; }
};

/// `hair_pbr_igc_CNR_lerp`: colour, normal and roughness mask lerped from a second set
/// (13, 48, 113) to the first by IGC Color Lerp.
public struct EnvHairLerpedSets : IEnvHairLayout
{
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord17().xy; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 color1Uv0(D4Interpolants i) { return i.texcoord15().zw; }
    public static float2 color1Uv1(D4Interpolants i) { return i.texcoord16().xy; }
    public static float2 occlusionUv(D4Interpolants i) { return i.texcoord15().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord14().zw; }
    public static float3 color(float3 albedoMap, D4Interpolants i)
    {
        return lerp(d4Sample(tex13, i.texcoord16().zw).xyz, albedoMap, mat(IGCColorLerp));
    }
    public static float3 tangentNormal(D4Interpolants i)
    {
        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float2 nb2 = d4Sample(tex48, i.texcoord11().xy).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 n2 = float3(nb2, sqrt(max(1.0 - nb2.x * nb2.x - nb2.y * nb2.y, 0.0)));
        return lerp(n2, n, mat(IGCColorLerp));
    }
    public static float roughnessMask(D4Interpolants i)
    {
        return lerp(d4Sample(tex113, i.texcoord11().zw).x, d4Sample(tex112, i.texcoord12().zw).x, mat(IGCColorLerp));
    }
};

/// The IGC hair. "zSwitch UVsets Color 1" picks the colour set: 0 the layout's colour,
/// 1 the second colour map (on its own UV set) with the roughness masked, else black.
public struct EnvHairIgc<L : IEnvHairLayout> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float blood = d4ActorBlood(tex159, i.texcoord7(), mat(BloodinessBias), mat(BloodColor).w);
        float grad = d4Sample(tex96, i.texcoord8().xy).x;
        float3 vd = normalize(-p);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float rough = lerp(hairRoughness(d4Sample(roughness, L.roughnessUv(i)).x), 0.100000001, blood) *
                      (1.0 - wet * 0.600000024);
        float edge = saturate(abs(dot(vd, g)) / mat(HairEdgeMaskingAmount));
        float4 albedoMap = d4Sample(albedo, L.albedoUv(i));

        float sw = mat(ZSwitchUVsetsColor1);
        float2 color1Uv = sw == 0.0 ? L.color1Uv0(i) : (sw == 1.0 ? L.color1Uv1(i) : L.color1Uv0(i));
        float3 color1 = d4Sample(tex11, color1Uv).xyz;
        float3 colorMap = sw == 0.0 ? L.color(albedoMap.xyz, i) : (sw == 1.0 ? color1 : float3(0.0, 0.0, 0.0));
        float rough1 = L.roughnessMask(i) * rough;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float3 n = L.tangentNormal(i);
        float3 bitangent = cross(g, t.xyz) * t.w;

        D4ActorHair h;
        h.surface.albedo = colorMap * hair;
        h.surface.roughness = sw == 0.0 ? rough : (sw == 1.0 ? rough1 : 0.0);
        h.surface.metal = 0.0;
        h.surface.ao = d4Sample(ao, L.aoUv(i)).x * d4Sample(tex120, L.occlusionUv(i)).x;
        h.surface.viewNormal = mul(n, float3x3(t.xyz, bitangent, g));
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither(((albedoMap.w * i.color0().x) * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        float2 w = hairStrandWeights(L.noiseUv(i), L.flowUv(i));
        h.strand = w.x * t.xyz + bitangent * w.y;
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
