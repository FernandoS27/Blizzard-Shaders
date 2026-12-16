// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' second emissive mask (`monster_opaque_emissiveUV1` and its alpha
// test): the skin's surface without a subsurface, its emissive mask a product of two
// masks and the vertex's TEXCOORD17.x.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The emissive masks' sampler (its register per slot, from the translator).
#ifndef D4_S_emissiveMaskSampler
#define D4_S_emissiveMaskSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_emissiveMaskSampler, 2)]]
#endif
SamplerState emissiveMaskSampler : register(D4_S_emissiveMaskSampler);

/// Metal and albedo in TEXCOORD11, AO and the normal in 12, the emissive map in 14's xy
/// and its colour in 15's xy.
public struct MonsterLayoutEmissiveUv1 : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.ao = i.texcoord12().xy;
        u.normal = i.texcoord12().zw;
        u.emissive = i.texcoord14().xy;
        u.emissiveColor = i.texcoord15().xy;
        return u;
    }
};

/// The vertex mask in TEXCOORD10.z, the frost everywhere, the roughness on TEXCOORD16's
/// xy; the emissive mask on TEXCOORD13 by "zSwitch UVsets Emissive", times the second on
/// 14's or 15's zw by its "2".
public struct MonsterSkinEmissiveUv1 : IMonsterSkinVariant
{
    public static float vertexMask(Interpolants i) { return i.texcoord10().z; }
    public static float emissiveMask(float4 uv0, Interpolants i)
    {
        float2 uv2 = mat(ZSwitchUVsetsEmissive2) == UvSet.Second ? i.texcoord15().zw : i.texcoord14().zw;
        float2 uv1 = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord13().zw : i.texcoord13().xy;
        return (sampleMapWith(tex202, emissiveMaskSampler, uv2).x * i.texcoord17().x) *
               sampleMapWith(tex86, emissiveMaskSampler, uv1).x;
    }
    public static float frost(float frost, MonsterUvs uv) { return frost; }
    public static float2 roughnessUv(float4 uv0, Interpolants i) { return i.texcoord16().xy; }
};
