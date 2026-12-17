// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The emission's sharpened mask and its flicker.

#include "prelude.slangh"

namespace diablo4::env
{
/// The emissive map, sharpened around SharpenMiddleValue where UseSharpen says.
float sharpenedMask(float mask)
{
    float width = min(mat(SharpenMiddleValue), mat(SharpenWidth));
    float sharp = saturate(((width - mat(SharpenMiddleValue)) + mask) / (width * 2.0));
    return matOn(UseSharpen) ? sharp : mask;
}

/// What takes the flicker's two summed sines (-2..2) to 0..1, about its half.
static const float kWavesToUnit = 0.25;

/// The flicker, EnvFlickerMin..EnvFlickerIntensity: two sines, the second
/// shifted by each vertex's @p offset.
float flicker(float offset)
{
    float now = scene::time();
    float waves = sin(now * mat(EnvFlickerSpeedFinalMult) * mat(EnvFlickerSpeed)) +
                  sin(mat(EnvFlickerPositionalOffsetMult) * offset +
                      mat(EnvFlickerSpeed2) * mat(EnvFlickerSpeedFinalMult) * now);
    return (waves * kWavesToUnit + 0.5) * (mat(EnvFlickerIntensity) - mat(EnvFlickerMin)) + mat(EnvFlickerMin);
}
/// The charred glow's edge pulses: its clock's usual rate, and the pulse's depth about its mean.
static const float kCharPulseRate = 2.0;
static const float kCharPulseDepth = 0.2, kCharPulseMean = 0.8;
/// The darkening's occlusion: a quarter, darker steeply as it darkens.
static const float kDarkeningAoSlope = 50.0;
static const float kDarkeningAoBase = 0.25;
/// How sharply the charred glow keeps to the downward faces.
static const float kCharDownPower = 3.0;

/// The charred glow's edge: how near the object position @p p, pulsing at @p rate and
/// scaled by EdgeGlowMultiplier, is to the local point.
float charredEdge(float3 p, float rate)
{
    float pulse = cos(scene::time() * rate) * kCharPulseDepth + kCharPulseMean;
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - pulse * p * mat(EdgeGlowMultiplier);
    return 1.0 - saturate(sqrt((d.y * d.y + d.z * d.z) + d.x * d.x));
}

/// How far the charred glow spreads: the edge, the burn and @p aoTerm, kept by the
/// occlusion and to the faces looking @p down.
float charredSpread(float edge, float burn, float aoTerm, float occlusion, float down)
{
    float charred = mad(edge, toSigned(burn), aoTerm + edge) * 0.5 + 0.5;
    return saturate(charred * (mat(EnvEmissiveMask1BInfluence) * (occlusion - 1.0) + 1.0) * powExp2(down, kCharDownPower));
}

/// The wick's sphere: a tenth of the bounds' height, its edge falling off over
/// a tenth more (1 / (1 - 0.9) as the game's compiler rounded it).
static const float kWickRadius = 0.1;
static const float kWickFalloff = asfloat(0x411FFFFEu);

/// Emissive where the object position @p p is within the wick's sphere at the
/// top of the bounds, fading over its edge.
float wickGlow(float3 p)
{
    float top = actor::boundsMax().z;
    float below = top - p.z;
    float d = sqrt((p.x * p.x + p.y * p.y) + below * below) - top * kWickRadius;
    return mat(Emissive) * (1.0 - saturate(d * kWickFalloff));
}
} // namespace diablo4::env
