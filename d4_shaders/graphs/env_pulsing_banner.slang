// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_emissive_pulsing_vertanim_banner_alphatest_doublesided`:
// EnvPropPulsing's surface, its hit flash's rim taken from the normal passed
// through the tangent frame twice (as the blue-noise props do).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropPulsingBanner : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv);
        float wave = d4PulseWave(d4FrostScroll());
        float glow = d4SharpenedMask(d4Sample(tex86, uv).x) *
                     (mat(EmissiveMin) + d4PulseNoise(i.texcoord7().xy) * wave) * mat(EmissiveMultiplier);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s = d4PulseSurface(i, uv, threshold);
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.emission = d4PulseEmission(glow, threshold);
        s.alpha = base.a;
        d4PropHitFlashWith(s, d4TangentToView(d4TangentToView(s.normal, i), i), i);
        return s;
    }
};
