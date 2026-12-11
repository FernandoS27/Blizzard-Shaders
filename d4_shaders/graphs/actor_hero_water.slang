// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing water (`hero_opaque_waterFlow` and its alpha test): the hero
// surface under a water normal, read twice (once scrolled) and refracting the maps' UVs
// where a mask allows, its albedo turned iridescent first.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The water normal map (50).
#ifdef D4_VK_BINDINGS
#define D4_HERO_WATER_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HERO_WATER_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex50
#define D4_T_tex50 t0
#endif
D4_HERO_WATER_ROLE(50)

/// Metal and albedo in TEXCOORD11, the water and the normal (and AO) in 12, the water's
/// second set and the detail sets in 13 to 15, the water mask and emissive colour in 16,
/// the iridescence mask in 17.
public struct HeroWaterFlow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 t11 = i.texcoord11(), t12 = i.texcoord12();
        float4 uvC = float4(i.texcoord13().zw, i.texcoord14().xy), uvD = float4(i.texcoord14().zw, i.texcoord15().xy);
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().zw);
        float vertexMask = i.texcoord10().z;

        // The water normal: its map read scrolled and still, halfway between.
        float sel = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvW = (i.texcoord13().xy - t12.xy) * sel + t12.xy;
        float2 w1 = d4Sample(tex50, float2(uvW.x, uvW.y + d4Time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float wz1 = sqrt(max(1.0 - w1.x * w1.x - w1.y * w1.y, 0.0));
        float2 w2 = d4Sample(tex50, uvW).xy * 2.0 - 1.0;
        float wz2 = sqrt(max(1.0 - w2.x * w2.x - w2.y * w2.y, 0.0));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float2 wn = (w1 - w2) * 0.5 + w2;
        float wz = (wz2 - 1.0) + (wz1 - wz2) * 0.5;
        float gDotV = dot(v, normalize(g));

        // The refraction: the water's lean, by its mask, off grazing views.
        float4 m107 = d4Sample(tex107, i.texcoord16().xy);
        float refr = m107.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0));
        float2 off = float2((mat(WaterFlowRefractionIntensity) * wn.x) * refr, (mat(WaterFlowRefractionIntensity) * wn.y) * refr);

        float2 nb = d4Sample(normal, off + t12.zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nbv = mul(float3(nb, zb), tbn);

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse + mat(IridescentFresnelPower);
        float3 nI = (g - nbv) * mat(FresnelVertexNormalInfluence) + nbv;
        float fres = saturate(exp2(log2(1.0 - dot(v, normalize(nI))) * power));
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;
        float cut = 1.0 - mat(IridescenceCutoff);
        float kW = mat(WaterFlowNormalIntensity) * refr;
        fres = (fres * -2.0 + 1.0) * inverse + fres;
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;

        // Normal: the base map with the water's added, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float3 A = float3(kW * wn.x + nb.x, kW * wn.y + nb.y, (zb + 1.0) + kW * wz);
        float rA = rsqrt(dot(A, A));
        float zA = rA * A.z;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3((z1 * A.x) * rA + (k1 * n1.x) * zA, (z1 * A.y) * rA + (k1 * n1.y) * zA, zA * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float lo = heroSmooth01(saturate(((-1.0 - edge) + fres) / width));
        float hi = heroSmooth01(saturate((((edge - 1.0) + width) + fres) / width));
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((z2 * a.x) * ra + (k2 * n2.x) * za, (z2 * a.y) * ra + (k2 * n2.y) * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((b.x * z3) * rb + (k3 * n3.x) * zb2, (b.y * z3) * rb + (k3 * n3.y) * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, off + t12.zw).x;
        float nDotV = dot(v, normalize(nv));

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 albedoRaw = d4Sample(albedo, off + t11.zw).xyz;
        float4 dyeTex = d4Sample(tex56, uv0);
        float metalRaw = d4Sample(metal, off + t11.xy).x;
        float3 hsv = d4RgbToHsv(albedoRaw);
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      d4Sample(worldDyeMask, i.texcoord17().xy).x;
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * m107.y;
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(u, u)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw, rampColor, shift) : lerp(albedoRaw, irid, k);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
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

        // The dye, over the water's roughness: the material's, by the mask, at the water.
        float dlo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float dhi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(dlo, dhi, dyeTex.x);
        float rough0 = d4Sample(roughness, off + uv0).x;
        float rough = (mat(WaterRoughnessBlend) * m107.x) * (mat(WaterRoughness) - rough0) + rough0;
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

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, off + uv0).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uvE.zw;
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
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : metalRaw;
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
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                              (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                          glowBefore) +
                             proximity * flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = D.alpha(d4Sample(albedo, off + t11.zw).w, d4BoundsAngle(obj), i);
        return s;
    }
};
