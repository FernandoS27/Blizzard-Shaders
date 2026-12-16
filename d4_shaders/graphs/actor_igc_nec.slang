// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The necromancer's IGC summons (`igc_nec_skeleton_opaque_pbr`,
// `igc_nec_golem_opaque_subsurface_pbr_colorLerp`): a bare surface whose albedo leans
// toward an emissive colour where an emissive mask and a fresnel-weighted map glow; no
// hit flash, wetness, highlight or exposure.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The summons' glow: the emissive mask (TEXCOORD8 or 9) and the fresnel-weighted map
/// at @p uvMap, and the colour the albedo leans toward (its map at @p uvColor, or the
/// appearance's bounds).
struct IgcNecGlow
{
    float mask, map;
    float3 color;

    static IgcNecGlow make(Interpolants i, float2 uvMap, float2 uvColor)
    {
        float3 geomNormal = i.viewNormal();
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        float fresnel = actor::fresnel(dot(viewVec, normalize(geomNormal)), mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                       mat(FresnelSlopeEmissive));
        float4 objectPos = i.texcoord7();
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord9().xy : i.texcoord8().xy;
        float2 uvC = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos) : uvColor;
        IgcNecGlow e;
        e.map = sampleMap(tex201, uvMap).x * invertBy(fresnel, mat(FresnelInverseEmissive));
        e.mask = sampleMap(tex86, uvEm).x;
        float3 mapped = sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvC)).xyz;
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

/// The skeleton: albedo and AO in TEXCOORD11, metal and the emissive map in 10, the
/// emissive colour and the normal in 12; the lean scaled by IGCColorToEmissive.
public struct IgcNecSkeleton : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 tc10 = i.texcoord10(), tc11 = i.texcoord11(), tc12 = i.texcoord12();
        IgcNecGlow e = IgcNecGlow.make(i, tc10.zw, tc12.xy);
        float4 albedoMap = sampleMap(albedo, tc11.xy);

        actor::Surface s;
        s.albedo = ((e.color - albedoMap.xyz) * e.lean()) * mat(IGCColorToEmissive) + albedoMap.xyz;
        s.roughness = sampleMap(roughness, i.texcoord8().xy).x;
        s.metal = sampleMap(metal, tc10.xy).x;
        s.ao = sampleMap(ao, tc11.zw).x;
        s.viewNormal = igcNecNormal(i, tc12.zw);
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
        u.metal = i.texcoord10().xy;
        u.subsurface = i.texcoord10().zw;
        u.albedo = i.texcoord11().xy;
        u.ao = i.texcoord11().zw;
        u.normal = i.texcoord12().xy;
        u.translucency = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.emissiveColor = i.texcoord13().zw;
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
        IgcNecGlow e = IgcNecGlow.make(i, uv.emissive, uv.emissiveColor);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 base = (sampleMap(tex13, i.texcoord14().xy).xyz - albedoMap.xyz) * mat(IGCColorLerp) + albedoMap.xyz;

        actor::Surface s;
        s.albedo = (e.color - base) * e.lean() + base;
        s.roughness = sampleMap(roughness, i.texcoord8().xy).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = igcNecNormal(i, uv.normal);
        s.emission = e.emission();
        s.visible = true;
        s.alpha = albedoMap.w;
        return s;
    }
};
