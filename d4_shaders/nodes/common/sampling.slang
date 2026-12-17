// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How a graph reads a material texture: SampleGrad with the coarse derivatives
// of its UV, scaled by the view's gradient scale.

#include "prelude.slangh"

namespace diablo4
{
public float4 sampleMap(Texture2D<float4> map, float2 uv)
{
    float2 gradScale = scene::gradientScale();
    return map.SampleGrad(d4Sampler0, uv, ddxCoarse(uv) * gradScale.x, ddyCoarse(uv) * gradScale.y);
}

/// The golden ratio: the dither steps the blue noise by it each frame.
public static const float kGoldenRatio = 1.61803;

/// The engine's blue noise (64 pixels square, tiled) at pixel @p screen.
public static const float kBlueNoiseTexel = 0.015625;
public float blueNoiseAt(float2 screen) { return blueNoise.SampleLevel(d4Sampler1, screen * kBlueNoiseTexel, 0.0).x; }

/// The blue noise at pixel @p screen, stepped by the golden ratio each frame, 0..1.
public float ditherNoise(float2 screen) { return frac(scene::frameCount() * kGoldenRatio + blueNoiseAt(screen)); }

/// The dither threshold this pixel's fade is compared with: the dither noise kept
/// inside (0.002, 0.998).
public static const float kDitherRange = 0.996;
public static const float kDitherFloor = 0.002000004;
public float ditherThreshold(float2 screen) { return ditherNoise(screen) * kDitherRange + kDitherFloor; }

/// The vertex fade: kept where the draw's fade reaches the dither threshold.
public float ditherVisible(Interpolants i, float threshold) { return i.fade() >= threshold ? 1.0 : 0.0; }

/// The vertex fade against this pixel's own threshold.
public bool fadeKept(Interpolants i) { return i.fade() >= ditherThreshold(i.position().xy); }
} // namespace diablo4
