// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_legendaryFish`: a prop surface whose colour is a ramp, picked
// by LegendaryFishType and read at the length of its shifted colour, that glows
// at its rim and in its occlusion, and passes light through.

#include "prelude.slangh"

public struct EnvLegendaryFish : ITranslucentGraph
{
    /// Each type's rim exponent and glow, and its occlusion's glow: the first ramp's,
    /// the second's and the third's.
    static const float kRimPowerThird = 0.5;
    static const float kRimGlowFirst = 1.5, kRimGlowThird = 5.0;
    static const float kAoGlowFirst = 20.0, kAoGlowOthers = 5.0;
    /// The power the occlusion's complement glows by.
    static const float kAoGlowPower = 3.0;

    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropTranslucentLayout.uvs(i).maps;
        float4 base = sampleMap(albedo, uv.albedo);
        Surface s = env::standardMaps(uv, uv.standard());

        float3 color = env::dyedAlbedo(base.rgb, uv.dyeMask, i);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        float at = length(lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
        float type = mat(LegendaryFishType);
        float3 fish = sampleMap(env::fishRampMap1, float2(at, at)).rgb;
        if (type == LegendaryFish.SecondRamp)
            fish = sampleMap(env::fishRampMap2, float2(at, at)).rgb;
        else if (type == LegendaryFish.ThirdRamp)
            fish = sampleMap(env::fishRampMap3, float2(at, at)).rgb;
        else if (type == LegendaryFish.OwnColor)
            fish = color;
        fish = saturate(fish * mat(EnvAlbedoBrightness));

        float rimPower = (type == LegendaryFish.FirstRamp || type == LegendaryFish.SecondRamp) ? 1.0 : (type == LegendaryFish.ThirdRamp ? kRimPowerThird : 0.0);
        float rimGlow = type == LegendaryFish.FirstRamp ? kRimGlowFirst
                      : type == LegendaryFish.SecondRamp ? 2.0
                      : type == LegendaryFish.ThirdRamp ? kRimGlowThird
                      : 0.0;
        float aoGlow = type == LegendaryFish.FirstRamp ? kAoGlowFirst : ((type == LegendaryFish.SecondRamp || type == LegendaryFish.ThirdRamp) ? kAoGlowOthers : 0.0);

        float threshold = ditherThreshold(i.position().xy);
        s.albedo = helltideDesaturate(fish);
        s.emission = env::propGlow(uv.emissive, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);

        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(s.normal, i)));
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float rim = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, rimPower));
        float occluded = powExp2(1.0 - s.ao, kAoGlowPower);
        s.emission = inverseExposure() * ((s.emission + occluded * aoGlow) + rimGlow * rim);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::layered2Translucency(s, PropTranslucentLayout.uvs(i).translucency);
    }
};
