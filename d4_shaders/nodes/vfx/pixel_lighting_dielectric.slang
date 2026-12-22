// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The light per pixel (nodes/vfx/pixel_lighting.slang) on a dielectric of Metalness 0 at any
// roughness (V5 round 3, fork L1): programs whose metal is no switch, so the game's compiler
// folded the 4% specular colour into the sun's, the directional lights', the spots' and the
// capsule's Fresnel as roughlight's (nodes/vfx/pixel_lighting_rough.slang) are; the point lights,
// whose colour scales it, are pixellight's.

#include "prelude.slangh"

namespace diablo4::dielectriclight
{
/// The dielectric's Schlick Fresnel from Schlick's @p fc.
float fresnel(float fc) { return fc * pixellight::kDielectricRest + pixellight::kDielectricF0; }

/// A directional light toward @p L of soft radius @p soft and colour @p radiance (roughlight's
/// at the pixel's roughness).
pixellight::LightTerms directionalLight(pixellight::Pixel px, float3 L, float soft, float3 radiance)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, L);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, soft);
    float fc = roughlight::schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max((fc * roughlight::kRestQuarter + roughlight::kF0Quarter) * D *
                         brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = radiance * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = roughlight::diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The directional light at CBLights @p row, its colour weighed by @p weight.
pixellight::LightTerms directionalLight(pixellight::Pixel px, int row, float weight)
{
    return directionalLight(px, -frame::directionalLightDirection(row), frame::directionalLightSinSoft(row),
                            frame::directionalLightColor(row).xyz * weight);
}

/// The spot light at CBLights @p row, a sphere where @p sphere; its colour weighed by @p tint.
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
    float fc = roughlight::schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    float specular = sphere ? max((fc * roughlight::kRestQuarter + roughlight::kF0Quarter) * (D * r.energy) * vis, 0.0)
                            : max(D * brdf::kMicrofacetQuarter * vis * fresnel(fc), 0.0);
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = shadowed ? tint * l.falloff * color * saturate(NoL) : color * l.falloff * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = roughlight::diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (frame::capsuleLight*).
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float fc = roughlight::schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * fresnel(fc), 0.0);
    float3 lit = frame::capsuleLightColor().xyz * l.falloff * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = roughlight::diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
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
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), false, false, 1.0, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i], epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i], epsilon));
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

/// roughlight::shade at the pixel's roughness: on pixellight::pixel's pixel of Metalness 0 in
/// @p albedo, the lights under shadows @p s (falloffs kept finite by @p epsilon), the
/// reflections, the SH ambient and @p emission; before the fog.
float3 shadeUnder(pixellight::Pixel px, pixellight::Shadows s, float3 albedo, float3 emission, SamplerState cubeSampler,
                  float epsilon)
{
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
    float3 ambient = albedo * roughlight::kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() *
                     scene::ambientScale();
    return ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient) + emission * scene::emissionScale();
}

/// shadeUnder the frame's filtered shadows.
public float3 shade(pixellight::Pixel px, float3 albedo, float3 emission, SamplerState cubeSampler, float epsilon)
{
    return shadeUnder(px, pixellight::shadows(px), albedo, emission, cubeSampler, epsilon);
}
} // namespace diablo4::dielectriclight
