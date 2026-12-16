// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' twitching cloth (`hero_opaque_cloth_twitch` and its alpha test): the cloth
// with its normal, roughness, albedo and emissive mask also read at a second UV set and
// mixed in by a vertex weight.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// TEXCOORD17: x the twitch's weight, yz its UV. Metal and AO in TEXCOORD11, albedo and
/// the normal in 12, the detail sets in 13 and 14, the flow map and emissive map in 15.
public struct HeroClothTwitch<D : IHeroDissolve> : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = sampleMap(tex88, i.texcoord15().xy).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 twitch = i.texcoord17();
        float twitchWeight = twitch.x, baseWeight = 1.0 - twitch.x;
        float2 uvTwitch = twitch.yz;
        float4 uvA = float4(i.texcoord11().xy, i.texcoord12().xy), uvB = float4(i.texcoord11().zw, i.texcoord12().zw);
        float4 uvC = i.texcoord13(), uvD = i.texcoord14();
        float4 uvE = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord10().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map and the twitch's mixed, then each detail set's map laid over.
        float3 mixedN = unpackNormal(sampleMap(normal, uvTwitch).xy) * twitchWeight +
                        unpackNormal(sampleMap(normal, uvB.zw).xy) * baseWeight;
        float3 n = sets.laidStepwise(mixedN);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));

        float4 albedoBase = sampleMap(albedo, uvA.zw);
        float3 albedoMap = albedoBase.xyz * baseWeight + sampleMap(albedo, uvTwitch).xyz * twitchWeight;
        actor::Dye dye = actor::Dye(uv0, sets.mask, albedoMap,
                          sampleMap(roughness, uv0).x * baseWeight + sampleMap(roughness, uvTwitch).x * twitchWeight);

        float emMask = sampleMap(tex86, uv0).x * baseWeight + sampleMap(tex86, uvTwitch).x * twitchWeight;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        float3 overlaid = lerp(lit, over.xyz, over.w * glow);
        float3 fuzzy = HeroClothFuzzy.albedo(overlaid, viewDir, nvFrostedUnit, nFrosted.z);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - sampleMap(tex108, uv0).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glowBefore) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                             readExposure(tex151, exposureSampler) +
                         glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoBase.w, actor::boundsAngle(objectPos), i);
        return s;
    }
};
