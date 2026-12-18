// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward trails' light per pixel (nodes/vfx/pixel_lighting.slang) on a dielectric of
// Roughness 1 (V5 round 2, fork T): the `_twoAlpha` trail's, whose program has those constants
// folded into its lights' Fresnel, GGX and visibility, and into its ambient. A light whose sum
// the folds leave as pixellight's is pixellight's.

#include "prelude.slangh"

namespace diablo4::roughlight
{
/// The dielectric's specular colour and its rest (pixellight::kDielectric*) by Cook-Torrance's
/// quarter and over pi, and that quarter over pi, as the game folds them.
static const float kF0Quarter = 0.00999999978;     // formula: 0.04 / 4
static const float kRestQuarter = 0.239999995;     // formula: 0.96 / 4
static const float kF0OverPi = 0.0127323950;       // formula: 0.04 / pi
static const float kRestOverPi = 0.305577457;      // formula: 0.96 / pi
static const float kQuarterOverPi = 0.0795774683;  // formula: 0.25 / pi

/// Schlick's (1 - v.h)^5.
float schlick(float VoH)
{
    float x = 1.0 - VoH;
    float x2 = x * x;
    return x2 * x2 * x;
}

/// What the dielectric's Fresnel leaves the diffuse, from Schlick's @p fc.
float diffuseShare(float fc) { return pixellight::kDielectricRest - fc * pixellight::kDielectricRest; }

/// The visibility's denominator at alpha 1 (k = 1/2).
float visibilityDenominator(float NoV, float NoL) { return (saturate(NoL) * 0.5 + 0.5) * (saturate(NoV) * 0.5 + 0.5); }

/// A directional light toward @p L of soft radius @p soft and colour @p radiance.
pixellight::LightTerms directionalLight(pixellight::Pixel px, float3 L, float soft, float3 radiance)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, L);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(1.0), d.VoH, 0.0, soft);
    float fc = schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max((fc * kRestQuarter + kF0Quarter) * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = radiance * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The directional light at CBLights @p row, its colour weighed by @p weight.
pixellight::LightTerms directionalLight(pixellight::Pixel px, int row, float weight)
{
    return directionalLight(px, -frame::directionalLightDirection(row), frame::directionalLightSinSoft(row),
                            frame::directionalLightColor(row).xyz * weight);
}

/// The point light at CBLights @p row that is no sphere (pixellight::pointLight's other half);
/// shadowed ones weigh their colour by @p shadow.
pixellight::LightTerms pointLight(pixellight::Pixel px, int row, bool shadowed, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, normalize(toLight));
    float f0 = color.w * pixellight::kDielectricF0;
    float F = (1.0 - f0) * schlick(d.VoH) + f0;
    float specular = max(kQuarterOverPi / visibilityDenominator(d.NoV, d.NoL) * F, 0.0);
    float3 lit = shadowed ? falloff * shadow * color.xyz * saturate(d.NoL) : color.xyz * falloff * saturate(d.NoL);
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = shadowed ? specular * color.w * scene::specularScale() * lit : specular * color.w * lit * scene::specularScale();
    return o;
}

/// The spot light at CBLights @p row, a sphere where @p sphere; its colour weighed by @p tint.
pixellight::LightTerms spotLight(pixellight::Pixel px, int row, bool sphere, bool shadowed, float3 tint, float epsilon)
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
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = shadowed ? tint * l.falloff * color * saturate(NoL) : color * l.falloff * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (frame::capsuleLight*).
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = schlick(d.VoH);
    float specular = max(brdf::kMicrofacetQuarter / visibilityDenominator(d.NoV, d.NoL) * (fc * kRestOverPi + kF0OverPi), 0.0);
    float3 lit = frame::capsuleLightColor().xyz * l.falloff * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The frame's lights on the pixel under shadows @p s, in pixellight::lights's order, their
/// falloffs kept finite by @p epsilon.
pixellight::LightTerms frameLights(pixellight::Pixel px, pixellight::Shadows s, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float cloud = pixellight::clouds(P);
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = directionalLight(px, frame::kForwardSunRow, min(1.0, cloud) * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(directionalLight(px, row, min(1.0, cloud)), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(directionalLight(px, row, s.directional[i]), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, false, 1.0, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), false, 1.0, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i], epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), true, s.point[i], epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), true, false, 1.0, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), false, false, 1.0, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * s.spot[i], epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * s.spot[i], epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, epsilon));
    return o;
}

/// pixellight::shade on a pixel of Metalness 0 and Roughness 1 (pixellight::pixel's) in
/// @p albedo, the lights' falloffs kept finite by @p epsilon (vertexlight::k*FalloffEpsilon):
/// the lights, the reflections, the SH ambient and @p emission; before the fog.
public float3 shade(pixellight::Pixel px, float3 albedo, float3 emission, SamplerState cubeSampler, float epsilon)
{
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = frameLights(px, s, epsilon);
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
    float3 ambient = albedo * kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
    return ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient) + emission * scene::emissionScale();
}
} // namespace diablo4::roughlight
