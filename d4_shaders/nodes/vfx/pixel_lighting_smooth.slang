// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The dielectric's light under the dimming lights (nodes/vfx/pixel_lighting_dielectric_dimmed.slang)
// on a pixel of Roughness 0 (V5 round 5, fork G): the refracting VAT actor's screen-mapped
// variant, whose program has GGX at brdf's floor alpha folded into the lights that are no sphere
// (the flat point and spot lights and the capsule). A light the folds leave as it was is
// dielectriclight's or pixellight's.

#include "prelude.slangh"

namespace diablo4::smoothlight
{
/// GGX at brdf's floor alpha a (roughness 0): a² by Cook-Torrance's quarter, what 1 + n.h² (a² - 1)
/// leaves of n.h², and that by pi, as the game folds them.
static const float kA2Quarter = 1.56855604e-05; // formula: 0.007921² / 4
static const float kRest = 0.999937236;         // formula: 1 - 0.007921²
static const float kPiRest = 3.14139557;        // formula: pi (1 - 0.007921²)

/// GGX at the floor alpha by the quarter, its denominator's pi distributed over its base.
float ggxQuarter(float NoH)
{
    float NoH2 = NoH * NoH;
    return kA2Quarter / ((kPi - NoH2 * kPiRest) * (1.0 - NoH2 * kRest));
}

/// pixellight::pointLight's flat light at CBLights @p row, its colour weighed by @p shadow.
pixellight::LightTerms pointLight(pixellight::Pixel px, int row, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, normalize(toLight));
    float3 F = brdf::fresnelSchlick(color.w * px.f0, d.VoH);
    float3 specular = max(ggxQuarter(d.NoH) * F * brdf::visibilitySchlick(brdf::kBrdfMinAlpha, d.NoV, d.NoL), 0.0);
    float3 lit = falloff * shadow * color.xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = specular * color.w * scene::specularScale() * lit;
    return o;
}

/// dielectriclight's flat spot light at CBLights @p row: its falloff weighed by @p occlusion where
/// @p shadowed is not, else its colour by @p tint.
pixellight::LightTerms spotLight(pixellight::Pixel px, int row, bool shadowed, float3 tint, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(ggxQuarter(d.NoH) * brdf::visibilitySchlick(brdf::kBrdfMinAlpha, d.NoV, d.NoL) *
                         dielectriclight::fresnel(fc), 0.0);
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = shadowed ? tint * l.falloff * color * saturate(d.NoL) : l.falloff * occlusion * color * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = shadowed ? lit * specular * scene::specularScale() : scene::specularScale() * specular * lit;
    o.diffuse = roughlight::diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (dielectriclight::occludedCapsule's), its falloff weighed by @p occlusion.
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(ggxQuarter(d.NoH) * brdf::visibilitySchlick(brdf::kBrdfMinAlpha, d.NoV, d.NoL) *
                         dielectriclight::fresnel(fc), 0.0);
    float3 lit = l.falloff * occlusion * frame::capsuleLightColor().xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = roughlight::diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// dielectriclight::occludedLights with the flat lights folded: frameLights under shadows @p s,
/// every light weighed by @p occlusion.
pixellight::LightTerms occludedLights(pixellight::Pixel px, pixellight::Shadows s, float occlusion, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = dielectriclight::directionalLight(px, frame::kForwardSunRow, open * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(dielectriclight::directionalLight(px, row, open), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(dielectriclight::directionalLight(px, row, s.directional[i] * occlusion), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(dielectriclight::occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), false, 1.0, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(dielectriclight::spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), true, s.cookie[i] * (s.spot[i] * occlusion), 1.0, epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, occlusion, epsilon));
    return o;
}

/// dielectriclight::shadeDimmed on a pixel of Roughness 0: the lights and the probes' reflections
/// under what the dimming lights leave, then the SH ambient and @p emission (scaled by the frame's).
public float3 shadeDimmed(pixellight::Pixel px, float3 albedo, float3 emission, SamplerState cubeSampler, float epsilon)
{
    float occlusion = vertexlight::dimming(px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = occludedLights(px, s, occlusion, epsilon);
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
    float3 ambient = albedo * roughlight::kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() *
                     scene::ambientScale();
    return ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient) + emission * scene::emissionScale();
}
} // namespace diablo4::smoothlight
