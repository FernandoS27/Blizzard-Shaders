// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The light per pixel (nodes/vfx/pixel_lighting.slang) on a black dielectric of Roughness 1
// (V5 round 3, fork L1): the spirit realm's ghosts (`X1_SpiritRealm`, `_Tainted`). Their
// programs have those constants folded as roughlight's (nodes/vfx/pixel_lighting_rough.slang)
// are, and with no diffuse left each light's specular is one product the game's compiler
// reordered: the light's weights first, then its colour, the specular, n.l and the frame's
// specular scale. The probes are pixellight's; there is no ambient.

#include "prelude.slangh"

namespace diablo4::blacklight
{
/// A directional light toward @p L of soft radius @p soft and colour @p radiance: its specular.
float3 directionalLight(pixellight::Pixel px, float3 L, float soft, float3 radiance)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, L);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(1.0), d.VoH, 0.0, soft);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max((roughlight::schlick(d.VoH) * roughlight::kRestQuarter + roughlight::kF0Quarter) * D *
                         brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    return radiance * specular * saturate(d.NoL) * scene::specularScale();
}

/// The directional light at CBLights @p row, its colour weighed by @p weight.
float3 directionalLight(pixellight::Pixel px, int row, float weight)
{
    return directionalLight(px, -frame::directionalLightDirection(row), frame::directionalLightSinSoft(row),
                            frame::directionalLightColor(row).xyz * weight);
}

/// The point light at CBLights @p row, a sphere where @p sphere; shadowed ones weigh it by
/// @p shadow.
float3 pointLight(pixellight::Pixel px, int row, bool sphere, bool shadowed, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    float f0 = color.w * pixellight::kDielectricF0;
    float specular, NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(toLight, toLight));
        float sinSoft = saturate(shape.w * invDist);
        brdf::LightDots d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(toLight, reflect(-px.V, px.N), shape.z));
        NoL = shape.z > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(shape.z * invDist)) : d.NoL;
        brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(1.0), d.VoH, 0.0, sinSoft);
        float F = (1.0 - f0) * roughlight::schlick(d.VoH) + f0;
        specular = max(brdf::distributionGgx(r.a2, d.NoH) * brdf::kMicrofacetQuarter * F *
                       brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0);
    }
    else
    {
        brdf::LightDots d = brdf::lightDots(px.N, px.V, normalize(toLight));
        NoL = d.NoL;
        float F = (1.0 - f0) * roughlight::schlick(d.VoH) + f0;
        specular = max(roughlight::kQuarterOverPi / roughlight::visibilityDenominator(d.NoV, d.NoL) * F, 0.0);
    }
    float weight = shadowed ? falloff * shadow * color.w : color.w * falloff;
    return weight * color.xyz * specular * saturate(NoL) * scene::specularScale();
}

/// The spot light at CBLights @p row, a sphere where @p sphere; shadowed ones weigh it by
/// @p tint (the shadow and projected texture).
float3 spotLight(pixellight::Pixel px, int row, bool sphere, bool shadowed, float3 tint, float epsilon)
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
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = shadowed ? tint * l.falloff * color : color * l.falloff;
    return lit * specular * saturate(NoL) * scene::specularScale();
}

/// The capsule light (frame::capsuleLight*).
float3 capsuleLight(pixellight::Pixel px, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(brdf::kMicrofacetQuarter / roughlight::visibilityDenominator(d.NoV, d.NoL) *
                         (fc * roughlight::kRestOverPi + roughlight::kF0OverPi), 0.0);
    return frame::capsuleLightColor().xyz * l.falloff * specular * saturate(d.NoL) * scene::specularScale();
}

/// The frame's lights' specular on the pixel under shadows @p s, in pixellight::lights's order,
/// their falloffs kept finite by @p epsilon.
float3 lights(pixellight::Pixel px, pixellight::Shadows s, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float cloud = pixellight::clouds(P);
    float3 o = 0.0;
    if (count.sun != 0)
        o = directionalLight(px, frame::kForwardSunRow, min(1.0, cloud) * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o = directionalLight(px, row, min(1.0, cloud)) * vertexlight::lightRegion(row, P) + o;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o = directionalLight(px, row, s.directional[i]) * vertexlight::lightRegion(row, P) + o;
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o = pointLight(px, frame::forwardPointRow(i), true, false, 1.0, epsilon) + o;
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o = pointLight(px, frame::forwardPointRow(i), false, false, 1.0, epsilon) + o;
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i], epsilon) + o;
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o = pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i], epsilon) + o;
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o = spotLight(px, frame::forwardSpotRow(i), true, false, 1.0, epsilon) + o;
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o = spotLight(px, frame::forwardSpotRow(i), false, false, 1.0, epsilon) + o;
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o = spotLight(px, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * s.spot[i], epsilon) + o;
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o = spotLight(px, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * s.spot[i], epsilon) + o;
    if (count.capsule > 0)
        o = capsuleLight(px, epsilon) + o;
    return o;
}

/// The black pixel lit, before the fog: the lights' specular and the probes' reflections, the
/// local probes' giving way to the global one with depth (pixellight::shade's, of a fully rough
/// pixel with neither diffuse nor emission); the lights' falloffs kept finite by @p epsilon.
public float3 shade(pixellight::Pixel px, SamplerState cubeSampler, float epsilon)
{
    pixellight::Shadows s = pixellight::shadows(px);
    float3 l = lights(px, s, epsilon);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float3 specColor = pixellight::splitSum(px);
    float3 global = max(scene::specularScale() *
                        pass85.SampleLevel(cubeSampler, scene::probeCoord(pixellight::toWorld(R)), kCubeRoughestMip).rgb *
                        specColor, 0.0);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = pixellight::localProbe(pass146, cubeSampler, 0, px, normalize(R), kCubeRoughestMip, specColor, local);
    if (probes > 1)
        local = pixellight::localProbe(pass147, cubeSampler, 1, px, normalize(R), kCubeRoughestMip, specColor, local);
    return (l + local) + (global - local) * depthFade;
}
} // namespace diablo4::blacklight
