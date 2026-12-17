// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The near mask: what fades out where the player stands close.

#include "prelude.slangh"

/// Where the box mask's box sits: TEXCOORD7, or 8 where the program's sets come first.
public struct BoxMaskUvs
{
    public static float4 box(Interpolants i) { return i.texcoord7(); }
    public static float4 boxAt8(Interpolants i) { return i.texcoord8(); }
};

namespace diablo4::env
{
/// 1 where the surface shows: its depth eased over the near mask's Min..Max
/// and raised to its Power, against the dither's @p noise.
float nearMask(Interpolants i, float noise)
{
    float k = saturate((-i.viewPosition().z - mat(NearMaskMinENV)) / (mat(NearMaskMaxENV) - mat(NearMaskMinENV)));
    return pow(saturate(smoothCurve(k)), mat(NearMaskPowerENV)) < noise ? 0.0 : 1.0;
}

/// 1 where the pixel shows: its world height above the box's bottom
/// (TEXCOORD7.z less .w [inferred: the box's centre height and half extent]),
/// over the Center Bias less the half extent, eased and raised to the Power,
/// against the dither's @p noise.
float boxHeightMask(Interpolants i, float noise) { return boxHeightMaskOf(BoxMaskUvs.box(i), i, noise); }

/// boxHeightMask with the box in @p box's zw.
float boxHeightMaskOf(float4 box, Interpolants i, float noise)
{
    float4 r = scene::inverseViewRow(2);
    float3 viewPos = i.viewPosition();
    float k = saturate((((-box.z - box.w) + r.w) + mad(r.z, viewPos.z, mad(r.y, viewPos.y, r.x * viewPos.x))) /
                       (mat(EnvBoundingBoxMaskCenterBias) - box.w));
    return pow(smoothCurve(k), mat(EnvBoundingBoxMaskPower)) < noise ? 0.0 : 1.0;
}
} // namespace diablo4::env
