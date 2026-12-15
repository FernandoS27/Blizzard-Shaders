// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_feathers`: `monster_hair`'s strands with the hair's gradient blended onto
// the albedo under a colour mask, an emissive mask and colour, the flow map and a
// roughness map; the coverage brightened by the material.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// "Color Blend Mode" of the gradient @p h over the albedo @p a: 1 soft light, 2 overlay,
/// else hard light.
float feathersBlend(float h, float a)
{
    float multiply = (h * 2.0) * a;
    float screen = 1.0 - ((1.0 - h) * 2.0) * (1.0 - a);
    float hard = a > 0.5 ? screen : multiply;
    float mode = mat(ColorBlendMode);
    if (mode == 0.0)
        return hard;
    if (mode == 1.0)
    {
        float d = h > 0.25 ? sqrt(h) : ((h * 16.0 - 12.0) * h + 4.0) * h;
        return (a > 0.5 ? (d - h) * (a * 2.0 - 1.0) : -((h * (1.0 - h)) * (1.0 - a * 2.0))) + h;
    }
    if (mode == 2.0)
        return h > 0.5 ? screen : multiply;
    return hard;
}

public struct MonsterFeathers : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));

        float2 nbRaw = d4Sample(normal, uv0).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float ao = d4Sample(ao, i.texcoord11().zw).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float4 albedoMap = d4Sample(albedo, i.texcoord11().xy);
        float3 blended = float3(feathersBlend(hair.x, albedoMap.x), feathersBlend(hair.y, albedoMap.y),
                                feathersBlend(hair.z, albedoMap.z));
        float3 color = lerp(albedoMap.xyz, blended, d4Sample(tex93, i.texcoord12().zw).x * mat(ColorMaskMultiplier));
        float emMask = d4Sample(tex86, i.texcoord13().zw).x;
        color = npcHairEmissiveTint(color, emMask, i.texcoord13().xy);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float em = npcHairEmissive(emMask) * (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(lerp(hairRoughness(d4Sample(roughness, i.texcoord14().xy).x), 0.100000001, blood) *
                                       (1.0 - wet * 0.600000024),
                                   0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (proximity * flashBoosted + glow) + em) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(((albedoMap.w * i.color0().x) * saturate(abs(dot(vd, g)) * 10.0)) *
                                         mat(AlphaBrightnessGlobal),
                                     i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord12().xy, uv0), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
