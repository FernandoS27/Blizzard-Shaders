// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' subsurface with a flowing glow (`mount_opaque_subsurface_emissiveFlow`): the
// mount subsurface, its emission two maps' product through a gradient under the mask,
// which also smooths the AO and roughens the surface.

#include "prelude.slangh"
__include "graphs/actor/mount/subsurface";

struct MountSubsurfaceFlowUvs
{
    float vertexMask;
    float2 dyeMask, flowMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        dyeMask = i.texcoord14().zw;
        flowMask = i.texcoord16().xy;
    }
};

/// Laid out as MountLayoutSubsurface; the flow's two maps on TEXCOORD15's zw and 16's xy.
public struct MountSubsurfaceFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountSubsurfaceFlowUvs uvs = MountSubsurfaceFlowUvs(i);
        MonsterUvs uv = MountLayoutSubsurface.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvDye = uvs.dyeMask;
        float vertexMask = uvs.vertexMask;

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uvDye).x, albedoMap,
                                    sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.maps.metal).x;

        // Emission: the flow (two maps' product) through the gradient, under the mask.
        float flow = sampleMap(actor::emissiveTextureMap, uv.maps.emissive).x *
                     sampleMap(actor::flowMaskMap, uvs.flowMask).x;
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float3 emColor = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(flow, kCelestialRampRow)).xyz;

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask * flow);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = wet.darkening(metalness) * color;

        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = wet.smoothing(metalness) * lerp(dye.roughness, kCelestialRoughness, mask);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, lerp(mat(EmissiveGradientMin), mat(EmissiveGradientMax), flow) * mask +
                                    rim.glow);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
