// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward particles' light, per vertex (V3, fork V): the frame's lights as the forward
// pass lays them in CBLights, each shadowed by its map at nine points about the particle's
// centre, lit on the vertex's normal in front (TEXCOORD4) and wrapped through the particle from
// behind (TEXCOORD6); and the froxel fog in front of the vertex (TEXCOORD5). Points and
// directions are in view space unless named otherwise.
//
// CBLights in the forward pass [inferred from these programs' reads; writer not traced]:
//   738..740    the counts: x the sun on, y directional lights, z shadowed directional ones
//               (2 at most), w point lights; 739.y shadowed point lights (4 at most), 739.w
//               spot lights; 740.y shadowed spot lights (4 at most), 740.z the capsule on
//   0 + 5i      directional light i: its direction (toward the scene), -, its colour, its
//               region (lightRegion), and the region's size
//   160, 162    the sun's direction and colour; 165..172 its two cascades' maps from the
//               world, 173..175 the cascades' depth windows and the one past them
//   179 + 5i    shadowed directional light i, laid as a directional one; 189 + 4i its map
//               from the world
//   199 + 4i    point light i, as the deferred one's (frame::pointLight*)
//   343 + 4i    shadowed point light i, laid as a point one; 359 + 4i its cube's frame
//               (three rows), 375 + i its cube's depth (pointShadow)
//   383 + 7i    spot light i, as the deferred one's (frame::spotLight*)
//   614 + 7i    shadowed spot light i, laid as a spot one; 642 + 4i its map (spotShadow)
//   698..701    the capsule light, as the deferred one's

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
/// The clouds' shadow is skipped below this strength; each layer of a pair is offset by this.
static const float kMinCloudShadow = 0.001;
static const float kCloudOffset = 0.5;
/// A local light with an exponent above this fades by it; under it, inverse-square kept finite
/// by this or, where the particle asks (softFalloff), by 1.
static const float kFalloffEpsilon = 1e-4;
static const float kSoftFalloffEpsilon = 1.0;
/// The light through the particle wraps n.l by 0.3, then scales it by this.
static const float kThroughWrap = 0.3;
static const float kThroughScale = 0.98449641;
/// The SH's bands 0 and 1 at a unit normal.
static const float kShBand0 = 0.88622755;
static const float kShBand1 = 1.0233277;
/// ln 2 and -log2(e): exp2((x - log2(t) ln 2) · this) is t exp(-x).
static const float kLn2 = 0.6931472;
static const float kNegLog2E = -1.442695;

/// CBCommon 5 [inferred: the world's fourth row, 0 0 0 1 for an affine world]: the shadows'
/// world point takes its w from it.
[ForceInline] public float4 worldLastRow() { return gCommon[5]; }

/// CBOther 23 [inferred]: above 0.5 the particle is lit (w); above 0 its local lights' inverse
/// square is kept finite by 1 rather than a ten-thousandth (z).
[ForceInline] public float litSwitch() { return gOther[23].w; }
[ForceInline] public float softFalloff() { return gOther[23].z; }

/// CBStatic 99 [inferred: the froxel fog's]: its slices' log2 depth step (x) and its strength (y).
[ForceInline] public float froxelSliceDepth() { return gStatic[99].x; }
[ForceInline] public float froxelStrength() { return gStatic[99].y; }

/// CBStatic 106 [inferred: the fog medium's]: the depth added to its thickness (x), its
/// density (y), the extinction added to the density (z), and its scattering's scale (w).
[ForceInline] public float4 fogMedium() { return gStatic[106]; }

/// CBLights 738 + @p row: the forward pass's light counts.
[ForceInline] public int4 lightCounts(int row) { return asint(gLights[738 + row]); }

/// The sun's cascade @p k's window: whole from x on over 1 / y, out from z on over 1 / w.
float cascadeIn(int k, float depth)
{
    float4 w = gLights[173 + k];
    return saturate((depth - w.x) * w.y);
}

float cascadeOut(int k, float depth)
{
    float4 w = gLights[173 + k];
    return saturate((depth - w.z) * w.w);
}

