// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' dithered fuzzy cloth (`mount_opaque_pbr_cloth_fuzzy_dithered`): the fuzzy
// cloth without detail maps, its albedo's alpha dithered against the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the flow
/// map in 14, the emissive map and its colour in 15.
public struct MountClothFuzzyDithered : actor::IAnisoGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float vertexMask = i.texcoord11().z;

        float2 baseRaw = sampleMap(normal, uvB.zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uvA.zw);
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, i.texcoord14().xy).x, albedoTex.xyz, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord15().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord15().zw, objectPos, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's tint; the ice bends the map's normal as the hair's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nvf = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     readExposure(tex151, exposureSampler);
        float3 overlaid = actor::darkenAndHighlight(color, death, highlight);
        s.albedo = overlaid;
        HeroFinishIn f;
        f.viewVec = viewVec;
        f.viewNormal = nvf;
        f.unitViewNormal = normalize(nvf);
        f.geomNormal = geomNormal;
        f.dyeMaskUv = i.texcoord14().xy;
        HeroFinishFuzz.finish(s, overlaid, f, i);

        // The blue noise's step this frame, which the fade and the albedo's alpha both dither by.
        float dither = ditherNoise(i.position().xy);
        s.visible = i.color1().x >= dither * 0.995999992 + 0.00200000405;
        s.alpha = albedoTex.w > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
    public static float3 flow(Interpolants i)
    {
        return float3(sampleMap(tex88, i.texcoord14().zw).xy * 2.0 - 1.0, mat(AnisoFlowMapStrength));
    }
};
