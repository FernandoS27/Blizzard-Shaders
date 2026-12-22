// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward trails' light, per pixel (V5, fork L): the frame's lights as the forward pass
// lays them in CBLights (types/frame_constants.slang, frame::forwardLightCounts), each shadowed
// by its map filtered about the pixel, through the shading model of the deferred lights
// (nodes/frame/brdf.slang); the probes' reflections and the SH ambient; and (`_translucent`) the
// light through it from behind, as the forward particles' (vertexlight::particleLighting's back)
// but per pixel. The fog in front of it is forward::foggedVolumes. Points and directions are in
// view space unless named otherwise.

#include "prelude.slangh"

namespace diablo4::pixellight
{
/// The 3x3 tent the maps but the sun's take, in four compares: an axis's taps weigh 3 - 2s and
/// 1 + 2s at (2 - s) / w0 - 1 and s / w1 + 1, all of them 16. The sun's is the 5x5 (kTent*).
static const float kSmallTentOuter = 3.0;
static const float kInvSmallTentSum = 0.0625;
/// A cube tap's compare depth is pulled toward the light by this; the four taps weigh a quarter.
static const float kCubeTapBias = 0.0005;
static const float kCubeTapWeight = 0.25;
/// The dielectric's specular colour and what is left of 1 above it.
static const float kDielectricF0 = 0.04;
static const float kDielectricRest = 0.96;
/// A sphere probe's reflection ray misses it at this discriminant or under.
static const float kMinProbeDiscriminant = 1e-5;
/// The light through the pixel wraps n.l by vertexlight::kThroughWrap, then scales it by this.
static const float kPixelThroughScale = 5.7390898e-05;

/// The probes' cubes (85, 146, 147), as types/frame_textures.slang declares them: one-cube arrays
/// on the engine, read at `scene::probeCoord`.
#ifdef D4_TARGET_FLAKES
typealias ProbeCube = TextureCubeArray<float4>;
#else
typealias ProbeCube = TextureCube<float4>;
#endif

/// What the lights see of a pixel: its view point, unit normal and direction to the eye, its
/// roughness, and the colours of its PBR: the diffuse over pi, the specular, and 1 less the
/// specular as the dielectric's rest.
public struct Pixel
{
    public float3 P;
    public float3 N;
    public float3 V;
    public float roughness;
    public float3 diffuseColor;
    public float3 f0;
    public float3 f0Rest;
};

/// The pixel of view point @p P, normal @p N and view direction @p V in @p albedo and @p metal.
public Pixel pixel(float3 P, float3 N, float3 V, float3 albedo, float metal, float roughness)
{
    Pixel px;
    px.P = P;
    px.N = N;
    px.V = V;
    px.roughness = roughness;
    px.diffuseColor = (albedo - metal * albedo) * kInvPi;
    float3 tint = metal * (albedo - kDielectricF0);
    px.f0 = tint + kDielectricF0;
    px.f0Rest = kDielectricRest - tint;
    return px;
}

// ---- The shadows

/// One compare of @p map at texel @p base + @p offset, texels @p texel apart.
float shadowTap(Texture2D<float4> map, float2 base, float u, float v, float2 texel, float depth)
{
    return map.SampleCmpLevelZero(passShadowSampler, float2((u + base.x) * texel.x, (v + base.y) * texel.y), depth);
}

/// The 5x5 tent about texel coordinate @p coord, unnormalised (144 whole).
float tent9(Texture2D<float4> map, float2 coord, float2 texel, float depth)
{
    float2 base = floor(coord + 0.5);
    float2 st = saturate(coord + 0.5 - base);
    base = base - 0.5;
    float2 w0 = kTentOuter - st * kTentSlope;
    float2 w2 = st * kTentSlope + 1.0;
    float2 o0 = (kTentSlope - st * 2.0) / w0 - 2.0;
    float2 o1 = (st + kTentSlope) * kInvTentMiddle;
    float2 o2 = st / w2 + 2.0;
    float row0 = (shadowTap(map, base, o1.x, o0.y, texel, depth) * kTentMiddle +
                  shadowTap(map, base, o0.x, o0.y, texel, depth) * w0.x +
                  shadowTap(map, base, o2.x, o0.y, texel, depth) * w2.x) * w0.y;
    float row1 = (shadowTap(map, base, o2.x, o1.y, texel, depth) * w2.x +
                  shadowTap(map, base, o0.x, o1.y, texel, depth) * w0.x) * kTentMiddle;
    float centre = shadowTap(map, base, o1.x, o1.y, texel, depth) * kTentCentre;
    float row2 = (shadowTap(map, base, o1.x, o2.y, texel, depth) * kTentMiddle +
                  shadowTap(map, base, o0.x, o2.y, texel, depth) * w0.x +
                  shadowTap(map, base, o2.x, o2.y, texel, depth) * w2.x) * w2.y;
    return ((centre + row0) + row1) + row2;
}

/// The 3x3 tent about texel coordinate @p coord, 0..1.
float tent4(Texture2D<float4> map, float2 coord, float2 texel, float depth)
{
    float2 base = floor(coord + 0.5);
    float2 st = saturate(coord + 0.5 - base);
    base = base - 0.5;
    float2 w0 = kSmallTentOuter - st * 2.0;
    float2 w1 = st * 2.0 + 1.0;
    float2 o0 = (2.0 - st) / w0 - 1.0;
    float2 o1 = st / w1 + 1.0;
    float row0 = (shadowTap(map, base, o1.x, o0.y, texel, depth) * w1.x +
                  shadowTap(map, base, o0.x, o0.y, texel, depth) * w0.x) * w0.y;
    float row1 = (shadowTap(map, base, o1.x, o1.y, texel, depth) * w1.x +
                  shadowTap(map, base, o0.x, o1.y, texel, depth) * w0.x) * w1.y;
    return (row1 + row0) * kInvSmallTentSum;
}

/// Map point @p m's texel coordinate at texel size @p texel, after the divide by w (@p inv).
float2 texelCoord(float4 m, float inv, float2 texel)
{
    return float2(inv * m.x * (1.0 / texel.x), inv * m.y * (1.0 / texel.y));
}

/// The sun's cascade @p k at world point @p world, @p depth from the eye, inside its window,
/// unnormalised.
float cascade(Texture2D<float4> map, int k, float4 world, float depth)
{
    float4 m = mul(frame::sunCascadeFromWorld(k), world);
    float inv = 1.0 / m.w;
    float2 texel = frame::sunCascadeTexelSize();
    return vertexlight::cascadeIn(k, depth) * tent9(map, texelCoord(m, inv, texel), texel, inv * m.z) *
           (1.0 - vertexlight::cascadeOut(k, depth));
}

/// Shadowed directional light @p k's map at world point @p world, faded out over its edge.
float directionalShadow(Texture2D<float4> map, int k, float4 world)
{
    float4 m = mul(frame::directionalShadowFromWorld(k), world);
    float edge = vertexlight::mapEdge(m);
    float inv = 1.0 / m.w;
    float2 texel = frame::directionalShadowTexelSize();
    return towardOne(tent4(map, texelCoord(m, inv, texel), texel, inv * m.z), edge);
}

/// One of a cube's four taps, along @p d about the cube frame's point @p q: the compare depth by
/// q's axis the tap's direction is major on.
float cubeTap(TextureCube<float4> cube, float3 q, float3 d, float4 depth)
{
    float3 a = abs(d);
    float major = a.x > a.y && a.x > a.z ? abs(q.x) : (a.y > a.z ? abs(q.y) : abs(q.z));
    return cube.SampleCmpLevelZero(passShadowSampler, normalize(d), (major * depth.y - depth.x) / major - kCubeTapBias);
}

/// Shadowed point light @p k's cube at view point @p p, four taps spread about the direction.
float pointShadow(TextureCube<float4> cube, int k, float3 p)
{
    float3 q = vertex::applyRows(frame::pointShadowFrame(k), p);
    float3 n = normalize(q);
    float s = frame::pointShadowSpread(k);
    float4 depth = frame::pointShadowDepth(k);
    float sum = cubeTap(cube, q, n - s, depth) + cubeTap(cube, q, float3(n.x + s, n.y - s, n.z + s), depth);
    sum = sum + cubeTap(cube, q, n + s, depth);
    float lit = (sum + cubeTap(cube, q, float3(n.x - s, n.y + s, n.z - s), depth)) * kCubeTapWeight;
    int row = frame::forwardShadowedPointRow(k);
    return vertexlight::shadowLeft(lit, frame::pointLightShadowKeep(row), length(q), frame::pointLightShadowFade(row));
}

/// Shadowed spot light @p k's map at view point @p p (vertexlight::spotShadow's), filtered by the
/// 3x3 tent.
float spotShadow(Texture2D<float4> map, int k, float3 p)
{
    float4 m = vertex::applyRows(frame::spotShadowFromView(k), p);
    int row = frame::forwardShadowedSpotRow(k);
    uint offsets = frame::spotLightShadowOffsets(row), scales = frame::spotLightShadowScales(row);
    float inv = 1.0 / m.w;
    float2 texel = frame::spotShadowTexelSize(k);
    float2 coord = float2((f16tof32(scales & 0xFFFFu) * m.x * inv + f16tof32(offsets & 0xFFFFu)) * (1.0 / texel.x),
                          (f16tof32(scales >> 16) * m.y * inv + f16tof32(offsets >> 16)) * (1.0 / texel.y));
    float pcf = tent4(map, coord, texel, inv * m.z);
    return vertexlight::shadowLeft(pcf, frame::spotLightShadowKeep(row), m.z, frame::spotLightShadowFade(row));
}

/// The clouds' shadow at view point @p p, 1 where there are none: each pair's darker layer
/// raised by CBStatic 58.z, the pairs blended by 69.w and applied by 53.z.
float clouds(float3 p)
{
    float strength = scene::cloudShadowStrength();
    if (strength < kMinCloudShadow)
        return 1.0;
    float nearPair = saturate(scene::cloudShadowLift() + min(vertexlight::cloudLayer(pass142, 50, p), vertexlight::cloudLayer(pass143, 54, p)));
    float farPair = saturate(scene::cloudShadowLift() + min(vertexlight::cloudLayer(pass238, 58, p), vertexlight::cloudLayer(pass239, 62, p)));
    return ((farPair - 1.0) + scene::cloudPairBlend() * (nearPair - farPair)) * strength + 1.0;
}

/// Shadowed spot @p k's projected texture at world point @p world.
float3 cookie(Texture2D<float4> map, int k, float4 world)
{
    float3 m = mul(frame::spotCookieFromWorld(k), world);
    float u = m.x / m.z * 0.5 + 0.5;
    float v = m.y / m.z * 0.5 + 0.5;
    float4 ru = frame::spotCookieU(k), rv = frame::spotCookieV(k);
    return map.Sample(passSampler1, float2(mad(ru.y, v, u * ru.x) + ru.w, mad(rv.y, v, u * rv.x) + rv.w)).rgb;
}

/// Whether shadowed spot @p k is there (of @p count) and casts a projected texture.
bool hasCookie(int k, int count)
{
    return count > k && frame::spotLightCookie(frame::forwardShadowedSpotRow(k)) > -1;
}

/// What the shadows leave of the lights: the sun's (over its floor, before the clouds), the
/// shadowed directional, point and spot lights', and the spots' projected textures.
struct Shadows
{
    float sun;
    float directional[2];
    float point[4];
    float spot[4];
    float3 cookie[4];
};

/// The shadows at the pixel, 1 for each light there is not.
Shadows shadows(Pixel px)
{
    float3 P = px.P;
    float4 world = float4(vertex::applyRow(scene::inverseViewRow(0), P), vertex::applyRow(scene::inverseViewRow(1), P),
                          vertex::applyRow(scene::inverseViewRow(2), P), vertex::applyRow(scene::inverseViewRow(3), P));
    frame::ForwardLightCounts count = frame::forwardLightCounts();

    float sun = 1.0;
    if (count.sun != 0)
    {
        float depth = -P.z;
        sun = (cascade(pass66, 0, world, depth) + cascade(pass67, 1, world, depth)) * kInvTentSum +
              (1.0 - vertexlight::cascadeOut(2, depth)) * vertexlight::cascadeIn(2, depth);
    }
    Shadows s;
    s.directional[0] = 1.0;
    s.directional[1] = 1.0;
    if (count.shadowedDirectional > 0)
        s.directional[0] = directionalShadow(pass153, 0, world);
    if (count.shadowedDirectional > 1)
        s.directional[1] = directionalShadow(pass249, 1, world);
    s.point[0] = count.shadowedPoint > 0 ? pointShadow(pass73, 0, P) : 1.0;
    s.point[1] = count.shadowedPoint > 1 ? pointShadow(pass74, 1, P) : 1.0;
    s.point[2] = count.shadowedPoint > 2 ? pointShadow(pass75, 2, P) : 1.0;
    s.point[3] = count.shadowedPoint > 3 ? pointShadow(pass76, 3, P) : 1.0;
    s.spot[0] = count.shadowedSpot > 0 ? spotShadow(pass69, 0, P) : 1.0;
    s.spot[1] = count.shadowedSpot > 1 ? spotShadow(pass70, 1, P) : 1.0;
    s.spot[2] = count.shadowedSpot > 2 ? spotShadow(pass71, 2, P) : 1.0;
    s.spot[3] = count.shadowedSpot > 3 ? spotShadow(pass72, 3, P) : 1.0;
    s.sun = scene::sunShadowFloor() * (1.0 - sun) + sun;
    s.cookie[0] = hasCookie(0, count.shadowedSpot) ? cookie(pass136, 0, world) : 1.0;
    s.cookie[1] = hasCookie(1, count.shadowedSpot) ? cookie(pass137, 1, world) : 1.0;
    s.cookie[2] = hasCookie(2, count.shadowedSpot) ? cookie(pass138, 2, world) : 1.0;
    s.cookie[3] = hasCookie(3, count.shadowedSpot) ? cookie(pass139, 3, world) : 1.0;
    return s;
}

// ---- The lights

/// A light's diffuse and specular, both scaled by the frame's.
struct LightTerms
{
    float3 diffuse;
    float3 specular;

