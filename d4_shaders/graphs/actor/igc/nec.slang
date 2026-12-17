// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The necromancer's IGC summons (`igc_nec_skeleton_opaque_pbr`,
// `igc_nec_golem_opaque_subsurface_pbr_colorLerp`): a bare surface whose albedo leans
// toward an emissive colour where an emissive mask and a fresnel-weighted map glow; no
// hit flash, wetness, highlight or exposure.

#include "prelude.slangh"
/// The summons' glow: the emissive mask (TEXCOORD8 or 9) and the fresnel-weighted map
/// at @p uvMap, and the colour the albedo leans toward (its map at @p uvColor, or the
/// appearance's bounds).
struct IgcNecGlow
{
    float mask, map;
    float3 color;

    static IgcNecGlow make(Interpolants i, float2 uvMap, float2 uvColor)
    {
        actor::Pixel px = actor::Pixel(i);
        float fresnel = actor::fresnel(dot(px.viewVec, normalize(px.geomNormal)), mat(FresnelDoubleSided),
                                       mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float2 uvC = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) :
                     uvColor;
        IgcNecGlow e;
        e.map = sampleMap(actor::emissiveTextureMap, uvMap).x * invertBy(fresnel, mat(FresnelInverseEmissive));
        e.mask = sampleMap(emissiveMaskMap, uvEm).x;
        float3 mapped = sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvC)).xyz;
        e.color = mat(EmissiveColorSource) == ColorSource.Texture ? mapped : mat(EmissiveColor).xyz;
        return e;
    }

    float emission() { return (mat(EmissiveTextureMultiplier) * (mask + map)) * mat(EmissiveMultiplier); }
    float lean() { return mat(EmissiveColorLerp) * mask + map; }
};

/// The summons' normal map at @p uv into view space.
float3 igcNecNormal(Interpolants i, float2 uv)
{
    float3 n = unpackNormal(sampleMap(normal, uv).xy);
    return mul(n, i.tangentFrame());
}

/// The interpolants this file's graphs read, by the map or value each feeds.
struct NecUvs
{
    [ForceInline] static float2 metal(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] static float2 glow(Interpolants i) { return i.texcoord10().zw; }
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] static float2 ao(Interpolants i) { return i.texcoord11().zw; }
    [ForceInline] static float2 glowColor(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 normal(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] static float2 albedo2(Interpolants i) { return i.texcoord14().xy; }
};

/// The skeleton: albedo and AO in TEXCOORD11, metal and the emissive map in 10, the
/// emissive colour and the normal in 12; the lean scaled by IGCColorToEmissive.
public struct IgcNecSkeleton : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcNecGlow e = IgcNecGlow.make(i, NecUvs.glow(i), NecUvs.glowColor(i));
        float4 albedoMap = sampleMap(albedo, NecUvs.albedo(i));

        actor::Surface s;
        s.albedo = ((e.color - albedoMap.xyz) * e.lean()) * mat(IGCColorToEmissive) + albedoMap.xyz;
        s.roughness = sampleMap(roughness, actor::PixelLayout.uv0(i).xy).x;
        s.metal = sampleMap(metal, NecUvs.metal(i)).x;
        s.ao = sampleMap(ao, NecUvs.ao(i)).x;
        s.viewNormal = igcNecNormal(i, NecUvs.normal(i));
        s.emission = e.emission();
        s.visible = true;
        s.alpha = albedoMap.w;
        return s;
    }
};

/// The golem's TEXCOORDs for MonsterTranslucency: the translucency in 12.zw, the
/// subsurface mask in 10.zw.
public struct IgcNecGolemLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord10(), u.maps.metal, u.subsurface);
        split(i.texcoord11(), u.maps.albedo, u.maps.ao);
        split(i.texcoord12(), u.maps.normal, u.translucency);
        split(i.texcoord13(), u.maps.emissive, u.maps.emissiveColor);
        u.dissolveNoise = float2(0.0, 0.0);
        u.dissolveSwipe = float2(0.0, 0.0);
        return u;
    }
};

/// The golem: the skeleton's surface on IgcNecGolemLayout, its albedo first lerped
/// toward a second colour map (TEXCOORD14) by IGCColorLerp.
public struct IgcNecGolem : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = IgcNecGolemLayout.uvs(i);
        IgcNecGlow e = IgcNecGlow.make(i, uv.maps.emissive, uv.maps.emissiveColor);
        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float3 base = (sampleMap(actor::albedo2Map, NecUvs.albedo2(i)).xyz - albedoMap.xyz) * mat(IGCColorLerp) +
                      albedoMap.xyz;

        actor::Surface s;
        s.albedo = (e.color - base) * e.lean() + base;
        s.roughness = sampleMap(roughness, actor::PixelLayout.uv0(i).xy).x;
        s.metal = sampleMap(metal, uv.maps.metal).x;
        s.ao = sampleMap(ao, uv.maps.ao).x;
        s.viewNormal = igcNecNormal(i, uv.maps.normal);
        s.emission = e.emission();
        s.visible = true;
        s.alpha = albedoMap.w;
        return s;
    }
};
