// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_bluenoise_alphatest_doublesided_vertAnim_noise_directional`:
// the props' world-dyed, flashed surface (EnvPropDyedFlash) with the blue noise eating into its alpha.

#include "prelude.slangh"
__include "graphs/env/prop/variants";

/// The directional noise's sets, packed after its wind (TEXCOORD7-9).
public struct PropLayoutNoiseDirectional : IPropLayout
{
    public static env::Uvs uvs(Interpolants i)
    {
        env::Uvs u;
        split(i.texcoord10(), u.albedo, u.aoThird);
        u.aoSecond = i.texcoord11().xy;
        u.emissive = i.texcoord12().zw;
        u.dyeMask = i.texcoord13().xy;
        return u;
    }
}

public struct EnvPropDyedFlashBlueNoise<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyedFlash<S>.evaluate(i);
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);
        return s;
    }
};
