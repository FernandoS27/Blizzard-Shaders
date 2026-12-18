// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward light that picks the shading model per pixel (V5 round 5, fork Y2:
// `IGC_opaque_subsurface_pbr_eye_dilation`): actorlight's lights, shadows, probes and occlusion
// (nodes/vfx/actor_lighting.slang), each light lit as the deferred lights light the G-buffer's
// models (roots/frame/light_ps.slang, sun_ps.slang, ibl_ps.slang): skin's fixed F0 and wrapped
// n.l, the anisotropic GGX and hair along the view's z (the forward pixel has no tangent),
// profiled specular. Hair has no metal here, so its scattered rest is gone.

#include "prelude.slangh"

namespace diablo4::modellight
{
/// The tangent the forward pixel's anisotropic and hair models run along.
static const float3 kTangent = float3(0.0, 0.0, 1.0);
/// The anisotropic GGX's alpha along the tangent is brdf::kBrdfMinAlpha: its inverse, and pi
/// times it.
static const float kInvMinAlpha = 126.24669;
static const float kPiMinAlpha = 0.024884555;

/// pixellight's pixel, its shading model, and the colour hair's lobes take (the albedo less
/// its metal's share, before the diffuse's 1 / pi).
public struct ModelPixel
{
    public pixellight::Pixel px;
    public gbuffer::ShadingModel model;
    public float3 hairColor;
};

/// actorlight::pixel by @p model: skin's dielectric is gbuffer::kSkinF0, hair keeps no metal.
public ModelPixel pixel(float3 P, float3 N, float3 V, float3 albedo, float metal, float roughness, float reflectance,
                        gbuffer::ShadingModel model)
{
    float dielectric =
        model == gbuffer::ShadingModel.Skin ? gbuffer::kSkinF0 : reflectance * reflectance * actorlight::kReflectanceF0;
    float bare = model == gbuffer::ShadingModel.Hair ? 0.0 : metal;
    ModelPixel m;
    m.model = model;
    m.hairColor = albedo - bare * albedo;
    m.px.P = P;
    m.px.N = N;
    m.px.V = V;
    m.px.roughness = roughness;
    m.px.diffuseColor = m.hairColor * kInvPi;
    m.px.f0 = (albedo - dielectric) * bare + dielectric;
    m.px.f0Rest = 1.0 - m.px.f0;
    return m;
}

/// brdf::distributionGgxAniso with the tangent and bitangent both kTangent and the alpha along
/// it brdf::kBrdfMinAlpha, as the game's compiler folded them; @p ToH the tangent's cosine.
float anisotropic(float a, float NoH, float ToH)
{
    float b = ToH / a;
    float t = ToH * kInvMinAlpha;
    float d = max(b * b + NoH * NoH + t * t, 1.0);
    return 1.0 / (d * d * (a * kPiMinAlpha));
}

/// brdf::hairAngles of a fibre along kTangent.
brdf::HairAngles hairAngles(float3 V, float3 L)
{
    float sinL = dot(L, kTangent);
    float sinV = dot(V, kTangent);
    brdf::HairAngles h;
    h.Lp = normalize(float3(L.x, L.y, L.z - sinL));
    h.Vp = normalize(float3(V.x, V.y, V.z - sinV));
    float cosThetaD = dot(V, h.Vp) * dot(L, h.Lp) - sinV * sinL;
    h.cosHalfThetaD = sqrt(saturate(cosThetaD * 0.5 + 0.5));
    h.cosPhi = dot(h.Lp, h.Vp);
    h.cosHalfPhi = sqrt(saturate(h.cosPhi * 0.5 + 0.5));
    h.sinSum = sinV + sinL;
    return h;
}

/// brdf::hairLobeR unshifted.
float lobeR(brdf::HairAngles h, float width) { return brdf::hairLobe(h.sinSum / width, width * brdf::kSqrtTwoPi); }

/// brdf::shadeHair along kTangent, unshifted and without its scattered rest; @p lit the light's
/// colour at the pixel, what reaches it applied, @p f0 its specular colour's red.
pixellight::LightTerms hair(ModelPixel m, brdf::LightDots d, brdf::Roughness r, float3 lit, float f0)
{
    float width = saturate(r.a + brdf::kHairMinWidth);
    brdf::HairAngles h = hairAngles(m.px.V, d.L);
    float R = saturate(d.VoL + 1.0) * brdf::kHairRWeight * h.cosHalfPhi * lobeR(h, width) *
              brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = brdf::hairTransmission(h, width, 0.0, f0, m.hairColor) * scene::hairTransmissionScale();
    pixellight::LightTerms o;
    o.specular = max((TT + scene::hairReflectionScale() * R) * saturate(dot(h.Vp, d.L)), 0.0) * lit * scene::specularScale();
    o.diffuse = 0.0;
    return o;
}

/// sunlight::shadeHair as hair's, which the sun and the shadowed lights light: the plain alpha's
/// width, R without the back-scatter term, and the rim, its scale before its shape.
pixellight::LightTerms hairInSun(ModelPixel m, brdf::LightDots d, brdf::Roughness r, float3 lit, float f0)
{
    float width = r.a;
    brdf::HairAngles h = hairAngles(m.px.V, d.L);
    float R = h.cosHalfPhi * brdf::kHairRWeight * lobeR(h, width) * brdf::hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = brdf::hairTransmission(h, width, 0.0, f0, m.hairColor) * scene::hairTransmissionScale();

    float ramp = brdf::hairLumaRamp(lumaRec709(m.hairColor));
    float4 rim = scene::hairRim();
    float back = pow(saturate(dot(m.px.V, -d.L)), rim.y);
    float edge = pow(1.0 - abs(d.NoV), rim.x);
    float always = scene::hairRimAlways();
    float3 glow = ((rim.w - rim.z) * ramp + rim.z) * pow(m.hairColor, scene::hairAlbedoPower()) * scene::hairRimScale() *
                  (((1.0 - always) * back + always) * edge);
    pixellight::LightTerms o;
    o.specular = max((TT + scene::hairReflectionScale() * R) * saturate(dot(h.Vp, d.L)) + glow, 0.0) * lit *
                 scene::specularScale();
    o.diffuse = 0.0;
    return o;
}

/// brdf::shadeSurface on the forward pixel: GGX (anisotropic along kTangent where the model is),
/// Lambert's diffuse, skin's n.l wrapped.
pixellight::LightTerms surface(ModelPixel m, brdf::LightDots d, brdf::Roughness r, float3 lit, float3 f0)
{
    float D;
    [branch]
    if (m.model == gbuffer::ShadingModel.Anisotropic)
        D = anisotropic(r.a, d.NoH, dot(kTangent, normalize(d.L + m.px.V)));
    else
        D = brdf::distributionGgx(r.a2, d.NoH);
    float3 F = brdf::fresnelSchlick(f0, d.VoH);
    float3 specular = max(F * brdf::kMicrofacetQuarter * (D * r.energy) * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float wrap = m.model == gbuffer::ShadingModel.Skin ? scene::skinWrap() * brdf::kSkinWrapScale : 0.0;
    float3 wrapped = lit * saturate((wrap + d.NoL) / ((wrap + 1.0) * (wrap + 1.0)));
    pixellight::LightTerms o;
    o.specular = scene::specularScale() * specular * wrapped;
    o.diffuse = (1.0 - F) * m.px.diffuseColor * wrapped * scene::diffuseScale();
    return o;
}

/// One light on the pixel by its model (brdf::shadeLight's): @p radiance the light's colour at
/// the pixel, @p occlusion what reaches it, @p f0 the specular colour it lights; hair as the sun
/// lights it where the light is @p shadowed.
pixellight::LightTerms shadeLight(ModelPixel m, brdf::LightDots d, brdf::Roughness r, float3 radiance, float3 occlusion,
                                  float3 f0, bool shadowed)
{
    float3 lit = radiance * occlusion;
    [branch]
    if (m.model == gbuffer::ShadingModel.Hair)
        return shadowed ? hairInSun(m, d, r, lit, f0.r) : hair(m, d, r, lit, f0.r);
    return surface(m, d, r, lit, f0);
}

/// The directional light at CBLights @p row (the sun's at kForwardSunRow) weighed by
/// @p occlusion; a profiled pixel's specular by its colour's w.
pixellight::LightTerms directionalLight(ModelPixel m, int row, float occlusion, bool shadowed)
{
    float4 light = frame::directionalLightColor(row);
    brdf::LightDots d = brdf::lightDots(m.px.N, m.px.V, -frame::directionalLightDirection(row));
    brdf::Roughness r =
        brdf::sphereRoughness(brdf::roughness(m.px.roughness), d.VoH, 0.0, frame::directionalLightSinSoft(row));
    pixellight::LightTerms o = shadeLight(m, d, r, light.xyz, occlusion, m.px.f0, shadowed);
    o.specular = (m.model == gbuffer::ShadingModel.Profiled ? light.w : 1.0) * o.specular;
    return o;
}

/// The point light at CBLights @p row (light_point_ps_main's), a sphere where @p sphere; its
/// specular colour and specular scaled by its colour's w (by the profiled half too, on a profiled
/// pixel).
pixellight::LightTerms pointLight(ModelPixel m, int row, bool sphere, bool shadowed, float3 occlusion, float epsilon)
{
    pixellight::Pixel px = m.px;
    float4 place = frame::pointLightPlace(row), light = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    float scale = (m.model == gbuffer::ShadingModel.Profiled ? frame::pointLightProfiledSpecular(row) : 1.0) * light.w;
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    if (sphere)
    {
        float invDist = rsqrt(dot(toLight, toLight));
        float sinAlpha = saturate((1.0 - r.a) * invDist * shape.z);
        float sinSoft = saturate(shape.w * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(toLight, reflect(-px.V, px.N), shape.z));
        if (shape.z > 0.0 && m.model != gbuffer::ShadingModel.Anisotropic)
            d.NoL = brdf::sphereHorizonNoL(d.NoL, saturate(shape.z * invDist));
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
        d = brdf::lightDots(px.N, px.V, normalize(toLight));
    pixellight::LightTerms o = shadeLight(m, d, r, light.xyz * falloff, occlusion, scale * px.f0, shadowed);
    o.specular = o.specular * scale;
    return o;
}

/// The spot light at CBLights @p row (light_spot_ps_main's), a sphere where @p sphere.
pixellight::LightTerms spotLight(ModelPixel m, int row, bool sphere, bool shadowed, float3 occlusion, float epsilon)
{
    pixellight::Pixel px = m.px;
    vertexlight::LocalLight l = vertexlight::spotLight(row, px.P, epsilon);
    float4 size = frame::spotLightSize(row);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    if (sphere)
    {
        float invDist = rsqrt(dot(l.L, l.L));
        float sinAlpha = saturate((1.0 - r.a) * invDist * size.x);
        float sinSoft = saturate(size.y * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(l.L, reflect(-px.V, px.N), size.x * kInvPi));
        if (size.x > 0.0 && m.model != gbuffer::ShadingModel.Anisotropic)
            d.NoL = brdf::sphereHorizonNoL(d.NoL, saturate(size.x * invDist));
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
        d = brdf::lightDots(px.N, px.V, l.L);
    return shadeLight(m, d, r, frame::spotLightColor(row).xyz * l.falloff, occlusion, px.f0, shadowed);
}

/// The capsule light (light_capsule_ps_main's).
pixellight::LightTerms capsuleLight(ModelPixel m, float3 occlusion, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, m.px.P, epsilon);
    return shadeLight(m, brdf::lightDots(m.px.N, m.px.V, l.L), brdf::roughness(m.px.roughness),
                      frame::capsuleLightColor().xyz * l.falloff, occlusion, m.px.f0, false);
}

/// actorlight::lights by the pixel's model: the sun and the shadowed lights light hair as the sun
/// does, the others as the local lights do.
pixellight::LightTerms lights(ModelPixel m, pixellight::Shadows s, float occlusion)
{
    float3 P = m.px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float open = min(occlusion, pixellight::clouds(P));
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    pixellight::LightTerms o;
    o.diffuse = 0.0;
    o.specular = 0.0;
    if (count.sun != 0)
        o = directionalLight(m, frame::kForwardSunRow, open * s.sun, true);
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o.add(directionalLight(m, row, open, false), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o.add(directionalLight(m, row, s.directional[i] * occlusion, true), vertexlight::lightRegion(row, P));
    }
    for (int i = 0; i < count.spherePoint && i < 32; i++)
        o.add(pointLight(m, frame::forwardPointRow(i), true, false, occlusion, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(m, frame::forwardPointRow(i), false, false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pointLight(m, frame::forwardShadowedPointRow(i), true, true, s.point[i] * occlusion, epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(m, frame::forwardShadowedPointRow(i), false, true, s.point[i] * occlusion, epsilon));
    for (int i = 0; i < count.sphereSpot && i < 32; i++)
        o.add(spotLight(m, frame::forwardSpotRow(i), true, false, occlusion, epsilon));
    for (int i = count.sphereSpot; i < count.spot && i < 32; i++)
        o.add(spotLight(m, frame::forwardSpotRow(i), false, false, occlusion, epsilon));
    for (int i = 0; i < count.shadowedSphereSpot && i < 4; i++)
        o.add(spotLight(m, frame::forwardShadowedSpotRow(i), true, true, s.cookie[i] * (s.spot[i] * occlusion), epsilon));
    for (int i = count.shadowedSphereSpot; i < count.shadowedSpot && i < 4; i++)
        o.add(spotLight(m, frame::forwardShadowedSpotRow(i), false, true, s.cookie[i] * (s.spot[i] * occlusion),
                        epsilon));
    if (count.capsule > 0)
        o.add(capsuleLight(m, occlusion, epsilon));
    return o;
}

/// ibl::hair's specular under the global probe, unshifted along kTangent and without the
/// occlusion: lit by the sky's SH (CBStatic 85..87) about the unnormalised world normal
/// [inferred: the probe's own SH is CBCommon 45..47's, which the ambient reads].
float3 hairProbe(ModelPixel m)
{
    pixellight::Pixel px = m.px;
    float width = saturate(brdf::roughness(px.roughness).a + brdf::kHairMinWidth);
    float NoV = dot(px.N, px.V);
    brdf::HairAngles h = hairAngles(px.V, px.N);
    float R = saturate(NoV + 1.0) * brdf::kHairRWeight * h.cosHalfPhi * lobeR(h, width) *
              brdf::hairFresnel(px.f0.r, sqrt(NoV * 0.5 + 0.5));
    float3 TT = brdf::hairTransmission(h, width, 0.0, px.f0.r, m.hairColor) * scene::hairTransmissionScale();
    float3 n = pixellight::toWorld(px.N);
    float4 basis = float4(kShBand0, n.y * -kShBand1, n.z * kShBand1, n.x * -kShBand1);
    float3 irradiance = float3(dot(basis, scene::skyAmbientSh(0)), dot(basis, scene::skyAmbientSh(1)),
                               dot(basis, scene::skyAmbientSh(2)));
    return max((TT + scene::hairReflectionScale() * R) * saturate(dot(h.Vp, px.N)), 0.0) * irradiance *
           scene::specularScale();
}

/// actorlight::reflected by the pixel's model: hair's global reflection is hairProbe's.
float3 reflected(ModelPixel m, float occlusion, SamplerState cubeSampler)
{
    pixellight::Pixel px = m.px;
    pixellight::Shadows s = pixellight::shadows(px);
    pixellight::LightTerms l = lights(m, s, occlusion);
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 global;
    [branch]
    if (m.model == gbuffer::ShadingModel.Hair)
        global = max(hairProbe(m), 0.0);
    else
        global = actorlight::probeColor(pass85, cubeSampler, pixellight::toWorld(R), mip, occlusion, pixellight::splitSum(px));
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    float3 specColor = pixellight::splitSum(px);
    if (probes > 0)
        local = actorlight::localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, occlusion, specColor, local);
    if (probes > 1)
        local = actorlight::localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, occlusion, specColor, local);
    return ((l.diffuse + l.specular) + local) + (global - local) * depthFade;
}

/// actorlight::shade by the pixel's model.
public float3 shade(ModelPixel m, float ao, float3 emission, SamplerState cubeSampler)
{
    return reflected(m, actorlight::occlusion(ao, m.px.P), cubeSampler) +
           (emission * scene::emissionScale() + pixellight::ambient(m.px)) * ao;
}
} // namespace diablo4::modellight
