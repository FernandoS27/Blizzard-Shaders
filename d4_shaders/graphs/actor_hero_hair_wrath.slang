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
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float ao = d4Sample(ao, i.texcoord11().zw).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);

        // The strands: root to the dyes' middle colour to the tip, over the albedo; the
        // emissive colour over them where both masks are.
        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, hairDyeBytes(8u, 2u) * 0.00392156886, d4SmoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, d4SmoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 emColor = d4Sample(tex11, i.texcoord15().zw).xyz;
        float3 color = albedoMap.xyz * hair;
        color = saturate(((emColor * mat(ColorIntensity1) - color) * d4Sample(albedo, i.texcoord11().xy).x) *
                             saturate(d4Sample(worldDyeMask, i.texcoord17().xy).x) +
                         color);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float emitted = ((d4Sample(tex42, i.texcoord15().xy).x * emColor.x) * mat(HairEmissiveTextureMultiplier)) *
                        mat(HairEmissiveMultiplier);
        float coverage = (albedoMap.w * i.color0().x) * saturate(abs(dot(vd, g)) * 4.0);
        float noise = hairNoise(i.texcoord12().xy);

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(d4BloodiedRoughness(hairRoughness(0.0), blood), wet), frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 hit.emission() + emitted * d4BloodEmissionScale(blood)) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = coverage >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
        h.strand = NpcHairUv2.strand(float2(noise + 0.219520003, noise + 1.0), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(0.0627451017);
        h.shift = d4HairShift();
        return h;
    }
};
