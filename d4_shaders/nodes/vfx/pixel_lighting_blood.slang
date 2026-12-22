// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// glasslight (nodes/vfx/pixel_lighting_glass.slang) on a blood whose albedo has no red. As with
// magentalight's green (nodes/vfx/pixel_lighting_magenta.slang), the game's compiler dropped
// red's diffuse, ambient and emission, and ordered its specular its own way; green and blue
// are actorlight's.

#include "prelude.slangh"

namespace diablo4::bloodlight
{
/// Red's specular, in magentalight::green's order.
float red(float light, float specular, float NoL) { return magentalight::green(light, specular, NoL); }

/// pixellight::directionalLight at CBLights @p row, its colour weighed by @p weight.
pixellight::LightTerms directionalLight(pixellight::Pixel px, int row, float weight)
{
    float3 radiance = frame::directionalLightColor(row).xyz * weight;
    brdf::LightDots d = brdf::lightDots(px.N, px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0,
                                              frame::directionalLightSinSoft(row));
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(F * brdf::kMicrofacetQuarter * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float NoL = saturate(d.NoL);
    float3 lit = radiance * NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.specular.x = red(radiance.x, specular.x, NoL);
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// pixellight::pointLight at CBLights @p row, a sphere where @p sphere, its colour weighed by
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
    float NoLs = saturate(NoL);
    float3 lit = falloff * shadow * color.xyz * NoLs;
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = specular * color.w * scene::specularScale() * lit;
    o.specular.x = red(((falloff * shadow) * color.w) * color.x, specular.x, NoLs);
    return o;
}

/// The spot light at CBLights @p row, a sphere where @p sphere, its falloff weighed by @p tint:
/// pixellight::spotLight's where @p shadowed, else actorlight::spotLight's.
pixellight::LightTerms spotLight(pixellight::Pixel px, int row, bool sphere, bool shadowed, float3 tint, float epsilon)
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
    float NoLs = saturate(NoL);
    float3 light = tint * l.falloff * frame::spotLightColor(row).xyz;
    float3 lit = light * NoLs;
    pixellight::LightTerms o;
    o.specular = shadowed ? lit * specular * scene::specularScale() : scene::specularScale() * specular * lit;
    o.specular.x = red(light.x, specular.x, NoLs);
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// actorlight::capsuleLight, its falloff weighed by @p occlusion.
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * F, 0.0);
    float NoL = saturate(d.NoL);
    float3 light = l.falloff * occlusion * frame::capsuleLightColor().xyz;
    float3 lit = light * NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.specular.x = red(light.x, specular.x, NoL);
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// actorlight::lights through these lights.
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
        o.add(spotLight(px, frame::forwardSpotRow(i), true, false, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), false, false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, occlusion, epsilon));
    return o;
}

/// glasslight::shade, emissive and refracting by @p translucency: green and blue its sum; red
/// the lights' specular, the probes' reflections and their light through the pixel alone.
public float3 shade(pixellight::Pixel px, float3 emission, float3 translucency, SamplerState cubeSampler)
{
    float occlusion = vertexlight::dimming(px.P);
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
    float3 color = (((l.diffuse + l.specular) + local) + (global - local) * depthFade) + pixellight::ambient(px) +
                   emission * scene::emissionScale();
    color.x = (local.x + l.specular.x) + (global.x - local.x) * depthFade;
    return color + glasslight::transmitted(refractlight::refracted(px, cubeSampler, depthFade), translucency);
}
} // namespace diablo4::bloodlight
