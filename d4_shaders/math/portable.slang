// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The game's clip and coarse derivatives. WGSL and MSL offer neither through
// slangc, so the engine build for them (D4_FL_PORTABLE) discards on the same
// compare and takes the plain derivative, whose coarseness is the device's
// choice there as D3D's ddx is.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4
{
public void portableClip(float x)
{
#ifdef D4_FL_PORTABLE
    if (x < 0.0)
        discard;
#else
    clip(x);
#endif
}

public float ddxCoarse(float v)
{
#ifdef D4_FL_PORTABLE
    return ddx(v);
#else
    return ddx_coarse(v);
#endif
}

public float ddyCoarse(float v)
{
#ifdef D4_FL_PORTABLE
    return ddy(v);
#else
    return ddy_coarse(v);
#endif
}

public vector<float, N> ddxCoarse<let N : int>(vector<float, N> v)
{
#ifdef D4_FL_PORTABLE
    return ddx(v);
#else
    return ddx_coarse(v);
#endif
}

public vector<float, N> ddyCoarse<let N : int>(vector<float, N> v)
{
#ifdef D4_FL_PORTABLE
    return ddy(v);
#else
    return ddy_coarse(v);
#endif
}
} // namespace diablo4
