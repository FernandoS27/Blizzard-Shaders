// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' flowing water (`monster_opaque_waterFlow`): the mount's water normal and
// iridescence without refraction, dye or frost. The iridescence turns the colour after the
// emissive lerp, the rim's override colour and the hit flash, not the albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, albedo and the water's first set in 13, the normal and the
/// water's second set in 14, the emissive map and colour in 15, the water mask and the
/// iridescence mask in 16.
public struct MonsterWaterFlow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 t13 = i.texcoord13(), t14 = i.texcoord14(), t15 = i.texcoord15(), t16 = i.texcoord16();

        float2 nb = d4Sample(normal, t14.xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, t15.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : t15.zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The iridescence's band: a fresnel on the normal leant toward the vertex normal.
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse + mat(IridescentFresnelPower);
        float3 nI = (g - nv) * mat(FresnelVertexNormalInfluence) + nv;
        float fres = saturate(exp2(log2(1.0 - dot(v, normalize(nI))) * power));
        fres = (fres * -2.0 + 1.0) * inverse + fres;
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = heroSmooth01(saturate(((-1.0 - edge) + fres) / width));
        float hi = heroSmooth01(saturate((((edge - 1.0) + width) + fres) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (hi - lo)) * d4Sample(worldDyeMask, t16.zw).x;

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;

        float3 color = lerp(d4Sample(albedo, t13.xy).xyz, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;

        // The colour turned iridescent: its hue shifted and saturation capped by the band and
        // the mask, or a ramp laid over it.
        float4 m107 = d4Sample(tex107, t16.xy);
        float3 hsv = d4RgbToHsv(color);
        float sat = (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift), sat, hsv.z));
        float k = ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * m107.y;
        float u = mat(IridescentColorGradientBoost) * shift;
        float3 rampColor = d4SampleWith(tex89, rampSampler, float2(u, u)).xyz;
        color = mat(IridescentColorType) == 1.0 ? lerp(color, rampColor, shift) : lerp(color, irid, k);
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(1.0 - metalMap * 0.300000012) * -0.649999976) * wet + 1.0);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        // The water normal: its map read scrolled and still, halfway between, laid on the
        // normal by its mask off grazing views.
        float sel = mat(Normal4UVSet) < 0.5 ? 0.0 : 1.0;
        float2 uvW = (t14.zw - t13.zw) * sel + t13.zw;
        float2 w1 = d4Sample(tex50, float2(uvW.x, uvW.y + d4Time() * mat(WaterFlowSecondaryScrollSpeed))).xy * 2.0 - 1.0;
        float wz1 = sqrt(max(1.0 - w1.x * w1.x - w1.y * w1.y, 0.0));
        float2 w2 = d4Sample(tex50, uvW).xy * 2.0 - 1.0;
        float wz2 = sqrt(max(1.0 - w2.x * w2.x - w2.y * w2.y, 0.0));
        float2 wn = (w1 - w2) * 0.5 + w2;
        float wz = (wz2 - 1.0) + (wz1 - wz2) * 0.5;
        float kW = ((1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0)) * m107.x) * mat(WaterFlowNormalIntensity);
        float3 A = float3(kW * wn.x + nb.x, kW * wn.y + nb.y, (zb + 1.0) + kW * wz);

        float rough0 = d4Sample(roughness, uv0.xy).x;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = ((mat(WaterRoughnessBlend) * m107.x) * (mat(WaterRoughness) - rough0) + rough0) *
                      (wet * (metalMap * asfloat(0x3D1374BBu) + asfloat(0xBDF5C290u)) + 1.0);
        s.metal = saturate(metalMap * 1.20000005);
        s.ao = mat(AOMultiplier) * d4Sample(ao, i.texcoord12().zw).x;
        s.viewNormal = mul(rsqrt(dot(A, A)) * A, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (proximity * flashBoosted + glow) + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = 1.0;
        return s;
    }
};
