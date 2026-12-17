// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' unique wings (`item_opaque_pbr_unique_wings`): the item surface with the
// mounts' colour noise (graphs/actor/mount/color_noise.slang) laid over it under a mask:
// the noise colours the albedo through a gradient, lifts the emissive mask and bends the
// base normal toward a fifth normal map.

#include "prelude.slangh"

struct ItemUniqueWingsUvs
{
    float2 metal, albedo, normal, emissive, emissiveColor, ao, detail1, detail2, dyeMask, detail3, opacity;
    float2 noiseMask;
    float3 animOffset;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, albedo);
        normal = i.texcoord11().zw;
        emissive = i.texcoord12().xy;
        split(i.texcoord13(), emissiveColor, ao);
        detail1 = i.texcoord14().zw;
        split(i.texcoord15(), detail2, dyeMask);
        split(i.texcoord16(), detail3, opacity);
        noiseMask = i.texcoord17().xy;
        animOffset = i.texcoord18().xyz;
    }
};

/// Metal and albedo in TEXCOORD10, the normal in 11's zw, the emissive map in 12's xy, its
/// colour and AO in 13, detail sets 1 and 2 in 14's zw and 15's xy (the dye mask in 15's
/// zw), set 3 and the opacity mask in 16, the noise's mask in 17's xy; the vertex
/// animation's offset in 18.
public struct ItemUniqueWings : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemUniqueWingsUvs uv = ItemUniqueWingsUvs(i);
        actor::Pixel px = actor::Pixel(i);

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortion =
            toSigned(sampleMap(actor::colorNoiseDistortionMap,
                               matTexTransform(D4_MATTEX_CNOISE_DISTORTION,
                                               actor::colorNoiseUv(px.uv0, px.objectPos))).xy);
        float2 uvNoise = actor::colorNoiseUv(px.uv0, px.objectPos);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                               (distortion.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);
        float noiseMask = sampleMap(actor::noiseMaskMap, uv.noiseMask).x;

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float2 fifthXy = toSigned(sampleMap(actor::noiseNormalMap, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy);
        float2 mapXy = toSigned(sampleMap(normal, uv.normal).xy);
        float fifthZ = normalZ(fifthXy);
        float mapZ = normalZ(mapXy);
        float fifthWeight = mat(Normal5Influence) * noiseMask;
        float2 baseXy = (fifthXy - mapXy) * fifthWeight + mapXy;
        float baseZ = (fifthZ - mapZ) * fifthWeight + mapZ;
        float3 n = DetailNormal(float3(baseXy, baseZ), sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3 viewNormal = mul(n, px.tbn);

        // The noise, and its mask: the mask map leant toward the vertex animation's reach.
        float3 animOffset = uv.animOffset;
        float reach = sqrt((animOffset.y * animOffset.y + animOffset.x * animOffset.x) + animOffset.z * animOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);
        float noise = sampleMapWith(actor::colorNoiseMap, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;

        // Emission: the mask leant toward the noise (optionally sharpened), the
        // fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = lerp(sampleMap(emissiveMaskMap, uvEm).x, noise * mat(EmissiveAddMultiplier), layer);
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float mask = actor::emissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the noise's gradient under its mask, then the emissive colour,
        // blood, the override colour on the rim, the hit flash's tint and colour, and the
        // highlight.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 gradient = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 color = lerp(albedoMap.xyz, gradient, layer);
        color = lerp(color, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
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
        s.alpha = sampleMap(actor::opacityMap, uv.opacity).x * albedoMap.w;
        return s;
    }
};
