// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// actorlight's light (nodes/vfx/actor_lighting.slang) on a metal (V5 round 5, fork T2): a
// surface of Metalness 1, whose specular colour is its albedo, as the game's compiler left it.
// With nothing to diffuse it dropped the diffuse and the SH ambient; each light is then used by
// its specular alone, and the compiler ordered that product its own way: the light before n.l,
// the BRDF's specular, n.l, then the frame's specular scale. The emission's product leads with
// the occlusion for the same reason.

#include "prelude.slangh"

namespace diablo4::metallight
{
/// A light's specular where it is all the light gives: the light before n.l (@p light), the
/// BRDF's @p specular, the saturated @p NoL, then the frame's scale, in the game's order.
float3 specularAlone(float3 light, float3 specular, float NoL)
{
    return ((light * specular) * NoL) * scene::specularScale();
}

/// The pixel of view point @p P, normal @p N and view direction @p V on a metal of colour
/// @p f0: nothing diffuse, 1 less the colour its rest.
public pixellight::Pixel pixel(float3 P, float3 N, float3 V, float3 f0, float roughness)
{
    pixellight::Pixel px;
    px.P = P;
    px.N = N;
    px.V = V;
    px.roughness = roughness;
    px.diffuseColor = 0.0;
    px.f0 = f0;
    px.f0Rest = 1.0 - f0;
    return px;
}

/// pixellight::directionalLight's specular at CBLights @p row, its colour weighed by @p weight.
float3 directionalLight(pixellight::Pixel px, int row, float weight)
{
    float3 radiance = frame::directionalLightColor(row).xyz * weight;
    brdf::LightDots d = brdf::lightDots(px.N, px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(F * brdf::kMicrofacetQuarter * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    return specularAlone(radiance, specular, saturate(d.NoL));
}

/// pixellight::pointLight's specular at CBLights @p row (a sphere where @p sphere), its colour
/// weighed by @p shadow.
float3 pointLight(pixellight::Pixel px, int row, bool sphere, float shadow, float epsilon)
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
    return specularAlone(((falloff * shadow) * color.w) * color.xyz, specular, saturate(NoL));
}

/// A spot light's falloff and direction, its BRDF's specular and n.l saturated.
struct SpotParts
{
    vertexlight::LocalLight l;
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
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    p.specular = sphere ? max(F * brdf::kMicrofacetQuarter * (D * r.energy) * vis, 0.0)
                        : max(D * brdf::kMicrofacetQuarter * vis * F, 0.0);
    p.NoL = saturate(NoL);
    return p;
}

/// The unshadowed spot light (actorlight::spotLight), its falloff weighed by @p occlusion.
float3 occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    return specularAlone((p.l.falloff * occlusion) * frame::spotLightColor(row).xyz, p.specular, p.NoL);
}

/// The shadowed spot light (pixellight::spotLight), its colour weighed by @p tint.
float3 shadowedSpot(pixellight::Pixel px, int row, bool sphere, float3 tint, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    return specularAlone((tint * p.l.falloff) * frame::spotLightColor(row).xyz, p.specular, p.NoL);
}

/// The capsule light (actorlight::capsuleLight), its falloff weighed by @p occlusion.
float3 capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * F, 0.0);
    return specularAlone((l.falloff * occlusion) * frame::capsuleLightColor().xyz, specular, saturate(d.NoL));
}

/// actorlight::lights' specular under shadows @p s, every light weighed by @p occlusion.
float3 lights(pixellight::Pixel px, pixellight::Shadows s, float occlusion)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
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
        o = pointLight(px, frame::forwardPointRow(i), true, occlusion, epsilon) + o;
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o = pointLight(px, frame::forwardPointRow(i), false, occlusion, epsilon) + o;
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), true, s.point[i] * occlusion, epsilon) + o;
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), false, s.point[i] * occlusion, epsilon) + o;
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o = occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon) + o;
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o = occludedSpot(px, frame::forwardSpotRow(i), false, occlusion, epsilon) + o;
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o = shadowedSpot(px, frame::forwardShadowedSpotRow(i), true, s.cookie[i] * (s.spot[i] * occlusion), epsilon) + o;
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o = shadowedSpot(px, frame::forwardShadowedSpotRow(i), false, s.cookie[i] * (s.spot[i] * occlusion), epsilon) + o;
    if (count.capsule > 0)
        o = capsuleLight(px, occlusion, epsilon) + o;
    return o;
}

/// actorlight::shade on a metal, before the fog: the lights' and the probes' specular under
/// the occlusion of @p ao (capped by the dimming lights), then @p emission under @p ao, scaled
/// by the frame's.
public float3 shade(pixellight::Pixel px, float ao, float3 emission, SamplerState cubeSampler)
{
    float occlusion = actorlight::occlusion(ao, px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    float3 specular = lights(px, s, occlusion);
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
    return ((specular + local) + (global - local) * depthFade) + (emission * ao) * scene::emissionScale();
}
} // namespace diablo4::metallight
