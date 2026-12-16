// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hero VFX layer with its emissive mask sharpened (`hero_opaque_vfxLayer`), its maps
// on other interpolants than the `_vertAnim_noise_directional` one.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD12's xy and 13's xy, the normal in 13's zw, AO in 12's zw;
/// detail sets 1 and 2 in 14, set 3 in 15's zw and the dye mask in 16's xy.
public struct HeroVfxLayerSharpen<A : IHeroVfxAlpha> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvC = i.texcoord14(),
               uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float2 uvNormal = i.texcoord13().zw, uvAo = i.texcoord12().zw;
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it (the second
        // stepwise too where the layer goes under the dye).
        float3 baseN = d4UnpackNormal(d4Sample(normal, uvNormal).xy);
        float3 n = A.layerUnderDye() ? sets.laidStepwise(baseN) : sets.laidLastStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvAo).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        HeroVfxLayerNode layer = HeroVfxLayerNode.make(uv0, obj);
        float mask = layer.mask, noise1 = layer.noise1, noise2 = layer.noise2;
        float3 layerColor = layer.color;
        float colorWeight = layer.colorWeight;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        float3 under = A.layerUnderDye() ? lerp(albedoMap, layerColor, colorWeight) : albedoMap;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, under, d4Sample(roughness, uv0.xy).x);

        // Emission: the layer's noise through its map, over the emissive mask.
        float emWeight = layer.emWeight, emNoise = layer.emNoise;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float layerEm = (mat(ChrVfxLayerEmissiveMultiplier) * emNoise) * layer.emissiveMap();
        float emMask = d4Sample(tex86, uvEm).x;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        emMask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                       : emMask;
        float emTerm = lerp(emMask * mat(ChrVfxLayerEmissiveTextureMultiplier), layerEm, emWeight);

        float roughDetail = A.layerUnderDye() ? saturate(((sets.rough1() + sets.rough2()) + dye.roughness) + sets.rough3())
                                              : sets.roughnessMount(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 base = dye.over(under);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 color = A.layerUnderDye() ? base : lerp(base, layerColor, colorWeight);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * emTerm + hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = A.alpha(d4Sample(albedo, uvA.zw).w, mask, emNoise, noise1, noise2, i);
        return s;
    }
};
