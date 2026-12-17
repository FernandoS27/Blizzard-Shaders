// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' standard surface (`prop_def_gbuff_basic` and its two-sided and
// opaque variants): the scene's surface with an actor's hit flash and an
// emissive map.

#include "prelude.slangh"

namespace diablo4::env
{
/// The props' colour: the scene's world dye and HSV shift (in that order, the
/// shift on the tinted colour), the brightness and Helltide after them.
float3 propAlbedo(float4 base, float2 dyeMaskUv, Interpolants i)
{
    float3 color = dyedAlbedo(base.rgb, dyeMaskUv, i);
    float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
    color = saturate(mat(EnvAlbedoBrightness) * lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
    return helltideDesaturate(color);
}

} // namespace diablo4::env

/// The props' colour, an emissive map whose faint texels dither (optionally
/// divided by the exposure) and the hit flash.
public struct EnvPropBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        Surface s = env::standardMaps(uv, uv.standard());
        s.albedo = env::propAlbedo(base, uv.dyeMask, i);

        float threshold = ditherThreshold(i.position().xy);
        float emission = env::propGlow(uv.emissive, threshold);
        s.emission = matOn(ENVEmissiveExposureCompensation) ? unexposed(emission) : emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = max(mat(Opaque), base.a);
        env::propHitFlashOn(s, i);
        return s;
    }
};
