// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world dye.

#include "prelude.slangh"

namespace diablo4::env
{
/// The world dye laid on @p base: a colour map over world xy, recoloured by the
/// albedo's own HSV, where the surface faces the dye's direction and the mask
/// (in the second UV set) lets it. EnvWorldDyeActive still chooses it.
public float3 worldDyed(float3 base, float3 world, float3 worldNormal, float2 maskUv)
{
    return worldDyeAt(base, float2(-(world.x / mat(EnvWorldDyeSize)), world.y / mat(EnvWorldDyeSize)), worldNormal,
                        maskUv);
}

/// The world dye read at @p dyeUv, for a shader that places the map itself.
public float3 worldDyeAt(float3 base, float2 dyeUv, float3 worldNormal, float2 maskUv)
{
    float facing = saturate(dot(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), worldNormal));
    float3 hsv = rgbToHsv(base);
    float3 preDyed = hsvToRgb(float3(frac(mat(PreDyedAlbedoHueShift) + hsv.x), hsv.y,
                                       saturate(hsv.z + mat(PreDyedAlbedoValue))));
    float blend = saturate(pow(saturate((facing + mat(EnvWorldDyeBlendBias)) * 2.0), mat(EnvWorldDyeBlendPower))) *
                  mat(EnvWorldDyeBlendOpacity);
    if (matOn(EnvWorldDyeClamp))
        dyeUv = clamp(dyeUv, 0.0, 1.0);
    preDyed = lerp(lumaNtsc(preDyed), preDyed, mat(PreDyedAlbedoSaturation));
    return lerp(base, sampleMap(worldDye, dyeUv).rgb * preDyed, blend * sampleMap(worldDyeMask, maskUv).x);
}
} // namespace diablo4::env
