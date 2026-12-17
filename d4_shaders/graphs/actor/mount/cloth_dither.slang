// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' dithered fuzzy cloth (`mount_opaque_pbr_cloth_fuzzy_dithered`): the fuzzy
// cloth without detail maps, its albedo's alpha dithered against the blue noise.

#include "prelude.slangh"
__include "graphs/actor/mount/cloth";

struct MountClothFuzzyDitheredUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, dyeMask, flow, emissive, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, normal);
        split(i.texcoord14(), dyeMask, flow);
        split(i.texcoord15(), emissive, emissiveColor);
    }
};

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the flow
/// map in 14, the emissive map and its colour in 15.
public struct MountClothFuzzyDithered : actor::IAnisoGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountClothFuzzyDitheredUvs uv = MountClothFuzzyDitheredUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        float ao = sampleMap(ao, uv.ao).x;

        // The dye: as the hero's.
        float4 albedoTex = sampleMap(albedo, uv.albedo);
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uv.dyeMask).x, albedoTex.xyz,
                                    sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        actor::Rim rim = actor::Rim(px.glow(viewNormal));
        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's tint; the ice bends the map's normal as the hair's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nvf = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), px.tbn);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, float2(0.0, 0.0)) +
                                    rim.glow);
        float3 overlaid = actor::darkenAndHighlight(color, death, highlight);
        s.albedo = overlaid;
        HeroFinishIn f;
        f.viewVec = px.viewVec;
        f.viewNormal = nvf;
        f.unitViewNormal = normalize(nvf);
        f.geomNormal = px.geomNormal;
        f.dyeMaskUv = uv.dyeMask;
        HeroFinishFuzz.finish(s, overlaid, f, i);

        // The blue noise's step this frame, which the fade and the albedo's alpha both dither by.
        float dither = ditherNoise(i.position().xy);
        s.visible = i.color1().x >= dither * kDitherVisibleRange + kDitherVisibleFloor;
        s.alpha = albedoTex.w > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
    public static float3 flow(Interpolants i)
    {
        MountClothFuzzyDitheredUvs uv = MountClothFuzzyDitheredUvs(i);
        return float3(toSigned(sampleMap(flowMap, uv.flow).xy), mat(AnisoFlowMapStrength));
    }
};
