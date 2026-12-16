// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_emissive_pulsing_vertanim_banner_alphatest_doublesided`:
// EnvPropPulsing's surface, its hit flash's rim taken from the normal passed
// through the tangent frame twice (as the blue-noise props do).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropPulsingBanner : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv);
        float wave = env::pulseWave(actor::frostScroll());
        float glow = env::sharpenedMask(sampleMap(tex86, uv).x) *
                     (mat(EmissiveMin) + env::pulseNoise(i.texcoord7().xy) * wave) * mat(EmissiveMultiplier);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = base.a;
        env::propHitFlashWith(s, tangentToView(tangentToView(s.normal, i), i), i);
        return s;
    }
};
