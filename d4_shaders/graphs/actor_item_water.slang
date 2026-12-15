// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing water (`item_opaque_waterFlow` and its alpha test): the item
// surface under the hero's water normal, which refracts the maps' UVs where its mask
// allows; the albedo turned iridescent, the roughness leant to the water's.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD10's xy (or 11's), metal and albedo in 9, the normal and AO on
/// 10's zw, the detail sets on 11's zw and 12, the dye mask and the emissive map in 13,
/// the water mask and the emissive colour in 14, the iridescence mask on 15's xy.
public struct ItemWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float4 t9 = i.texcoord9(), t10 = i.texcoord10();

        // The water normal: its map read scrolled and still, halfway between.
        float sel = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvW = (i.texcoord11().xy - t10.xy) * sel + t10.xy;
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
        float4 m107 = d4Sample(tex107, i.texcoord14().xy);
        float refr = m107.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0));
        float2 off = float2((mat(WaterFlowRefractionIntensity) * wn.x) * refr, (mat(WaterFlowRefractionIntensity) * wn.y) * refr);
        float kW = mat(WaterFlowNormalIntensity) * refr;

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, i.texcoord13().xy).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map with the water's added, then each detail set's map laid
        // over it as the item lays them.
        float2 n1 = d4Sample(tex212, i.texcoord11().zw).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, i.texcoord12().xy).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, i.texcoord12().zw).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, off + t10.zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 A = float3(nb.x + kW * wn.x, nb.y + kW * wn.y, (kW * wz + 1.0) + zb);
        float rA = rsqrt(dot(A, A));
        float zA = rA * A.z;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3((A.x * z1) * rA + (k1 * n1.x) * zA, (A.y * z1) * rA + (k1 * n1.y) * zA, zA * z1);
        float ra = rsqrt(dot(a, a));
        float za = a.z * ra;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + (k2 * n2.x) * za, (ra * z2) * a.y + (k2 * n2.y) * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = b.z * rb;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + (k3 * n3.x) * zb2, (rb * z3) * b.y + (k3 * n3.y) * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);
        float3 nbv = mul(float3(nb, zb), tbn);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The iridescence's band: a fresnel on the base normal leant toward the vertex normal.
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse + mat(IridescentFresnelPower);
        float3 nI = (g - nbv) * mat(FresnelVertexNormalInfluence) + nbv;
        float fres = saturate(exp2(log2(1.0 - dot(v, normalize(nI))) * power));
        fres = (fres * -2.0 + 1.0) * inverse + fres;
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = heroSmooth01(saturate(((-1.0 - edge) + fres) / width));
        float hi = heroSmooth01(saturate((((edge - 1.0) + width) + fres) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) *
                      d4Sample(worldDyeMask, i.texcoord15().xy).x;

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float4 albedoRaw = d4Sample(albedo, off + t9.zw);
        float metalRaw = d4Sample(metal, off + t9.xy).x;
        float3 hsv = d4RgbToHsv(albedoRaw.xyz);
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * m107.y;
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(u, u)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, k);

        // Emission: the mask at the refracted UV, the fresnel-weighted map and the colour.
        float2 uv0 = i.texcoord8().xy;
        float mask = d4Sample(tex86, off + uv0).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord13().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord14().zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalness = metalRaw - metalRaw * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(albedoMap, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        // The roughness, its detail sets' and the water's by the mask.
        float rough0 = d4Sample(roughness, off + uv0).x;
        float roughDetail = saturate(((((d4Sample(tex218, i.texcoord11().zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                       ((d4Sample(tex219, i.texcoord12().xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                      ((d4Sample(tex220, i.texcoord12().zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                      rough0) +
                                     (mat(WaterRoughnessBlend) * m107.x) * (mat(WaterRoughness) - rough0));
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, off + t10.zw).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoRaw.w;
        return s;
    }
};
