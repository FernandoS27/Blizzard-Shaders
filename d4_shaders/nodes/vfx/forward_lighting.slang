// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward particles' light, per vertex (V3, fork V): the frame's lights as the forward
// pass lays them in CBLights (types/frame_constants.slang, frame::forwardLightCounts), each
// shadowed by its map at nine points about the particle's centre, lit on the vertex's normal in
// front (TEXCOORD4) and wrapped through the particle from behind (TEXCOORD6), the polar forms'
// under what the dimming lights leave (nodes/vfx/forward_dimmers.slang); and the froxel fog in
// front of the vertex (TEXCOORD5). Points and directions are in view space unless named
// otherwise.

#include "prelude.slangh"

namespace diablo4::vertexlight
{
/// The nine points the shadows are averaged over: the centre and its neighbours a twentieth
/// of a unit off it, in the object's space.
static const float kSampleSpread = 0.05;
static const float kSampleWeight = 0.11111111;
static const float3 kSampleOffsets[9] = { float3(-1.0, 0.0, 1.0), float3(0.0, 0.0, 1.0), float3(0.0, 1.0, 0.0),
                                          float3(-1.0, 0.0, 0.0), float3(0.0, 0.0, 0.0), float3(1.0, 0.0, 0.0),
                                          float3(0.0, -1.0, 0.0), float3(0.0, 0.0, -1.0), float3(1.0, 0.0, -1.0) };
/// A directional map's shadow fades out over its edge, from 0.8 of its radius on.
static const float kMapEdge = 0.8;
static const float kMapEdgeScale = 5.0000005;
/// A cube's compare depth is pulled toward the light by this.
static const float kCubeBias = 0.001;
/// Each cloud layer of a pair is offset by this.
static const float kCloudOffset = 0.5;
/// A local light with an exponent above this fades by it; under it, inverse-square kept finite
/// by this or, where the effect asks (its soft falloff), by 1.
public static const float kFalloffEpsilon = 1e-4;
public static const float kSoftFalloffEpsilon = 1.0;
/// The light through the particle wraps n.l by 0.3, then scales it by this.
public static const float kThroughWrap = 0.3;
static const float kThroughScale = 0.98449641;
/// A directional light's box region measures the larger of its two axes to this power.
static const float kRegionBoxPower = 4.0;

/// The sun's cascade @p k's window at @p depth from the eye: how far in it is, and how far out.
public float cascadeIn(int k, float depth)
{
    float4 w = frame::sunCascadeWindow(k);
    return saturate((depth - w.x) * w.y);
}

public float cascadeOut(int k, float depth)
{
    float4 w = frame::sunCascadeWindow(k);
    return saturate((depth - w.z) * w.w);
}

/// The sun's cascade @p k at world point @p world, @p depth from the eye, inside its window.
float cascade(Texture2D<float4> map, int k, float4 world, float depth)
{
    float4 m = mul(frame::sunCascadeFromWorld(k), world);
    float inv = 1.0 / m.w;
    float lit = map.SampleCmpLevelZero(passShadowSampler, float2(inv * m.x, inv * m.y), inv * m.z);
    return cascadeIn(k, depth) * lit * (1.0 - cascadeOut(k, depth));
}

/// How far a directional map's point @p m (0..1 across it) is into the map's faded edge.
public float mapEdge(float4 m)
{
    return saturate((length(float2(m.x * 2.0 - 1.0, m.y * 2.0 - 1.0)) - kMapEdge) * kMapEdgeScale);
}

/// Shadowed directional light @p k's map at world point @p world, faded out over its edge.
float directionalShadow(Texture2D<float4> map, int k, float4 world)
{
    float4 m = mul(frame::directionalShadowFromWorld(k), world);
    float edge = mapEdge(m);
    float inv = 1.0 / m.w;
    float lit = map.SampleCmpLevelZero(passShadowSampler, float2(inv * m.x, inv * m.y), inv * m.z);
    return towardOne(lit, edge);
}

/// What a shadowed light's map leaves, @p lit, raised toward 1 by one less the shadow's
/// strength @p keep, then faded out past the distance its halves @p fade carry (low) over one
/// over how far (high), at @p dist.
public float shadowLeft(float lit, float keep, float dist, uint fade)
{
    lit = towardOne(lit, keep);
    return towardOne(lit, saturate((dist - f16tof32(fade & 0xFFFFu)) * f16tof32(fade >> 16)));
}

/// Shadowed point light @p k's cube at view point @p view: the point carried into the cube's
/// frame, its compare depth over the major axis.
float pointShadow(TextureCube<float4> cube, int k, float4 view)
{
    float3 q = mul(frame::pointShadowFrame(k), view);
    float3 a = abs(q);
    float major = a.x > a.y && a.x > a.z ? a.x : (a.y > a.z ? a.y : a.z);
    float4 depth = frame::pointShadowDepth(k);
    float lit = cube.SampleCmpLevelZero(passShadowSampler, normalize(q), (major * depth.y - depth.x) / major - kCubeBias);
    int row = frame::forwardShadowedPointRow(k);
    return shadowLeft(lit, frame::pointLightShadowKeep(row), length(q), frame::pointLightShadowFade(row));
}

/// Shadowed spot light @p k's map at view point @p view, its offset and scale in halves.
float spotShadow(Texture2D<float4> map, int k, float4 view)
{
    float4 m = mul(frame::spotShadowFromView(k), view);
    int row = frame::forwardShadowedSpotRow(k);
    uint offsets = frame::spotLightShadowOffsets(row), scales = frame::spotLightShadowScales(row);
    float inv = 1.0 / m.w;
    float2 uv = float2(f16tof32(scales & 0xFFFFu) * m.x * inv + f16tof32(offsets & 0xFFFFu),
                       f16tof32(scales >> 16) * m.y * inv + f16tof32(offsets >> 16));
    float lit = map.SampleCmpLevelZero(passShadowSampler, uv, inv * m.z);
    return shadowLeft(lit, frame::spotLightShadowKeep(row), m.z, frame::spotLightShadowFade(row));
}

/// One cloud layer at view point @p p, over the plane CBOther @p row and @p row + 1 map it to.
public float cloudLayer(Texture2D<float4> layer, int row, float3 p)
{
    float2 uv = float2(vertex::applyRow(gOther[row], p), vertex::applyRow(gOther[row + 1], p));
    return layer.SampleLevel(passSampler2, uv, 0.0).x;
}

/// The clouds' shadow at view point @p p, 1 where there are none: two pairs of layers, each
/// pair summed less a half, blended by CBStatic 69.w and applied by 53.z.
float clouds(float3 p)
{
    float strength = scene::cloudShadowStrength();
    if (strength < kMinCloudShadow)
        return 1.0;
    float nearPair = saturate(cloudLayer(pass142, 50, p) - kCloudOffset + cloudLayer(pass143, 54, p));
    float farPair = saturate(cloudLayer(pass238, 58, p) - kCloudOffset + cloudLayer(pass239, 62, p));
    return (farPair - 1.0 + scene::cloudPairBlend() * (nearPair - farPair)) * strength + 1.0;
}

/// The shadows' averages over the nine points.
struct Shadows
{
    float sun;
    float clouds;
    float directional[2];
    float point[4];
    float spot[4];
};

/// Adds the shadows at object-space point @p p, a ninth each.
void addShadows(float3 p, inout Shadows s)
{
    float4 world = float4(vertex::applyRows(draw::world(), p), vertex::applyRow(draw::worldLastRow(), p));
    float4 view = vertex::applyRows(draw::worldView(), p);
    frame::ForwardLightCounts count = frame::forwardLightCounts();

    float sun = 1.0;
    if (count.sun != 0)
    {
        float depth = -view.z;
        sun = cascade(pass66, 0, world, depth) + cascade(pass67, 1, world, depth) +
              (1.0 - cascadeOut(2, depth)) * cascadeIn(2, depth);
    }
    float directional0 = count.shadowedDirectional > 0 ? directionalShadow(pass153, 0, world) : 1.0;
    float directional1 = count.shadowedDirectional > 1 ? directionalShadow(pass249, 1, world) : 1.0;

    float point0 = count.shadowedPoint > 0 ? pointShadow(pass73, 0, view) : 1.0;
    float point1 = count.shadowedPoint > 1 ? pointShadow(pass74, 1, view) : 1.0;
    float point2 = count.shadowedPoint > 2 ? pointShadow(pass75, 2, view) : 1.0;
    float point3 = count.shadowedPoint > 3 ? pointShadow(pass76, 3, view) : 1.0;

    float spot0 = count.shadowedSpot > 0 ? spotShadow(pass69, 0, view) : 1.0;
    float spot1 = count.shadowedSpot > 1 ? spotShadow(pass70, 1, view) : 1.0;
    float spot2 = count.shadowedSpot > 2 ? spotShadow(pass71, 2, view) : 1.0;
    float spot3 = count.shadowedSpot > 3 ? spotShadow(pass72, 3, view) : 1.0;

    float cloud = clouds(view.xyz);

    s.sun = sun * kSampleWeight + s.sun;
    s.clouds = cloud * kSampleWeight + s.clouds;
    s.directional[0] = directional0 * kSampleWeight + s.directional[0];
    s.directional[1] = directional1 * kSampleWeight + s.directional[1];
    s.point[0] = point0 * kSampleWeight + s.point[0];
    s.point[1] = point1 * kSampleWeight + s.point[1];
    s.point[2] = point2 * kSampleWeight + s.point[2];
    s.point[3] = point3 * kSampleWeight + s.point[3];
    s.spot[0] = spot0 * kSampleWeight + s.spot[0];
    s.spot[1] = spot1 * kSampleWeight + s.spot[1];
    s.spot[2] = spot2 * kSampleWeight + s.spot[2];
    s.spot[3] = spot3 * kSampleWeight + s.spot[3];
}

/// A local light's falloff over its radius @p window at @p dist: the window to the exponent, or
/// inverse-square kept finite by @p bias and @p epsilon.
public float falloff(float window, float dist, float bias, float exponent, float epsilon)
{
    [branch]
    if (exponent > kFalloffEpsilon)
        return powExp2(window, exponent);
    return window * (1.0 / (dist * dist + epsilon + bias * bias));
}

/// A spot's cone: whole inside cos @p cosInner, falling linearly to 0 at cos @p cosOuter.
public float spotCone(float cosAngle, float cosOuter, float cosInner)
{
    float inside = cosAngle < cosInner ? 0.0 : 1.0;
    return (1.0 - inside) * max((cosAngle - cosOuter) / (cosInner - cosOuter), 0.0) + inside;
}

/// A local light as a point lit from it sees it: the unit direction to it and its falloff.
public struct LocalLight
{
    public float3 L;
    public float falloff;
};

/// The point light at CBLights @p row seen from @p c.
public LocalLight pointLight(int row, float3 c, float epsilon)
{
    float4 place = frame::pointLightPlace(row);
    float3 toLight = place.xyz - c;
    float dist = length(toLight);
    LocalLight l;
    l.falloff = falloff(brdf::radiusWindow(dist, place.w), dist, frame::pointLightShape(row).x, frame::pointLightExponent(row),
                        epsilon);
    l.L = normalize(toLight);
    return l;
}

/// The spot light at CBLights @p row seen from @p c, its cone in its falloff.
public LocalLight spotLight(int row, float3 c, float epsilon)
{
    float3 toLight = frame::spotLightPosition(row) - c;
    float dist = length(toLight);
    float4 axis = frame::spotLightAxis(row), cone = frame::spotLightCone(row);
    LocalLight l;
    l.L = normalize(toLight);
    l.falloff = spotCone(dot(l.L, -axis.xyz), cone.z, cone.w) *
                falloff(brdf::radiusWindow(dist, cone.x), dist, axis.w, frame::spotLightExponent(row), epsilon);
    return l;
}

/// From @p c to the nearest point on the axis of the capsule light at CBLights @p row.
public float3 capsuleToLight(int row, float3 c)
{
    float4 center = frame::capsuleLightCenter(row), axis = frame::capsuleLightAxis(row);
    float along = max(min(dot(c - center.xyz, axis.xyz), axis.w), -axis.w);
    return center.xyz - c + axis.xyz * along;
}

/// The capsule light at CBLights @p row seen from @p c.
public LocalLight capsuleLight(int row, float3 c, float epsilon)
{
    float3 toLight = capsuleToLight(row, c);
    float dist = length(toLight);
    LocalLight l;
    l.falloff = falloff(brdf::radiusWindow(dist, frame::capsuleLightCenter(row).w), dist, frame::capsuleLightBias(row), 0.0,
                        epsilon);
    l.L = normalize(toLight);
    return l;
}

/// How much of the directional light at CBLights @p row reaches view point @p c through its
/// region (frame::directionalLightRegion): a sphere's or a box's, the box measuring the larger
/// of its two axes.
public float lightRegion(int row, float3 c)
{
    float4 place = frame::directionalLightRegion(row), size = frame::directionalLightRegionSize(row);
    if (place.w < 0.0)
        return 1.0;
    float x = place.x - vertex::applyRow(scene::inverseViewRow(0), c);
    float y = place.y - vertex::applyRow(scene::inverseViewRow(1), c);
    float d;
    if (size.y < 0.0)
    {
        float4 r = scene::inverseViewRow(2);
        float z = (-r.w - mad(r.z, c.z, mad(r.y, c.y, r.x * c.x))) + place.z;
        d = length(float3(x, y, z)) / size.x;
    }
    else
        d = powExp2(max(abs(x) / size.x, abs(y) / size.y), kRegionBoxPower);
    d = max(0.0, min(1.0, d));
    return 1.0 - min(1.0, max(0.0, (d - place.w) / (size.w - place.w)));
}

/// The light from @p toLight through a surface of normal @p n from behind: n.l on the far side
/// wrapped, by @p scale and what the frame lets through (CBStatic 2.w).
public float through(float3 n, float3 toLight, float scale)
{
    return saturate(dot(-n, toLight) + kThroughWrap) * scale * scene::transmissionScale();
}

/// The probe's SH ambient on view-space normal @p n, the normal turned into the world and made
/// unit as the basis is laid.
public float3 shAmbient(float3 n)
{
    float3 nw = mul(float3x3(scene::inverseViewRow(0).xyz, scene::inverseViewRow(1).xyz, scene::inverseViewRow(2).xyz), n);
    float invLen = rsqrt(dot(nw, nw));
    float4 basis = float4(kShBand0, -kShBand1 * nw.y * invLen, kShBand1 * nw.z * invLen, -kShBand1 * nw.x * invLen);
    return float3(dot(basis, frame::shCoefficients(0)), dot(basis, frame::shCoefficients(1)), dot(basis, frame::shCoefficients(2)));
}

/// The vertex's light: in front, the lights on its normal by the diffuse scale over the probe's
/// SH ambient (xyz) and the sun's shadow under the clouds' (w); behind, the light through it.
public struct Lighting
{
    public float4 front;
    public float3 back;
};

/// The light at a particle of object-space centre @p centre, on view-space normal @p n. Where
/// @p Dimmed, what the dimming lights leave takes the place of 1 as the clouds' cap on the sun's
/// and the directional lights' light, and scales the local lights'; the light through the
/// particle and front.w are not dimmed.
public Lighting particleLighting<let Dimmed : bool>(float3 centre, float3 n)
{
    Shadows s;
    s.sun = 0.0;
    s.clouds = 0.0;
    s.directional[0] = 0.0;
    s.directional[1] = 0.0;
    s.point[0] = 0.0;
    s.point[1] = 0.0;
    s.point[2] = 0.0;
    s.point[3] = 0.0;
    s.spot[0] = 0.0;
    s.spot[1] = 0.0;
    s.spot[2] = 0.0;
    s.spot[3] = 0.0;
    [loop]
    for (int k = 0; k < 9; k++)
        addShadows(kSampleOffsets[k] * kSampleSpread + centre, s);

    float3 c = vertex::applyRows(draw::worldView(), centre).xyz;
    float sun = scene::sunShadowFloor() * (1.0 - s.sun) + s.sun;
    float epsilon = appearance::particleSoftFalloff() > 0.0 ? kSoftFalloffEpsilon : kFalloffEpsilon;
    // 1 in the plain form, which the products below fold away.
    float left = Dimmed ? dimming(c) : 1.0;
    float clouds = min(left, s.clouds);
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    const int sunRow = frame::kForwardSunRow;

    float3 front = 0.0;
    if (count.sun != 0)
        front = saturate(dot(n, -frame::directionalLightDirection(sunRow))) * kInvPi * sun *
                frame::directionalLightColor(sunRow).xyz * clouds;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        front = frame::directionalLightColor(row).xyz * (saturate(dot(n, -frame::directionalLightDirection(row))) * kInvPi) *
                    clouds + front;
    }
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        front = frame::directionalLightColor(row).xyz * (saturate(dot(n, -frame::directionalLightDirection(row))) * kInvPi) *
                    s.directional[i] * clouds + front;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        LocalLight l = pointLight(row, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz + front;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        LocalLight l = pointLight(row, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::pointLightColor(row).xyz * s.point[i] + front;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        LocalLight l = spotLight(row, c, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(n, l.L)) * kInvPi * left) * l.falloff + front;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        LocalLight l = spotLight(row, c, epsilon);
        front = frame::spotLightColor(row).xyz * (saturate(dot(n, l.L)) * kInvPi * left) * l.falloff * s.spot[i] + front;
    }
    if (count.capsule != 0)
    {
        LocalLight l = capsuleLight(698, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * (l.falloff * left) * frame::capsuleLightColor().xyz + front;
    }

    float3 back = 0.0;
    for (int i = 0; i < count.directional && i < 32; i++)
    {
        int row = frame::forwardDirectionalRow(i);
        back = lightRegion(row, c) * kInvPi * through(n, -frame::directionalLightDirection(row), kThroughScale) *
                   frame::directionalLightColor(row).xyz + back;
    }
    for (int i = 0; i < count.spot && i < 32; i++)
    {
        int row = frame::forwardSpotRow(i);
        LocalLight l = spotLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * frame::spotLightColor(row).xyz * l.falloff + back;
    }
    for (int i = 0; i < count.point && i < 32; i++)
    {
        int row = frame::forwardPointRow(i);
        LocalLight l = pointLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * l.falloff * frame::pointLightColor(row).xyz + back;
    }
    if (count.sun != 0)
        back = sun * kInvPi * through(n, -frame::directionalLightDirection(sunRow), kThroughScale) *
                   frame::directionalLightColor(sunRow).xyz + back;
    for (int i = 0; i < count.shadowedDirectional && i < 2; i++)
    {
        int row = frame::forwardShadowedDirectionalRow(i);
        back = lightRegion(row, c) * kInvPi * through(n, -frame::directionalLightDirection(row), kThroughScale) *
                   frame::directionalLightColor(row).xyz * s.directional[i] + back;
    }
    for (int i = 0; i < count.shadowedPoint && i < 4; i++)
    {
        int row = frame::forwardShadowedPointRow(i);
        LocalLight l = pointLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * l.falloff * frame::pointLightColor(row).xyz * s.point[i] + back;
    }
    for (int i = 0; i < count.shadowedSpot && i < 4; i++)
    {
        int row = frame::forwardShadowedSpotRow(i);
        LocalLight l = spotLight(row, c, kSoftFalloffEpsilon);
        back = through(n, l.L, kThroughScale) * kInvPi * frame::spotLightColor(row).xyz * s.spot[i] * l.falloff + back;
    }

    Lighting o;
    o.front = float4(shAmbient(n) * kInvPi * scene::diffuseScale() * scene::ambientScale() + scene::diffuseScale() * front,
                     min(1.0, s.clouds) * sun);
    o.back = back;
    return o;
}

/// The froxel fog between the eye and a vertex at view point @p viewPos, clip point @p clip:
/// forward::fogVolumes at its screen point, in-scatter (xyz) and transmittance (w).
public float4 froxelFog(float4 viewPos, float4 clip)
{
    float2 uv = float2((clip.x / clip.w + 1.0) * 0.5, (clip.y / clip.w - 1.0) * -0.5);
    float4 froxel = pass134.SampleLevel(passSampler1, float3(uv, forward::froxelSlice(viewPos.z)), 0.0);
    forward::FogVolumes v = forward::fogVolumes(uv, viewPos.z, froxel, passSampler1, passSampler0);
    return float4(v.local + v.froxel, v.through);
}
} // namespace diablo4::vertexlight
