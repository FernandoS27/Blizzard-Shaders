// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `vfx_actor_gbuffer` (pixel), the forms whose tail is not the environment
// template's: a view-space normal with a translucency in the w lanes.

implementing d4_shaders;

/// A graph whose normal is in view space (unnormalised) and which writes a translucency.
public interface IVfxTranslucentGraph
{
    static D4Surface evaluate(D4Interpolants i);
    /// 0..1, before its gamma encode.
    static float translucency();
}

/// The translucency, gamma-encoded, in the w lanes: in 4 bits over flags in RT0.w and
/// RT3.w, whole (at least one step) in RT2.w.
[shader("fragment")]
public D4GBuffer vfx_translucent_ps_main<G : IVfxTranslucentGraph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    D4Surface s = G.evaluate(i);
    D4GBuffer o = d4WriteGBufferPacked<A, F>(s, s.normal, d4EncodeMetal(s.metal), i);
    float g = pow(G.translucency(), 0.454545438);
    float steps = round(g * 15.0) * 0.0627451017;
    o.rt0.w = steps + 0.0470588244;
    o.rt2.w = max(0.00392156886, g);
    o.rt3.w = steps + 0.0156862754;
    return o;
}
