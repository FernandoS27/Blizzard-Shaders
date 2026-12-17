// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_twitch` and its alpha test: the mount surface without detail sets,
// its normal, albedo, emissive mask and roughness each blending their base sample
// toward one at TEXCOORD15's twitch UV (yz) by its weight (x), as the items' twitch.

#include "prelude.slangh"

struct MountTwitchUvs
{
    float vertexMask, twitchWeight;
    float2 metal, ao, albedo, normal, dyeMask, emissive, emissiveColor, twitch;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, ao);
        split(i.texcoord12(), albedo, normal);
        split(i.texcoord13(), dyeMask, emissive);
        emissiveColor = i.texcoord14().xy;
        twitchWeight = i.texcoord15().x;
        twitch = i.texcoord15().yz;
    }
};

/// Metal and AO in TEXCOORD11, albedo and the normal in 12, the dye mask and the
/// emissive map in 13, the emissive colour map in 14.
public struct MountTwitch<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountTwitchUvs uv = MountTwitchUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;
        float w = uv.twitchWeight, iw = 1.0 - w;
        float2 tuv = uv.twitch;

        float3 n = unpackNormal(sampleMap(normal, tuv).xy) * w + unpackNormal(sampleMap(normal, uv.normal).xy) * iw;

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        float4 albedoBase = sampleMap(albedo, uv.albedo);
        float3 albedoMap = sampleMap(albedo, tuv).xyz * w + albedoBase.xyz * iw;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uv.dyeMask).x, albedoMap, sampleMap(roughness, tuv).x *
                                    w + sampleMap(roughness, px.uv0.xy).x * iw);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        float mask = sampleMap(emissiveMaskMap, tuv).x * w + sampleMap(emissiveMaskMap, px.uv0.xy).x * iw;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float3 base = dye.over(albedoMap);
        float3 color = em.over(base);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = actor::emitted(highlight, em.term() + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoBase.w, i);
        return s;
    }
};
