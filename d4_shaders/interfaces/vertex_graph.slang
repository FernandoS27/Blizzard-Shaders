// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What a vertex root is generic over: the graph's vertex half (the UV sets and
// any vertex node it passes on) and where the root takes its normals' frame.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The vertex half of a material graph: the interpolants past the template's
/// (TEXCOORD7 on), from the vertex and the material's UV transforms.
public interface IGraph
{
    static void vertex(VertexIn v, inout Interpolants o);
}

/// A graph's vertex animation: the skinned object-space position and its
/// (unnormalised) normal, moved. Where last frame's pose matters the root calls
/// it again on that pose with @p last set; otherwise last frame's position is
/// this frame's.
public interface IAnim
{
    static bool lastPose() { return true; }
    static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal);
}

/// The 3×3 that carries a vertex's normal and tangent into view space.
public interface INormalFrame
{
    /// @p worldView is the rows of view · world the root composed.
    static float3x3 frame(VertexIn v, float3x3 worldView);
}
} // namespace diablo4::vertex

/// No vertex animation.
public struct NoVertexAnim : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal) {}
};

/// The instance's own normal matrix (TEXCOORD13..15), under the inverse view's rows.
public struct InstanceNormalMatrix : vertex::INormalFrame
{
    public static float3x3 frame(VertexIn v, float3x3 worldView)
    {
        float3x3 nm = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        return mul(transpose((float3x3)scene::inverseView()), nm);
    }
};

/// View · world itself: an instance without a normal matrix (Remesh).
public struct WorldViewFrame : vertex::INormalFrame
{
    public static float3x3 frame(VertexIn v, float3x3 worldView) { return worldView; }
};

namespace diablo4::speedtree
{
/// What a tree's graph writes from TEXCOORD8 on, given the root's pigment
/// projection and fade.
public interface IUvs
{
    static void vertex(VertexIn v, float3 pigment, float fade, inout Interpolants o);
}
} // namespace diablo4::speedtree
