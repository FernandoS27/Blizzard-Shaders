// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How a graph reads a material texture: SampleGrad with the coarse derivatives
// of its UV, scaled by the view's gradient scale.

implementing d4_shaders;

public float4 d4Sample(Texture2D<float4> t, float2 uv)
{
    float2 g = d4GradientScale();
    return t.SampleGrad(d4Sampler0, uv, d4DdxCoarse(uv) * g.x, d4DdyCoarse(uv) * g.y);
}

/// The dither threshold this pixel's fade is compared with: the blue noise,
/// stepped by the golden ratio each frame, kept inside (0.002, 0.998).
public float d4DitherThreshold(float2 screen)
{
    float noise = blueNoise.SampleLevel(d4Sampler1, screen * 0.015625, 0.0).x;
    return frac(d4FrameCount() * 1.61802995 + noise) * 0.995999992 + 0.00200000405;
}
