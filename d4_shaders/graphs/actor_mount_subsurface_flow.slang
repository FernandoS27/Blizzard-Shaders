// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' subsurface with a flowing glow (`mount_opaque_subsurface_emissiveFlow`): the
// mount subsurface, its emission two maps' product through a gradient under the mask,
// which also smooths the AO and roughens the surface.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Laid out as MountLayoutSubsurface; the flow's two maps on TEXCOORD15's zw and 16's xy.
public struct MountSubsurfaceFlow : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MountLayoutSubsurface.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvDye = i.texcoord14().zw;
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sampleMap(tex54, uvDye).x, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the flow (two maps' product) through the gradient, under the mask.
        float flow = sampleMap(tex201, uv.emissive).x * sampleMap(tex202, i.texcoord16().xy).x;
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float3 emColor = sampleMapWith(tex89, dissolveSampler, float2(flow, 0.200000003)).xyz;

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask * flow);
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
        s.roughness = wet.smoothing(metalness) * lerp(dye.roughness, 0.899999976, mask);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         lerp(mat(EmissiveGradientMin), mat(EmissiveGradientMax), flow) * mask + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
