// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' glass (`mount_opaque_pbr_glass`): the mount's surface without detail maps,
// rim glow or override colour; the frost lays its ice normal over the map's.

#include "prelude.slangh"

struct MountGlassUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, dyeMask, emissive, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, normal);
        split(i.texcoord14(), dyeMask, emissive);
        emissiveColor = i.texcoord15().xy;
    }
};

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask in 14's xy, the
/// emissive map in 14's zw, the emissive colour map's UV in 15's xy.
public struct MountGlass : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountGlassUvs uv = MountGlassUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);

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

        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's tint; its ice normal laid over the map's.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float2 ice = actor::iceTexel(px.objectPos);
        float2 iceN = toSigned(ice);
        float3 iceNormal = float3(ice.x * kIceNormalSpread - kIceNormalHalf, ice.y * kIceNormalSpread - kIceNormalHalf,
                                  (normalZ(iceN) - 1.0) * kIceNormalDepth + 1.0);
        float3 nf = (iceNormal - n) * frost.cover + n;
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(wet.smoothing(metalness) * dye.roughness);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, px.tbn);
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, float2(0.0, 0.0)));
        s.visible = fadeKept(i);
        s.alpha = albedoTex.w;
        return s;
    }
};
