// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' celestial subsurface (`hero_opaque_subsurface_celestial`): the mounts'
// three parallax-shifted layers through a gradient, laid on the albedo by a lerp, with the
// hero's frost, hit flash and override; the alpha dithered against the blue noise.

#include "prelude.slangh"

/// Metal and AO in TEXCOORD12, albedo and the subsurface mask in 13, the normal and the dye
/// mask in 14, the translucency and the first layer in 15, the other two in 16; the
/// gradient's row mask in 17's xy.
public struct HeroLayoutSubsurfaceCelestial : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.ao);
        split(i.texcoord13(), u.maps.albedo, u.subsurface);
        u.maps.normal = i.texcoord14().xy;
        split(i.texcoord15(), u.translucency, u.maps.emissive);
        return u;
    }
};

struct HeroSubsurfaceCelestialUvs
{
    float vertexMask;
    float2 dyeMask, layer2, layer3, gradientRow;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        dyeMask = i.texcoord14().zw;
        split(i.texcoord16(), layer2, layer3);
        gradientRow = i.texcoord17().xy;
    }
};

public struct HeroSubsurfaceCelestial : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroSubsurfaceCelestialUvs uvs = HeroSubsurfaceCelestialUvs(i);
        MonsterUvs uv = HeroLayoutSubsurfaceCelestial.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float2 uvDye = uvs.dyeMask;
        float vertexMask = uvs.vertexMask;

        float maskMap = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw :
                                  px.uv0.xy).x;
        float mask = smoothCurve(saturate(maskMap * kCelestialMaskGain));
        float ao = lerp(sampleMap(ao, uv.maps.ao).x, 1.0, mask);

        // The mask flattens the normal toward the surface's.
        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 n = float3(baseXy.x - baseXy.x * mask, baseXy.y - baseXy.y * mask, (1.0 - baseZ) * mask + baseZ);
        float3 viewNormal = mul(n, px.tbn);

        float height = actor::boundsHeight(px.objectPos);

        // Frost: the hero's, on the mask's lifted AO.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float3 nvFrostedUnit = normalize(nvFrosted);

        // The three layers, each pushed along the view by its depth.
        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float depth3 = mat(Emissive3ParallaxDepth) - 0.5;
        float2 uv3 = float2(uvs.layer3.x - (tanView.x * depth3) * invViewLen,
                            (tanView.y * depth3) * invViewLen + uvs.layer3.y);
        float depth2 = mat(Emissive2ParallaxDepth) - 0.5;
        float2 uv2 = float2(uvs.layer2.x - (tanView.x * depth2) * invViewLen,
                            (tanView.y * depth2) * invViewLen + uvs.layer2.y);
        float depth1 = mat(Emissive1ParallaxDepth) - 0.5;
        float2 uv1 = float2(uv.maps.emissive.x - (tanView.x * depth1) * invViewLen, (tanView.y * depth1) * invViewLen +
                            uv.maps.emissive.y);
        float row = 1.0 - sampleMap(actor::gradientRowMap, uvs.gradientRow).x * mat(ColorGradientV);
        float layer3 = sampleMap(actor::celestialLayer3Map, uv3).x;
        float layer2 = sampleMap(actor::celestialLayer2Map, uv2).x;
        float layer1 = sampleMap(actor::celestialLayer1Map, uv1).x;
        float flow = mad(layer1, layer2, layer3);

        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sampleMap(dyeMaskMap, uvDye).x, albedoMap,
                                    sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.maps.metal).x;

        actor::HitFlash hit = px.hit(viewNormal);

        // The gradient over the dye.color albedo, the override on the mapped normal's rim, then
        // the hit flash, the wetness and the frost.
        float3 gradient = sampleMapWith(actor::colorRampMap, dissolveSampler, float2(flow, row)).xyz;
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, gradient, mat(AlbedoGradientMapLerp));
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float edge = saturate((maskMap - kCelestialEdgeStart) * kCelestialEdgeGain);
        float coverage = (sampleMap(albedo, uv.maps.albedo).w * i.color0().x) * mat(AlphaBrightnessGlobal);

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(wet.smoothing(metalness) * lerp(dye.roughness, kCelestialRoughness, mask));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight,
                                    ((((edge * edge) * flow) * mat(EmissiveMultiplier)) * (3.0 - edge * 2.0) + // formula
                                     glowBefore) + hit.emission()) + glow;
        s.visible = coverage >= ditherThreshold(i.position().xy);
        s.alpha = s.visible ? 1.0 : 0.0;
        return s;
    }
};
