// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What a vertex root is generic over: the graph's vertex half (the UV sets and
// any vertex node it passes on) and where the root takes its normals' frame.

implementing d4_shaders;

/// The vertex half of a material graph: the interpolants past the template's
/// (TEXCOORD7 on), from the vertex and the material's UV transforms.
public interface ID4VertexGraph
{
    static void vertex(D4VertexIn v, inout D4Interpolants o);
}

/// A graph's vertex animation: the skinned object-space position and its
/// (unnormalised) normal, moved. Where last frame's pose matters the root calls
/// it again on that pose with @p last set; otherwise last frame's position is
/// this frame's.
public interface ID4VertexAnim
{
    static bool lastPose();
    static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n);
}

/// No vertex animation.
public struct NoVertexAnim : ID4VertexAnim
{
    public static bool lastPose() { return true; }
    public static void displace(D4VertexIn v, bool last, inout float3 p, inout float3 n) {}
};

/// The 3×3 that carries a vertex's normal and tangent into view space.
public interface ID4NormalFrame
{
    /// @p worldView is the rows of view · world the root composed.
    static float3x3 frame(D4VertexIn v, float3x3 worldView);
}

/// The instance's own normal matrix (TEXCOORD13..15), under the inverse view's rows.
public struct InstanceNormalMatrix : ID4NormalFrame
{
    public static float3x3 frame(D4VertexIn v, float3x3 worldView)
    {
        float3x3 nm = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        return mul(transpose((float3x3)d4InverseView()), nm);
    }
};

/// View · world itself: an instance without a normal matrix (Remesh).
public struct WorldViewFrame : ID4NormalFrame
{
    public static float3x3 frame(D4VertexIn v, float3x3 worldView) { return worldView; }
};
