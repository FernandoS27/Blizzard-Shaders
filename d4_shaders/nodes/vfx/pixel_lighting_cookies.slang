// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// pixellight's lights (nodes/vfx/pixel_lighting.slang) where the spots that cast no shadow cast
// projected textures too (V5 round 3, fork A; `_vertexAnim_noUVDist`): the pass's projected
// texture slots past the shadowed spots' are theirs, each spot names its slot, and one naming
// none weighs its colour by its row's tint (frame::spotLightTint).

#include "prelude.slangh"

namespace diablo4::cookielight
{
/// The unshadowed spots' projected textures, 1 in a slot they do not hold.
struct SpotCookies
{
    float3 cookie[4];
};

/// Projected texture slot @p k is an unshadowed spot's: the pass holds more than @p k of them
/// (@p cookies) and the shadowed spots fewer than k + 1.
bool holds(int k, int cookies, int shadowedSpots)
{
    return cookies > k && shadowedSpots <= k;
}

/// The unshadowed spots' projected textures at the pixel.
SpotCookies spotCookies(pixellight::Pixel px)
{
    float3 P = px.P;
    float4 world = float4(vertex::applyRow(scene::inverseViewRow(0), P), vertex::applyRow(scene::inverseViewRow(1), P),
                          vertex::applyRow(scene::inverseViewRow(2), P), vertex::applyRow(scene::inverseViewRow(3), P));
    int cookies = frame::forwardSpotCookieCount();
    int shadowed = frame::forwardLightCounts().shadowedSpot;
    SpotCookies c;
    c.cookie[0] = holds(0, cookies, shadowed) ? pixellight::cookie(pass136, 0, world) : 1.0;
    c.cookie[1] = holds(1, cookies, shadowed) ? pixellight::cookie(pass137, 1, world) : 1.0;
    c.cookie[2] = holds(2, cookies, shadowed) ? pixellight::cookie(pass138, 2, world) : 1.0;
    c.cookie[3] = holds(3, cookies, shadowed) ? pixellight::cookie(pass139, 3, world) : 1.0;
    return c;
}

/// What the unshadowed spot at CBLights @p row weighs its colour by: the projected texture of
/// the slot it names, or its tint.
float3 spotTint(int row, SpotCookies c)
{
    switch (frame::spotLightCookie(row))
    {
    case 0: return c.cookie[0];
    case 1: return c.cookie[1];
    case 2: return c.cookie[2];
    case 3: return c.cookie[3];
    default: return frame::spotLightTint(row).xyz;
    }
}

/// The unshadowed spot light at CBLights @p row (pixellight::spotLight's), a sphere where
/// @p sphere, its colour weighed by @p tint after its falloff.
pixellight::LightTerms spotLight(pixellight::Pixel px, int row, bool sphere, float3 tint, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(l.L, l.L));
        float sinAlpha = saturate((1.0 - r.a) * invDist * size.x);
        float sinSoft = saturate(size.y * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(l.L, reflect(-px.V, px.N), size.x * kInvPi));
        NoL = size.x > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(size.x * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, l.L);
        NoL = d.NoL;
    }
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    float3 specular = sphere ? max(F * brdf::kMicrofacetQuarter * (D * r.energy) * vis, 0.0)
                             : max(D * brdf::kMicrofacetQuarter * vis * F, 0.0);
    float3 lit = l.falloff * tint * frame::spotLightColor(row).xyz * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// pixellight::lights with the unshadowed spots' projected textures @p c.
pixellight::LightTerms lights(pixellight::Pixel px, pixellight::Shadows s, SpotCookies c)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float cloud = pixellight::clouds(P);
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = pixellight::directionalLight(px, frame::kForwardSunRow, min(1.0, cloud) * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, min(1.0, cloud)), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, s.directional[i]), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, false, 1.0, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), false, false, 1.0, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i], epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i], epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        o.add(spotLight(px, row, true, spotTint(row, c), epsilon));
    }
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        o.add(spotLight(px, row, false, spotTint(row, c), epsilon));
    }
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(pixellight::spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * s.spot[i], epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(pixellight::spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * s.spot[i], epsilon));
    if (count.capsule > 0)
        o.add(pixellight::capsuleLight(px, epsilon));
    return o;
}

/// pixellight::shade with the unshadowed spots' projected textures.
public float3 shade(pixellight::Pixel px, float3 emission, SamplerState cubeSampler)
{
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(px, s, spotCookies(px));
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = max(scene::specularScale() * pass85.SampleLevel(cubeSampler, scene::probeCoord(pixellight::toWorld(R)), mip).rgb *
                        specColor, 0.0);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = pixellight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, specColor, local);
    if (probes > 1)
        local = pixellight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, specColor, local);
    return ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + pixellight::ambient(px)) +
           emission * scene::emissionScale();
}
} // namespace diablo4::cookielight