    /// Adds light @p l, weighed by @p weight.
    [mutating] void add(LightTerms l, float weight = 1.0)
    {
        diffuse = l.diffuse * weight + diffuse;
        specular = l.specular * weight + specular;
    }
};

/// Schlick's Fresnel of the pixel's colours, the dielectric's rest as they keep it.
float3 fresnel(Pixel px, float VoH)
{
    float x = 1.0 - VoH;
    float x2 = x * x;
    return (x2 * x2 * x) * px.f0Rest + px.f0;
}

/// A directional light toward @p L of soft radius @p soft and colour @p radiance (n.l to come).
LightTerms directionalLight(Pixel px, float3 L, float soft, float3 radiance)
{
    brdf::LightDots d = brdf::lightDots(px.N, px.V, L);
    brdf::Roughness r = brdf::sphereRoughness(brdf::roughness(px.roughness), d.VoH, 0.0, soft);
    float3 F = fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(F * brdf::kMicrofacetQuarter * D * brdf::visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);
    float3 lit = radiance * saturate(d.NoL);
    LightTerms o;
    o.specular = scene::specularScale() * specular * lit;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The directional light at CBLights @p row, its colour weighed by @p weight.
LightTerms directionalLight(Pixel px, int row, float weight)
{
    return directionalLight(px, -frame::directionalLightDirection(row), frame::directionalLightSinSoft(row),
                            frame::directionalLightColor(row).xyz * weight);
}

/// The point light at CBLights @p row, a sphere where @p sphere; shadowed ones weigh their colour
/// by @p shadow.
LightTerms pointLight(Pixel px, int row, bool sphere, bool shadowed, float shadow, float epsilon)
{
    float4 place = frame::pointLightPlace(row), color = frame::pointLightColor(row), shape = frame::pointLightShape(row);
    float3 toLight = place.xyz - px.P;
    float dist = length(toLight);
    float falloff = vertexlight::falloff(brdf::radiusWindow(dist, place.w), dist, shape.x, frame::pointLightExponent(row), epsilon);
    brdf::Roughness r = brdf::roughness(px.roughness);
    brdf::LightDots d;
    float NoL;
    if (sphere)
    {
        float invDist = rsqrt(dot(toLight, toLight));
        float sinAlpha = saturate((1.0 - r.a) * invDist * shape.z);
        float sinSoft = saturate(shape.w * invDist);
        d = brdf::lightDots(px.N, px.V, brdf::sphereLightDirection(toLight, reflect(-px.V, px.N), shape.z));
        NoL = shape.z > 0.0 ? brdf::sphereHorizonNoL(d.NoL, saturate(shape.z * invDist)) : d.NoL;
        r = brdf::sphereRoughness(r, d.VoH, sinAlpha, sinSoft);
    }
    else
    {
        d = brdf::lightDots(px.N, px.V, normalize(toLight));
        NoL = d.NoL;
    }
    float3 F = brdf::fresnelSchlick(color.w * px.f0, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH) * r.energy;
    float3 specular = max(D * brdf::kMicrofacetQuarter * F * brdf::visibilitySchlick(r.a, d.NoV, NoL), 0.0);
    float3 lit = shadowed ? falloff * shadow * color.xyz * saturate(NoL) : color.xyz * falloff * saturate(NoL);
    LightTerms o;
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    o.specular = shadowed ? specular * color.w * scene::specularScale() * lit : specular * color.w * lit * scene::specularScale();
    return o;
}

/// The spot light at CBLights @p row, a sphere where @p sphere; its colour weighed by @p tint
/// (the shadow and projected texture).
LightTerms spotLight(Pixel px, int row, bool sphere, bool shadowed, float3 tint, float epsilon)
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
    float3 F = fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float vis = brdf::visibilitySchlick(r.a, d.NoV, NoL);
    float3 specular = sphere ? max(F * brdf::kMicrofacetQuarter * (D * r.energy) * vis, 0.0)
                             : max(D * brdf::kMicrofacetQuarter * vis * F, 0.0);
    float3 color = frame::spotLightColor(row).xyz;
    float3 lit = shadowed ? tint * l.falloff * color * saturate(NoL) : color * l.falloff * saturate(NoL);
    LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The capsule light (frame::capsuleLight*).
LightTerms capsuleLight(Pixel px, float epsilon)
{
    vertexlight::LocalLight l = vertexlight::capsuleLight(698, px.P, epsilon);
    brdf::LightDots d = brdf::lightDots(px.N, px.V, l.L);
    brdf::Roughness r = brdf::roughness(px.roughness);
    float3 F = fresnel(px, d.VoH);
    float D = brdf::distributionGgx(r.a2, d.NoH);
    float3 specular = max(D * brdf::kMicrofacetQuarter * brdf::visibilitySchlick(r.a, d.NoV, d.NoL) * F, 0.0);
    float3 lit = frame::capsuleLightColor().xyz * l.falloff * saturate(d.NoL);
    LightTerms o;
    o.specular = lit * specular * scene::specularScale();
    o.diffuse = (1.0 - F) * px.diffuseColor * lit * scene::diffuseScale();
    return o;
}

/// The frame's lights on the pixel under shadows @p s: the sun, the directional lights in their
/// regions, the point and spot lights (spheres first, then the shadowed ones) and the capsule,
/// the falloffs kept finite by @p epsilon.
LightTerms lights(Pixel px, Shadows s, float epsilon)
{
    float3 P = px.P;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float cloud = clouds(P);
    LightTerms o;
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
        o.add(pointLight(px, frame::forwardPointRow(i), true, false, 1.0, epsilon));
    for (int i = count.spherePoint; i < count.point && i < 32; i++)
        o.add(pointLight(px, frame::forwardPointRow(i), false, false, 1.0, epsilon));
    for (int i = 0; i < count.shadowedSpherePoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), true, true, s.point[i], epsilon));
    for (int i = count.shadowedSpherePoint; i < count.shadowedPoint && i < 4; i++)
        o.add(pointLight(px, frame::forwardShadowedPointRow(i), false, true, s.point[i], epsilon));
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

/// n.l on the far side of the pixel from @p toLight, wrapped, times what the frame lets through.
float throughWrap(float3 N, float3 toLight)
{
    return vertexlight::through(N, toLight, kPixelThroughScale);
}

/// The light through the pixel from behind under shadows @p s, tinted by @p color over pi: the
/// forward particles' lights in their order (vertexlight::particleLighting's back), the local
/// ones kept finite by 1.
float3 throughLights(Pixel px, Shadows s, float3 color)
{
    float3 P = px.P, N = px.N;
    float3 tint = color * kInvPi;
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const float soft = vertexlight::kSoftFalloffEpsilon;
    const int sunRow = frame::kForwardSunRow;
    float3 o = 0.0;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        o = tint * vertexlight::lightRegion(row, P) * frame::directionalLightColor(row).xyz *
                throughWrap(N, -frame::directionalLightDirection(row)) + o;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, soft);
        o = tint * throughWrap(N, l.L) * frame::spotLightColor(row).xyz * l.falloff + o;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, soft);
        o = tint * throughWrap(N, l.L) * l.falloff * frame::pointLightColor(row).xyz + o;
    }
    if (count.sun != 0)
        o = tint * s.sun * frame::directionalLightColor(sunRow).xyz * throughWrap(N, -frame::directionalLightDirection(sunRow)) + o;
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        o = tint * vertexlight::lightRegion(row, P) * frame::directionalLightColor(row).xyz *
                throughWrap(N, -frame::directionalLightDirection(row)) * s.directional[i] + o;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        vertexlight::LocalLight l = vertexlight::pointLight(row, P, soft);
        o = tint * throughWrap(N, l.L) * l.falloff * frame::pointLightColor(row).xyz * s.point[i] + o;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        vertexlight::LocalLight l = vertexlight::spotLight(row, P, soft);
        o = tint * throughWrap(N, l.L) * frame::spotLightColor(row).xyz * s.spot[i] * l.falloff + o;
    }
    return o;
}

