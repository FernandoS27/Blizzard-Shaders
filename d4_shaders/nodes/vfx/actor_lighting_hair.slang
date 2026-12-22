// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward light on a hero's hair (its soft fringe, graphs/actor/hair/fringe.slang):
// modellight's hair (nodes/vfx/actor_lighting_models.slang) with what the G-buffer's hair
// has and that one folds away: the strand itself, the lobes' shift and the scattered rest.
// The sun and the shadowed lights light it as the deferred sun does (roots/frame/sun_ps.slang),
// the others as the deferred local lights do (nodes/frame/brdf.slang), the global probe as
// roots/frame/ibl_ps.slang's.

#include "prelude.slangh"

namespace diablo4::hairlight
{
/// The ambient's dielectric share: actorlight::kReflectanceF0 over pi, as the game's compiler
/// folded it.
static const float kReflectanceOverPi = 0.05092958;

/// The hair at a pixel: pixellight's pixel of its dielectric, the colour its lobes take, the
/// strand across the normal, the highlight's shift, the scattering and the reflectance.
public struct HairPixel
{
    public pixellight::Pixel px;
    public float3 color;
    public float3 strand;
    public float shift;
    public float scattering;
    public float reflectance;
};

/// The hair of @p tint and @p roughness at view point @p P, along @p strand made square to
/// the normal @p N.
public HairPixel pixel(float3 P, float3 N, float3 V, float3 strand, float3 tint, float roughness, float reflectance,
                       float shift, float scattering)
{
    float3 along = normalize(strand);
    HairPixel h;
    h.color = tint;
    h.strand = normalize(along - dot(along, N) * N);
    h.shift = shift;
    h.scattering = scattering;
    h.reflectance = reflectance;
    h.px.P = P;
    h.px.N = N;
    h.px.V = V;
    h.px.roughness = roughness;
    h.px.f0 = reflectance * reflectance * actorlight::kReflectanceF0;
    h.px.f0Rest = 1.0 - h.px.f0;
    h.px.diffuseColor = tint * kInvPi;
    return h;
}

/// brdf::hairScatterColor under an occlusion of each channel's own.
float3 scatterColor(brdf::HairAngles a, float3 L, float3 tint, float luma, float3 occlusion)
{
    float scatter = (dot(a.Vp, L) + 1.0) * brdf::kInvFourPi;
    return scatter * pow(tint / max(luma, brdf::kHairLumaFloor), 1.0 - occlusion) * pow(tint, scene::hairAlbedoPower());
}

/// brdf::hairScatterStrength of the material's scattering.
float scatterStrength(HairPixel h, float ramp)
{
    return h.scattering * 2.0 * ((scene::hairScatterBright() - scene::hairScatterDark()) * ramp + scene::hairScatterDark());
}

/// TT by its scale over R by its own, @p R the reflected lobe.
float3 lobes(HairPixel h, brdf::HairAngles a, float width, float f0, float R)
{
    float3 TT = brdf::hairTransmission(a, width, h.shift, f0, h.color) * scene::hairTransmissionScale();
    return TT + scene::hairReflectionScale() * R;
}

/// What reaches the hair of a light: its colour there with @p occlusion in it (@p lit), and
/// the occlusion alone, which tints the scattered rest; @p gain the light's specular's.
struct Reach
{
    float3 lit;
    float3 occlusion;
    float gain;
};

Reach reach(float3 lit, float3 occlusion, float gain = 1.0)
{
    Reach r;
    r.lit = lit;
    r.occlusion = occlusion;
    r.gain = gain;
    return r;
}

/// brdf::shadeHair: a local light's lobes of width saturate(a + 0.2).
pixellight::LightTerms local(HairPixel h, brdf::LightDots d, float alpha, Reach r)
{
    float width = saturate(alpha + brdf::kHairMinWidth);
    float f0 = r.gain * h.px.f0.r;
    brdf::HairAngles a = brdf::hairAngles(h.strand, h.px.V, d.L);
    float luma = lumaRec709(h.color);
    float R = saturate(d.VoL + 1.0) * brdf::kHairRWeight * a.cosHalfPhi * brdf::hairLobeR(a, width, h.shift) *
              brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 rest = scatterColor(a, d.L, h.color, luma, r.occlusion) * scene::hairScatterScale() *
                  scatterStrength(h, brdf::hairLumaRamp(luma));
    pixellight::LightTerms o;
    o.specular = max(lobes(h, a, width, f0, R) * saturate(dot(a.Vp, d.L)), 0.0) * (r.lit * r.gain) * scene::specularScale();
    o.diffuse = max(rest, 0.0) * r.lit * scene::diffuseScale();
    return o;
}

/// sunlight::shadeHair: the lobes at the plain alpha's width, R without its back-scatter term,
/// and the rim.
pixellight::LightTerms inSun(HairPixel h, brdf::LightDots d, float alpha, Reach r)
{
    float f0 = r.gain * h.px.f0.r;
    brdf::HairAngles a = brdf::hairAngles(h.strand, h.px.V, d.L);
    float luma = lumaRec709(h.color);
    float ramp = brdf::hairLumaRamp(luma);
    float R = a.cosHalfPhi * brdf::kHairRWeight * brdf::hairLobeR(a, alpha, h.shift) *
              brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 rest = scatterColor(a, d.L, h.color, luma, r.occlusion) * scatterStrength(h, ramp) * scene::hairScatterScale();

    float4 rim = scene::hairRim();
    float back = pow(saturate(dot(h.px.V, -d.L)), rim.y);
    float edge = pow(1.0 - abs(d.NoV), rim.x);
    float always = scene::hairRimAlways();
    float3 glow = ((rim.w - rim.z) * ramp + rim.z) * pow(h.color, scene::hairAlbedoPower()) *
                  (((1.0 - always) * back + always) * edge) * scene::hairRimScale();
    pixellight::LightTerms o;
    o.specular = max(lobes(h, a, alpha, f0, R) * saturate(dot(a.Vp, d.L)) + glow, 0.0) * (r.lit * r.gain) *
                 scene::specularScale();
    o.diffuse = max(rest, 0.0) * r.lit * scene::diffuseScale();
    return o;
}

pixellight::LightTerms shadeLight(HairPixel h, brdf::LightDots d, float alpha, Reach r, bool shadowed)
{
    return shadowed ? inSun(h, d, alpha, r) : local(h, d, alpha, r);
}

/// The directional light at CBLights @p row (the sun's at kForwardSunRow) under @p occlusion.
pixellight::LightTerms directionalLight(HairPixel h, int row, float occlusion, bool shadowed)
{
    brdf::LightDots d = brdf::lightDots(h.px.N, h.px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r =
        brdf::sphereRoughness(brdf::roughness(h.px.roughness), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    return shadeLight(h, d, r.a, reach(frame::directionalLightColor(row).xyz * occlusion, occlusion), shadowed);
}

/// The point light at CBLights @p row, a sphere where @p sphere; its colour's w scales its
/// specular colour and its specular.
pixellight::LightTerms pointLight(HairPixel h, int row, bool sphere, bool shadowed, float occlusion, float epsilon)
{
    float4 place = frame::pointLightPlace(row), light = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - h.px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::Roughness r = brdf::roughness(h.px.roughness);
    brdf::LightDots d;
    if (sphere)
    {
        d = brdf::lightDots(h.px.N, h.px.V, brdf::sphereLightDirection(toLight, reflect(-h.px.V, h.px.N), shape.z));
        r = brdf::sphereRoughness(r, d.VoH, 0.0, saturate(shape.w * rsqrt(dot(toLight, toLight))));
    }
    else
        d = brdf::lightDots(h.px.N, h.px.V, normalize(toLight));
    return shadeLight(h, d, r.a, reach(falloff * occlusion * light.xyz, occlusion, light.w), shadowed);
}

/// The spot light at CBLights @p row, a sphere where @p sphere.
pixellight::LightTerms spotLight(HairPixel h, int row, bool sphere, bool shadowed, float3 occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::spotLight(row, h.px.P, epsilon);
    float3 light = frame::spotLightColor(row).xyz;
    brdf::Roughness r = brdf::roughness(h.px.roughness);
    if (sphere)
    {
        float4 size = frame::spotLightSize(row);
        brdf::LightDots d = brdf::lightDots(
            h.px.N, h.px.V, brdf::sphereLightDirection(l.L, reflect(-h.px.V, h.px.N), size.x * kInvPi));
        r = brdf::sphereRoughness(r, d.VoH, 0.0, saturate(size.y * rsqrt(dot(l.L, l.L))));
        return shadeLight(h, d, r.a, reach(l.falloff * occlusion * light, occlusion), shadowed);
    }
    return shadeLight(h, brdf::lightDots(h.px.N, h.px.V, l.L), r.a, reach(light * occlusion * l.falloff, occlusion), shadowed);
}

/// The capsule light.
pixellight::LightTerms capsuleLight(HairPixel h, float occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, h.px.P, epsilon);
    return local(h, brdf::lightDots(h.px.N, h.px.V, l.L), brdf::roughness(h.px.roughness).a,
                 reach(l.falloff * occlusion * frame::capsuleLightColor().xyz, occlusion));
}

/// modellight::lights on the hair.
pixellight::LightTerms lights(HairPixel h, pixellight::Shadows s, float occlusion)
{
    float3 P = h.px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = directionalLight(h, frame::kForwardSunRow, open * s.sun, true);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(directionalLight(h, row, open, false), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(directionalLight(h, row, s.directional[i] * occlusion, true), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pointLight(h, frame::forwardPointRow(i), true, false, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(h, frame::forwardPointRow(i), false, false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pointLight(h, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(h, frame::forwardShadowedPointRow(i), false, true, s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(spotLight(h, frame::forwardSpotRow(i), true, false, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(h, frame::forwardSpotRow(i), false, false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(h, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(h, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * (s.spot[i] * occlusion),
                        epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(h, occlusion, epsilon));
    return o;
}

/// ibl::hair under the global probe without the occlusion: lit along the normal by the sky's SH
/// (CBStatic 85..87) about the unnormalised world normal, as modellight::hairProbe.
float3 globalProbe(HairPixel h)
{
    pixellight::Pixel px = h.px;
    float width = saturate(brdf::roughness(px.roughness).a + brdf::kHairMinWidth);
    float NoV = dot(px.N, px.V);
    brdf::HairAngles a = brdf::hairAngles(h.strand, px.V, px.N);
    float R = saturate(NoV + 1.0) * brdf::kHairRWeight * a.cosHalfPhi * brdf::hairLobeR(a, width, h.shift) *
              brdf::hairFresnel(px.f0.r, sqrt(NoV * 0.5 + 0.5));
    float facing = dot(a.Vp, px.N);
    float3 rest = pow(h.color, scene::hairAlbedoPower()) * ((facing + 1.0) * brdf::kInvFourPi) * scene::hairScatterScale() *
                  scatterStrength(h, brdf::hairLumaRamp(lumaRec709(h.color)));
    float3 n = pixellight::toWorld(px.N);
    float4 basis = float4(kShBand0, n.y * -kShBand1, n.z * kShBand1, n.x * -kShBand1);
    float3 irradiance = float3(dot(basis, scene::skyAmbientSh(0)), dot(basis, scene::skyAmbientSh(1)),
                               dot(basis, scene::skyAmbientSh(2)));
    float3 reflected = scene::diffuseScale() * max(rest, 0.0) +
                       scene::specularScale() * max(lobes(h, a, width, px.f0.r, R) * saturate(facing), 0.0);
    return max(reflected * irradiance, 0.0);
}

/// The hair lit, before the fog: the lights and the probes' reflections (the local ones the
/// dielectric's) under the occlusion of @p ao, capped by the dimming lights; then the ambient
/// and @p emission (scaled by the frame's), both in the hair's colour, under @p ao.
public float3 shade(HairPixel h, float ao, float emission, SamplerState cubeSampler)
{
    pixellight::Pixel px = h.px;
    float occlusion = actorlight::occlusion(ao, px.P);
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(h, s, occlusion);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 global = globalProbe(h);
    float3 nearby = global;
    int probes = frame::forwardLightCounts().localProbes;
    float3 specColor = pixellight::splitSum(px);
    if (probes > 0)
        nearby = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, nearby);
    if (probes > 1)
        nearby = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, nearby);
    float3 reflected = ((l.diffuse + l.specular) + nearby) + (global - nearby) * depthFade;
    float3 ambient = (kInvPi - h.reflectance * h.reflectance * kReflectanceOverPi) * vertexlight::shAmbient(px.N) *
                     scene::diffuseScale() * scene::ambientScale();
    return reflected + h.color * (scene::emissionScale() * emission + ambient) * ao;
}
} // namespace diablo4::hairlight
