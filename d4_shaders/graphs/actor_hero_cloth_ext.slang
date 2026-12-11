// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' twitching cloth (`hero_opaque_cloth_twitch` and its alpha test): the cloth
// with its normal, roughness, albedo and emissive mask also read at a second UV set and
// mixed in by a vertex weight.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// TEXCOORD17: x the twitch's weight, yz its UV. Metal and AO in TEXCOORD11, albedo and
/// the normal in 12, the detail sets in 13 and 14, the flow map and emissive map in 15.
public struct HeroClothTwitch<D : IHeroDissolve> : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 f = d4Sample(tex88, i.texcoord15().xy).xy * 2.0 - 1.0;
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 twitch = i.texcoord17();
        float w = twitch.x, iw = 1.0 - twitch.x;
        float2 uvT = twitch.yz;
        float4 uvA = float4(i.texcoord11().xy, i.texcoord12().xy), uvB = float4(i.texcoord11().zw, i.texcoord12().zw);
        float4 uvC = i.texcoord13(), uvD = i.texcoord14();
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord10().z;

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map and the twitch's mixed, then each detail set's map laid over.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float z1n = sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0));
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float2 nt = d4Sample(normal, uvT).xy * 2.0 - 1.0;
        float zt = sqrt(max(1.0 - nt.x * nt.x - nt.y * nt.y, 0.0));
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float3 nm = float3(nt, zt) * w + float3(nb, zb) * iw;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float z1 = (z1n - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nm.x * z1 + k1 * n1.x * nm.z, nm.y * z1 + k1 * n1.y * nm.z, nm.z * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((z2 * a.x) * ra + k2 * n2.x * za, (z2 * a.y) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3(b.x * z3 * rb + k3 * n3.x * zb2, b.y * z3 * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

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

        float4 dyeTex = d4Sample(tex56, uv0);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0).x * iw + d4Sample(roughness, uvT).x * w;
        float4 albedoBase = d4Sample(albedo, uvA.zw);
        float3 albedoMap = albedoBase.xyz * iw + d4Sample(albedo, uvT).xyz * w;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, uv0).x * iw + d4Sample(tex86, uvT).x * w;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uvE.zw;
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float emMap = d4Sample(tex201, uvE.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 nvf = mul(nf, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nfin = normalize(nvf);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float tintFresnel = d4HitFlashByMode(d4HitFlashTintShape().y, flash);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float metalness = metalMap - metalMap * blood;
        float tintWeight = exp2(log2(saturate(tintFresnel)) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float highlightFresnel = exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float glow = d4ActorRimGlow(nfin, height);
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        float roughWet = (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(roughDetail, 0.100000001, blood);
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = HeroClothFuzzy.albedo(overlaid, vd, nfin, nf.z);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, uv0).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (proximity * flashBoosted + glowBefore) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                             d4Exposure(tex151, exposureSampler) +
                         glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = D.alpha(albedoBase.w, d4BoundsAngle(obj), i);
        return s;
    }
};
