// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex sets of the soft surfaces (layer 22) that no opaque sibling writes.

#include "prelude.slangh"
__include "graphs/vertex/env/motion";

/// `prop_def_gsoft_hatred`: G's sets, then at TEXCOORD kAt the hatred's flicker about the
/// object's origin.
public struct HatredPropFlickerUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord(kAt, float4(vertex::hatredFlicker(), 0.0, 0.0));
    }
};

/// `scene_def_gsoft_parallaxocclusion_wo_normals_distort2`: the instance's TEXCOORD16 as it
/// comes (its y scales the pixel program's distortion [inferred]) on TEXCOORD7, then G's sets.
public struct InstanceRow16Uvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.texcoord16());
        G.vertex(v, o);
    }
};
