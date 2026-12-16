// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' VFX layer (`item_opaque_vfxLayer`): the item surface, its emissive colour
// replaced by the heroes' VFX layer (graphs/actor_hero_vfx.slang), which colours the albedo
// and lends the emission its noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The item surface with the VFX layer: the layer's colour on the albedo by its colour lerp,
/// its emission over the emissive mask's by its emissive lerp (the two weights each in the
/// other's float order from the heroes'). The third set (TEXCOORD14) and the dye mask move
/// past TEXCOORD13.
public struct ItemVfxLayer : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvAoNormal = i.texcoord11(), uvDetails = i.texcoord12(), uvDetails2 = i.texcoord14();

        D4DetailSets sets = D4DetailSets(uvDetails2.zw, uvDetails.xy, uvDetails.zw, uvDetails2.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidSecondStepwise(d4UnpackNormal(d4Sample(normal, uvAoNormal.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The layer, its colour's and its emission's weights.
        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);
        float mask = layer.mask;
        float colorLerp = mat(ChrVfxLayerColorLerp), emLerp = mat(ChrVfxLayerEmissiveLerp);
        float colorWeight =
            colorLerp * (((mask - (mask * 2.0) * colorLerp) + mad(colorLerp, 2.0, -1.0) * (1.0 - mask)) + mask * 2.0);
        float emWeight =
            ((mask - (emLerp * 2.0) * mask) + (1.0 - mask) * mad(emLerp, 2.0, -1.0)) * emLerp + (emLerp * 2.0) * mask;

        // Emission: the mask (optionally sharpened), toward the layer's noise through its map.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float sharpened = d4EmissiveSharpen(emMask);
        float maskEm = sharpened * mat(ChrVfxLayerEmissiveTextureMultiplier);
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * layer.emNoise) * layer.emissiveMap();

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalMap = d4Sample(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nvUnit = normalize(nv);
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        // Albedo: toward the layer's colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(d4Sample(albedo, uvBase.zw).xyz, layer.color, colorWeight);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = ((d4BloodEmissionScale(blood) * lerp(maskEm, layerEm, emWeight) + glow) +
                          hit.emission() + d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = sets.roughness(d4Sample(roughness, uv0.xy).x);
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, uvAoNormal.xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rimSq * d4PvpTint() + emission;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uvBase.zw).w;
        return s;
    }
};
