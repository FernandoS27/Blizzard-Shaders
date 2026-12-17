// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The tuned values twin graphs of two or more actor families share: the liquid and sand
// fills, the texture lerp's mirror, the flowing emission, the celestial subsurface, the
// dithered visibility and the skin's tone.

#include "prelude.slangh"

/// The liquid and sand fills: the ripple's height, the concave's power, the bubbles' far
/// parallax and drift, the edge's sharpness, the sun's power and gain, the sparkle's scroll
/// and gain, the colour variation's range, the facing's bias, the scatter's scale and floor,
/// and the emission's lift under the surface.
public static const float kFillRipple = 0.01;
public static const float kFillConcavePower = 1.4;
public static const float kFillBubbleFar = 0.3;
public static const float kFillBubbleDrift = 1.3;
public static const float kFillEdgeSharpness = 200.0;
public static const float kFillSunPower = 3.0;
public static const float kFillSunGain = 0.4;
public static const float kFillSparkleScroll = 0.01;
public static const float kFillSparkleGain = 5.0;
public static const float kFillVariationRange = 16.0;
public static const float kFillFacingBias = 0.05;
public static const float kFillScatterScale = 0.7;
public static const float kFillScatterFloor = 0.3;
public static const float kFillUnderLift = 0.3;
/// The sand: its map's weight, the grains' gain and the grain map's.
public static const float kSandWeight = 0.95;
public static const float kSandGrainMapGain = 6.0;
public static const float kSandGrainGain = 5.0;
/// The texture lerp's mirror: its scroll, its warp's spread about its middle, the height's
/// range, the bumps' base, the background's parallax, and the fade's span (0.4 folded) and
/// floor.
public static const float kLerpMirrorScroll = 0.1;
public static const float kLerpWarpSpread = 0.2;
public static const float kLerpWarpHalf = 0.1;
public static const float kLerpHeightRange = 0.2;
public static const float kLerpBumpBase = 1.1;
public static const float kLerpBackgroundDepth = 1.5;
public static const float kLerpFadeSpan = asfloat(0x3ECCCCCCu);
public static const float kLerpFadeFloor = 0.6;
/// The flowing emission's phase and push.
public static const float kFlowPhaseScale = 3.0;
/// The celestial subsurface: the mask's gain, the edge's start and gain, the masked
/// roughness, and the ramp's row.
public static const float kCelestialMaskGain = 3.3333333;
public static const float kCelestialEdgeStart = 0.1;
public static const float kCelestialEdgeGain = 2.5;
public static const float kCelestialRoughness = 0.9;
public static const float kCelestialRampRow = 0.2;
/// The dithered visibility: the dither's range and floor.
public static const float kDitherVisibleRange = 0.996;
public static const float kDitherVisibleFloor = 0.002000004;
/// The skin tone's least peak.
public static const float kSkinToneMin = 0.1;
