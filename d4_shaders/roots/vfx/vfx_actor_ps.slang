// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_actor_gbuffer` (pixel), the forms whose tail is not the environment
// template's: a view-space normal with a translucency in the w lanes.

implementing d4_shaders;
using namespace diablo4;

/// A graph whose normal is in view space (unnormalised) and which writes a translucency.
public interface IVfxTranslucentGraph
{
    static Surface evaluate(Interpolants i);
    /// 0..1, before its gamma encode.
    static float translucency();
}

/// The translucency, gamma-encoded, in the w lanes: in 4 bits over flags in RT0.w and
/// RT3.w, whole (at least one step) in RT2.w.
[shader("fragment")]
public D4GBuffer vfx_translucent_ps_main<G : IVfxTranslucentGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    Surface s = G.evaluate(i);
    D4GBuffer o = gbuffer::writeGBufferPacked<A, F>(s, s.normal, gbuffer::encodeMetal(s.metal), i);
    float translucency = G.translucency();
    float4 lanes = gbuffer::translucencyLanesLit(float3(translucency, translucency, translucency));
    o.rt0.w = lanes.x;
    o.rt2.w = lanes.z;
    o.rt3.w = lanes.w;
    return o;
}