// ---- The probes and the ambient

/// The probe's split sum: the specular colour the reflections are weighed by.
float3 splitSum(Pixel px)
{
    float2 env = pass83.SampleLevel(passSampler1, float2(px.roughness, saturate(dot(px.N, px.V) - scene::splitSumBias())), 0.0).xy;
    return env.x * px.f0 + env.y;
}

/// The view's direction @p dir in the world.
float3 toWorld(float3 dir)
{
    return mul(float3x3(scene::inverseViewRow(0).xyz, scene::inverseViewRow(1).xyz, scene::inverseViewRow(2).xyz), dir);
}

/// Local probe @p j's reflection along unit ray @p R, blended over @p under by how far inside
/// it the pixel is: a sphere's or a box's, the ray corrected for parallax by its intersection.
float3 localProbe(ProbeCube cube, SamplerState cubeSampler, int j, Pixel px, float3 R, float mip, float3 specColor,
                  float3 under)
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
        if (disc > kMinProbeDiscriminant)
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
    float3 color = max(scene::specularScale() * cube.SampleLevel(cubeSampler, scene::probeCoord(toWorld(dir)), mip).rgb *
                       specColor, 0.0);
    return (color - under) * fade + under;
}

/// The probe's SH ambient on the pixel's diffuse, less what the specular takes.
float3 ambient(Pixel px)
{
    return px.diffuseColor * px.f0Rest * vertexlight::shAmbient(px.N) * scene::diffuseScale() * scene::ambientScale();
}

