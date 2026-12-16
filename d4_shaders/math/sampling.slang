// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How a graph reads a material texture: SampleGrad with the coarse derivatives
// of its UV, scaled by the view's gradient scale.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4
{
public float4 sampleMap(Texture2D<float4> map, float2 uv)
{
    float2 gradScale = scene::gradientScale();
    return map.SampleGrad(d4Sampler0, uv, ddxCoarse(uv) * gradScale.x, ddyCoarse(uv) * gradScale.y);
}

/// The golden ratio: the dither steps the blue noise by it each frame.
public static const float kGoldenRatio = 1.61802995;

/// The engine's blue noise (64 pixels square, tiled) at pixel @p screen.
public float blueNoiseAt(float2 screen) { return blueNoise.SampleLevel(d4Sampler1, screen * 0.015625, 0.0).x; }

/// The blue noise at pixel @p screen, stepped by the golden ratio each frame, 0..1.
public float ditherNoise(float2 screen) { return frac(scene::frameCount() * kGoldenRatio + blueNoiseAt(screen)); }

/// The dither threshold this pixel's fade is compared with: the dither noise kept
/// inside (0.002, 0.998).
public float ditherThreshold(float2 screen) { return ditherNoise(screen) * 0.995999992 + 0.00200000405; }

/// The vertex fade: kept where the draw's fade reaches the dither threshold.
public float ditherVisible(Interpolants i, float threshold) { return i.fade() >= threshold ? 1.0 : 0.0; }

/// The vertex fade against this pixel's own threshold.
public bool fadeKept(Interpolants i) { return i.fade() >= ditherThreshold(i.position().xy); }
} // namespace diablo4
