// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Two vertex halves graphs/vertex/vfx/actor_forward.slang's VfxActorColorPairs does not spell
// (V5 round 3, fork L4): the spiritborn ruler's (`vfx_actor_unique_spiritborn_ruler`,
// `sprint_cat_spectral`), whose 24 pairs take a fourth code word and whose rim rides
// TEXCOORD23, and `actor_blend_trans`'s, which passes both vertex colours and its fade on
// COLOR2.

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_forward";
__include "graphs/vertex/vfx/actor_blend_moved";

/// VfxActorColorPairs with up to 24 pairs: C's colour, R's raw values, then kCount pairs from
/// TEXCOORD kFirst. Pair j's code is the five bits at 5 * (j % 6) of kCodes0 (pairs 0..5),
/// kCodes6, kCodes12 or kCodes18: transform code >> 1, on uv1 where code & 1, else on uv0.
public struct VfxActorColorPairsLong<C : IVfxActorColor, R : IWindNoiseRaw, let kFirst : int, let kCount : int,
                                     let kCodes0 : int, let kCodes6 : int, let kCodes12 : int, let kCodes18 : int>
    : vertex::IGraph
{
    static float2 pair(VertexIn v, int j)
    {
        int code = ((j < 6 ? kCodes0 : j < 12 ? kCodes6 : j < 18 ? kCodes12 : kCodes18) >> (5 * (j % 6))) & 31;
        if ((code & 1) != 0)
            return uvTransform(code >> 1, v.texcoord1().xy);
        return uvTransform(code >> 1, v.texcoord0().xy);
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        C.tint(v, o);
        R.raw(v, o);
        // Unrolled, so a form with no uv1 pair reads no uv1.
        [unroll]
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? pair(v, j + 1) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(pair(v, j), second));
        }
    }
};

/// The spiritborn ruler's rim: the vertex's facing to the half power, alone in x. The pixel
/// half scales how far the distortion moves its normal map by it.
public struct VfxFresnelSquareRoot : IVfxVertexFresnel
{
    public static float4 value(float facing) { return float4(saturate(powExp2(facing, 0.5)), 0.0, 0.0, 0.0); }
};

/// `actor_blend_trans`: both vertex colours in linear (COLOR0, COLOR1), the draw's fade on
/// COLOR2.
public struct VfxTwoVertexColorsFaded : IVfxActorColor
{
    public static void tint(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        float4 second = v.color1();
        o.setColor1(float4(gammaDecode(second.xyz), second.w));
        o.setColor2(float4(draw::fade(), 0.0, 0.0, 0.0));
    }
};
