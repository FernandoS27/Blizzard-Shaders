// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' twitching cloth (`hero_opaque_cloth_twitch` and its alpha test): the cloth
// with its normal, roughness, albedo and emissive mask also read at a second UV set and
// mixed in by a vertex weight.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// TEXCOORD17: x the twitch's weight, yz its UV. Metal and AO in TEXCOORD11, albedo and
/// the normal in 12, the detail sets in 13 and 14, the flow map and emissive map in 15.
public struct HeroClothTwitch<D : IHeroDissolve> : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 flowXy = d4Sample(tex88, i.texcoord15().xy).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 twitch = i.texcoord17();
        float twitchWeight = twitch.x, baseWeight = 1.0 - twitch.x;
        float2 uvTwitch = twitch.yz;
        float4 uvA = float4(i.texcoord11().xy, i.texcoord12().xy), uvB = float4(i.texcoord11().zw, i.texcoord12().zw);
        float4 uvC = i.texcoord13(), uvD = i.texcoord14();
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord10().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map and the twitch's mixed, then each detail set's map laid over.
        float3 mixedN = d4UnpackNormal(d4Sample(normal, uvTwitch).xy) * twitchWeight +
                        d4UnpackNormal(d4Sample(normal, uvB.zw).xy) * baseWeight;
        float3 n = sets.laidStepwise(mixedN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);

        float4 albedoBase = d4Sample(albedo, uvA.zw);
        float3 albedoMap = albedoBase.xyz * baseWeight + d4Sample(albedo, uvTwitch).xyz * twitchWeight;
        D4Dye dye = D4Dye(uv0, sets.mask, albedoMap,
                          d4Sample(roughness, uv0).x * baseWeight + d4Sample(roughness, uvTwitch).x * twitchWeight);

        float emMask = d4Sample(tex86, uv0).x * baseWeight + d4Sample(tex86, uvTwitch).x * twitchWeight;
        float twoSided = mat(FresnelDoubleSided);
        float mask = d4EmissiveSharpen(emMask);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = HeroClothFuzzy.albedo(overlaid, vd, nvFrostedUnit, nFrosted.z);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, uv0).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glowBefore) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                             d4Exposure(tex151, exposureSampler) +
                         glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(albedoBase.w, d4BoundsAngle(obj), i);
        return s;
    }
};
