// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hollow (`mount_opaque_pbr_hollow`): the hollow layer swiped in over the
// mount's surface, the base maps pushed by its distortion where the mask is.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_HOLLOW_LAYER
#define D4_MATTEX_HOLLOW_LAYER 0
#endif
#ifndef D4_MATTEX_HOLLOW_ALBEDO
#define D4_MATTEX_HOLLOW_ALBEDO 0
#endif
#ifndef D4_MATTEX_HOLLOW_NORMAL
#define D4_MATTEX_HOLLOW_NORMAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_ROUGHNESS
#define D4_MATTEX_HOLLOW_ROUGHNESS 0
#endif
#ifndef D4_MATTEX_HOLLOW_METAL
#define D4_MATTEX_HOLLOW_METAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_EMISSIVE
#define D4_MATTEX_HOLLOW_EMISSIVE 0
#endif
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD11, AO and the normal on 12's zw, the distortion on 14's
/// zw, the emissive map on 15's xy and its colour on 16's xy, the detail sets in 19 and
/// 20, the dye mask on 21's xy.
public struct MountHollow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvC = i.texcoord19(), uvD = i.texcoord20();
        float2 uvDye = i.texcoord21().xy;
        float vertexMask = i.texcoord10().z;

        actor::HollowLayer hollow = actor::hollow(uv0, i.texcoord14().zw, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().zw, uvBase0 = hollow.offset + uv0;

        actor::DetailSets sets = actor::DetailSets(uvDye, uvC.xy, uvD.xy, uvD.zw);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                            unpackNormal(sampleMap(tex48, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = DetailNormal(baseN, sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvBase).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = sampleMap(albedo, hollow.offset + i.texcoord11().zw);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        actor::Dye dye = actor::Dye(uv0, sets.mask, albedoMap,
                          lerp(sampleMap(roughness, uvBase0).x,
                               sampleMap(tex113, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount));
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5
                              ? dye.tex.z
                              : lerp(sampleMap(metal, hollow.offset + i.texcoord11().xy).x,
                                     sampleMap(tex117, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(tex86, uvBase0).x,
                          sampleMap(tex202, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float emMap = actor::emissiveMap(i.texcoord15().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(i.texcoord16().xy, objectPos, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
