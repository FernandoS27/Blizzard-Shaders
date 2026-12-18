// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The blood cover's vertex half (`vfx_actor_unique_bloodCover`, instanced_vs_main): its six
// UV sets, each uv1 through its own transform, two to an interpolant from TEXCOORD7.

#include "prelude.slangh"
__include "graphs/vertex/vfx/uvs";

/// The vertex colour, then transforms 0..5 on uv1 at TEXCOORD7..9 (no instance colour and no
/// fresnel, unlike VfxActorInstance's forms).
public struct VfxBloodCoverVertexUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        float2 uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(uvTransform(0, uv1), uvTransform(1, uv1)));
        o.setTexcoord8(float4(uvTransform(2, uv1), uvTransform(3, uv1)));
        o.setTexcoord9(float4(uvTransform(4, uv1), uvTransform(5, uv1)));
    }
};
