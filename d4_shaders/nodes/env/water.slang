// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The water layer 18 lays over the G-buffer (V5 round 4): the scene behind it, read from the
// refraction copy (the G-buffer's albedo after layer 22) where a view normal bends the screen
// uv, and how much water the ray crosses (the scene's depth, pass texture 39).

#include "prelude.slangh"

namespace diablo4::water
{
/// How far a view normal's xy bends the screen uv, at a view depth of 0.
public static const float kRefractStrength = 0.1;

/// The flat simulations' distortion normal, in tangent space: a constant lean (k, k, 1).
public static const float kFlatLean = 0.334458;

/// What the scene's own depth behind the water absorbs by before its exp2: ten times
/// -log2(e) (a material's depth takes kNegLog2E).
public static const float kNegLog2ETenfold = -14.42695;

/// This pixel's uv on the screen (the refraction copy's and the depth's).
public float2 screenUv(Interpolants i) { return scene::screenFromPixel(i.position().xy); }

/// The scene's view-space z under @p uv, the nearest (min) or the farthest (max) of the
/// four depths about it.
public float nearestSceneZ(float2 uv)
{
    float4 d = pass39.GatherRed(passSampler4, uv);
    return scene::viewZFromDepth(min(d.x, min(d.y, min(d.z, d.w))));
}
public float farthestSceneZ(float2 uv)
{
    float4 d = pass39.GatherRed(passSampler4, uv);
    return scene::viewZFromDepth(max(d.x, max(d.y, max(d.z, d.w))));
}

/// The screen uv the water sees the scene at: @p uv bent by @p viewNormal's xy (less with
/// depth), folded back in at the screen's edges, and only as far as the scene under the bent
/// uv lies behind the water (so nothing in front of it is refracted).
public float2 refractedUv(float2 uv, float3 viewNormal, float viewZ)
{
    float2 offset = viewNormal.xy * kRefractStrength / (abs(viewZ) + 1.0);
    float behind = -(nearestSceneZ(offset + uv) - viewZ);
    offset = offset - max((uv - 1.0) + offset, 0.0) * 2.0;
    offset = max(-(uv + offset), 0.0) * 2.0 + offset;
    return offset * saturate(behind) + uv;
}

/// This pixel's screen uv bent by the constant lean (kFlatLean) about its normal.
public float2 leanedUv(Interpolants i)
{
    float3 lean = tangentToView(float3(kFlatLean, kFlatLean, 1.0), i);
    return refractedUv(screenUv(i), lean, i.viewPosition().z);
}

/// The scene behind the water at the refracted uv (the refraction copy, through pass sampler 3).
public float3 refracted(float2 uv) { return refraction.Sample(passSampler3, uv).rgb; }

/// How much water lies behind the surface at the refracted @p uv: the farthest depth there.
public float thickness(float2 uv, float viewZ) { return max(-(farthestSceneZ(uv) - viewZ), 0.0); }

/// The soft edge where the water meets the scene behind it: 0 there, 1 from 1/@p sharpness on.
public float softEdge(Interpolants i, float sharpness)
{
    return saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * sharpness);
}

/// The light water with translucency @p tint lets through, per channel, @p depth deep in
/// exp2's units (a depth times kNegLog2E or kNegLog2ETenfold).
public float3 absorbed(float depth, float3 tint) { return exp2(depth * (1.0 - tint)); }

/// absorbed with the tint first: exp2((1 - @p tint) * kNegLog2E * @p depth), @p depth in the
/// material's units (the IGC water's order).
public float3 absorbedThrough(float3 tint, float depth) { return exp2((1.0 - tint) * kNegLog2E * depth); }

/// The light @p through lets of the @p scene behind, scaled by @p gain, in the IGC programs'
/// order per lane: the gain goes on the x lane's light and on the other lanes' scene.
public float3 dimmedScene(float3 scene, float gain, float3 through)
{
    return float3((through.x * gain) * scene.x, (scene.yz * gain) * through.yz);
}
} // namespace diablo4::water
