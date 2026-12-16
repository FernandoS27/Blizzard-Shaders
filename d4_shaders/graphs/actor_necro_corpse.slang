// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The necromancer's corpses (`necro_corpse_opaque_subsurface_pbr_layeredDissolve`): the
// monsters' layered-dissolve skin without the rim glow, glowing by a fresnel and a
// height gradient instead of its emissive maps.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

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

/// Blood, frost (off the subsurface), wetness, the hit flash and the highlight over the
/// albedo; darker once dead.
public struct NecroCorpseSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The emissive maps only tint the albedo.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        actor::Frost frost = actor::Frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) *
                      (1.0 - sampleMap(tex145, uv.subsurface).x) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = MonsterOpacityLayered.color(blood.albedo(color), uv);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         MonsterOpacityLayered.emission(hit.emission() + necroCorpseGlow(objectPos, viewVec, viewNormal), uv)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = MonsterOpacityLayered.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
