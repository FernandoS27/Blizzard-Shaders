// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// actorlight's light (nodes/vfx/actor_lighting.slang) on skin (V5 round 5, fork T2): the
// dielectric's specular colour is skin's 0.028 (gbuffer::kSkinF0), and every light wraps n.l by
// a tenth of CBStatic 3.y as the G-buffer's skin does (brdf::kSkinWrapScale), in the light both
// the diffuse and the specular take. Each light is pixellight's or actorlight's, in its order.

#include "prelude.slangh"

namespace diablo4::wraplight
{
/// What is left of 1 above skin's specular colour.
static const float kSkinRest = 0.972; // formula: 1 - gbuffer::kSkinF0

/// The pixel of view point @p P, normal @p N and view direction @p V in @p albedo and @p metal,
/// its dielectric skin's.
public pixellight::Pixel pixel(float3 P, float3 N, float3 V, float3 albedo, float metal, float roughness)
{
    pixellight::Pixel px;
    px.P = P;
    px.N = N;
    px.V = V;
    px.roughness = roughness;
    px.diffuseColor = (albedo - metal * albedo) * kInvPi;
    float3 tint = metal * (albedo - gbuffer::kSkinF0);
    px.f0 = tint + gbuffer::kSkinF0;
    px.f0Rest = kSkinRest - tint;
    return px;
}

/// @p NoL wrapped as skin's, normalised.
float wrapped(float NoL)
{
    float wrap = scene::skinWrap() * brdf::kSkinWrapScale;
    return saturate((wrap + NoL) / ((wrap + 1.0) * (wrap + 1.0)));
}

/// pixellight::directionalLight at CBLights @p row, its colour weighed by @p weight.
pixellight::LightTerms directionalLight(pixellight::Pixel px, int row, float weight)
{
    float3 radiance = frame::directionalLightColor(row).xyz * weight;
    brdf::LightDots d = brdf::lightDots(px.N, px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(F * brdf::kMicrofacetQuarter * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = radiance * wrapped(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// pixellight::pointLight at CBLights @p row (a sphere where @p sphere), its colour weighed by
/// @p shadow.
pixellight::LightTerms pointLight(pixellight::Pixel px, int row, bool sphere, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(toLight, toLight));
        float sinAlpha = saturate((1.0 - r.a) * invDist * shape.z);
        float sinSoft = saturate(shape.w * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(toLight, reflect(-px.V, px.N), shape.z));
        NoL = shape.z > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(shape.z * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, normalize(toLight));
        NoL = d.NoL;
    }
    float3 F = brdf::fresnelSchlick(color.w * px.f0, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH) * r.energy;
    float3 specular = max(D * brdf::kMicrofacetQuarter * F * brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0);
    float3 lit = falloff * shadow * color.xyz * wrapped(NoL);
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = specular * color.w * scene::specularScale() * lit;
    return o;
}

/// A spot light's falloff and direction, its BRDF's Fresnel and specular, and n.l wrapped.
struct SpotParts
{
    vertexlight::LocalLight l;
    float3 F;
    float3 specular;
    float NoL;
};

/// The parts of the spot light at CBLights @p row (pixellight::spotLight's), a sphere where
/// @p sphere.
SpotParts spotParts(pixellight::Pixel px, int row, bool sphere, float epsilon)
{
    SpotParts p;
    p.l = vertexlight::spotLight(row, px.P, epsilon);
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(p.l.L, p.l.L));
        float sinAlpha = saturate((1.0 - r.a) * invDist * size.x);
        float sinSoft = saturate(size.y * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(p.l.L, reflect(-px.V, px.N), size.x * kInvPi));
        NoL = size.x > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(size.x * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, p.l.L);
        NoL = d.NoL;
    }
    p.F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    p.specular = sphere ? max(p.F * brdf::kMicrofacetQuarter * (D * r.energy) * vis, 0.0)
                        : max(D * brdf::kMicrofacetQuarter * vis * p.F, 0.0);
    p.NoL = wrapped(NoL);
    return p;
}

/// The unshadowed spot light (actorlight::spotLight), its falloff weighed by @p occlusion.
pixellight::LightTerms occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    float3 lit = p.l.falloff * occlusion * frame::spotLightColor(row).xyz * p.NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * p.specular * lit;
    o.diffuse = (1.0 - p.F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The shadowed spot light (pixellight::spotLight), its colour weighed by @p tint.
pixellight::LightTerms shadowedSpot(pixellight::Pixel px, int row, bool sphere, float3 tint, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    float3 lit = tint * p.l.falloff * frame::spotLightColor(row).xyz * p.NoL;
    pixellight::LightTerms o;
    o.specular = lit * p.specular * scene::specularScale();
    o.diffuse = (1.0 - p.F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (actorlight::capsuleLight), its falloff weighed by @p occlusion.
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * F, 0.0);
    float3 lit = l.falloff * occlusion * frame::capsuleLightColor().xyz * wrapped(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// actorlight::lights under shadows @p s, every light weighed by @p occlusion.
pixellight::LightTerms lights(pixellight::Pixel px, pixellight::Shadows s, float occlusion)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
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
        o.add(pointLight(px, frame::forwardPointRow(i), true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), false, s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(shadowedSpot(px, frame::forwardShadowedSpotRow(i), true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(shadowedSpot(px, frame::forwardShadowedSpotRow(i), false, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, occlusion, epsilon));
    return o;
}

/// actorlight::shade on skin, before the fog: the lights and the probes' reflections under the
/// occlusion of @p ao (capped by the dimming lights), then the ambient and @p emission (scaled by
/// the frame's) under @p ao.
public float3 shade(pixellight::Pixel px, float ao, float3 emission, SamplerState cubeSampler)
{
    float occlusion = actorlight::occlusion(ao, px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(px, s, occlusion);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = actorlight::probeColor(pass85, cubeSampler, pixellight::toWorld(R), mip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, local);
    if (probes > 1)
        local = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, local);
    return (((l.diffuse + l.specular) + local) + (global - local) * depthFade) +
           (emission * scene::emissionScale() + pixellight::ambient(px)) * ao;
}
} // namespace diablo4::wraplight
