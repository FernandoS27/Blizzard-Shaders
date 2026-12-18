// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Fork L1's black light (nodes/vfx/pixel_lighting_black.slang) under what the dimming lights
// leave (V5 round 3, fork L5): Akarat's golden ghost (`akarat_goldenGhost`). The dimming weighs
// every light and reflection as actorlight::shadeDimmed's does (nodes/vfx/actor_lighting.slang);
// the lights' folds and order are blacklight's.

#include "prelude.slangh"

namespace diablo4::blacklight
{
/// The unshadowed spot light at CBLights @p row (spotLight's), a sphere where @p sphere, its
/// falloff weighed by @p occlusion.
float3 occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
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
    float fc = roughlight::schlick(d.VoH);
    float specular = sphere ? max((fc * roughlight::kRestQuarter + roughlight::kF0Quarter) * brdf::distributionGgx(r.a2, d.NoH) *
                                      brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0)
                            : max(brdf::kMicrofacetQuarter / roughlight::visibilityDenominator(d.NoV, NoL) *
                                      (fc * roughlight::kRestOverPi + roughlight::kF0OverPi), 0.0);
    return l.falloff * occlusion * frame::spotLightColor(row).xyz * specular * saturate(NoL) * scene::specularScale();
}

/// The capsule light (capsuleLight's), its falloff weighed by @p occlusion.
float3 occludedCapsule(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(brdf::kMicrofacetQuarter / roughlight::visibilityDenominator(d.NoV, d.NoL) *
                         (fc * roughlight::kRestOverPi + roughlight::kF0OverPi), 0.0);
    return l.falloff * occlusion * frame::capsuleLightColor().xyz * specular * saturate(d.NoL) * scene::specularScale();
}

/// lights under shadows @p s, every light weighed by @p occlusion as actorlight::lights weighs
/// them: the clouds' cap on the sun's and the directional lights' is the occlusion where lower.
float3 occludedLights(pixellight::Pixel px, pixellight::Shadows s, float occlusion, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    float3 o = 0.0;
    if (count.sun != 0)
        o = directionalLight(px, frame::kForwardSunRow, open * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o = directionalLight(px, row, open) * vertexlight::lightRegion(row, P) + o;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o = directionalLight(px, row, s.directional[i] * occlusion) * vertexlight::lightRegion(row, P) + o;
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o = pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon) + o;
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o = pointLight(px, frame::forwardPointRow(i), false, true, occlusion, epsilon) + o;
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon) + o;
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i] * occlusion, epsilon) + o;
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o = occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon) + o;
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o = occludedSpot(px, frame::forwardSpotRow(i), false, occlusion, epsilon) + o;
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o = spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon) + o;
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o = spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon) + o;
    if (count.capsule > 0)
        o = occludedCapsule(px, occlusion, epsilon) + o;
    return o;
}

/// The black pixel lit as shade's, before the fog, under what the dimming lights leave: the
/// lights' specular and the probes' reflections, each weighed by it (actorlight's probes).
public float3 shadeDimmed(pixellight::Pixel px, SamplerState cubeSampler, float epsilon)
{
    float occlusion = vertexlight::dimming(px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    float3 l = occludedLights(px, s, occlusion, epsilon);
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
    return (l + local) + (global - local) * depthFade;
}
} // namespace diablo4::blacklight
