// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' other surfaces: the subsurface (`mount_opaque_subsurface` and its alpha
// test), the mount's dyes over one normal map.

#include "prelude.slangh"
/// Metal and the subsurface mask in TEXCOORD12, albedo and AO in 13, the normal and the
/// dye mask in 14, the translucency and the emissive map in 15, the emissive colour in 16.
public struct MountLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.subsurface);
        split(i.texcoord13(), u.maps.albedo, u.maps.ao);
        u.maps.normal = i.texcoord14().xy;
        split(i.texcoord15(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord16().xy;
        return u;
    }
};

struct MountSubsurfaceUvs
{
    float vertexMask;
    float2 dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        dyeMask = i.texcoord14().zw;
    }
};

/// `mount_opaque_subsurface`: the mount's dye and emission on one normal map, no vertex
/// colour; the wetness darkens less, frost spares the subsurface and bends no normal,
/// and leaves the roughness be.
public struct MountSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountSubsurfaceUvs uvs = MountSubsurfaceUvs(i);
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

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float mask = sampleMap(emissiveMaskMap, uvEm).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float3 base = dye.over(albedoMap);
        float3 color = em.over(base);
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
        s.roughness = wet.smoothing(metalness) * dye.roughness;
        s.metal = frost.metal(metalness);
        s.ao = ao * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, em.term() + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
