// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' other surfaces: the vertex-animated layered dissolve's layout.

#include "prelude.slangh"

/// `_layeredDissolve_vertAnim`: metal and the swipe's second set in TEXCOORD12, the
/// dissolve's mask and albedo in 13, the normal in 14's zw, the translucency in 16's zw,
/// the emissive maps in 17, the subsurface mask and AO in 19, the swipe's first set in 20.
public struct MonsterLayoutSkinLayeredVertAnim : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.maps.metal = i.texcoord12().xy;
        split(i.texcoord13(), u.dissolveNoise, u.maps.albedo);
        u.maps.normal = i.texcoord14().zw;
        u.translucency = i.texcoord16().zw;
        split(i.texcoord17(), u.maps.emissive, u.maps.emissiveColor);
        split(i.texcoord19(), u.subsurface, u.maps.ao);
        float4 objectPos = i.texcoord7();
        float method = mat(DissolveUVMethod);
        u.dissolveSwipe = method == LayerUv.First ? i.texcoord20().xy
                        : method == LayerUv.Second ? i.texcoord12().zw
                        : actor::boundsCylinderUv(objectPos);
        return u;
    }
};
