// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's atmosphere and stars (V5 round 4, fork K): the sun's light scattered along a
// view ray through the atmosphere, its horizon, and the stars laid on a cube about the eye.
// Every sky program but the textured ones (graphs/sky/) reads them.

#include "prelude.slangh"

namespace diablo4::sky
{
/// How much of the ray to the atmosphere's shell the scattering samples [inferred: kept just
/// inside the shell].
static const float kRayLengthScale = 0.99999;
/// log2(e): exp2(x kLog2E) is exp(x).
static const float kLog2E = 1.442695;
/// The Rayleigh phase's normalisation, 3 / (16 pi).
static const float kRayleighPhase = 0.059683103;
/// The power of the Mie phase's base.
static const float kMiePhasePower = -1.5;

/// The stars' hash of a cell: its seed dotted with these, the sine scaled by the last.
static const float2 kStarHashWeights = float2(12.9898, 78.233);
static const float kStarHashScale = 43758.5453;
/// How sharply a star falls off from its cell's centre.
static const float kStarFalloffPower = 10.0;
/// The rough reciprocal's magic: asfloat(magic - asint(x)) is near 1 / x.
static const int kRoughReciprocalMagic = 0x7EF311C2;

/// 1 / @p x to within a tenth, by its bits alone.
public float roughReciprocal(float x) { return asfloat(kRoughReciprocalMagic - asint(x)); }

/// Where world direction @p d meets the cube about the eye: the face its largest axis picks
/// (z, then y, then x on ties), in 0..1 across the face.
public float2 cubeFaceUv(float3 d)
{
    float3 a = abs(d);
    // The face's axis, then the axes of v and u on it.
    float3 c;
    if (a.z >= a.x && a.z >= a.y)
        c = d.zyx;
    else if (a.y >= a.x)
        c = d.yzx;
    else
        c = d;
    float inv = roughReciprocal(max(abs(c.x), kFloatEpsilon));
    return float2(c.z * inv, c.y * inv) * 0.5 + 0.5;
}

/// The star at cube face point @p uv: the cell's hash past the threshold, falling off from the
/// cell's centre.
public float starTwinkle(float2 uv)
{
    float2 cell = scene::starCells() * uv;
    float2 centre = floor(cell + 0.5);
    float hash = frac(sin(dot(scene::starSeedScale() * centre, kStarHashWeights)) * kStarHashScale);
    float threshold = scene::starThreshold();
    float star = hash >= threshold ? (hash - threshold) * roughReciprocal(1.0 - threshold) : 0.0;
    float2 off = saturate(abs(centre - cell) * scene::starSharpness());
    return powExp2(saturate((1.0 - off.x) * star * (1.0 - off.y)), kStarFalloffPower);
}

/// The stars' light along view direction @p dir, weighted by @p weight.
public float3 starLight(float3 dir, float weight)
{
    return scene::starColor() * weight * scene::starBrightness() * starTwinkle(cubeFaceUv(viewToWorld(dir)));
}

/// How dark the sky is: 1 by night, 0 by day.
public float night() { return 1.0 - scene::daylight(); }

/// The sun's light the atmosphere scatters toward the eye along unit view direction @p dir,
/// turned to the horizon's colour under its height and faded out below the horizon.
public float3 scatter(float3 dir)
{
    float3 world = viewToWorld(dir);
    float3 up = normalize(float3(world.xy, world.z - scene::skyCenterDrop()));
    float3 sunDir = scene::skySunDirection();
    float mu = dot(dir, sunDir);
    float3 sun = scene::sunStrength() * scene::sunColor();
    float radius = scene::planetRadius();
    float rise = radius * saturate(up.z);
    float rayLength = (sqrt(rise * rise + scene::atmosphereShellSq()) - rise) * kRayLengthScale;
    int samples = scene::skySampleCount();
    float step = rayLength / float(samples);
    float3 extinction = scene::skyExtinction();
    float3 stepThrough = exp2((step * kLog2E) * extinction);
    float3 stepScatter = 1.0 - stepThrough;
    float rayleigh = (mu * mu + 1.0) * kRayleighPhase;
    float mie = powExp2(scene::miePhaseSlope() * mu + scene::miePhaseBase(), kMiePhasePower) * scene::miePhaseScale();
    float3 mieLight = (mie * stepScatter) * scene::mieShare();
    float2 ramp = scene::sunGlowRamp();
    float glow = saturate(ramp.x * mu + ramp.y);
    glow = glow * glow;

    float3 rayleighSum = float3(0.0), mieSum = float3(0.0), through = float3(1.0);
    for (int k = 0; k <= samples; k++)
    {
        float t = float(k) * step;
        float3 p = up * t;
        float3 fromCentre = float3(p.xy, p.z + radius);
        float shell = scene::atmosphereRadiusSq() - dot(fromCentre, fromCentre);
        float toSun = radius + dot(t * dir, sunDir);
        float sunRay = sqrt(shell + toSun * toSun) - toSun;
        float3 lit = exp2((extinction * kLog2E) * sunRay) * through;
        rayleighSum = (stepScatter * rayleigh) * scene::rayleighShare() * lit + rayleighSum;
        mieSum = lit * (glow + mieLight) + mieSum;
        through = through * stepThrough;
    }
    float3 inScatter = sun * (scene::mieTint() * mieSum + scene::rayleighTint() * rayleighSum);

    float lift = 1.0 - smoothCurve(saturate(up.z / scene::horizonHeight()));
    float sink = smoothCurve(saturate(up.z / -scene::horizonFadeDepth()));
    float3 c = (scene::horizonFog() - inScatter) * (scene::horizonStrength() * lift) + inScatter;
    return c - c * sink;
}

/// How far up the sky's alpha ramp world height @p z is: 0 at @p start, 1 at @p end.
public float heightRamp(float z, float start, float end) { return saturate((z - start) / (end - start)); }

/// View point @p v raised by @p offset in world space, back in view space: the sky's dome moved
/// up its world z (the inverse view's rows, then the view's).
public float3 raised(float3 v, float offset)
{
    float4 r = scene::inverseViewRow(2);
    float3 world = float3(vertex::applyRow(scene::inverseViewRow(0), v), vertex::applyRow(scene::inverseViewRow(1), v),
                          vertex::applyRow(float4(r.xyz, r.w + offset), v));
    float4x4 view = scene::view();
    return float3(vertex::applyRow(view[0], world), vertex::applyRow(view[1], world), vertex::applyRow(view[2], world));
}

/// World height of view point @p v.
public float worldHeight(float3 v) { return vertex::applyRow(scene::inverseViewRow(2), v); }

/// `sky_bg`'s dome at view point @p v: the atmosphere seen from the dome raised by `offset`,
/// the stars coming out up its alpha ramp, toward the effects' fog by Env Distance Fog Effect
/// (less, up the ramp, by Env Fog To Sky Gradient Influence).
public float3 background(float3 v)
{
    float a = smoothCurve(heightRamp(worldHeight(v), mat(EnvAlphaStartMin), mat(EnvAlphaStartMax)));
    float3 lifted = raised(v, mat(Offset));
    float3 dome = scatter(normalize(lifted)) * mat(SkyColorFinalMultiplier) + starLight(normalize(v), a * night());
    float3 world = mul(scene::inverseView(), float4(lifted, 1.0)).xyz;
    float3 fog = forward::fogged(float3(1.0), vfx::blendFogDistance(world), 1.0, lifted);
    return ((fog - dome) + (mat(EnvFogToSkyGradientInfluence) * a) * (dome - fog)) * mat(EnvDistanceFogEffect) + dome;
}
} // namespace diablo4::sky
