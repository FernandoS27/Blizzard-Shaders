// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' parallax iridescence (`item_opaque_parallax_iridescent` and the alpha-tested
// `_stone`): the item's surface under the hero's parallax iridescence.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and albedo on 11's and 12's xy, the normal on 13's, AO on 16's zw; the detail
/// sets on 17 and 18 (the dye mask on 18's xy); the emissive maps on 14 and 15; the
/// vertex fade's mask on 19.
public struct ItemLayoutParallax : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(float4(i.texcoord11().xy, i.texcoord12().xy), float4(i.texcoord16().zw, i.texcoord13().xy),
                       i.texcoord17(), float4(i.texcoord18().zw, i.texcoord18().xy), i.texcoord19().xy,
                       i.texcoord14().xy, i.texcoord15().zw);
    }
};

/// The hostile glow in the cloth's order.
public struct ItemShadingParallax : IItemShading
{
    public static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, Interpolants i) { return lit; }
    public static float emission(float emission, float rim2) { return (actor::pvpTint() * rim2) * mat(PvPGlowIntensity) + emission; }
};

/// The item, its iridescent layer's distortion on 13's zw, the alpha noises on 11's and
/// 12's zw and the mask on 16's xy; the vertex fade weighed by a mask.
public struct ItemParallax : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Surface s = ItemOpaque<ItemLayoutParallax, ItemOpacityAlbedo, ItemShadingParallax>.evaluate(i);
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        actor::parallaxIridescence(s, s.albedo, viewVec, s.viewNormal, normalize(s.viewNormal), i.texcoord13().zw,
                              i.texcoord11().zw, i.texcoord12().zw, i.texcoord16().xy, i);
        s.visible = sampleMap(tex87, i.texcoord19().xy).x * i.color0().x >= ditherThreshold(i.position().xy);
        return s;
    }
};