/// The sun's cascade @p k at world point @p world, @p depth from the eye, inside its window.
float cascade(Texture2D<float4> map, int k, float4 world, float depth)
{
    float4 m = mul(float4x4(gLights[165 + 4 * k], gLights[166 + 4 * k], gLights[167 + 4 * k], gLights[168 + 4 * k]), world);
    float inv = 1.0 / m.w;
    float lit = map.SampleCmpLevelZero(passShadowSampler, float2(inv * m.x, inv * m.y), inv * m.z);
    return cascadeIn(k, depth) * lit * (1.0 - cascadeOut(k, depth));
}

/// Shadowed directional light @p k's map at world point @p world, faded out over its edge.
float directionalShadow(Texture2D<float4> map, int k, float4 world)
{
    float4 m = mul(float4x4(gLights[189 + 4 * k], gLights[190 + 4 * k], gLights[191 + 4 * k], gLights[192 + 4 * k]), world);
    float edge = saturate((length(float2(m.x * 2.0 - 1.0, m.y * 2.0 - 1.0)) - kMapEdge) * kMapEdgeScale);
    float inv = 1.0 / m.w;
    float lit = map.SampleCmpLevelZero(passShadowSampler, float2(inv * m.x, inv * m.y), inv * m.z);
    return (1.0 - lit) * edge + lit;
}

/// Shadowed point light @p k's cube at view point @p view: CBLights 359 + 4k (three rows) carry
/// the point into the cube's frame, 375 + k's y less its x over the major axis is the compare
/// depth; 345 + 4k's y is one less the shadow's strength, and 346 + 4k's y two halves, the
/// distance the shadow fades out from (low) and one over how far (high).
float pointShadow(TextureCube<float4> cube, int k, float4 view)
{
    float3 q = mul(float3x4(gLights[359 + 4 * k], gLights[360 + 4 * k], gLights[361 + 4 * k]), view);
    float3 a = abs(q);
    float major = a.x > a.y && a.x > a.z ? a.x : (a.y > a.z ? a.y : a.z);
    float4 depth = gLights[375 + k];
    float lit = cube.SampleCmpLevelZero(passShadowSampler, normalize(q), (major * depth.y - depth.x) / major - kCubeBias);
    float dist = length(q);
    lit = gLights[345 + 4 * k].y * (1.0 - lit) + lit;
    uint fade = asuint(gLights[346 + 4 * k].y);
    float t = saturate((dist - f16tof32(fade & 0xFFFFu)) * f16tof32(fade >> 16));
    return (1.0 - lit) * t + lit;
}

/// Shadowed spot light @p k's map at view point @p view: CBLights 642 + 4k carry the point onto
/// it, 618 + 7k's y and z are its offset and scale in halves (u low, v high); 614 + 7k's w is one
/// less the shadow's strength, and 617 + 7k's w two halves, the map depth the shadow fades out
/// from (low) and one over how far (high).
float spotShadow(Texture2D<float4> map, int k, float4 view)
{
    float4 m = mul(float4x4(gLights[642 + 4 * k], gLights[643 + 4 * k], gLights[644 + 4 * k], gLights[645 + 4 * k]), view);
    uint offsets = asuint(gLights[618 + 7 * k].y), scales = asuint(gLights[618 + 7 * k].z);
    float inv = 1.0 / m.w;
    float2 uv = float2(f16tof32(scales & 0xFFFFu) * m.x * inv + f16tof32(offsets & 0xFFFFu),
                       f16tof32(scales >> 16) * m.y * inv + f16tof32(offsets >> 16));
    float lit = map.SampleCmpLevelZero(passShadowSampler, uv, inv * m.z);
    lit = gLights[614 + 7 * k].w * (1.0 - lit) + lit;
    uint fade = asuint(gLights[617 + 7 * k].w);
    float t = saturate((m.z - f16tof32(fade & 0xFFFFu)) * f16tof32(fade >> 16));
    return (1.0 - lit) * t + lit;
}

