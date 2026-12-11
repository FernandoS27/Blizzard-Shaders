// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The game's clip and coarse derivatives. WGSL and MSL offer neither through
// slangc, so the engine build for them (D4_FL_PORTABLE) discards on the same
// compare and takes the plain derivative, whose coarseness is the device's
// choice there as D3D's ddx is.

implementing d4_shaders;

public void d4Clip(float x)
{
#ifdef D4_FL_PORTABLE
    if (x < 0.0)
        discard;
#else
    clip(x);
#endif
}

public float d4DdxCoarse(float v)
{
#ifdef D4_FL_PORTABLE
    return ddx(v);
#else
    return ddx_coarse(v);
#endif
}

public float d4DdyCoarse(float v)
{
#ifdef D4_FL_PORTABLE
    return ddy(v);
#else
    return ddy_coarse(v);
#endif
}

public vector<float, N> d4DdxCoarse<let N : int>(vector<float, N> v)
{
#ifdef D4_FL_PORTABLE
    return ddx(v);
#else
    return ddx_coarse(v);
#endif
}

public vector<float, N> d4DdyCoarse<let N : int>(vector<float, N> v)
{
#ifdef D4_FL_PORTABLE
    return ddy(v);
#else
    return ddy_coarse(v);
#endif
}
