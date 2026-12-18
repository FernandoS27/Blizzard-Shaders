// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft pulsing surfaces (`prop_def_gsoft_basic_vertanim_pulseVertically` and the
// scenes'): EnvPropPulseVertical's band and colour, its glow not divided by the exposure.

#include "prelude.slangh"
__include "graphs/env/emissive/pulse_vertical";

/// EnvPropPulseVertical with the glow, day or night and its faint values dithered, as it is;
/// the albedo's alpha faded by the soft edge.
public struct EnvSoftPulseVertical : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        PulseVerticalUvs at = PulseVerticalUvs(i);
        float2 uv = at.maps;
        float4 base = sampleMap(albedo, uv);
        float wave = env::verticalPulse(at.objectPos);
        float glow = env::sharpenedMask(sampleMap(emissiveMaskMap, uv).x) *
                     (mat(EmissiveMin) + wave * env::pulseNoise(at.noise)) * mat(EmissiveMultiplier);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, at.detail, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = ditheredGlow(dayNightEmissive() * glow, threshold);
        s.alpha = base.a * env::softEdge(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
