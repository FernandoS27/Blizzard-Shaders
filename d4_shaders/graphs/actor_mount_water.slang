// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing water (`mount_opaque_waterFlow` and its alpha test): the item's water
// normal, refraction and iridescence under the mount's glass-like tail (dye, rim glow and
// override colour, frost, death), without detail maps.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The water on TEXCOORD12's xy (or 13's), the normal and AO on 12's zw, metal and albedo
/// in 11, the dye mask on 13's zw, the emissive map and colour in 14, the water mask and
/// the iridescence mask in 15, the frost's vertex mask on 10's z.
public struct MountWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 t11 = i.texcoord11(), t12 = i.texcoord12();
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
        float4 m107 = d4Sample(tex107, i.texcoord15().xy);
        float refr = m107.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0));
        float2 off = float2((mat(WaterFlowRefractionIntensity) * wn.x) * refr, (mat(WaterFlowRefractionIntensity) * wn.y) * refr);
        float kW = mat(WaterFlowNormalIntensity) * refr;

        float2 nb = d4Sample(normal, off + t12.zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nbv = mul(float3(nb, zb), tbn);
        float3 A = float3(kW * wn.x + nb.x, kW * wn.y + nb.y, (zb + 1.0) + kW * wz);
        float3 n = rsqrt(dot(A, A)) * A;
        float3 nfin = normalize(mul(n, tbn));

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
                      d4Sample(worldDyeMask, i.texcoord15().zw).x;

        float4 albedoRaw = d4Sample(albedo, off + t11.zw);
        float ao = d4Sample(ao, off + t12.zw).x;
        float metalRaw = d4Sample(metal, off + t11.xy).x;

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0);
        float dlo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float dhi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(dlo, dhi, dyeTex.x);

        // The albedo turned iridescent: its hue shifted and saturation capped by the band
        // and the mask, or a ramp laid over it.
        float3 hsv = d4RgbToHsv(albedoRaw.xyz);
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = ((metalRaw - 1.0) * mat(IridescentMetalFactor) + 1.0) * m107.y;
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(u, u)).xyz;
        float3 albedoMap = mat(IridescentColorType) == 1.0 ? lerp(albedoRaw.xyz, rampColor, shift)
                                                           : lerp(albedoRaw.xyz, irid, k);

        // The roughness, leant to the water's by the mask.
        float rough0 = d4Sample(roughness, off + uv0).x;
        float rough = (mat(WaterRoughnessBlend) * m107.x) * (mat(WaterRoughness) - rough0) + rough0;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : metalRaw;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, i.texcoord13().zw).x <= 0.0 || !d4DyesOn())
                           ? 0u
                           : (uint(d4Sample(tex54, i.texcoord13().zw).x * 255.0) >> 5) + 1u;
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
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord14().xy).x *
                      (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord14().zw, obj, i)
                                                         : mat(EmissiveColor).xyz;
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        // Frost: as the glass's; its ice normal laid over the water's.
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
        // Unlike the glass, the ice's offsets are taken from the water normal first.
        float3 toIce = float3((-0.200000003 - n.x) + ice.x * 0.400000006, (-0.200000003 - n.y) + ice.y * 0.400000006,
                              (1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003);
        float3 nf = toIce * frost + n;
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp((wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * dyedRough, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoRaw.w;
        return s;
    }
};
