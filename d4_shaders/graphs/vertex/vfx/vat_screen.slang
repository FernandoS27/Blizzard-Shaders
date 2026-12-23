// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the vertex halves of the vertex-animated passes that move the scene
// (graphs/screen/vat_motion.slang; fork C) add to the list's UV sets: what else the simulation
// holds where VatLookupPose finds the vertex.

#include "prelude.slangh"
__include "graphs/vertex/env/prop_motion";

/// `IGC_POP_VAT_fire*`'s blur: G's sets, then at TEXCOORD8 the vertex's motion.
public struct VatLookupMotionUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord8(vertex::vatMotionMap.SampleLevel(d4Sampler0, VatLookupPose.lookup(v), 0.0));
    }
};

/// The refracting blood's push: G's sets, then at TEXCOORD8 the vertex's normal in the world.
public struct VatLookupNormalUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float3 position, normal;
        VatLookupPose.pose(v, position, normal);
        o.setTexcoord8(float4(normal, 0.0));
    }
};
