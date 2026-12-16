// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' other surfaces: the vertex-animated layered dissolve's layout.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `_layeredDissolve_vertAnim`: metal and the swipe's second set in TEXCOORD12, the
/// dissolve's mask and albedo in 13, the normal in 14's zw, the translucency in 16's zw,
/// the emissive maps in 17, the subsurface mask and AO in 19, the swipe's first set in 20.
public struct MonsterLayoutSkinLayeredVertAnim : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.dissolveNoise = i.texcoord13().xy;
        u.albedo = i.texcoord13().zw;
        u.normal = i.texcoord14().zw;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().xy;
        u.emissiveColor = i.texcoord17().zw;
        u.subsurface = i.texcoord19().xy;
        u.ao = i.texcoord19().zw;
        float4 objectPos = i.texcoord7();
        float method = mat(DissolveUVMethod);
        u.dissolveSwipe = method == LayerUv.First ? i.texcoord20().xy
                        : method == LayerUv.Second ? i.texcoord12().zw
                        : actor::boundsCylinderUv(objectPos);
        return u;
    }
};
