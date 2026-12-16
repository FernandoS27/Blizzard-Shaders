// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' two emissive masks (`monster_opaque_twoEmissive`, its alpha test): the
// dissolve's surface, translucent throughout, its frost off the subsurface.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD11, AO and the subsurface mask in 12, the normal and the
/// first mask in 13, the translucency and the emissive map in 14, the second mask and
/// the emissive colour in 15.
public struct MonsterLayoutTwoEmissive : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.ao = i.texcoord12().xy;
        u.subsurface = i.texcoord12().zw;
        u.normal = i.texcoord13().xy;
        u.translucency = i.texcoord14().xy;
        u.emissive = i.texcoord14().zw;
        u.emissiveColor = i.texcoord15().zw;
        return u;
    }
};

/// The vertex mask in TEXCOORD10; the frost off the subsurface; the emissive mask the
/// two masks multiplied or added as the blend mode says, the first by the multiplier.
public struct MonsterFrontTwoEmissive : IMonsterFront
{
    public static float vertexMask(Interpolants i) { return i.texcoord10().z; }
    public static float frost(float frost, MonsterUvs uv)
    {
        return (frost * (1.0 - sampleMap(tex145, uv.subsurface).x)) * actor::surfaceState().y;
    }
    public static float mask(Interpolants i)
    {
        float first = mat(EmissiveMultiplier) * sampleMap(tex86, i.texcoord13().zw).x;
        float second = sampleMap(tex202, i.texcoord15().xy).x * mat(EmissiveMultiplier2);
        return mat(EmissiveBlendMode) == MaskBlend.Multiply ? first * second : first + second;
    }
};
