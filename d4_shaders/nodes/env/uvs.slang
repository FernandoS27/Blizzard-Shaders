// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The UVs the env graphs read: the maps nearly every graph has (env::Uvs) and where
// a prop's three UV sets start.

#include "prelude.slangh"

namespace diablo4::env
{
/// The maps nearly every env graph reads, each at its UV. A graph with more maps
/// embeds it in a struct of its own; a layout that has no such map leaves it unset.
public struct Uvs
{
    /// The albedo's; the other standard maps' too where StandardTextureUVType is 0.
    public float2 albedo;
    /// The occlusion's where OverrideAOUVSet picks its second set (AoUvSet.Second).
    public float2 aoSecond;
    /// The occlusion's where OverrideAOUVSet picks its third set (AoUvSet.Third).
    public float2 aoThird;
    /// The world dye's mask.
    public float2 dyeMask;
    /// The emissive map's.
    public float2 emissive;

    /// The standard maps' UV (roughness, metal, normal and the occlusion's first set):
    /// the albedo's where StandardTextureUVType is 0, else none.
    public float2 standard() { return mat(StandardTextureUVType) == UvSet.First ? albedo : float2(0.0, 0.0); }

    /// The occlusion's UV for the standard maps' @p mapsUv.
    public float2 occlusion(float2 mapsUv) { return occlusionUv(mapsUv, aoThird, aoSecond); }
}

/// A prop's maps on three consecutive interpolants: the albedo and the occlusion's
/// second set, the occlusion's third set and the dye's mask, the emissive map.
public Uvs propUvs(float4 set0, float4 set1, float4 set2)
{
    Uvs u;
    split(set0, u.albedo, u.aoSecond);
    split(set1, u.aoThird, u.dyeMask);
    u.emissive = set2.xy;
    return u;
}

/// The maps that each have an interpolant of their own, which they read where
/// StandardTextureUVType is not 0 (where it is 0, the albedo's UV serves them all).
public struct OwnUvs
{
    public Uvs maps;
    public float2 ao, normal, roughness, metal;

    /// @p own where StandardTextureUVType is not 0, else the albedo's UV.
    public float2 pick(float2 own) { return mat(StandardTextureUVType) == UvSet.First ? maps.albedo : own; }
}

/// The sub-normalized props' own sets on four interpolants: metal and albedo, the
/// occlusion's own and its second set, its third set and the normal, the dye's mask
/// and the roughness.
public OwnUvs subUvs(float4 set0, float4 set1, float4 set2, float4 set3)
{
    OwnUvs u;
    split(set0, u.metal, u.maps.albedo);
    split(set1, u.ao, u.maps.aoSecond);
    split(set2, u.maps.aoThird, u.normal);
    split(set3, u.maps.dyeMask, u.roughness);
    return u;
}

/// The scenes' own sets on three interpolants: metal and the occlusion's own, the
/// albedo and the occlusion's third set, its second set and the normal. The dye's
/// mask, the roughness and the emissive map sit where each program puts them.
public OwnUvs sceneOwnUvs(float4 set0, float4 set1, float4 set2)
{
    OwnUvs u;
    split(set0, u.metal, u.ao);
    split(set1, u.maps.albedo, u.maps.aoThird);
    split(set2, u.maps.aoSecond, u.normal);
    return u;
}

/// The dyed scenes' maps on four interpolants: sceneOwnUvs on the first three, then
/// the dye's mask and the roughness.
public OwnUvs sceneDyedUvs(float4 set0, float4 set1, float4 set2, float4 set3)
{
    OwnUvs u = sceneOwnUvs(set0, set1, set2);
    split(set3, u.maps.dyeMask, u.roughness);
    return u;
}

/// The translucent scenes' maps: their own sets and the translucency map's.
public struct SceneTranslucentUvs
{
    public OwnUvs own;
    public float2 translucency;
}

/// The translucent scenes' maps on five interpolants: sceneOwnUvs on the first three,
/// then the translucency map and the dye's mask, then the roughness.
public SceneTranslucentUvs sceneTranslucentUvs(float4 set0, float4 set1, float4 set2, float4 set3, float4 set4)
{
    SceneTranslucentUvs u;
    u.own = sceneOwnUvs(set0, set1, set2);
    split(set3, u.translucency, u.own.maps.dyeMask);
    u.own.roughness = set4.xy;
    return u;
}

/// The translucent props' maps: the standard ones and the translucency map's.
public struct TranslucentUvs
{
    public Uvs maps;
    public float2 translucency;
}

/// The translucent props' maps on three consecutive interpolants: the translucency
/// map and the albedo, the occlusion's second and third sets, the dye's mask and
/// the emissive map.
public TranslucentUvs translucentUvs(float4 set0, float4 set1, float4 set2)
{
    TranslucentUvs u;
    split(set0, u.translucency, u.maps.albedo);
    split(set1, u.maps.aoSecond, u.maps.aoThird);
    split(set2, u.maps.dyeMask, u.maps.emissive);
    return u;
}
} // namespace diablo4::env

