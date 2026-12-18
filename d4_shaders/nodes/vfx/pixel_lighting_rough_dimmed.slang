// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Fork T's rough light (nodes/vfx/pixel_lighting_rough.slang) under what the dimming lights
// leave (V5 round 3, fork L1): actorlight::shadeDimmed's (nodes/vfx/actor_lighting.slang) on a
// dielectric of Roughness 1, the lit transparent surfaces' `lacuni_trapper_bola`. The dimming
// weighs every light and reflection as actorlight's does; the folds are roughlight's.

#include "prelude.slangh"

namespace diablo4::roughlight
{
/// The unshadowed spot light at CBLights @p row (spotLight's), a sphere where @p sphere, its
/// falloff weighed by @p occlusion; its specular scaled before the light (actorlight's order).
pixellight::LightTerms occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(1.0);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(l.L, l.L));
        float sinSoft = saturate(size.y * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(l.L, reflect(-px.V, px.N), size.x * kInvPi));
        NoL = size.x > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(size.x * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, 0.0, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, l.L);
        NoL = d.NoL;
    }
    float fc = schlick(d.VoH);
    float specular = sphere ? max((fc * kRestQuarter + kF0Quarter) * brdf::distributionGgx(r.a2, d.NoH) *
                                      brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0)
                            : max(brdf::kMicrofacetQuarter / visibilityDenominator(d.NoV, NoL) * (fc * kRestOverPi + kF0OverPi), 0.0);
    float3 lit = l.falloff * occlusion * frame::spotLightColor(row).xyz * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (capsuleLight's), its falloff weighed by @p occlusion; its specular scaled
/// before the light.
pixellight::LightTerms occludedCapsule(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = schlick(d.VoH);
    float specular = max(brdf::kMicrofacetQuarter / visibilityDenominator(d.NoV, d.NoL) * (fc * kRestOverPi + kF0OverPi), 0.0);
    float3 lit = l.falloff * occlusion * frame::capsuleLightColor().xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// frameLights under shadows @p s, every light weighed by @p occlusion as actorlight::lights
/// weighs them.
pixellight::LightTerms occludedLights(pixellight::Pixel px, pixellight::Shadows s, float occlusion, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = directionalLight(px, frame::kForwardSunRow, open * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(directionalLight(px, row, open), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(directionalLight(px, row, s.directional[i] * occlusion), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), true, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), true, s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    if (count.capsule > 0)
        o.add(occludedCapsule(px, occlusion, epsilon));
    return o;
}

/// actorlight::shadeDimmed on a pixel of Metalness 0 and Roughness 1 in @p albedo, before the
/// fog: the lights and the probes' reflections under what the dimming lights leave, then the SH
/// ambient; @p emission (scaled by the frame's) where @p glowing.
public float3 shadeDimmed(pixellight::Pixel px, float3 albedo, bool glowing, float3 emission, SamplerState cubeSampler,
                          float epsilon)
{
    float occlusion = vertexlight::dimming(px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = occludedLights(px, s, occlusion, epsilon);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float3 specColor = pixellight::splitSum(px);
    float3 global = actorlight::probeColor(pass85, cubeSampler, pixellight::toWorld(R), kCubeRoughestMip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), kCubeRoughestMip, occlusion, specColor, local);
    if (probes > 1)
        local = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), kCubeRoughestMip, occlusion, specColor, local);
    float3 ambient = albedo * kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
    float3 color = (((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient;
    return glowing ? color + emission * scene::emissionScale() : color;
}
} // namespace diablo4::roughlight
