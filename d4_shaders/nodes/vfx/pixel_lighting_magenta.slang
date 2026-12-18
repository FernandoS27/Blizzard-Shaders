// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// roughlight's dimmed light (nodes/vfx/pixel_lighting_rough_dimmed.slang) on the missing
// material's magenta (V5 round 5, fork T2). Its albedo's green is 0, so the game's compiler
// dropped green's diffuse, ambient and emission; each light's green is then used by its
// specular alone, and the compiler ordered that product its own way: the light before n.l,
// the BRDF's specular, n.l, then the frame's specular scale. Red and blue are roughlight's, but
// on their albedo of 1 the compiler folded Fresnel's rest and 1/pi into one diffuse share.

#include "prelude.slangh"

namespace diablo4::magentalight
{
/// Green's specular in the game's order: the light before n.l (@p light), the BRDF's
/// @p specular, the saturated @p NoL, then the frame's scale.
float green(float light, float specular, float NoL)
{
    return ((light * specular) * NoL) * scene::specularScale();
}

/// What the dielectric's Fresnel leaves red's and blue's diffuse, over pi, from Schlick's @p fc:
/// on their albedo of 1 the game folds the rest and 1/pi into one constant.
float diffuseShare(float fc) { return roughlight::kRestOverPi - fc * roughlight::kRestOverPi; }

/// roughlight::directionalLight at CBLights @p row, its colour weighed by @p weight.
pixellight::LightTerms directionalLight(pixellight::Pixel px, int row, float weight)
{
    float3 radiance = frame::directionalLightColor(row).xyz * weight;
    brdf::LightDots d = brdf::lightDots(px.N, px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(1.0), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    float fc = roughlight::schlick(d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float specular = max((fc * roughlight::kRestQuarter + roughlight::kF0Quarter) * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL),
                         0.0);
    float NoL = saturate(d.NoL);
    float3 lit = radiance * NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.specular.y = green(radiance.y, specular, NoL);
    o.diffuse = lit * diffuseShare(fc) * scene::diffuseScale();
    return o;
}

/// The point light at CBLights @p row, its colour weighed by @p shadow: a sphere as
/// pixellight::pointLight lights it, else as roughlight::pointLight.
pixellight::LightTerms pointLight(pixellight::Pixel px, int row, bool sphere, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::LightDots d;
    float NoL, specular, F;
    if (sphere)
    {
        brdf::Roughness r = brdf::roughness(px.roughness);
        float invDist = rsqrt(dot(toLight, toLight));
        float sinAlpha = saturate((1.0 - r.a) * invDist * shape.z);
        float sinSoft = saturate(shape.w * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(toLight, reflect(-px.V, px.N), shape.z));
        NoL = shape.z > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(shape.z * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
        F = brdf::fresnelSchlick(color.w * px.f0, d.VoH).y;
        float D = brdf::distributionGgx(r.a2, d.NoH) * r.energy;
        specular = max(D * brdf::kMicrofacetQuarter * F * brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, normalize(toLight));
        NoL = d.NoL;
        float f0 = color.w * pixellight::kDielectricF0;
        F = (1.0 - f0) * roughlight::schlick(d.VoH) + f0;
        specular = max(roughlight::kQuarterOverPi / roughlight::visibilityDenominator(d.NoV, NoL) * F, 0.0);
    }
    float NoLs = saturate(NoL);
    float3 lit = falloff * shadow * color.xyz * NoLs;
    pixellight::LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = specular * color.w * scene::specularScale() * lit;
    o.specular.y = green(((falloff * shadow) * color.w) * color.y, specular, NoLs);
    return o;
}

/// A spot light's BRDF on a fully rough dielectric (roughlight::spotLight's): its falloff and
/// direction, Schlick's power, the specular and n.l saturated.
struct SpotParts
{
    vertexlight::LocalLight l;
    float fc;
    float specular;
    float NoL;
};

/// The parts of the spot light at CBLights @p row, a sphere where @p sphere.
SpotParts spotParts(pixellight::Pixel px, int row, bool sphere, float epsilon)
{
    SpotParts p;
    p.l = vertexlight::spotLight(row, px.P, epsilon);
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(1.0);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(p.l.L, p.l.L));
        float sinSoft = saturate(size.y * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(p.l.L, reflect(-px.V, px.N), size.x * kInvPi));
        NoL = size.x > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(size.x * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, 0.0, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, p.l.L);
        NoL = d.NoL;
    }
    p.fc = roughlight::schlick(d.VoH);
    p.specular = sphere ? max((p.fc * roughlight::kRestQuarter + roughlight::kF0Quarter) * brdf::distributionGgx(r.a2, d.NoH) *
                                  brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0)
                        : max(brdf::kMicrofacetQuarter / roughlight::visibilityDenominator(d.NoV, NoL) *
                                  (p.fc * roughlight::kRestOverPi + roughlight::kF0OverPi), 0.0);
    p.NoL = saturate(NoL);
    return p;
}

/// The unshadowed spot light (roughlight::occludedSpot), its falloff weighed by @p occlusion.
pixellight::LightTerms occludedSpot(pixellight::Pixel px, int row, bool sphere, float occlusion, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = p.l.falloff * occlusion * color * p.NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * p.specular * lit;
    o.specular.y = green((p.l.falloff * occlusion) * color.y, p.specular, p.NoL);
    o.diffuse = lit * diffuseShare(p.fc) * scene::diffuseScale();
    return o;
}

/// The shadowed spot light (roughlight::spotLight), its colour weighed by @p tint.
pixellight::LightTerms shadowedSpot(pixellight::Pixel px, int row, bool sphere, float3 tint, float epsilon)
{
    SpotParts p = spotParts(px, row, sphere, epsilon);
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = tint * p.l.falloff * color * p.NoL;
    pixellight::LightTerms o;
    o.specular = lit * p.specular * scene::specularScale();
    o.specular.y = green((tint.y * p.l.falloff) * color.y, p.specular, p.NoL);
    o.diffuse = lit * diffuseShare(p.fc) * scene::diffuseScale();
    return o;
}

/// The capsule light (roughlight::occludedCapsule), its falloff weighed by @p occlusion.
pixellight::LightTerms capsuleLight(pixellight::Pixel px, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    float fc = roughlight::schlick(d.VoH);
    float specular = max(brdf::kMicrofacetQuarter / roughlight::visibilityDenominator(d.NoV, d.NoL) *
                             (fc * roughlight::kRestOverPi + roughlight::kF0OverPi), 0.0);
    float3 color = frame::capsuleLightColor().xyz;
    float NoL = saturate(d.NoL);
    float3 lit = l.falloff * occlusion * color * NoL;
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.specular.y = green((l.falloff * occlusion) * color.y, specular, NoL);
    o.diffuse = lit * diffuseShare(fc) * scene::diffuseScale();
    return o;
}

/// roughlight::occludedLights through these lights.
pixellight::LightTerms lights(pixellight::Pixel px, pixellight::Shadows s, float occlusion, float epsilon)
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

/// roughlight::shadeDimmed glowing, in @p albedo: red and blue its sum; green the lights'
/// specular and the probes' reflections alone.
public float3 shadeDimmed(pixellight::Pixel px, float3 albedo, float3 emission, SamplerState cubeSampler, float epsilon)
{
    float occlusion = vertexlight::dimming(px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(px, s, occlusion, epsilon);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float3 specColor = pixellight::splitSum(px);
    float3 global = actorlight::probeColor(pass85, cubeSampler, pixellight::toWorld(R), kCubeRoughestMip, occlusion, specColor);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), kCubeRoughestMip, occlusion, specColor, local);
    if (probes > 1)
        local = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), kCubeRoughestMip, occlusion, specColor, local);
    float3 ambient = albedo * roughlight::kRestOverPi * vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
    float3 color = ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient) +
                   emission * scene::emissionScale();
    color.y = (local.y + l.specular.y) + (global.y - local.y) * depthFade;
    return color;
}
} // namespace diablo4::magentalight
