// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the vertex halves of the actors that move the scene (graphs/screen/) add to
// graphs/vertex/vfx/actor_forward.slang's pairs and actor_unique.slang's raw values (V6, fork A).

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_unique";

/// The distortion passes' fresnel: Fresnel Distortion Power with no slope, inverted by Post
/// Distortion Fresnel Inverse.
public struct VfxFresnelPostDistortion : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float fresnel = saturate(powExp2(facing, mat(FresnelDistortionPower)));
        return float4(invertBy(fresnel, mat(PostDistortionFresnelInverse)), 0.0, 0.0, 0.0);
    }
};

/// The apparitions': the stream's object-space point at TEXCOORD7, and the world's wind in view
/// space at TEXCOORD8, which their pixel program leaves unread.
public struct VfxPositionWindRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(mul((float3x3)draw::worldView(), scene::worldWind()), 0.0));
    }
};
