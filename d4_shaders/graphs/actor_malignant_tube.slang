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
        float4 obj = i.texcoord7();
        float2 uv = i.texcoord16().xy;
        float2 maskUv = i.texcoord13().zw;

        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The glow: the fresnel-weighted map, toward the rim's own by the fresnel strength,
        // through the two masks.
        float emTex = d4Sample(tex201, i.texcoord14().xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = emTex * d4InvertBy(emFresnel, d4Switch(mat(FresnelInverseEmissive)));
        float rim = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), 5.0, 2.0);
        float lit = lerp(emMap, max((rim * 0.5) * emTex, emMap), saturate(mat(FresnelStrength)));
        float masks = d4SampleWith(tex86, emissiveMaskSampler, maskUv).x * d4SampleWith(tex86, emissiveMaskSampler, maskUv * 2.0).x;
        float glow = mad(masks, lit, emMap) * i.texcoord16().z;

        float3 gradient = d4Sample(tex92, float2(saturate(glow), mat(ColorGradientV))).xyz;
        float3 color = lerp(d4Sample(albedo, uv).xyz * mat(ColorTintIntensity), gradient * mat(EmissiveColor).xyz,
                            saturate(mat(EmissiveGradientMultiplier) * glow));

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv).x;
        float metalness = metalMap - metalMap * blood;

        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        // Row 54's x, which leans the hit flash, here leans night to day.
        float dayNight = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv).x, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                          (mat(EmissiveMultiplier) * glow) * d4BloodEmissionScale(blood) +
                              hit.emission()) /
                      d4Exposure(tex151, exposureSampler)) *
                     dayNight;
        s.visible = d4FadeKept(i);
        s.alpha = mat(AlphaMul) * d4Sample(albedo, uv).w;
        return s;
    }
};
