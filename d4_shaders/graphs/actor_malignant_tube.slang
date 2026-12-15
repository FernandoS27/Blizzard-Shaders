// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant tubes (`malignant_tube_vertex_offset_opaque_pbr`): a glow from the
// emissive map, brighter at the rim and masked twice, picks its colour off a gradient
// and fades the tinted albedo into it; the emission scaled between night and day.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Every map on TEXCOORD16's xy, the glow's strength in its z; the emissive map in 14,
/// its masks (texture 86, on their own sampler) in 13's zw.
public struct MalignantTubeOffset : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv = i.texcoord16().xy;
        float2 maskUv = i.texcoord13().zw;

        float2 nb = d4Sample(normal, uv).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The glow: the fresnel-weighted map, toward the rim's own by the fresnel strength,
        // through the two masks.
        float emTex = d4Sample(tex201, i.texcoord14().xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = emTex * (saturate(ceil(mat(FresnelInverseEmissive))) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float rim = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), 5.0, 2.0);
        float lit = lerp(emMap, max((rim * 0.5) * emTex, emMap), saturate(mat(FresnelStrength)));
        float masks = d4SampleWith(tex86, emissiveMaskSampler, maskUv).x * d4SampleWith(tex86, emissiveMaskSampler, maskUv * 2.0).x;
        float glow = mad(masks, lit, emMap) * i.texcoord16().z;

        float3 gradient = d4Sample(tex92, float2(saturate(glow), mat(ColorGradientV))).xyz;
        float3 color = lerp(d4Sample(albedo, uv).xyz * mat(ColorTintIntensity), gradient * mat(EmissiveColor).xyz,
                            saturate(mat(EmissiveGradientMultiplier) * glow));

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv).x;
        float metalness = metalMap - metalMap * blood;

        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        // Row 54's x, which leans the hit flash, here leans night to day.
        float dayNight = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, uv).x, 0.100000001, blood) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                          (mat(EmissiveMultiplier) * glow) * (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                              proximity * flashBoosted) /
                      d4Exposure(tex151, exposureSampler)) *
                     dayNight;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = mat(AlphaMul) * d4Sample(albedo, uv).w;
        return s;
    }
};
