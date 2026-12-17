// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monster's UV layout and its policies, which bosses, companions, NPCs, IGC characters
// and mounts follow too.

#include "prelude.slangh"

/// Where a monster variant's maps sit among its interpolants.
public struct MonsterUvs
{
    public actor::Uvs maps;
    public float2 subsurface, translucency;
    /// The dissolve's noise (the layered one's mask) and swipe maps.
    public float2 dissolveNoise, dissolveSwipe;
};

public interface IMonsterLayout
{
    static MonsterUvs uvs(Interpolants i);
}

/// The skin's translucency: the translucency map, kept above a floor, tints the hero
/// translucency colour where the subsurface mask is set.
public struct MonsterTranslucency<L : IMonsterLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(actor::translucencyMap, L.uvs(i).translucency).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).subsurface).x > 0.5; }
};

/// What a monster's alpha test compares, and what its dissolve lays over the bloodied
/// colour and adds to the emission.
public interface IMonsterOpacity
{
    static float alpha(float albedoAlpha, MonsterUvs uv, Interpolants i);
    static float3 color(float3 bloodied, MonsterUvs uv);
    static float emission(float emission, MonsterUvs uv);
}

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the dissolve wraps around the bounds.
public struct MonsterLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.ao);
        split(i.texcoord13(), u.maps.emissive, u.maps.albedo);
        split(i.texcoord14(), u.maps.normal, u.maps.emissiveColor);
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// Metal and the subsurface mask in TEXCOORD12, albedo and AO in 13, the normal and
/// the translucency in 14, the emissive maps in 15.
public struct MonsterLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord12(), u.maps.metal, u.subsurface);
        split(i.texcoord13(), u.maps.albedo, u.maps.ao);
        split(i.texcoord14(), u.maps.normal, u.translucency);
        split(i.texcoord15(), u.maps.emissive, u.maps.emissiveColor);
        // The dissolve wraps around the bounds.
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// Metal and the emissive map in TEXCOORD12, AO and albedo in 13, the normal and the
/// emissive colour in 14.
public struct PetLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = MonsterLayoutOpaque.uvs(i);
        u.maps.emissive = i.texcoord12().zw;
        u.maps.ao = i.texcoord13().xy;
        return u;
    }
};
