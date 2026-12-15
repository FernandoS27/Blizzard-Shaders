// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_skin_frozenSwipe`: `monster_opaque_skin` frozen by a swipe up the bounds
// (over time, or with the dissolve): behind it an ice normal, an ice colour (by the
// albedo's alpha and the vertex colour, as the monster freezes) snowed on from above,
// ice's roughness and glow, and a shading model of its own (5).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct MonsterFrozenSwipe : ID4ActorModelGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out uint model, out float3 translucency)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // The swipe: the progress up the bounds, its edge noised and smoothed.
        float progress = mat(DissolveAnimationMethod) == 1.0 ? mat(CharacterDissolve) * 2.0 : d4AppearanceAge() * mat(Speed);
        float noise = d4Sample(tex97, float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))).x;
        float lo = mad(mat(SwipeSmoothness), -0.5, 0.5), hi = mad(mat(SwipeSmoothness), 0.5, 0.5);
        float edge = saturate((((progress - d4BoundsAt(obj, 2)) + mat(SwipeNoiseContribution) * (noise * 2.0 - 1.0)) - lo) /
                              (hi - lo));
        float swipe = (edge * edge) * (3.0 - edge * 2.0);

        // The ice normal laid over the mapped one, behind the swipe.
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float2 ni = d4Sample(tex159, uv0.xy * 3.0).xy * 2.0 - 1.0;
        float zi = sqrt(max(1.0 - ni.x * ni.x - ni.y * ni.y, 0.0));
        float3 n = float3(nb, zb);
        float3 ice = normalize(float3(nb.x * zi + zb * ni.x, nb.y * zi + zb * ni.y, zb * zi));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(lerp(n, ice, swipe), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // Snow: where the unswiped normal faces up in the world.
        float3 worldN = mul((float3x3)d4InverseView(), mul(n, tbn));
        float top = saturate(saturate(exp2(log2(saturate((saturate(dot(float3(0.0, 0.0, 1.0), worldN)) - 0.300000012) * 2.0)) *
                                           8.5)));
        // The ice's fresnel, squared.
        float iceDot = dot(v, normalize(mul(ice, tbn)));
        float iceFresnel = (1.0 - iceDot) - (abs(iceDot) - iceDot) * (mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0);
        iceFresnel = saturate(iceFresnel * iceFresnel);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        float mask = MonsterSkinPlain.emissiveMask(uv0, i);
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex160, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = (metalMap - metalMap * blood) + ((blood - top) * swipe) * metalMap;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = MonsterSkinPlain.frost(saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                                      saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))),
                                             uv) *
                      d4ActorSurfaceState().y;

        // Frozen: the albedo toward the ice's colour as the monster freezes, snowed on.
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float iceTint = albedoMap.w * i.color0().x;
        float3 iceColor = float3((iceFresnel * 0.108710997) * iceTint, (iceFresnel * asfloat(0x3EE78DD7u) + 0.00120199996) * iceTint,
                                 (iceFresnel * 0.589851975 + 0.0025859999) * iceTint);
        float iceAmount = max(d4DeathDarkenHeld() >= 0.00999999978 ? 0.0 : 1.0, saturate(gAppearance[5].y * 4.0));
        float3 frozen = lerp(lerp(albedoMap.xyz, iceColor, iceAmount), float3(0.373614997, 0.827726007, 0.899384975), top);

        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(lerp(color, mat(BloodColor).xyz, blood), frozen, swipe);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        color = lerp(color, over.xyz, over.w * glow) * wetDarken;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float metalSat = saturate(metalness * 1.20000005);

        float em = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                   (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);
        float iceGlow = ((1.0 - iceFresnel) * 0.0700000003) * iceAmount + mask;
        float frozenEm = iceGlow - iceGlow * top;
        float rough = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood);
        float iceRough = (0.899999976 - d4Sample(tex161, uv0.xy * 3.0).x) * top + 0.100000001;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(rough, iceRough, swipe) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((proximity * flashBoosted + glow) + em) + (frozenEm - em) * swipe) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;

        float translucent = saturate(max(d4Sample(tex104, uv.translucency).x * mat(TranslucencyIntensity),
                                         mat(TranslucencyMinimumBrightness)));
        translucency = lerp(mat(TranslucencyColorHero).xyz * translucent, 0.5 - top * 0.5, swipe);
        model = swipe > 0.5 ? 5u : (d4Sample(tex145, uv.subsurface).x > 0.5 ? 1u : 0u);
        return s;
    }
};
