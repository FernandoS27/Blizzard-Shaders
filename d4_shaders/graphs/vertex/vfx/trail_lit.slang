// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward trails' vertex graph (V5, fork V, roots/vfx/trail_vs.slang): the unlit trail's
// interpolants, for the `_pbrTex` permutation whose ninth transform VfxRopeUvs's nibbles cannot
// name.

#include "prelude.slangh"
__include "graphs/vertex/vfx/uvs";

/// VfxRopeUvs with five bits a pair code: pair j's code is field j % 6 of kPairs0 (pairs 0..5),
/// kPairs6 or kPairs12.
public struct VfxRopeWideUvs<let kCount : int, let kPairs0 : int, let kPairs6 : int, let kPairs12 : int> : vertex::IGraph
{
    static int code(int j)
    {
        int packed = j < 6 ? kPairs0
                   : j < 12 ? kPairs6
                   : kPairs12;
        return (packed >> (5 * (j % 6))) & 31;
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        o.setTexcoord3(float4(v.color1().w, 0.0, 0.0, 0.0));
        o.setTexcoord7(v.texcoord1());
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vfxRopePair(v, code(j + 1)) : float2(0.0, 0.0);
            vfxSetTexcoord(o, 8 + j / 2, float4(vfxRopePair(v, code(j)), second));
        }
    }
};
