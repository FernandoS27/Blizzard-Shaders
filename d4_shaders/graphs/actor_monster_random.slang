// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_skin_randomVariation`: the monster skin with a second look (normal,
// colour, emissive mask, metal, roughness and AO) blended in by a variation mask, the
// colour shifted along a gradient by the actor's random value and darkened toward
// its edges, which the alpha test cuts.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The variation mask's sampler (its register per slot).
#ifndef D4_S_variationSampler
#define D4_S_variationSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_variationSampler, 2)]]
#endif
SamplerState variationSampler : register(D4_S_variationSampler);

/// Metal and the variant normal in TEXCOORD12, the variant roughness and albedo in 13,
/// an edge map and the subsurface mask in 14, AO and the second edge map in 15, the
/// normal and the translucency in 16, the variant AO and the emissive map in 17, the
/// emissive colour and the variation mask in 18.
public struct MonsterLayoutRandom : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord14().zw;
        u.albedo = i.texcoord13().zw;
        u.ao = i.texcoord15().xy;
        u.normal = i.texcoord16().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().zw;
        u.emissiveColor = i.texcoord18().xy;
        u.dissolveNoise = float2(0.0, 0.0);
        u.dissolveSwipe = float2(0.0, 0.0);
        return u;
    }
};

public struct MonsterSkinRandom : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutRandom.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float variation = d4SampleWith(tex108, variationSampler, i.texcoord18().zw).x;

        float2 nv2 = d4Sample(tex48, i.texcoord12().zw).xy * 2.0 - 1.0;
        float3 nVariant = float3(nv2, sqrt(max(1.0 - nv2.x * nv2.x - nv2.y * nv2.y, 0.0)));
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = lerp(float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))), nVariant, variation);
        float edgeMap = d4Sample(tex97, i.texcoord14().xy).x * d4Sample(tex98, i.texcoord15().zw).x;
        float edge = saturate(exp2(log2(edgeMap) * mat(EdgeColorPower)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The colour: the variant's toward its edges, shifted along the gradient row the
        // actor's random value picks, the edge colour away from them.
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 base = lerp(albedoMap.xyz, d4Sample(tex11, uv0.xy).xyz, saturate((variation + 1.0) - edge));
        float shiftU = saturate(mat(ColorGradientUAdd) + dot(base, float3(0.212599993, 0.715200007, 0.0722000003)));
        float3 shifted = lerp(base, d4Sample(tex89, float2(shiftU, d4FrostScroll())).xyz * base, mat(ColorGradientIntensity));
        float3 edged = lerp(mat(EdgeColor).xyz * shifted, shifted, edge);

        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float mask = lerp(emMask, d4Sample(tex201, uv0.xy).x, variation);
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
        float metalMap = lerp(d4Sample(metal, uv.metal).x, mat(Metalness), variation);
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                      (1.0 - d4Sample(tex145, uv.subsurface).x) * d4ActorSurfaceState().y;

        float3 color = lerp(edged, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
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
        float roughMap = lerp(d4Sample(roughness, uv0.xy).x, d4Sample(tex112, i.texcoord13().xy).x, variation);
        float aoMap = lerp(d4Sample(ao, uv.ao).x, d4Sample(tex120, i.texcoord17().xy).x, variation);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughMap, 0.100000001, blood) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (proximity * flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w * edgeMap;
        return s;
    }
};