/// One cloud layer at view point @p p, over the plane CBOther @p row and @p row + 1 map it to.
float cloudLayer(Texture2D<float4> layer, int row, float3 p)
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
    float3x4 w = draw::world();
    float4 world = float4(vertex::applyRow(w[0], p), vertex::applyRow(w[1], p), vertex::applyRow(w[2], p),
                          vertex::applyRow(worldLastRow(), p));
    float4x4 wv = draw::worldView();
    float4 view = float4(vertex::applyRow(wv[0], p), vertex::applyRow(wv[1], p), vertex::applyRow(wv[2], p),
                         vertex::applyRow(wv[3], p));
    int4 counts = lightCounts(0);

    float sun = 1.0;
    if (counts.x != 0)
    {
        float depth = -view.z;
        sun = cascade(pass66, 0, world, depth) + cascade(pass67, 1, world, depth) +
              (1.0 - cascadeOut(2, depth)) * cascadeIn(2, depth);
    }
    float directional0 = counts.z > 0 ? directionalShadow(pass153, 0, world) : 1.0;
    float directional1 = counts.z > 1 ? directionalShadow(pass249, 1, world) : 1.0;

    int points = lightCounts(1).y;
    float point0 = points > 0 ? pointShadow(pass73, 0, view) : 1.0;
    float point1 = points > 1 ? pointShadow(pass74, 1, view) : 1.0;
    float point2 = points > 2 ? pointShadow(pass75, 2, view) : 1.0;
    float point3 = points > 3 ? pointShadow(pass76, 3, view) : 1.0;

    int spots = lightCounts(2).y;
    float spot0 = spots > 0 ? spotShadow(pass69, 0, view) : 1.0;
    float spot1 = spots > 1 ? spotShadow(pass70, 1, view) : 1.0;
    float spot2 = spots > 2 ? spotShadow(pass71, 2, view) : 1.0;
    float spot3 = spots > 3 ? spotShadow(pass72, 3, view) : 1.0;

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
float falloff(float window, float dist, float bias, float exponent, float epsilon)
{
    [branch]
    if (exponent > kFalloffEpsilon)
        return powExp2(window, exponent);
    return window * (1.0 / (dist * dist + epsilon + bias * bias));
}

/// A spot's cone: whole inside cos @p cosInner, falling linearly to 0 at cos @p cosOuter.
float spotCone(float cosAngle, float cosOuter, float cosInner)
{
    float inside = cosAngle < cosInner ? 0.0 : 1.0;
    return (1.0 - inside) * max((cosAngle - cosOuter) / (cosInner - cosOuter), 0.0) + inside;
}

/// A local light as a point lit from it sees it: the unit direction to it and its falloff.
struct LocalLight
{
    float3 L;
    float falloff;
};

/// The point light at CBLights @p row (place, colour, shape, halves) seen from @p c.
LocalLight pointLight(int row, float3 c, float epsilon)
{
    float4 place = gLights[row];
    float3 toLight = place.xyz - c;
    float dist = length(toLight);
    LocalLight l;
    l.falloff = falloff(brdf::radiusWindow(dist, place.w), dist, gLights[row + 2].x,
                        f16tof32(asuint(gLights[row + 3].z) >> 16), epsilon);
    l.L = normalize(toLight);
    return l;
}

/// The spot light at CBLights @p row (position, axis and bias, cone, -, exponent) seen from @p c.
LocalLight spotLight(int row, float3 c, float epsilon)
{
    float3 toLight = gLights[row].xyz - c;
    float dist = length(toLight);
    float4 axis = gLights[row + 1], cone = gLights[row + 2];
    LocalLight l;
    l.L = normalize(toLight);
    l.falloff = spotCone(dot(l.L, -axis.xyz), cone.z, cone.w) *
                falloff(brdf::radiusWindow(dist, cone.x), dist, axis.w, f16tof32(asuint(gLights[row + 4].w) & 0xFFFFu), epsilon);
    return l;
}

/// How much of a directional light at CBLights @p row reaches view point @p c through its
/// region: row's xyz a world point, w where the fade starts (below 0, no region); the next row's
/// x and y the region's half size, a sphere of radius x where y is below 0, its w where the fade
/// ends. The box measures the larger of its two axes to the fourth.
float lightRegion(int row, float3 c)
{
    float4 place = gLights[row], size = gLights[row + 1];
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
        d = powExp2(max(abs(x) / size.x, abs(y) / size.y), 4.0);
    d = max(0.0, min(1.0, d));
    return 1.0 - min(1.0, max(0.0, (d - place.w) / (size.w - place.w)));
}

