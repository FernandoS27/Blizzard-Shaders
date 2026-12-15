// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `env_layered` (pixel): the environment's layered G-buffer programs
// (`scene_def_gbuff_layered_*`, `prop_def_gbuff_layered_*`). They share the
// basic template's tail; a slot picks its shader's graph, the pass's alpha test
// and how back faces turn.

implementing d4_shaders;

[shader("fragment")]
public D4GBuffer env_layered_ps_main<G : ID4Graph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    return d4WriteGBuffer<A, F>(G.evaluate(i), i);
}

/// A graph that also passes light through: the targets' w carry its colour,
/// thickness and strength.
public interface ID4TranslucentGraph : ID4Graph
{
    /// RT0..RT3's w, from the surface the graph returned.
    static float4 translucency(D4Surface s, D4Interpolants i);
}

[shader("fragment")]
public D4GBuffer env_layered_translucent_ps_main<G : ID4TranslucentGraph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    D4GBuffer o = d4WriteGBuffer<A, F>(s, i);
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
public D4GBuffer env_layered_soft_ps_main<G : ID4Graph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    float4 t = i.viewTangent();
    float3 bitangent = cross(i.viewNormal(), t.xyz) * t.w;
    float3 n = mul(s.normal, float3x3(t.xyz, bitangent, i.viewNormal()));
    D4GBuffer o = d4WriteGBufferPacked<A, F>(
        s, n, round(s.roughness * 31.0) * 0.00392156886 + round(s.metal * 7.0) * 0.125490203, i);
    o.rt2.x = 1.0;
    return o;
}
