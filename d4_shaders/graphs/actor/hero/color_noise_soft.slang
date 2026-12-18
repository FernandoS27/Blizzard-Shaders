// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' soft colour noise (`hero_gsoft_colorNoise_emissive`, its alpha test and
// `_vertAnim_noise_directional`): the hero's colour noise with the mounts' mask map, and
// the hero body's emission and rim override.

#include "prelude.slangh"

/// The soft colour noise's places, at first the mounts' (MountColorNoiseUvs's).
public struct HeroSoftNoiseUvs
{
    public float vertexMask;
    public float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask, emissive, emissiveColor, noiseMask;
    public float3 animOffset;
    [ForceInline] public __init(Interpolants i)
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

/// Where a soft colour noise's vertex program puts its places.
public interface IHeroSoftNoiseLayout
{
    static HeroSoftNoiseUvs uvs(Interpolants i);
}

/// The mounts' places.
public struct HeroSoftNoiseMountLayout : IHeroSoftNoiseLayout
{
    public static HeroSoftNoiseUvs uvs(Interpolants i) { return HeroSoftNoiseUvs(i); }
};

/// `_vertAnim_noise_directional`: the vertex noise takes TEXCOORD14's and 15's xy, so
/// the albedo joins the metal in 12, the emissive maps take 14's and 15's zw, the AO
/// 16's xy, the detail sets and the dye mask 17 and 18, the noise's mask 19's xy and
/// the animation's offset 20.
public struct HeroSoftNoiseDirectionalLayout : IHeroSoftNoiseLayout
{
    public static HeroSoftNoiseUvs uvs(Interpolants i)
    {
        HeroSoftNoiseUvs uv = HeroSoftNoiseUvs(i);
        split(i.texcoord12(), uv.metal, uv.albedo);
        uv.emissive = i.texcoord14().zw;
        uv.emissiveColor = i.texcoord15().zw;
        uv.ao = i.texcoord16().xy;
        split(i.texcoord17(), uv.detail1, uv.detail2);
        split(i.texcoord18(), uv.dyeMask, uv.detail3);
        uv.noiseMask = i.texcoord19().xy;
        uv.animOffset = i.texcoord20().xyz;
        return uv;
    }
};

/// HeroColorNoise's surface with the noise's mask in a map (the mount's); the emission
/// over the exposure with the blood's scale, the hit flash and the rim glow, and the
/// override colour on the glowing rim, as HeroBody's; the albedo's alpha through the
/// druid's dissolve where @p D has one.
public struct HeroSoftColorNoise<D : IHeroDissolve, L : IHeroSoftNoiseLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroSoftNoiseUvs uv = L.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;
        float noiseMask = sampleMap(actor::noiseMaskMap, uv.noiseMask).x;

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

        // The noise, and its layer: the mask leant toward the animation's reach.
        float noise = sampleMapWith(actor::colorNoiseMap, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 animOffset = uv.animOffset;
        float reach = sqrt((animOffset.y * animOffset.y + animOffset.x * animOffset.x) + animOffset.z * animOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        float3 gradient = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(sampleMap(albedo, uv.albedo).xyz, gradient, layer);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // The emissive mask leant toward the noise, sharpened.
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
        float4 over = actor::overrideColor();
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float3 highlight = actor::highlight(px.gDotV);
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, em.term() * blood.emissionScale() + hit.emission()) + glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.albedo).w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};
