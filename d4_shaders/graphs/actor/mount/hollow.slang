// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hollow (`mount_opaque_pbr_hollow`): the hollow layer swiped in over the
// mount's surface, the base maps pushed by its distortion where the mask is.

#include "prelude.slangh"

struct MountHollowUvs
{
    float vertexMask;
    float2 metal, albedo, base, distortion, emissive, emissiveColor, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        base = i.texcoord12().zw;
        distortion = i.texcoord14().zw;
        emissive = i.texcoord15().xy;
        emissiveColor = i.texcoord16().xy;
        detail1 = i.texcoord19().xy;
        split(i.texcoord20(), detail2, detail3);
        dyeMask = i.texcoord21().xy;
    }
};

/// Metal and albedo in TEXCOORD11, AO and the normal on 12's zw, the distortion on 14's
/// zw, the emissive map on 15's xy and its colour on 16's xy, the detail sets in 19 and
/// 20, the dye mask on 21's xy.
public struct MountHollow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountHollowUvs uv = MountHollowUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvDye = uv.dyeMask;
        float vertexMask = uv.vertexMask;

        actor::HollowLayer hollow = actor::hollow(px.uv0.xy, uv.distortion, D4_MATTEX_HOLLOW_LAYER,
                                                  D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + uv.base, uvBase0 = hollow.offset + px.uv0.xy;

        actor::DetailSets sets = actor::DetailSets(uvDye, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                            unpackNormal(sampleMap(actor::hollowNormalMap, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = DetailNormal(baseN, sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvBase).x;
        float height = actor::boundsHeight(px.objectPos);

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = sampleMap(albedo, hollow.offset + uv.albedo);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap,
                                    lerp(sampleMap(roughness, uvBase0).x,
                                         sampleMap(actor::hollowRoughnessMap, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x,
                                         amount));
        float metalness = matOn(UsesDyeOpacityPackedTexture)
                              ? dye.tex.z
                              : lerp(sampleMap(metal, hollow.offset + uv.metal).x,
                                     sampleMap(actor::hollowMetalMap, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(emissiveMaskMap, uvBase0).x,
                          sampleMap(actor::hollowEmissiveMap, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, float2(0.0, 0.0)) + glow);
        s.visible = fadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