/// What keeps a local light's falloff finite: the actor's choice.
[ForceInline] float actorEpsilon()
{
    return actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
}

/// The pixel lit: the lights (falloffs kept finite by @p epsilon), the reflections, the ambient
/// and @p emission (scaled by the frame's), and where @p translucent the light through it tinted
/// by @p translucency; before the fog.
float3 shadeWith(Pixel px, float3 emission, SamplerState cubeSampler, bool translucent, float3 translucency, float epsilon)
{
    Shadows s = shadows(px);
    LightTerms l = lights(px, s, epsilon);
    // The global probe's cube, and over it the local probes', which give way to it with depth.
    float2 fadeWithDepth = scene::probeDepthFade();
    float depthFade = saturate(fadeWithDepth.x * px.P.z + fadeWithDepth.y);
    float3 R = -reflect(px.V, px.N);
    float mip = px.roughness * kCubeRoughestMip;
    float3 specColor = splitSum(px);
    float3 global = max(scene::specularScale() * pass85.SampleLevel(cubeSampler, scene::probeCoord(toWorld(R)), mip).rgb *
                        specColor, 0.0);
    float3 local = global;
    int probes = frame::forwardLightCounts().localProbes;
    if (probes > 0)
        local = localProbe(pass146, cubeSampler, 0, px, normalize(R), mip, specColor, local);
    if (probes > 1)
        local = localProbe(pass147, cubeSampler, 1, px, normalize(R), mip, specColor, local);
    float3 color = ((((l.diffuse + l.specular) + local) + (global - local) * depthFade) + ambient(px)) +
                   emission * scene::emissionScale();
    if (translucent)
        color = color + throughLights(px, s, translucency);
    return color;
}

public float3 shade(Pixel px, float3 emission, SamplerState cubeSampler)
{
    return shadeWith(px, emission, cubeSampler, false, 0.0, actorEpsilon());
}

/// The pixel lit as shade's, with the light through it tinted by @p translucency.
public float3 shadeTranslucent(Pixel px, float3 emission, float3 translucency, SamplerState cubeSampler)
{
    return shadeWith(px, emission, cubeSampler, true, translucency, actorEpsilon());
}

/// shadeTranslucent with every local light's falloff the soft one, whatever the actor says.
public float3 shadeSoftTranslucent(Pixel px, float3 emission, float3 translucency, SamplerState cubeSampler)
{
    return shadeWith(px, emission, cubeSampler, true, translucency, vertexlight::kSoftFalloffEpsilon);
}
} // namespace diablo4::pixellight
