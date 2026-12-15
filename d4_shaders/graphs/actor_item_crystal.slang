// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_pbr_crystal`: the hero's crystal (its faceted normal, sun highlight and
// sparkles) over the item's surface; no AO map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the bump in TEXCOORD10, albedo and normal in 11, the detail sets in 12 and
/// 13 (the dye mask last), the opacity mask and emissive map in 14, the sparkles in 15
/// and the emissive colour in 16.
public struct ItemCrystal : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord10(), uvB = i.texcoord11(), uvC = i.texcoord12(), uvD = i.texcoord13();
        float4 uvE = i.texcoord14(), uvF = i.texcoord15();

        // The crystal normal, its map pushed along the view by the bump height, laid
        // over the base normal and cut to facets by the quantize value.
        float3 tv = crystalTangentView(-p, g, t);
        float rv = rsqrt(dot(tv, tv));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(uvA.z + ((tv.x * 0.0500000007) * bump) * rv, uvA.w - ((bump * 0.0500000007) * tv.y) * rv);
        float2 nx = d4Sample(tex49, uvBump).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float zx = sqrt(max(1.0 - nx.x * nx.x - nx.y * nx.y, 0.0));
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float k = mat(CrystalNormalIntensity);
        float3 sum = float3(nb.x + nx.x * k, nb.y + nx.y * k, ((zx - 1.0) * k + 1.0) + zb);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 facet = floor(crystal * mat(QuantizeValue)) / max(mat(QuantizeValue), 0.00999999978);

        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float crystalMask = saturate(emMask + mat(CrystalMaskBias));

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the crystal over the base where the mask is, then each detail set's.
        float3 nbase = lerp(float3(nb, zb), crystal, crystalMask);
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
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
        float3 nq = mul(facet, tbn);
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float twoSided = mat(FresnelDoubleSided);
        float facetFresnel = d4ActorFresnel(dot(v, normalize(nq)), twoSided, mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));

        // The facets' highlight and the bonus fresnel, as the hero's.
        float facing = dot(normalize(d4SunDirection() + vd), facet);
        float sun = saturate(d4SunStrength() * 0.5 - 1.0);
        float sunFade = (sun * sun * (3.0 - sun * 2.0) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float inverse = saturate(ceil(mat(FresnelInverse)));
        float bonusFresnel = inverse * (facetFresnel * -2.0 + 1.0) + facetFresnel;
        float bonus = bonusFresnel < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env = ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                                  sunFade) +
                     (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * facetFresnel) +
                    mat(EnvBonusFresnelMult) * bonus;

        float depth = (mat(Emissive3ParallaxDepth) - 0.5) * 0.0500000007;
        float2 uvSparkle = float2(uvF.z + (depth * tv.x) * rv, uvF.w - (depth * tv.y) * rv);
        float sparkle = ((d4Sample(tex202, uvF.xy).x * env) * d4Sample(tex203, uvSparkle).x) * mat(SparklingEmissiveMultiplier);

        float4 albedoMap = d4Sample(albedo, uvB.xy);
        float3 lifted = saturate(albedoMap.xyz * facetFresnel + albedoMap.xyz);
        float3 highlightColor = mat(UseCustomColorForHighlight) > 0.5 ? mat(ReflectionHighlightColor).xyz : d4SunColor();
        float3 crystalColor = ((lifted - albedoMap.xyz) + (highlightColor - lifted) * saturate(bonus)) * crystalMask +
                              albedoMap.xyz;

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Emission: the mask leaning to the highlight and the sparkles where the crystal
        // is (optionally sharpened), the fresnel-weighted map and the colour.
        float glowMask = ((env - emMask) + sparkle) * crystalMask + emMask;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float mask = mat(UseSharpen) > 0.5 ? saturate(((glowMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : glowMask;
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : i.texcoord16().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The item's: blood, the override colour on the rim, the hit flash, the highlight
        // and a hostile player's red.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(crystalColor, emColor, emLerp);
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

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = 1.0;
        s.viewNormal = nv;
        s.emission = mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(tex87, uvE.xy).x * albedoMap.w;
        return s;
    }
};
