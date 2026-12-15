// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_hollowSwipe`: the hollow monster with the noise vertex animation
// (graphs/actor_hollow_monster.slang), its interpolants from TEXCOORD10 on one register
// down, swiped in from the bottom of its bounds over time; the albedo's alpha unused.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_HOLLOW_LAYER
#define D4_MATTEX_HOLLOW_LAYER 0
#endif
#ifndef D4_MATTEX_HOLLOW_ALBEDO
#define D4_MATTEX_HOLLOW_ALBEDO 0
#endif
#ifndef D4_MATTEX_HOLLOW_NORMAL
#define D4_MATTEX_HOLLOW_NORMAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_ROUGHNESS
#define D4_MATTEX_HOLLOW_ROUGHNESS 0
#endif
#ifndef D4_MATTEX_HOLLOW_METAL
#define D4_MATTEX_HOLLOW_METAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_EMISSIVE
#define D4_MATTEX_HOLLOW_EMISSIVE 0
#endif
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The swipe: the bounds' height against the clock (or the dissolve, as the material
/// animates it), broken by a noise wrapped about the bounds and smoothed.
float hollowSwipeIn(float4 obj)
{
    float noise = d4Sample(tex97, float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))).x;
    float clock = mat(DissolveAnimationMethod) == 1.0 ? mat(CharacterDissolve) * 2.0 : d4AppearanceAge() * mat(Speed);
    float x = (clock - d4BoundsAt(obj, 2)) + mat(SwipeNoiseContribution) * (noise * 2.0 - 1.0);
    float lo = mad(mat(SwipeSmoothness), -0.5, 0.5);
    float s = saturate((x - lo) / (mad(mat(SwipeSmoothness), 0.5, 0.5) - lo));
    return (s * s) * (3.0 - s * 2.0);
}

public struct HollowMonsterSwipe : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer h = d4Hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float m = h.amount;
        float2 uvBase = h.offset + i.texcoord12().zw, uvBase0 = h.offset + uv0;

        float2 nh = d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, h.uv)).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvBase).xy * 2.0 - 1.0;
        float3 n = lerp(float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))),
                        float3(nh, sqrt(max(1.0 - nh.x * nh.x - nh.y * nh.y, 0.0))), m);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);

        float mask = lerp(d4Sample(tex86, uvBase0).x, d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, h.uv)).x, m);
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord14().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord16().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = lerp(d4Sample(metal, h.offset + i.texcoord11().xy).x,
                              d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, h.uv)).x, m);
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

        float4 albedoBase = d4Sample(albedo, h.offset + i.texcoord11().zw);
        float3 base = lerp(albedoBase.xyz, h.albedo.xyz, m);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = lerp(color * wetDarken, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float rough = lerp(d4Sample(roughness, uvBase0).x,
                           d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, h.uv)).x, m);
        float roughWet = lerp(rough, 0.100000001, blood) * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(metalness * 1.20000005);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = hollowSwipeIn(obj);
        return s;
    }
};
