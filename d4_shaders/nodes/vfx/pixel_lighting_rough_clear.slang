// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Fork T's rough light (nodes/vfx/pixel_lighting_rough.slang) with no shadow map and no cloud
// shadow (V5 round 3, fork G): the cinematics' motion-vector flipbook's. Its sun and
// unshadowed directional lights keep their full colour, which leaves their specular
// associated apart from the weighed ones'.

#include "prelude.slangh"

namespace diablo4::roughlight
{
/// The directional light at CBLights @p row at its full colour: directionalLight's terms, the
/// specular by the light before the specular scale.
pixellight::LightTerms clearDirectional(pixellight::Pixel px, int row)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(1.0), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    float fc = schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max((fc * kRestQuarter + kF0Quarter) * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = frame::directionalLightColor(row).xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = (lit * specular) * scene::specularScale();
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// frameLights's lights with every shadow 1 and no clouds; the shadowed points lit as the
/// others, whose specular takes the light before the specular scale.
pixellight::LightTerms clearLights(pixellight::Pixel px, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    pixellight::Shadows s = simplelight::unshadowed();
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = clearDirectional(px, frame::kForwardSunRow);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(clearDirectional(px, row), vertexlight::lightRegion(row, P));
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
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, false, 1.0, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), false, 1.0, epsilon));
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

/// shade with no shadow map and no cloud shadow.
public float3 shadeClear(pixellight::Pixel px, float3 albedo, float3 emission, SamplerState cubeSampler, float epsilon)
{
    pixellight::LightTerms l = clearLights(px, epsilon);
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
