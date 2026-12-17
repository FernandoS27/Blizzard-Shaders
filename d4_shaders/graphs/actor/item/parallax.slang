// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' parallax iridescence (`item_opaque_parallax_iridescent` and the alpha-tested
// `_stone`): the item's surface under the hero's parallax iridescence.

#include "prelude.slangh"
__include "graphs/actor/item/item";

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

struct ItemParallaxUvs
{
    float2 noise1, noise2, distortion, mask, opacity;
    [ForceInline] __init(Interpolants i)
    {
        noise1 = i.texcoord11().zw;
        noise2 = i.texcoord12().zw;
        distortion = i.texcoord13().zw;
        mask = i.texcoord16().xy;
        opacity = i.texcoord19().xy;
    }
};

/// The item, its iridescent layer's distortion on 13's zw, the alpha noises on 11's and
/// 12's zw and the mask on 16's xy; the vertex fade weighed by a mask.
public struct ItemParallax : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemParallaxUvs uv = ItemParallaxUvs(i);
        actor::Surface s = ItemOpaque<ItemLayoutParallax, ItemOpacityAlbedo, ItemShadingParallax>.evaluate(i);
        actor::Pixel px = actor::Pixel(i);
        actor::parallaxIridescence(s, s.albedo, px.viewVec, s.viewNormal, normalize(s.viewNormal), uv.distortion,
                                   uv.noise1, uv.noise2, uv.mask, i);
        s.visible = sampleMap(actor::opacityMap, uv.opacity).x * i.color0().x >= ditherThreshold(i.position().xy);
        return s;
    }
};
