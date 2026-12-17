// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' two emissive masks (`monster_opaque_twoEmissive`, its alpha test): the
// dissolve's surface, translucent throughout, its frost off the subsurface.

#include "prelude.slangh"

/// Metal and albedo in TEXCOORD11, AO and the subsurface mask in 12, the normal and the
/// first mask in 13, the translucency and the emissive map in 14, the second mask and
/// the emissive colour in 15.
public struct MonsterLayoutTwoEmissive : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.metal, u.maps.albedo);
        split(i.texcoord12(), u.maps.ao, u.subsurface);
        u.maps.normal = i.texcoord13().xy;
        split(i.texcoord14(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord15().zw;
        return u;
    }
};

struct MonsterFrontTwoEmissiveUvs
{
    float vertexMask;
    float2 emissiveMask, emissive2;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        emissiveMask = i.texcoord13().zw;
        emissive2 = i.texcoord15().xy;
    }
};

/// The vertex mask in TEXCOORD10; the frost off the subsurface; the emissive mask the
/// two masks multiplied or added as the blend mode says, the first by the multiplier.
public struct MonsterFrontTwoEmissive : IMonsterFront
{
    public static float vertexMask(Interpolants i) { return MonsterFrontTwoEmissiveUvs(i).vertexMask; }
    public static float frost(float frost, MonsterUvs uv)
    {
        return (frost * (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x)) * actor::surfaceState().y;
    }
    public static float mask(Interpolants i)
    {
        MonsterFrontTwoEmissiveUvs uv = MonsterFrontTwoEmissiveUvs(i);
        float first = mat(EmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        float second = sampleMap(actor::emissive2Map, uv.emissive2).x * mat(EmissiveMultiplier2);
        return mat(EmissiveBlendMode) == MaskBlend.Multiply ? first * second : first + second;
    }
};
