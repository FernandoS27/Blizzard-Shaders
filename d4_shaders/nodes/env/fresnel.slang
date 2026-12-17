// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The fresnels several env subfolders share: the emissive map's and the iridescence's.

#include "prelude.slangh"

namespace diablo4::env
{
/// What the iridescent fresnel's power is inverted against where
/// IridescentFresnelInverse says.
static const float kIridescentInversePower = 0.33;

/// The fresnel the noise glows take, its normal the emissive map's colour (as
/// the game reads it), both sides where FresnelDoubleSided, inverted where
/// FresnelInverse.
float mapFresnel(float2 uv, Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    float nDotV = dot(normalize(view), normalize(tangentToView(sampleMap(emissiveMaskMap, uv).rgb, i)));
    float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    float fresnel = saturate(pow((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    return invertBy(fresnel, asSwitch(mat(FresnelInverse)));
}

/// The iridescence's rim before its clamp (a gradient rides it raw): the normal
/// leaning to the vertex's by FresnelVertexNormalInfluence, its power inverted
/// where IridescentFresnelInverse says.
float iridescentFresnelRaw(float3 normal, Interpolants i)
{
    float inv = asSwitch(mat(IridescentFresnelInverse));
    float power = lerp(mat(IridescentFresnelPower), kIridescentInversePower / mat(IridescentFresnelPower), inv);
    float3 rimNormal = lerp(tangentToView(normal, i), i.viewNormal(), mat(FresnelVertexNormalInfluence));
    return pow(1.0 - dot(normalize(normalize(-i.viewPosition())), normalize(rimNormal)), power);
}

/// The fresnel band the iridescence shows in, 0..1, from its rim @p fresnel
/// (inverted where IridescentFresnelInverse says): between IridescenceCutoff and 1,
/// its edges softened by IridescenceCutoffContrast.
float iridescentBandAt(float fresnel)
{
    float inv = asSwitch(mat(IridescentFresnelInverse));
    float f = saturate(fresnel);
    f = invertBy(f, inv);

    float cut = 1.0 - mat(IridescenceCutoff);
    float soft = cut * 0.5 * mat(IridescenceCutoffContrast);
    float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
    float a = saturate(((-1.0 - soft) + f) / width);
    float b = saturate((((soft - 1.0) + width) + f) / width);
    return smoothCurve(b) - smoothCurve(a);
}

/// The iridescence's band on @p normal's rim.
float iridescentBand(float3 normal, Interpolants i) { return iridescentBandAt(iridescentFresnelRaw(normal, i)); }
} // namespace diablo4::env
