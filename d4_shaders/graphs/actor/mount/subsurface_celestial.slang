// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial subsurface (`mount_opaque_subsurface_celestial`): the mount
// subsurface with three parallax-shifted emissive layers through a gradient, under a
// mask that also flattens the normal and smooths the AO and the roughness.

#include "prelude.slangh"

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// dye mask in 14, the translucency and the first emissive layer in 15, the other two in 16.
public struct MountLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs uv = (MonsterUvs)0;
        split(i.texcoord12(), uv.maps.metal, uv.maps.albedo);
        split(i.texcoord13(), uv.subsurface, uv.maps.ao);
        uv.maps.normal = i.texcoord14().xy;
        split(i.texcoord15(), uv.translucency, uv.maps.emissive);
        uv.maps.emissiveColor = i.texcoord16().xy;
        return uv;
    }
};

struct MountSubsurfaceCelestialUvs
{
    float vertexMask;
    float2 dyeMask, layer2, layer3;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        dyeMask = i.texcoord14().zw;
        split(i.texcoord16(), layer2, layer3);
    }
};

public struct MountSubsurfaceCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountSubsurfaceCelestialUvs uvs = MountSubsurfaceCelestialUvs(i);
        MonsterUvs uv = MountLayoutSubsurfaceCelestial.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float2 uvDye = uvs.dyeMask;
        float vertexMask = uvs.vertexMask;

        float maskMap = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw :
                                  px.uv0.xy).x;
        float mask = smoothCurve(saturate(maskMap * kCelestialMaskGain));

        // The mask flattens the normal toward the surface's.
        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(uvs.layer3.x - (tanView.x * depth3) * invLenView,
                            (tanView.y * depth3) * invLenView + uvs.layer3.y);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(uvs.layer2.x - (tanView.x * depth2) * invLenView,
                            (tanView.y * depth2) * invLenView + uvs.layer2.y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.maps.emissive.x - (tanView.x * depth1) * invLenView, (tanView.y * depth1) * invLenView +
                            uv.maps.emissive.y);
        float layer3 = sampleMap(actor::celestialLayer3Map, uv3).x;
        float layer2 = sampleMap(actor::celestialLayer2Map, uv2).x;
        float layer1 = sampleMap(actor::celestialLayer1Map, uv1).x;

        // The dye: as the mount's.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uvDye).x, albedoMap,
                                    sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.maps.metal).x;

        float flow = mad(layer1, layer2, layer3);
        float3 emColor = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(flow, kCelestialRampRow)).xyz;

        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, mask);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = wet.darkening(metalness) * color;

        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float edge = saturate((maskMap - kCelestialEdgeStart) * kCelestialEdgeGain);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = wet.smoothing(metalness) * lerp(dye.roughness, kCelestialRoughness, mask);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * lerp(ao, 1.0, mask);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + // formula
                                    glow);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
