// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `env_layered` (pixel): the environment's layered G-buffer programs
// (`scene_def_gbuff_layered_*`, `prop_def_gbuff_layered_*`). They share the
// basic template's tail; a slot picks its shader's graph, the pass's alpha test
// and how back faces turn.

implementing d4_shaders;
using namespace diablo4;

[shader("fragment")]
public D4GBuffer env_layered_ps_main<G : IGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    return gbuffer::writeGBuffer<A, F>(G.evaluate(i), i);
}

namespace diablo4
{
/// A graph that also passes light through: the targets' w carry its colour,
/// thickness and strength.
public interface ITranslucentGraph : IGraph
{
    /// RT0..RT3's w, from the surface the graph returned.
    static float4 translucency(Surface s, Interpolants i);
}
} // namespace diablo4

[shader("fragment")]
public D4GBuffer env_layered_translucent_ps_main<G : ITranslucentGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    D4GBuffer o = gbuffer::writeGBuffer<A, F>(s, i);
    float4 w = G.translucency(s, i);
    o.rt0.w = w.x;
    o.rt1.w = w.y;
    o.rt2.w = w.z;
    o.rt3.w = w.w;
    return o;
}

/// The `gsoft` programs: RT2.x is 1, and the roughness rides in RT2.y's low
/// five bits under the metal.
[shader("fragment")]
public D4GBuffer env_layered_soft_ps_main<G : IGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    float4 tangent = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
    float3 n = mul(s.normal, float3x3(tangent.xyz, bitangent, i.viewNormal()));
    D4GBuffer o = gbuffer::writeGBufferPacked<A, F>(
        s, n, gbuffer::encodeMetalOver(s.metal, s.roughness), i);
    o.rt2.x = 1.0;
    return o;
}
