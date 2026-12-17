// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' second emissive mask (`monster_opaque_emissiveUV1` and its alpha
// test): the skin's surface without a subsurface, its emissive mask a product of two
// masks and the vertex's TEXCOORD17.x.

#include "prelude.slangh"
__include "graphs/actor/monster/skin";

/// Metal and albedo in TEXCOORD11, AO and the normal in 12, the emissive map in 14's xy
/// and its colour in 15's xy.
public struct MonsterLayoutEmissiveUv1 : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.metal, u.maps.albedo);
        split(i.texcoord12(), u.maps.ao, u.maps.normal);
        u.maps.emissive = i.texcoord14().xy;
        u.maps.emissiveColor = i.texcoord15().xy;
        return u;
    }
};

struct MonsterSkinEmissiveUv1Uvs
{
    float vertexMask, emissive2Amount;
    float2 emissiveMask, emissiveMaskSecond, emissive2, emissive2Second, roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord13(), emissiveMask, emissiveMaskSecond);
        emissive2 = i.texcoord14().zw;
        emissive2Second = i.texcoord15().zw;
        roughness = i.texcoord16().xy;
        emissive2Amount = i.texcoord17().x;
    }
};

/// The vertex mask in TEXCOORD10.z, the frost everywhere, the roughness on TEXCOORD16's
/// xy; the emissive mask on TEXCOORD13 by "zSwitch UVsets Emissive", times the second on
/// 14's or 15's zw by its "2".
public struct MonsterSkinEmissiveUv1 : IMonsterSkinVariant
{
    public static float vertexMask(Interpolants i) { return MonsterSkinEmissiveUv1Uvs(i).vertexMask; }
    public static float emissiveMask(float4 uv0, Interpolants i)
    {
        MonsterSkinEmissiveUv1Uvs uv = MonsterSkinEmissiveUv1Uvs(i);
        float2 uv2 = mat(ZSwitchUVsetsEmissive2) == UvSet.Second ? uv.emissive2Second : uv.emissive2;
        float2 uv1 = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv.emissiveMaskSecond : uv.emissiveMask;
        return (sampleMapWith(actor::emissive2Map, emissiveMaskSampler, uv2).x * uv.emissive2Amount) *
               sampleMapWith(emissiveMaskMap, emissiveMaskSampler, uv1).x;
    }
    public static float frost(float frost, MonsterUvs uv) { return frost; }
    public static float2 roughnessUv(float4 uv0, Interpolants i) { return MonsterSkinEmissiveUv1Uvs(i).roughness; }
};
