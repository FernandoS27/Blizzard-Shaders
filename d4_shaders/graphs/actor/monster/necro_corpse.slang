// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The necromancer's corpses (`necro_corpse_opaque_subsurface_pbr_layeredDissolve`): the
// monsters' layered-dissolve skin without the rim glow, glowing by a fresnel and a
// height gradient instead of its emissive maps.

#include "prelude.slangh"
__include "graphs/actor/monster/skin";

/// The corpse's glow: the brighter of the mapped normal's fresnel and a gradient falling
/// up the body, cut by a second gradient.
float necroCorpseGlow(float4 obj, float3 viewDir, float3 viewNormal)
{
    float fresnel = actor::fresnel(dot(viewDir, normalize(viewNormal)), mat(FresnelDoubleSided), mat(NecroCorpseFresnelPower),
                                   mat(NecroCorpseFresnelMultiplier));
    float gradient = saturate(1.0 - (obj.z - mat(NecroCorpseFresnelGradientMin)) /
                                        (mat(NecroCorpseFresnelGradientMax) - mat(NecroCorpseFresnelGradientMin)));
    gradient = saturate(powExp2(gradient * mat(NecroCorpseFresnelGradientMultiplier), mat(NecroCorpseFresnelGradientPower)));
    float mask = (1.0 - (obj.z - mat(NecroCorpseEmissiveGradientMin)) /
                            (mat(NecroCorpseEmissiveGradientMax) - mat(NecroCorpseEmissiveGradientMin))) *
                 mat(NecroCorpseEmissiveMaskMultiplier);
    mask = saturate(powExp2(mask, mat(NecroCorpseEmissiveMaskPower)));
    return (max(saturate(fresnel), 1.0 - gradient) * mat(EmissiveMultiplier)) * (1.0 - mask);
}

struct NecroCorpseSkinUvs
{
    float vertexMask;
    [ForceInline] __init(Interpolants i) { vertexMask = i.texcoord11().z; }
};

/// Blood, frost (off the subsurface), wetness, the hit flash and the highlight over the
/// albedo; darker once dead.
public struct NecroCorpseSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        NecroCorpseSkinUvs uvs = NecroCorpseSkinUvs(i);
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // The emissive maps only tint the albedo.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) *
                                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x) *
                                          actor::surfaceState().y);

        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = MonsterOpacityLayered.color(blood.albedo(color), uv);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight,
                                    MonsterOpacityLayered.emission(hit.emission() +
                                                                   necroCorpseGlow(px.objectPos, px.viewVec,
                                                                                   viewNormal), uv));
        s.visible = fadeKept(i);
        s.alpha = MonsterOpacityLayered.alpha(sampleMap(albedo, uv.maps.albedo).w, uv, i);
        return s;
    }
};
