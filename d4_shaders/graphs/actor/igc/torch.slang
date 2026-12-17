// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_POP_torch_cloth_opaque_pbr`: the IGC character without the procedural blood, a
// fire mask (45) wobbled by a distortion map (107) burning where the dye mask is set.

#include "prelude.slangh"

/// The fire: its map's offset and wobble, its power and gain, the glow's gain, and the
/// flame's colour by the mask.
static const float kTorchFireOffset = 0.4;
static const float kTorchFireWobble = 0.8;
static const float kTorchFirePower = 5.0;
static const float kTorchGlowGain = 20.0;
static const float kTorchFlameRed = 1.4;
static const float kTorchFlameGreen = 0.35;
static const float kTorchFlameBlue = 0.035;

struct IgcTorchClothUvs
{
    float2 metal, ao, albedo, normal, detail1, detail2, detail3, dyeMask, wobble, fire;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, normal);
        split(i.texcoord14(), detail1, detail2);
        split(i.texcoord15(), detail3, dyeMask);
        split(i.texcoord16(), wobble, fire);
    }
};

/// Metal and AO in TEXCOORD12, albedo and normal in 13, the detail sets in 14 and 15.xy,
/// the dye mask in 15.zw, the distortion and the fire in 16.
public struct IgcTorchCloth : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcTorchClothUvs uv = IgcTorchClothUvs(i);
        actor::Pixel px = actor::Pixel(i);
        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));
        float3 viewNormal = mul(n, i.tangentFrame());
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap.xyz, sampleMap(roughness, px.uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dye.color * chrFresnel * mat(CharacterFresnelToggle) + dye.color);

        actor::HitFlash hit = px.hit(viewNormal);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? 0.0 : sampleMap(metal, uv.metal).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float3 lit = actor::darkenAndHighlight(color, death, highlight);
        float glow = actor::emitted(highlight, sampleMap(emissiveMaskMap, uvEm).x + hit.emission());

        // The fire: its mask, wobbled, to the fifth lifted; it burns orange where the dye
        // mask is, by the emissive multiplier.
        float2 wobble = clamp(sampleMap(actor::wobbleMap, uv.wobble).xy, 0.0, 1.0);
        float fire = sampleMap(actor::fireMap, (uv.fire + -kTorchFireOffset) + wobble * kTorchFireWobble).x;
        fire = powExp2(fire, kTorchFirePower) * kTorchFirePower + fire;
        float occlusion = sampleMap(ao, uv.ao).x;
        float glowFire = (fire * kTorchGlowGain) * glow;
        float burn = (mat(EmissiveMultiplier) * sets.mask) *
                     ((clamp(mat(EmissiveMultiplier), 0.0, 1.0) * fire) * occlusion + glowFire);

        actor::Surface s;
        s.albedo = lerp(lit,
                        float3(sets.mask * kTorchFlameRed, sets.mask * kTorchFlameGreen, sets.mask * kTorchFlameBlue),
                        clamp(burn, 0.0, 1.0));
        s.roughness = roughDetail * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = occlusion;
        s.viewNormal = viewNormal;
        s.emission = burn + glowFire;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
