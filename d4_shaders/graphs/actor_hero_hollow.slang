// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow (`hero_opaque_hollow`, `hollow_monster_opaque` and their alpha tests): a
// second layer of maps swiped in over the hero's or the monster's surface by a
// distorted mask, the base maps pushed by the same distortion where the mask is.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the transforms (the translator's): the layer's UV, then its
// albedo, normal, roughness, metal and emissive mask maps; the emissive colour map's.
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

// The swipe's mask (221) and the layer's metal (117); its albedo, normal and roughness
// are 13, 48 and 113, its emissive mask 202, the distortion 105.
#ifdef D4_VK_BINDINGS
#define D4_HOLLOW_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HOLLOW_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex117
#define D4_T_tex117 t0
#endif
#ifndef D4_T_tex221
#define D4_T_tex221 t0
#endif
D4_HOLLOW_ROLE(117)
D4_HOLLOW_ROLE(221)

/// The hollow layer at a pixel.
public struct D4HollowLayer
{
    /// The layer's UV, before each of its maps' own transform.
    public float2 uv;
    public float4 albedo;
    /// How much of the layer shows: the swiped mask times the albedo's alpha.
    public float amount;
    /// The offset the base maps take where the undistorted mask swipes.
    public float2 offset;
};

/// The swipe's falloff: smoothstep between the falloff's ends.
float hollowSwipe(float mask)
{
    float s = saturate((mask - mat(HollowMaskSwipeFalloffMin)) /
                       (mat(HollowMaskSwipeFalloffMax) - mat(HollowMaskSwipeFalloffMin)));
    return saturate((s * s) * (3.0 - s * 2.0));
}

/// The distortion map (at @p distortionUv) pushes the mask's, the layer's and the base
/// maps' UVs, each by its own strength; @p layerRow and @p albedoRow are the CBMatTex
/// rows of the layer's UV and its albedo.
public D4HollowLayer d4Hollow(float2 uv0, float2 distortionUv, uint layerRow, uint albedoRow)
{
    float2 d = (d4SampleWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0) *
               float2(mat(UVDistortionGlobalUStrengthHollow), mat(UVDistortionGlobalVStrengthHollow)) *
               mat(UVDistortionGlobalStrengthHollow);
    float bias = mat(HollowMask) * 2.0 - 1.0;
    float maskK = mat(UVDistortionHollowMask), layerK = mat(UVDistortionHollowLayer);
    D4HollowLayer h;
    h.uv = d4MatTexTransform(layerRow, mad(d, float2(layerK, layerK), uv0));
    h.albedo = d4Sample(tex13, d4MatTexTransform(albedoRow, h.uv));
    h.amount = hollowSwipe(saturate(bias + d4Sample(tex221, mad(float2(maskK, maskK), d, uv0)).x)) * h.albedo.w;
    h.offset = (d * mat(UVDistortionBaseLayerHollow)) * hollowSwipe(saturate(bias + d4Sample(tex221, uv0).x));
    return h;
}

/// The hero surface with the hollow layer's albedo, normal, roughness, metal and
/// emissive mask over its own.
public struct HeroHollow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvC = i.texcoord19(), uvD = i.texcoord20();
        float2 uvDye = i.texcoord21().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer h = d4Hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float m = h.amount;
        float2 uvBase = h.offset + i.texcoord12().xy, uvBase0 = h.offset + uv0;

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvDye).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the layer's over the base where it shows, then each detail set's.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.zw).xy * 2.0 - 1.0;
        float2 nh = d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, h.uv)).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvBase).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float3 nbase = lerp(float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))),
                            float3(nh, sqrt(max(1.0 - nh.x * nh.x - nh.y * nh.y, 0.0))), m);
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nbase.x * z1 + k1 * n1.x * nbase.z, nbase.y * z1 + k1 * n1.y * nbase.z, nbase.z * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb2, (b.y * z3) * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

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

        // The dye, over the layered albedo and roughness.
        float4 dyeTex = d4Sample(tex56, uv0);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = lerp(d4Sample(roughness, uvBase0).x,
                           d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, h.uv)).x, m);
        float4 albedoBase = d4Sample(albedo, h.offset + i.texcoord11().zw);
        float3 albedoMap = lerp(albedoBase.xyz, h.albedo.xyz, m);
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvDye).x <= 0.0 || !d4DyesOn()) ? 0u : (uint(d4Sample(tex54, uvDye).x * 255.0) >> 5) + 1u;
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

        // Emission: the layered mask (optionally sharpened), the fresnel-weighted map and the colour.
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = lerp(d4Sample(tex86, uvBase0).x,
                            d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, h.uv)).x, m);
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord16().xy;
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float emMap = d4Sample(tex201, i.texcoord14().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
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
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5
                             ? dyeTex.z
                             : lerp(d4Sample(metal, h.offset + i.texcoord11().xy).x,
                                    d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, h.uv)).x, m);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float metalness = metalMap - metalMap * blood;
        float tintWeight = exp2(log2(saturate(tintFresnel)) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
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
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                         proximity * flashBoosted) / d4Exposure(tex151, exposureSampler) + glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = D.alpha(albedoBase.w, d4BoundsAngle(obj), i);
        return s;
    }
};

/// `hollow_monster_opaque`: the monster's surface under the hollow layer, ordered as the
/// dissolve's (the override colour before the flash, on the rim of the unfrosted
/// normal, its glow inside the exposure) and frosted as the hero's.
public struct HollowMonster : ID4ActorGraph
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

        // Normal: the layer's over the base where it shows.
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

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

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
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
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
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the override colour, the flash, wetness and frost.
        float4 albedoBase = d4Sample(albedo, h.offset + i.texcoord11().zw);
        float3 base = lerp(albedoBase.xyz, h.albedo.xyz, m);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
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
                         (proximity * flashBoosted + glow) +
                             (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoBase.w;
        return s;
    }
};
