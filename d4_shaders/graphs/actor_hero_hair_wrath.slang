// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The barbarian's wrath hair (`hero_hair_barbarianWrath`): the monsters' hair with its
// middle colour from the dyes alone, an emissive colour map laid over the strands by two
// masks, and the coverage dithered against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The normal and the noise in TEXCOORD12, the over-colour mask (the albedo's red) and
/// AO in 11, the emissive mask and colour in 15, the fresnel mask in 17's xy.
public struct HeroHairWrath : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, i.texcoord12().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float ao = d4Sample(ao, i.texcoord11().zw).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);

        // The strands: root to the dyes' middle colour to the tip, over the albedo; the
        // emissive colour over them where both masks are.
        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, hairDyeBytes(8u, 2u) * 0.00392156886, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 emColor = d4Sample(tex11, i.texcoord15().zw).xyz;
        float3 color = albedoMap.xyz * hair;
        color = saturate(((emColor * mat(ColorIntensity1) - color) * d4Sample(albedo, i.texcoord11().xy).x) *
                             saturate(d4Sample(worldDyeMask, i.texcoord17().xy).x) +
                         color);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float emitted = ((d4Sample(tex42, i.texcoord15().xy).x * emColor.x) * mat(HairEmissiveTextureMultiplier)) *
                        mat(HairEmissiveMultiplier);
        float coverage = (albedoMap.w * i.color0().x) * saturate(abs(dot(vd, g)) * 4.0);
        float noise = hairNoise(i.texcoord12().xy);

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, color);
        h.surface.roughness = lerp(lerp(hairRoughness(0.0), 0.100000001, blood) * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 proximity * flashBoosted + emitted * (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = coverage >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
        h.strand = NpcHairUv2.strand(float2(noise + 0.219520003, noise + 1.0), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(0.0627451017);
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
