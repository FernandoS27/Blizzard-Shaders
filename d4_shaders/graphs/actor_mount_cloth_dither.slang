// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' dithered fuzzy cloth (`mount_opaque_pbr_cloth_fuzzy_dithered`): the fuzzy
// cloth without detail maps, its albedo's alpha dithered against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the flow
/// map in 14, the emissive map and its colour in 15.
public struct MountClothFuzzyDithered : ID4ActorAnisoGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float vertexMask = i.texcoord11().z;

        float2 nbRaw = d4Sample(normal, uvB.zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float3 dyed = albedoTex.xyz;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, i.texcoord14().xy).x <= 0.0 || !d4DyesOn())
                           ? 0u
                           : (uint(d4Sample(tex54, i.texcoord14().xy).x * 255.0) >> 5) + 1u;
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

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord15().xy).x *
                      (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord15().zw, obj, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float3 base = lerp(albedoTex.xyz, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        // Frost: as the hero's tint; the ice bends the map's normal as the hair's.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float3 nvf = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.roughness = lerp((wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * dyedRough, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     d4Exposure(tex151, exposureSampler);
        float3 overlaid = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.albedo = overlaid;
        HeroFinishIn f;
        f.v = v;
        f.nvf = nvf;
        f.nfin = normalize(nvf);
        f.g = g;
        f.dyeMaskUv = i.texcoord14().xy;
        HeroFinishFuzz.finish(s, overlaid, f, i);

        // The blue noise's step this frame, which the fade and the albedo's alpha both dither by.
        float dither = frac(d4FrameCount() * 1.61802995 + blueNoise.SampleLevel(d4Sampler1, i.position().xy * 0.015625, 0.0).x);
        s.visible = i.color1().x >= dither * 0.995999992 + 0.00200000405;
        s.alpha = albedoTex.w > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
    public static float3 flow(D4Interpolants i)
    {
        return float3(d4Sample(tex88, i.texcoord14().zw).xy * 2.0 - 1.0, mat(AnisoFlowMapStrength));
    }
};
