// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent model surfaces' light, per pixel (V5 round 3, fork E: `actor_transparent_pbr`
// and its family): pixellight's lights, shadows and probes (nodes/vfx/pixel_lighting.slang) on
// a surface with an ambient occlusion. Its specular colour is the dielectric's 0.16
// reflectance², toward the albedo by the metal; what the dimming lights leave
// (nodes/vfx/forward_dimmers.slang) caps the occlusion, which weighs every light and
// reflection; the occlusion alone weighs the ambient and the emission.

#include "prelude.slangh"

namespace diablo4::actorlight
{
/// The dielectric's specular colour is this times the reflectance squared.
static const float kReflectanceF0 = 0.16;

/// The pixel of view point @p P, normal @p N and view direction @p V in @p albedo and @p metal,
/// its dielectric's specular colour of @p reflectance; 1 less the specular is the rest.
pixellight::Pixel pixel(float3 P, float3 N, float3 V, float3 albedo, float metal, float roughness, float reflectance)
{
    float dielectric = reflectance * reflectance * kReflectanceF0;
    pixellight::Pixel px;
    px.P = P;
    px.N = N;
    px.V = V;
    px.roughness = roughness;
    px.diffuseColor = (albedo - metal * albedo) * kInvPi;
    px.f0 = (albedo - dielectric) * metal + dielectric;
    px.f0Rest = 1.0 - px.f0;
    return px;
}

/// The occlusion the lights see at view point @p P: the surface's @p ao, capped by what the
/// dimming lights leave.
float occlusion(float ao, float3 P) { return min(ao, vertexlight::dimming(P)); }

/// The unshadowed spot light at CBLights @p row (pixellight::spotLight's), a sphere where
/// @p sphere, its falloff weighed by @p occlusion; its specular scaled before the light.
pixellight::LightTerms spotLight(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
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
    float3 lit = l.falloff * occlusion * frame::spotLightColor(row).xyz * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (pixellight::capsuleLight's), its falloff weighed by @p occlusion; its
/// specular scaled before the light.
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float3 F = pixellight::fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * F, 0.0);
    float3 lit = l.falloff * occlusion * frame::capsuleLightColor().xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// pixellight::lights under shadows @p s, every light weighed by @p occlusion: the clouds' cap
/// on the sun's and the directional lights' is the occlusion where it is lower, and it scales
/// the shadowed lights' maps and the local lights' falloffs.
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
        o = pixellight::directionalLight(px, frame::kForwardSunRow, open * s.sun);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, open), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(pixellight::directionalLight(px, row, s.directional[i] * occlusion), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), false, true, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(px, frame::forwardSpotRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(pixellight::spotLight(px, frame::forwardShadowedSpotRow(i), true, true,
                                    s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(pixellight::spotLight(px, frame::forwardShadowedSpotRow(i), false, true,
                                    s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(px, occlusion, epsilon));
    return o;
}

/// A probe's cube along world direction @p dir, weighed by @p occlusion and the split sum's
/// @p specColor.
float3 probeColor(pixellight::ProbeCube cube, SamplerState cubeSampler, float3 dir, float mip, float occlusion,
                  float3 specColor)
{
    return max(cube.SampleLevel(cubeSampler, scene::probeCoord(dir), mip).rgb * occlusion * scene::specularScale() *
               specColor, 0.0);
}

/// pixellight::localProbe's reflection, weighed by @p occlusion.
float3 localProbe(pixellight::ProbeCube cube, SamplerState cubeSampler, int j, pixellight::Pixel px, float3 R, float mip,
                  float occlusion, float3 specColor, float3 under)
{
    float4 centre = frame::localProbeCentre(j), extent = frame::localProbeExtent(j);
    float inner = extent.x * centre.w;
    float range = extent.x - inner;
    float3 pc = px.P - centre.xyz;
    float fade;
    float3 dir;
    if (frame::localProbeShape(j) == 0)
    {
        fade = 1.0 - saturate((length(pc) - inner) / range);
        float b = dot(R, pc) * 2.0;
        float c = dot(pc, pc) - extent.x * extent.x;
        float disc = b * b - c * 4.0; // formula: the quadratic's discriminant
        dir = R;
        if (disc > pixellight::kMinProbeDiscriminant)
        {
            float3 hit = (sqrt(disc) * 0.5 - b) * R + px.P;
            dir = (normalize(hit - centre.xyz) - R) * extent.w + R;
        }
    }
    else
    {
        float3x4 box = frame::localProbeFromView(j);
        float3 innerBox = float3(inner, extent.y * centre.w, extent.z * centre.w);
        float3 local = vertex::applyRows(box, px.P);
        float3 edge = 1.0 - saturate((abs(local) - innerBox) / float3(range, extent.y - innerBox.y, extent.z - innerBox.z));
        fade = min(min(edge.x, edge.y), edge.z);
        float3 ray = mul(float3x3(box[0].xyz, box[1].xyz, box[2].xyz), R);
        float3 far = max((extent.xyz - local) / ray, (-extent.xyz - local) / ray);
        float3 hit = pc + min(far.x, min(far.y, far.z)) * R;
        dir = (normalize(hit) - R) * extent.w + R;
    }
    float3 color = probeColor(cube, cubeSampler, pixellight::toWorld(dir), mip, occlusion, specColor);
    return (color - under) * fade + under;
}

/// The lights and the probes' reflections under @p occlusion: the lights' sum, and the global
/// probe's and local probes' reflections, which give way to the global with depth.
float3 reflected(pixellight::Pixel px, float occlusion, SamplerState cubeSampler)
{
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(px, s, occlusion);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = pixellight::splitSum(px);
    float3 global = probeColor(pass85, cubeSampler, pixellight::toWorld(R), mip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, local);
    if (probes > 1)
        local = localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, local);
    return ((l.diffuse + l.specular) + local) + (global - local) * depthFade;
}

/// The pixel lit, before the fog: the lights and the probes' reflections under the occlusion
/// of @p ao (capped by the dimming lights), then the ambient and @p emission (scaled by the
/// frame's) under @p ao.
public float3 shade(pixellight::Pixel px, float ao, float3 emission, SamplerState cubeSampler)
{
    return reflected(px, occlusion(ao, px.P), cubeSampler) +
           (emission * scene::emissionScale() + pixellight::ambient(px)) * ao;
}

/// The pixel of a surface without emission lit as shade's: the occlusion of @p ao leads the
/// ambient's product.
public float3 shadeUnlit(pixellight::Pixel px, float ao, SamplerState cubeSampler)
{
    return reflected(px, occlusion(ao, px.P), cubeSampler) + ao * px.f0Rest * px.diffuseColor *
           vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
}

/// The pixel of a surface with no occlusion map lit, before the fog: the lights and reflections
/// under what the dimming lights leave, then the ambient and @p emission (scaled by the frame's),
/// in pixellight::shade's order.
public float3 shadeDimmed(pixellight::Pixel px, float3 emission, SamplerState cubeSampler)
{
    return (reflected(px, vertexlight::dimming(px.P), cubeSampler) + pixellight::ambient(px)) +
           emission * scene::emissionScale();
}
} // namespace diablo4::actorlight
