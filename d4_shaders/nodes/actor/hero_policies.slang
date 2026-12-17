// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The policies a hero graph is generic over, which mounts and hair share: its dissolve,
// variant, finish and emissive.

#include "prelude.slangh"

/// The druid's shapeshift dissolve, which the alpha carries (CBActor 62).
public interface IHeroDissolve
{
    static float alpha(float albedoAlpha, float angle, Interpolants i);
}

/// Where a hero program reads its maps: the ones nearly every actor has, the frost's
/// vertex mask, the three detail sets and the dye mask, at the standard places. The
/// emissive mask and its distortion are only placed by the variants that read them.
public struct HeroUvs
{
    public actor::Uvs maps;
    public float frostMask;
    public float2 detail1, detail2, detail3, dyeMask;
    public float2 emissiveMask, emissiveDistortion;

    [ForceInline] public __init(Interpolants i)
    {
        frostMask = i.texcoord11().z;
        split(i.texcoord12(), maps.metal, maps.albedo);
        split(i.texcoord13(), maps.ao, maps.normal);
        split(i.texcoord14(), detail1, detail2);
        split(i.texcoord15(), detail3, dyeMask);
        split(i.texcoord16(), maps.emissive, maps.emissiveColor);
        emissiveMask = float2(0.0, 0.0);
        emissiveDistortion = float2(0.0, 0.0);
    }
};

/// Where a hero variant's maps sit, and what its packed dye texture's blue is.
public interface IHeroVariant
{
    static HeroUvs uvs(Interpolants i) { return HeroUvs(i); }
    /// The emissive mask's UV, from the first two sets (@p uv0).
    static float2 emissiveMaskUv(float4 uv0, HeroUvs uv) { return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy; }
    static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    /// The albedo under a dye: the packed texture's green is the dye's opacity.
    static float3 dye(float3 albedo, actor::Dye dyed) { return dyed.over(albedo); }
}

/// What a finish reads besides the surface it changes.
public struct HeroFinishIn
{
    /// The view direction, normalised twice as the graph does.
    public float3 viewVec;
    /// The final normal in view space, unnormalised and normalised, and the vertex normal.
    public float3 viewNormal;
    public float3 unitViewNormal;
    public float3 geomNormal;
    /// The dye mask's UV.
    public float2 dyeMaskUv;
};

/// Sets the albedo from the overlaid colour; may add to the emission.
public interface IHeroFinish
{
    static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i);
}

/// No finish: the overlaid colour is the albedo.
public struct HeroFinishNone : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i) { s.albedo = overlaid; }
};

/// How a hero surface weighs its emissive map, colours the emission and sums it.
public interface IHeroEmissive
{
    /// What the inverted fresnel weighs on the emissive map.
    static float inverse();
    /// The emissive colour map's colour, @p uv its UV set's.
    static float3 color(float2 uv, float4 obj, Interpolants i);
    /// The emission before exposure, from the emissive term, the rim glow and the hit flash's.
    static float sum(float emissive, float glow, float flash) { return (emissive + glow) + flash; }
    /// The emissive term before the blood dims it, from the mask, the map and the map's UV.
    static float term(float mask, float emMap, float2 emissiveUv);
    /// The albedo with the emissive colour laid over it.
    static float3 lay(float3 base, float3 emColor, float emLerp);
}

/// The colour map by its CBMatTex transform, on its UV set or around the bounds.
public struct HeroEmissiveMapped : IHeroEmissive
{
    public static float inverse() { return mat(FresnelInverseEmissive); }
    public static float3 color(float2 uv, float4 obj, Interpolants i)
    {
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(obj) : uv;
        return sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz;
    }
    public override static float sum(float emissive, float glow, float flash) { return (flash + glow) + emissive; }
    public static float term(float mask, float emMap, float2 emissiveUv)
    {
        return (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
    }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return lerp(base, emColor, emLerp); }
};
