// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hero VFX layer with its emissive mask sharpened (`hero_opaque_vfxLayer`), its maps
// on other interpolants than the `_vertAnim_noise_directional` one.

#include "prelude.slangh"
__include "graphs/actor/hero/vfx";

struct HeroVfxLayerSharpenUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord14(), detail1, detail2);
        detail3 = i.texcoord15().zw;
        dyeMask = i.texcoord16().xy;
    }
};

/// Metal and albedo in TEXCOORD12's xy and 13's xy, the normal in 13's zw, AO in 12's zw;
/// detail sets 1 and 2 in 14, set 3 in 15's zw and the dye mask in 16's xy.
public struct HeroVfxLayerSharpen<A : IHeroVfxAlpha> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroVfxLayerSharpenUvs uv = HeroVfxLayerSharpenUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvNormal = uv.normal, uvAo = uv.ao;
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it (the second
        // stepwise too where the layer goes under the dye).
        float3 baseN = unpackNormal(sampleMap(normal, uvNormal).xy);
        float3 n = A.layerUnderDye() ? sets.laidStepwise(baseN) : sets.laidLastStepwise(baseN);

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvAo).x;

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(px.uv0, px.objectPos);
        float mask = layer.mask, noise1 = layer.noise1, noise2 = layer.noise2;
        float3 layerColor = layer.color;
        float colorWeight = layer.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, under, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = layer.emWeight, emNoise = layer.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * layer.emissiveMap();
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        emMask = matOn(UseSharpen) ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                       : emMask;
        float emTerm = lerp(emMask * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm, emWeight);

        float roughDetail = A.layerUnderDye() ? saturate(((sets.rough1() + sets.rough2()) + dye.roughness) + sets.rough3())
                                              : sets.roughnessMount(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(under);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        actor::Rim rim = actor::Rim(actor::rimGlow(nvFrostedUnit, height));
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = rim.over(lit);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, blood.emissionScale() * emTerm + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = A.alpha(sampleMap(albedo, uv.albedo).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
