// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' VFX layer (`item_opaque_vfxLayer`): the item surface, its emissive colour
// replaced by the heroes' VFX layer (graphs/actor/hero/vfx.slang), which colours the albedo
// and lends the emission its noise.

#include "prelude.slangh"

struct ItemVfxLayerUvs
{
    float2 metal, albedo, ao, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, albedo);
        split(i.texcoord11(), ao, normal);
        split(i.texcoord12(), detail1, detail2);
        split(i.texcoord14(), detail3, dyeMask);
    }
};

/// The item surface with the VFX layer: the layer's colour on the albedo by its colour lerp,
/// its emission over the emissive mask's by its emissive lerp (the two weights each in the
/// other's float order from the heroes'). The third set (TEXCOORD14) and the dye mask move
/// past TEXCOORD13.
public struct ItemVfxLayer : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemVfxLayerUvs uv = ItemVfxLayerUvs(i);
        actor::Pixel px = actor::Pixel(i);

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidSecondStepwise(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        // The layer, its colour's and its emission's weights.
        HeroVfxLayerNode layer = HeroVfxLayerNode.make(px.uv0, px.objectPos);
        float mask = layer.mask;
        float colorLerp = mat(ChrVfxLayerColorLerp), emLerp = mat(ChrVfxLayerEmissiveLerp);
        float colorWeight =
            colorLerp * (((mask - (mask * 2.0) * colorLerp) + mad(colorLerp, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        float emWeight =
            ((mask - (emLerp * 2.0) * mask) + (1.0 - mask) * mad(emLerp, 2.0, -1.0)) * emLerp + (emLerp * 2.0) * mask;

        // Emission: the mask (optionally sharpened), toward the layer's noise through its map.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float sharpened = actor::emissiveSharpen(emMask);
        float maskEm = sharpened * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * layer.emNoise) * layer.emissiveMap();

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the layer's colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, layer.color, colorWeight);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = ((blood.emissionScale() * lerp(maskEm, layerEm, emWeight) + glow) +
                          hit.emission() + lumaRec709(actor::highlightColor()) * highlightFresnel) /
                         viewExposure();
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
