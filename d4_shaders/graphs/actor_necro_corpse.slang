// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The necromancer's corpses (`necro_corpse_opaque_subsurface_pbr_layeredDissolve`): the
// monsters' layered-dissolve skin without the rim glow, glowing by a fresnel and a
// height gradient instead of its emissive maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The corpse's glow: the brighter of the mapped normal's fresnel and a gradient falling
/// up the body, cut by a second gradient.
float necroCorpseGlow(float4 obj, float3 viewDir, float3 viewNormal)
{
    float fresnel = d4ActorFresnel(dot(viewDir, normalize(viewNormal)), mat(FresnelDoubleSided), mat(NecroCorpseFresnelPower),
                                   mat(NecroCorpseFresnelMultiplier));
    float gradient = saturate(1.0 - (obj.z - mat(NecroCorpseFresnelGradientMin)) /
                                        (mat(NecroCorpseFresnelGradientMax) - mat(NecroCorpseFresnelGradientMin)));
    gradient = saturate(d4Pow(gradient * mat(NecroCorpseFresnelGradientMultiplier), mat(NecroCorpseFresnelGradientPower)));
    float mask = (1.0 - (obj.z - mat(NecroCorpseEmissiveGradientMin)) /
                            (mat(NecroCorpseEmissiveGradientMax) - mat(NecroCorpseEmissiveGradientMin))) *
                 mat(NecroCorpseEmissiveMaskMultiplier);
    mask = saturate(d4Pow(mask, mat(NecroCorpseEmissiveMaskPower)));
    return (max(saturate(fresnel), 1.0 - gradient) * mat(EmissiveMultiplier)) * (1.0 - mask);
}

/// Blood, frost (off the subsurface), wetness, the hit flash and the highlight over the
/// albedo; darker once dead.
public struct NecroCorpseSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The emissive maps only tint the albedo.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        float frost = d4FrostCoverFlat(vertexMask, obj, uv0.xy) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = MonsterOpacityLayered.color(lerp(color, mat(BloodColor).xyz, blood), uv);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        color = d4Frosted(color, frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         MonsterOpacityLayered.emission(hit.emission() + necroCorpseGlow(obj, v, nv), uv)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = MonsterOpacityLayered.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
