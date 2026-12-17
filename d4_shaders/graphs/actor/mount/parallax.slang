// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_subsurface_parallax`: the mount's subsurface with its normal, albedo,
// metal and emissive mask read at a parallax offset by a height map.

#include "prelude.slangh"

/// AO and the subsurface mask in TEXCOORD11, the height map and the dye mask in 12, the
/// translucency and the emissive map in 13, the emissive colour and the roughness in 14.
public struct MountLayoutSubsurfaceParallax : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.ao, u.subsurface);
        split(i.texcoord13(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord14().xy;
        return u;
    }
};

struct MountSubsurfaceParallaxUvs
{
    float vertexMask;
    float2 height, dyeMask, roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord12(), height, dyeMask);
        roughness = i.texcoord14().zw;
    }
};

/// MountSubsurface at the parallaxed UV.
public struct MountSubsurfaceParallax : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountSubsurfaceParallaxUvs uvs = MountSubsurfaceParallaxUvs(i);
        MonsterUvs uv = MountLayoutSubsurfaceParallax.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float2 uvDye = uvs.dyeMask;
        float vertexMask = uvs.vertexMask;

        // The height map (TEXCOORD12's xy) offsets the maps along the tangent-space view.
        float height = sampleMap(actor::heightMap, uvs.height).x;
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3 toEye = -px.viewPos;
        float3 tanView = tangentView(toEye, px.geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 uvP = float2(uvs.height.x - (tanView.x * height) * invViewLen, (tanView.y * height) * invViewLen + uvs.height.y);

        float3 n = unpackNormal(sampleMap(normal, uvP).xy);
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float boundsHeight = actor::boundsHeight(px.objectPos);

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uvP).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uvDye).x, albedoMap,
                                    sampleMap(roughness, uvs.roughness).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uvP).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, uvP).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), boundsHeight));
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
        s.alpha = sampleMap(albedo, uvP).w;
        return s;
    }
};