/// Where a prop's three UV sets start: a vertex animation's own interpolants push
/// them up from TEXCOORD7.
public interface IPropLayout
{
    static env::Uvs uvs(Interpolants i);
}

public struct PropLayoutAt7 : IPropLayout
{
    public static env::Uvs uvs(Interpolants i) { return env::propUvs(i.texcoord7(), i.texcoord8(), i.texcoord9()); }
}

public struct PropLayoutAt8 : IPropLayout
{
    public static env::Uvs uvs(Interpolants i) { return env::propUvs(i.texcoord8(), i.texcoord9(), i.texcoord10()); }
}

public struct PropLayoutAt9 : IPropLayout
{
    public static env::Uvs uvs(Interpolants i) { return env::propUvs(i.texcoord9(), i.texcoord10(), i.texcoord11()); }
}

public struct PropLayoutAt10 : IPropLayout
{
    public static env::Uvs uvs(Interpolants i) { return env::propUvs(i.texcoord10(), i.texcoord11(), i.texcoord12()); }
}

public struct PropLayoutAt11 : IPropLayout
{
    public static env::Uvs uvs(Interpolants i) { return env::propUvs(i.texcoord11(), i.texcoord12(), i.texcoord13()); }
}

/// The translucent props' maps on TEXCOORD7-9 (env::translucentUvs).
public struct PropTranslucentLayout
{
    public static env::TranslucentUvs uvs(Interpolants i)
    {
        return env::translucentUvs(i.texcoord7(), i.texcoord8(), i.texcoord9());
    }
};

/// The actors' PBR maps, each on its own set, and the maps some programs add: a dissolve's
/// map and its noise or mask, an erode's frame, a second albedo and the translucency's.
public struct ActorPbrUvs
{
    public float2 metal, albedo, ao, normal, emissive, roughness;
    public float2 dissolve, dissolveNoise, frame, secondAlbedo, translucency;

    /// Metal and the albedo on @p s0, the occlusion and the normal on @p s1, the emissive and the roughness on @p s2.
    public static ActorPbrUvs pairs(float4 s0, float4 s1, float4 s2)
    {
        ActorPbrUvs u;
        split(s0, u.metal, u.albedo);
        split(s1, u.ao, u.normal);
        split(s2, u.emissive, u.roughness);
        return u;
    }
    /// `actor_opaque_pbr`'s, from TEXCOORD7; Duriel's intro's one register on.
    public static ActorPbrUvs standard(Interpolants i) { return pairs(i.texcoord7(), i.texcoord8(), i.texcoord9()); }
    public static ActorPbrUvs at8(Interpolants i) { return pairs(i.texcoord8(), i.texcoord9(), i.texcoord10()); }
    /// `_alphatest_dissolve`'s: the dissolve's mask and map on TEXCOORD9, before the emissive's.
    public static ActorPbrUvs dissolved(Interpolants i)
    {
        ActorPbrUvs u = pairs(i.texcoord7(), i.texcoord8(), i.texcoord10());
        split(i.texcoord9(), u.dissolveNoise, u.dissolve);
        return u;
    }
    /// `_erode`'s: the frame first, then the PBR maps one pair on.
    public static ActorPbrUvs eroded(Interpolants i)
    {
        ActorPbrUvs u;
        split(i.texcoord7(), u.frame, u.metal);
        split(i.texcoord8(), u.albedo, u.ao);
        split(i.texcoord9(), u.normal, u.emissive);
        u.roughness = i.texcoord10().xy;
        return u;
    }
    /// Andariel's: the dissolve's map where the occlusion's would be, after the normal.
    public static ActorPbrUvs andariel(Interpolants i)
    {
        ActorPbrUvs u;
        split(i.texcoord7(), u.metal, u.albedo);
        split(i.texcoord8(), u.normal, u.dissolve);
        split(i.texcoord9(), u.emissive, u.roughness);
        return u;
    }
    /// Andariel's under the character dissolve: no occlusion nor dissolve map, from TEXCOORD8.
    public static ActorPbrUvs andarielDissolve(Interpolants i)
    {
        ActorPbrUvs u;
        split(i.texcoord8(), u.metal, u.albedo);
        split(i.texcoord9(), u.normal, u.emissive);
        u.roughness = i.texcoord10().xy;
        return u;
    }
    /// The corrupted goatman's: the translucency's first, a second albedo and a corruption map.
    public static ActorPbrUvs goatman(Interpolants i)
    {
        ActorPbrUvs u;
        split(i.texcoord7(), u.translucency, u.albedo);
        split(i.texcoord8(), u.ao, u.secondAlbedo);
        split(i.texcoord9(), u.normal, u.dissolve);
        split(i.texcoord10(), u.emissive, u.roughness);
        return u;
    }
};
