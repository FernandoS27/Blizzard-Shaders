// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_alphatest_doublesided_vertAnim_noise_directional`:
// the props' world-dyed, flashed surface (EnvPropDyedFlash) with the blue noise eating into its alpha.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The directional noise's sets, packed after its wind (TEXCOORD7-9).
public struct PropSetsNoiseDirectional : IPropSets
{
    static float4 set0(D4Interpolants i) { return float4(i.texcoord10().xy, i.texcoord11().xy); }
    static float4 set1(D4Interpolants i) { return float4(i.texcoord10().zw, i.texcoord13().xy); }
    static float4 set2(D4Interpolants i) { return float4(i.texcoord12().zw, 0.0, 0.0); }
}

public struct EnvPropDyedFlashBlueNoise<S : IPropSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvPropDyedFlash<S>.evaluate(i);
        s.alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + s.alpha);
        return s;
    }
};
