// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' VFX layer (`item_opaque_vfxLayer`): the item surface, its emissive colour
// replaced by the heroes' VFX layer (graphs/actor_hero_vfx.slang), which colours the albedo
// and lends the emission its noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The item surface with the VFX layer: the layer's colour on the albedo by its colour lerp,
/// its emission over the emissive mask's by its emissive lerp (the two weights each in the
/// other's float order from the heroes'). The third set (TEXCOORD14) and the dye mask move
/// past TEXCOORD13.
public struct ItemVfxLayer : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvAoNormal = i.texcoord11(), uvDetails = i.texcoord12(), uvDetails2 = i.texcoord14();

        actor::DetailSets sets = actor::DetailSets(uvDetails2.zw, uvDetails.xy, uvDetails.zw, uvDetails2.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidSecondStepwise(unpackNormal(sampleMap(normal, uvAoNormal.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The layer, its colour's and its emission's weights.
        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, objectPos);
        float mask = layer.mask;
        float colorLerp = mat(ChrVfxLayerColorLerp), emLerp = mat(ChrVfxLayerEmissiveLerp);
        float colorWeight =
            colorLerp * (((mask - (mask * 2.0) * colorLerp) + mad(colorLerp, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        float emWeight =
            ((mask - (emLerp * 2.0) * mask) + (1.0 - mask) * mad(emLerp, 2.0, -1.0)) * emLerp + (emLerp * 2.0) * mask;

        // Emission: the mask (optionally sharpened), toward the layer's noise through its map.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;
        float sharpened = actor::emissiveSharpen(emMask);
        float maskEm = sharpened * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * layer.emNoise) * layer.emissiveMap();

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the layer's colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(sampleMap(albedo, uvBase.zw).xyz, layer.color, colorWeight);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = ((blood.emissionScale() * lerp(maskEm, layerEm, emWeight) + glow) +
                          hit.emission() + lumaRec709(actor::highlightColor()) * highlightFresnel) /
                         readExposure(tex151, exposureSampler);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uvAoNormal.xy).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvBase.zw).w;
        return s;
    }
};