/// The light from @p toLight through the particle from behind: n.l on the far side wrapped,
/// times what the frame lets through (CBStatic 2.w).
float through(float3 n, float3 toLight)
{
    return saturate(dot(-n, toLight) + kThroughWrap) * kThroughScale * scene::transmissionScale();
}

/// The vertex's light: in front, the lights on its normal by the diffuse scale over the probe's
/// SH ambient (xyz) and the sun's shadow under the clouds' (w); behind, the light through it.
public struct Lighting
{
    public float4 front;
    public float3 back;
};

/// The light at a particle of object-space centre @p centre, on view-space normal @p n.
public Lighting particleLighting(float3 centre, float3 n)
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

    float4x4 wv = draw::worldView();
    float3 c = float3(vertex::applyRow(wv[0], centre), vertex::applyRow(wv[1], centre), vertex::applyRow(wv[2], centre));
    float sun = scene::sunShadowFloor() * (1.0 - s.sun) + s.sun;
    float epsilon = softFalloff() > 0.0 ? kSoftFalloffEpsilon : kFalloffEpsilon;
    int4 counts0 = lightCounts(0), counts1 = lightCounts(1), counts2 = lightCounts(2);

    float3 front = 0.0;
    if (counts0.x != 0)
        front = saturate(dot(n, -gLights[160].xyz)) * kInvPi * sun * gLights[162].xyz * min(1.0, s.clouds);
    for (int i = 0; i < counts0.y && i < 32; i++)
        front = gLights[5 * i + 2].xyz * (saturate(dot(n, -gLights[5 * i].xyz)) * kInvPi) * min(1.0, s.clouds) + front;
    for (int i = 0; i < counts0.z && i < 2; i++)
        front = gLights[5 * i + 181].xyz * (saturate(dot(n, -gLights[5 * i + 179].xyz)) * kInvPi) * s.directional[i] *
                    min(1.0, s.clouds) + front;
    for (int i = 0; i < counts0.w && i < 32; i++)
    {
        LocalLight l = pointLight(199 + 4 * i, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * l.falloff * gLights[200 + 4 * i].xyz + front;
    }
    for (int i = 0; i < counts1.y && i < 4; i++)
    {
        LocalLight l = pointLight(343 + 4 * i, c, epsilon);
        front = saturate(dot(n, l.L)) * kInvPi * l.falloff * gLights[344 + 4 * i].xyz * s.point[i] + front;
    }
    for (int i = 0; i < counts1.w && i < 32; i++)
    {
        LocalLight l = spotLight(383 + 7 * i, c, epsilon);
        front = gLights[388 + 7 * i].xyz * (saturate(dot(n, l.L)) * kInvPi) * l.falloff + front;
    }
    for (int i = 0; i < counts2.y && i < 4; i++)
    {
        LocalLight l = spotLight(614 + 7 * i, c, epsilon);
        front = gLights[619 + 7 * i].xyz * (saturate(dot(n, l.L)) * kInvPi) * l.falloff * s.spot[i] + front;
    }
    if (counts2.z != 0)
    {
        float4 center = frame::capsuleLightCenter(), axis = frame::capsuleLightAxis();
        float along = max(min(dot(c - center.xyz, axis.xyz), axis.w), -axis.w);
        float3 toLight = center.xyz - c + axis.xyz * along;
        float dist = length(toLight);
        float f = falloff(brdf::radiusWindow(dist, center.w), dist, frame::capsuleLightBias(), 0.0, epsilon);
        front = saturate(dot(n, normalize(toLight))) * kInvPi * f * frame::capsuleLightColor().xyz + front;
    }

    float3 nw = mul(float3x3(scene::inverseViewRow(0).xyz, scene::inverseViewRow(1).xyz, scene::inverseViewRow(2).xyz), n);
    float invLen = rsqrt(dot(nw, nw));
    float4 basis = float4(kShBand0, -kShBand1 * nw.y * invLen, kShBand1 * nw.z * invLen, -kShBand1 * nw.x * invLen);
    float3 ambient = float3(dot(basis, frame::shCoefficients(0)), dot(basis, frame::shCoefficients(1)),
                            dot(basis, frame::shCoefficients(2)));

    float3 back = 0.0;
    for (int i = 0; i < counts0.y && i < 32; i++)
        back = lightRegion(5 * i + 3, c) * kInvPi * through(n, -gLights[5 * i].xyz) * gLights[5 * i + 2].xyz + back;
    for (int i = 0; i < counts1.w && i < 32; i++)
    {
        LocalLight l = spotLight(383 + 7 * i, c, kSoftFalloffEpsilon);
        back = through(n, l.L) * kInvPi * gLights[388 + 7 * i].xyz * l.falloff + back;
    }
    for (int i = 0; i < counts0.w && i < 32; i++)
    {
        LocalLight l = pointLight(199 + 4 * i, c, kSoftFalloffEpsilon);
        back = through(n, l.L) * kInvPi * l.falloff * gLights[200 + 4 * i].xyz + back;
    }
    if (counts0.x != 0)
        back = sun * kInvPi * through(n, -gLights[160].xyz) * gLights[162].xyz + back;
    for (int i = 0; i < counts0.z && i < 2; i++)
        back = lightRegion(5 * i + 182, c) * kInvPi * through(n, -gLights[5 * i + 179].xyz) * gLights[5 * i + 181].xyz *
                   s.directional[i] + back;
    for (int i = 0; i < counts1.y && i < 4; i++)
    {
        LocalLight l = pointLight(343 + 4 * i, c, kSoftFalloffEpsilon);
        back = through(n, l.L) * kInvPi * l.falloff * gLights[344 + 4 * i].xyz * s.point[i] + back;
    }
    for (int i = 0; i < counts2.y && i < 4; i++)
    {
        LocalLight l = spotLight(614 + 7 * i, c, kSoftFalloffEpsilon);
        back = through(n, l.L) * kInvPi * gLights[619 + 7 * i].xyz * s.spot[i] * l.falloff + back;
    }

    Lighting o;
    o.front = float4(ambient * kInvPi * scene::diffuseScale() * scene::ambientScale() + scene::diffuseScale() * front,
                     min(1.0, s.clouds) * sun);
    o.back = back;
    return o;
}

