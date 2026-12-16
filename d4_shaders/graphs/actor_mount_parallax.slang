// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_subsurface_parallax`: the mount's subsurface with its normal, albedo,
// metal and emissive mask read at a parallax offset by a height map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// AO and the subsurface mask in TEXCOORD11, the height map and the dye mask in 12, the
/// translucency and the emissive map in 13, the emissive colour and the roughness in 14.
public struct MountLayoutSubsurfaceParallax : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.subsurface = i.texcoord11().zw;
        u.ao = i.texcoord11().xy;
        u.translucency = i.texcoord13().xy;
        u.emissive = i.texcoord13().zw;
        u.emissiveColor = i.texcoord14().xy;
        return u;
    }
};

/// MountSubsurface at the parallaxed UV.
public struct MountSubsurfaceParallax : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurfaceParallax.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord12().zw;
        float vertexMask = i.texcoord10().z;

        // The height map (TEXCOORD12's xy) offsets the maps along the tangent-space view.
        float height = sampleMap(tex87, i.texcoord12().xy).x;
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 toEye = -viewPos;
        float3 tanView = tangentView(toEye, geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 uvP = float2(i.texcoord12().x - (tanView.x * height) * invViewLen, (tanView.y * height) * invViewLen + i.texcoord12().y);

        float3 n = unpackNormal(sampleMap(normal, uvP).xy);
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float boundsHeight = actor::boundsHeight(objectPos);

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uvP).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvDye).x, albedoMap, sampleMap(roughness, i.texcoord14().zw).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvP).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, uvP).x;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float glow = actor::rimGlow(normalize(viewNormal), boundsHeight);
        float4 over = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = wet.darkening(metalness) * color;

        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = wet.smoothing(metalness) * dye.roughness;
        s.metal = frost.metal(metalness);
        s.ao = ao * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvP).w;
        return s;
    }
};
