// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_SLY_fxRnD_monster_opaque_subsurface_pbr`: the monsters' skin with each map able to
// flow along a flow map, an emissive mask bump-offset by a height, a soul stone's
// dissolving glow, and the albedo raised to a power; no rim glow, override colour or AO
// multiplier.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 13's zw,
/// the emissive map in 14's xy, the emissive colour in 15's xy, AO and the subsurface mask
/// in 16.
public struct IgcSlyLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord13().zw;
        u.emissive = i.texcoord14().xy;
        u.emissiveColor = i.texcoord15().xy;
        u.ao = i.texcoord16().xy;
        u.subsurface = i.texcoord16().zw;
        u.dissolveNoise = i.texcoord13().xy;
        u.dissolveSwipe = i.texcoord18().zw;
        return u;
    }
};

/// The flow: two phases half a cycle apart, each offsetting the UV along the flow map,
/// blended by the distance from the cycle's middle.
struct IgcSlyFlow
{
    float2 offA, offB;
    float w;

    static IgcSlyFlow make(D4Interpolants i)
    {
        float2 flow = d4Sample(tex88, i.texcoord17().zw).xy * 2.0 - 1.0;
        float strength = d4Sample(tex107, i.texcoord14().zw).x;
        float phase = d4Time() * mat(FlowSpeed);
        float a = frac(phase), b = frac(phase + 0.5);
        float2 off = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                            (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcSlyFlow f;
        f.offA = a * off;
        f.offB = b * off;
        f.w = abs(a * 2.0 - 1.0);
        return f;
    }
};

float3 igcSlyNormal(float2 uv)
{
    float2 nb = d4Sample(normal, uv).xy * 2.0 - 1.0;
    return float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
}

public struct IgcSlySkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = IgcSlyLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;
        IgcSlyFlow f = IgcSlyFlow.make(i);

        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5
                       ? lerp(igcSlyNormal(f.offA + uv.normal), igcSlyNormal(f.offB + uv.normal), f.w)
                       : igcSlyNormal(uv.normal);
        float3 cr = cross(g, t.xyz);
        float3 bitangent = cr * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 mp = -p;
        float3 vd = normalize(mp);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The emissive mask's UV: dithered, then offset along the view in tangent space.
        float3 vt = float3(mad(t.z, mp.z, mad(t.y, mp.y, t.x * mp.x)),
                           mad(bitangent.z, mp.z, mad(bitangent.y, mp.y, (t.w * mp.x) * cr.x)),
                           mad(g.z, mp.z, mad(g.y, mp.y, g.x * mp.x)));
        float rv = rsqrt(dot(vt, vt));
        float height = (mat(FunctionIGCBumpHeight) - 0.5) * mat(FunctionIGCHeightRatio);
        float2 dither = d4Sample(tex48, i.texcoord15().zw).xy * 2.0 - 1.0;
        float intensity = mat(FunctionIGCBumpOffsetNormalDitherIntensity);
        float2 bump = float2((intensity * dither.x + i.texcoord15().z) + (height * vt.x) * rv,
                             (intensity * dither.y + i.texcoord15().w) - (height * vt.y) * rv);
        float2 uvMask = i.texcoord17().xy;
        float emMask = mat(FunctionIGCToggleFlowEmissive) > 0.5
                           ? lerp(d4Sample(tex86, (f.offA + uvMask) + bump).x, d4Sample(tex86, (f.offB + uvMask) + bump).x, f.w)
                           : d4Sample(tex86, bump + uvMask).x;

        // The soul stone: its map glowing as its dissolve runs.
        float stone = saturate((mat(IGCEmissiveSoulStoneDissolveAnim) * 2.0 - 1.0) +
                               saturate(exp2(log2(d4SampleWith(tex94, dissolveSampler, i.texcoord18().zw).x) *
                                             mat(AlphaDissolvePowerMax))));
        float mask = mat(IGCEmissivePerShotMult) *
                     ((d4Sample(tex99, i.texcoord13().xy).x * stone) * mat(IGCEmissiveSoulStoneAnimMult) + emMask);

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
        float metalMap = mat(FunctionIGCToggleFlowMetalness) > 0.5 ? d4Sample(metal, f.offA + uv.metal).x
                                                                   : d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - d4Sample(tex145, uv.subsurface).x)) *
                      d4ActorSurfaceState().y;

        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float4 albedoA = d4Sample(albedo, f.offA + uv.albedo), albedoB = d4Sample(albedo, f.offB + uv.albedo);
        float bloat = d4Sample(tex98, i.texcoord12().xy).x;
        float3 base = mat(FunctionIGCToggleFlowColor) > 0.5
                          ? lerp(albedoA.xyz, albedoB.xyz, f.w)
                          : albedoMap.xyz * ((1.0 - bloat) * mat(FunctionIGCNoiseEmissiveBloat1) + bloat);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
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

        // Dead: darker over the darkening's duration, unless held off.
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        float2 uvRough = i.texcoord18().xy;
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5
                          ? lerp(d4Sample(roughness, f.offA + uvRough).x, d4Sample(roughness, f.offB + uvRough).x, f.w)
                          : d4Sample(roughness, uvRough).x;

        D4ActorSurface s;
        s.albedo = exp2(log2(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death))) * mat(Power)) *
                   mat(ColorIntensity);
        s.roughness = lerp(rough, 0.100000001, blood) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(FunctionIGCToggleFlowAO) > 0.5 ? lerp(d4Sample(ao, f.offA + uv.ao).x, d4Sample(ao, f.offB + uv.ao).x, f.w)
                                                  : d4Sample(ao, uv.ao).x;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                             proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(albedoA.w, albedoB.w, f.w) : albedoMap.w;
        return s;
    }
};
