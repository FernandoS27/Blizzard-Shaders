// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scrolling glass's highlight UV, which the emissive glass shares.

#include "prelude.slangh"

namespace diablo4::env
{
/// Where the sweep starts, and the thirds the mask repeats in.
static const float kSweepStart = 1.5, kThird = 0.33333334, kThirds = 3.0;

/// The highlight mask's UV: @p at (the bounds' y and z) turned about its centre
/// and swept by the clock, a third of each axis repeated three times.
float2 glassScrollUv(float2 at)
{
    float angle = mat(EmissiveDistortionUVRotate) * kDegreesToRadians;
    float2 p = at - 0.5;
    float period = mat(TimeOffset) + 1.0;
    float sweep = ((-1.0 - mat(TimeOffset) * 0.5) + frac(scene::time() * mat(HighlightScrollSpeed) / period) * period) * 2.0 +
                  kSweepStart;
    float u = clamp(mat(EmissiveDistortionUVMulV) * (sweep + dot(p, float2(cos(angle), -sin(angle)))) -
                        (mat(EmissiveDistortionUVMulV) - 1.0) * 0.5,
                    0.0, 1.0);
    float v = clamp(mat(EmissiveDistortionUVMulU) * (sweep + dot(p, float2(sin(angle), cos(angle)))) -
                        (mat(EmissiveDistortionUVMulU) - 1.0) * 0.5,
                    0.0, 1.0);
    return saturate(frac(float2(u, v) * kThird) * kThirds);
}
} // namespace diablo4::env
