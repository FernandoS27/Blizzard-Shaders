// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' colour noise (`mount_opaque_colorNoise_emissive` and its dithered blur):
// the mount's surface with a distorted noise laid over it under a mask, colouring the
// albedo through a gradient, lifting the emissive mask and bending the base normal
// toward a fifth normal map.

#include "prelude.slangh"

struct MountColorNoiseUvs
{
    float vertexMask;
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask, emissive, emissiveColor, noiseMask;
    float3 animOffset;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord15(), detail1, detail2);
        split(i.texcoord16(), detail3, dyeMask);
        emissive = i.texcoord17().xy;
        split(i.texcoord18(), emissiveColor, noiseMask);
        animOffset = i.texcoord19().xyz;
    }
};

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 15, set 3
/// and the dye mask in 16, the emissive map in 17's xy, its colour map in 18's xy and the
/// noise's mask in 18's zw; the vertex animation's offset in 19.
public struct MountColorNoise<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountColorNoiseUvs uv = MountColorNoiseUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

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

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The noise, and its mask: the mask map leant toward the vertex animation's reach.
        float noise = sampleMapWith(actor::colorNoiseMap, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 animOffset = uv.animOffset;
        float reach = sqrt((animOffset.y * animOffset.y + animOffset.x * animOffset.x) + animOffset.z * animOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        // The dye: as the hero's.
        float3 gradient = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(sampleMap(albedo, uv.albedo).xyz, gradient, layer);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the mask leant toward the noise, the fresnel-weighted map and the colour.
        float mask =
            lerp(sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x,
                 mat(EmissiveAddMultiplier) * noise, layer);
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, uv.emissive) + glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(0.0, i);
        return s;
    }
};
