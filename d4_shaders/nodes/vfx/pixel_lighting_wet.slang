// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The light of a wet film (V5 round 5, fork Y: the heroes' `Hero_Eye_WetPool`): a dielectric of
// Roughness 0 and Specular Reflectance 0.2 (actorlight::pixel's colour, 0.0064), lit as
// dielectriclight::shadeDimmed lights a 4% one (nodes/vfx/pixel_lighting_dielectric_dimmed.slang).
// Both are constants, so the game's compiler folded the colour into every light's Fresnel as
// dielectriclight's are folded, and the GGX of the lights that are no sphere: its D / 4 is
// a² / 4 over pi (1 - (1 - a²) n.h²) (1 - (1 - a²) n.h²), pi and a² multiplied in apart.

#include "prelude.slangh"

namespace diablo4::wetlight
{
/// The film's specular reflectance; its specular colour is actorlight's 0.16 reflectance², as
/// the program rounds it.
public static const float kReflectance = 0.2;
static const float kF0 = 0.0064000003;                // formula: 0.16 * 0.2 * 0.2
/// What is left of 1 above it; both by Cook-Torrance's quarter, and the rest over pi.
static const float kRest = 0.993600011;               // formula: 1 - kF0
static const float kF0Quarter = 0.00160000008;        // formula: kF0 / 4
static const float kRestQuarter = 0.248400003;        // formula: kRest / 4
static const float kRestOverPi = 0.316272706;         // formula: kRest / pi
/// GGX at Roughness 0 (brdf's alpha floor, a = 0.007921): 1 - a², pi (1 - a²) and a² / 4.
static const float kSmoothA2Rest = 0.999937236;       // formula: 1 - a * a
static const float kSmoothPiA2Rest = 3.14139557;      // formula: pi * (1 - a * a)
static const float kSmoothA2Quarter = 1.56855604e-05; // formula: a * a / 4

/// The film's Schlick Fresnel from Schlick's @p fc.
float fresnel(float fc) { return fc * kRest + kF0; }

/// What the film's Fresnel leaves the diffuse, from Schlick's @p fc.
float diffuseShare(float fc) { return kRest - fc * kRest; }

/// GGX's D / 4 at Roughness 0 for @p NoH, as the game's compiler folded it.
float ggxQuarter(float NoH)
{
    float t = NoH * NoH;
    float d = 1.0 - t * kSmoothA2Rest;
    return kSmoothA2Quarter / ((kPi - t * kSmoothPiA2Rest) * d);
}

/// A directional light toward @p L of soft radius @p soft and colour @p radiance
/// (dielectriclight's, the film's colour).
pixellight::LightTerms directionalLight(pixellight::Pixel px, float3 L, float soft, float3 radiance)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, L);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, soft);
    float fc = roughlight::schlick(d.VoH);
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

/// The point light at CBLights @p row that is no sphere (pixellight::pointLight's other half,
/// its GGX folded), its colour weighed by @p shadow.
pixellight::LightTerms pointLight(pixellight::Pixel px, int row, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, normalize(toLight));
    float3 F = brdf::fresnelSchlick(color.w * px.f0, d.VoH);
    float3 specular = max(ggxQuarter(d.NoH) * F * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = falloff * shadow * color.xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = specular * color.w * scene::specularScale() * lit;
    return o;
}

/// Spot light @p l at CBLights @p row, a sphere where @p sphere: its specular (the sphere's
/// Fresnel folded, the other's GGX too), its n.l and Schlick's @p fc.
float spotSpecular(pixellight::Pixel px, vertexlight::LocalLight l, int row, bool sphere, out float NoL, out float fc)
{
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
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
    fc = roughlight::schlick(d.VoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    if (sphere)
        return max((fc * kRestQuarter + kF0Quarter) * (brdf::distributionGgx(r.a2, d.NoH) * r.energy) * vis, 0.0);
    return max(ggxQuarter(d.NoH) * vis * fresnel(fc), 0.0);
}

/// The unshadowed spot light at CBLights @p row (dielectriclight::occludedSpot's), its falloff
/// weighed by @p occlusion; its specular scaled before the light.
pixellight::LightTerms occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    float NoL, fc;
    float specular = spotSpecular(px, l, row, sphere, NoL, fc);
    float3 lit = l.falloff * occlusion * frame::spotLightColor(row).xyz * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The shadowed spot light at CBLights @p row (dielectriclight::spotLight's), its colour
/// weighed by @p tint.
pixellight::LightTerms shadowedSpot(pixellight::Pixel px, int row, bool sphere, float3 tint, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    float NoL, fc;
    float specular = spotSpecular(px, l, row, sphere, NoL, fc);
    float3 lit = tint * l.falloff * frame::spotLightColor(row).xyz * saturate(NoL);
    pixellight::LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (dielectriclight::occludedCapsule's), its falloff weighed by @p occlusion.
pixellight::LightTerms occludedCapsule(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(ggxQuarter(d.NoH) * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * fresnel(fc), 0.0);
    float3 lit = l.falloff * occlusion * frame::capsuleLightColor().xyz * saturate(d.NoL);
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = diffuseShare(fc) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The frame's lights under shadows @p s, every light weighed by @p occlusion
/// (dielectriclight::occludedLights's order); the sphere point lights are pixellight's.
pixellight::LightTerms occludedLights(pixellight::Pixel px, pixellight::Shadows s, float occlusion, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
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
        o.add(pixellight::pointLight(px, frame::forwardPointRow(i), true, true, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pixellight::pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), true, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(occludedSpot(px, frame::forwardSpotRow(i), false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(shadowedSpot(px, frame::forwardShadowedSpotRow(i), true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(shadowedSpot(px, frame::forwardShadowedSpotRow(i), false, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    if (count.capsule > 0)
        o.add(occludedCapsule(px, occlusion, epsilon));
    return o;
}

/// actorlight::shadeDimmed on the film (actorlight::pixel's of Metalness 0, Roughness 0 and
/// kReflectance) in @p albedo, before the fog: the lights and the probes' reflections under
/// what the dimming lights leave, then the SH ambient. It has no emission.
public float3 shadeDimmed(pixellight::Pixel px, float3 albedo, SamplerState cubeSampler, float epsilon)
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
    float3 ambient = albedo * kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
    return (((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient;
}
} // namespace diablo4::wetlight
