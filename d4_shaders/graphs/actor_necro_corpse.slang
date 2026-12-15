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
float necroCorpseGlow(float4 obj, float3 v, float3 nv)
{
    float fresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(NecroCorpseFresnelPower),
                                   mat(NecroCorpseFresnelMultiplier));
    float gradient = saturate(1.0 - (obj.z - mat(NecroCorpseFresnelGradientMin)) /
                                        (mat(NecroCorpseFresnelGradientMax) - mat(NecroCorpseFresnelGradientMin)));
    gradient = saturate(exp2(log2(gradient * mat(NecroCorpseFresnelGradientMultiplier)) *
                             mat(NecroCorpseFresnelGradientPower)));
    float mask = (1.0 - (obj.z - mat(NecroCorpseEmissiveGradientMin)) /
                            (mat(NecroCorpseEmissiveGradientMax) - mat(NecroCorpseEmissiveGradientMin))) *
                 mat(NecroCorpseEmissiveMaskMultiplier);
    mask = saturate(exp2(log2(mask) * mat(NecroCorpseEmissiveMaskPower)));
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
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The emissive maps only tint the albedo.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = MonsterOpacityLayered.color(lerp(color, mat(BloodColor).xyz, blood), uv);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float highlightFresnel = exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         MonsterOpacityLayered.emission(proximity * flashBoosted + necroCorpseGlow(obj, v, nv), uv)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = MonsterOpacityLayered.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