/// The froxel fog between the eye and a vertex at view point @p viewPos, clip point @p clip:
/// the medium (pass texture 225, density w) over the thickness from a depth (227's x) to the
/// scene's (226, unprojected), through the froxel volume (134) at the vertex's slice; in-scatter
/// (xyz) and transmittance (w).
public float4 froxelFog(float4 viewPos, float4 clip)
{
    float2 uv = float2((clip.x / clip.w + 1.0) * 0.5, (clip.y / clip.w - 1.0) * -0.5);
    float start = pass227.SampleLevel(passSampler1, uv, 0.0).x;
    float4 medium = pass225.SampleLevel(passSampler1, uv, 0.0);
    float depth = pass226.SampleLevel(passSampler0, uv, 0.0).x;
    float4 r49 = scene::unprojectA(), r50 = scene::unprojectB();
    float sceneZ = (-r49.x - r50.y * depth) / (r50.x * depth + r49.y);
    float4 f = fogMedium();
    float thickness = max(start - viewPos.z + f.x + sceneZ, 0.0);
    float density = medium.w * f.y * thickness;
    float extinction = f.w * (f.z + f.y) * medium.w * thickness;
    float4 froxel = pass134.SampleLevel(passSampler1, float3(uv, log2(-viewPos.z) / froxelSliceDepth()), 0.0);
    float3 scatter = froxel.xyz * froxelStrength();
    float transmittance = (froxel.w - 1.0) * froxelStrength() + 1.0;
    return float4(medium.xyz * f.w * density * transmittance + scatter,
                  saturate(exp2((extinction - log2(transmittance) * kLn2) * kNegLog2E)));
}
} // namespace diablo4::vertexlight
