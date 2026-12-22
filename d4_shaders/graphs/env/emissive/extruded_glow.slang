// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The body under the extruded glow's shell (`*_basic_vertanim_noise_extrudedGlow`, pass 1):
// the pulsing surface with the emissive map's fresnel in place of its wave, every map on
// one set.

#include "prelude.slangh"

/// The body's one set of maps.
struct ExtrudedGlowBodyUvs
{
    [ForceInline] static float2 maps(Interpolants i) { return i.texcoord7().xy; }
};

public struct EnvExtrudedGlowBody : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = ExtrudedGlowBodyUvs.maps(i);
        float fresnel = env::mapFresnel(uv, i);
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + env::pulseNoise(uv) * fresnel) *
                     env::sharpenedMask(sampleMap(emissiveMaskMap, uv).x);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, uv, threshold);
        s.albedo = env::pulseColor(sampleMap(albedo, uv).rgb, fresnel, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = 1.0;
        return s;
    }
};
