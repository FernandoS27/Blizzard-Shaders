// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' colour noise (`hero_opaque_colorNoise_emissive_vertanim_pulse` and its
// alpha test): the hero's surface with the mounts' distorted noise laid over it under
// the vertex colour's mask, and only the mask emitting.

#include "prelude.slangh"

struct HeroColorNoiseUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask, emissive, emissiveColor;
    float3 vanimOffset;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord15(), detail1, detail2);
        split(i.texcoord16(), detail3, dyeMask);
        emissive = i.texcoord17().xy;
        emissiveColor = i.texcoord18().xy;
        vanimOffset = i.texcoord19().xyz;
    }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 15, set 3
/// and the dye mask in 16, the emissive map in 17's xy and its colour map in 18's xy; the
/// noise's mask in COLOR0's w and the vertex animation's offset in TEXCOORD19.
public struct HeroColorNoise : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroColorNoiseUvs uv = HeroColorNoiseUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;
        float noiseMask = i.color0().w;

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortXy = toSigned(sampleMap(actor::colorNoiseDistortionMap,
                                    matTexTransform(D4_MATTEX_CNOISE_DISTORTION,
                                                    actor::colorNoiseUv(px.uv0, px.objectPos))).xy);
        float2 uvNoise = actor::colorNoiseUv(px.uv0, px.objectPos);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                               (distortXy.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float influence5 = mat(Normal5Influence) * noiseMask;
        float2 normal5Xy = toSigned(sampleMap(actor::noiseNormalMap, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy);
        float2 mapXy = toSigned(sampleMap(normal, uv.normal).xy);
        float normal5Z = normalZ(normal5Xy);
        float mapZ = normalZ(mapXy);
        float2 baseXy = (normal5Xy - mapXy) * influence5 + mapXy;
        float baseZ = (normal5Z - mapZ) * influence5 + mapZ;
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The noise, and its layer: the vertex colour's mask leant toward the animation's reach.
        float noise = sampleMapWith(actor::colorNoiseMap, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 vanimOffset = uv.vanimOffset;
        float reach = sqrt((vanimOffset.y * vanimOffset.y + vanimOffset.x * vanimOffset.x) + vanimOffset.z * vanimOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        float3 gradient = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(sampleMap(albedo, uv.albedo).xyz, gradient, layer);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // The mask leant toward the noise: it emits as it is, and colours sharpened.
        float emitted =
            lerp(sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x,
                 mat(EmissiveAddMultiplier) * noise, layer);
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emitted);
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        // The override colour on the rim.
        float overWeight = actor::rimOverrideWeight(actor::rimShape(nvFrostedUnit, height), height);

        actor::Surface s;
        s.albedo = lerp(lit, actor::overrideColor().xyz, overWeight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = emitted;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
