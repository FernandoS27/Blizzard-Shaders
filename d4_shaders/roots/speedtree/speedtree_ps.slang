// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `speedtree` (pixel): the SpeedTree G-buffer programs
// (`speed_tree_8_*_pbr`, `speed_tree_9_*_pbr`). Their template writes the
// basic targets with no metal, no emission and no alpha test, and packs a
// translucency into the four targets' w.

implementing d4_shaders;

/// A SpeedTree surface: the basic one, its normal already in view space, and
/// the translucency (rgb, scaled) where it is on.
public struct D4SpeedTreeSurface
{
    public D4Surface surface;
    public float3 translucency;
    public bool translucent;
};

public interface ID4SpeedTreeGraph
{
    static D4SpeedTreeSurface evaluate(D4Interpolants i);
}

/// The translucency's w channels: x and z in 4 bits over flags (12 and 4 of
/// 255), y whole; all gamma-encoded. RT1.w marks a translucent pixel.
D4GBuffer d4WriteSpeedTree<A : IAlphaTest>(D4SpeedTreeSurface t, D4Interpolants i)
{
    return d4WriteSpeedTreeFaced<A, FacingNone>(t, i);
}

D4GBuffer d4WriteSpeedTreeFaced<A : IAlphaTest, F : IFacing>(D4SpeedTreeSurface t, D4Interpolants i)
{
    D4GBuffer o = d4WriteGBufferPacked<A, F>(t.surface, t.surface.normal, d4EncodeMetal(t.surface.metal), i);
    if (t.translucent)
    {
        float3 g = pow(t.translucency, 0.454545438);
        o.rt0.w = round(g.x * 15.0) * 0.0627451017 + 0.0470588244;
        o.rt2.w = g.y;
        o.rt3.w = round(g.z * 15.0) * 0.0627451017 + 0.0156862754;
    }
    o.rt1.w = float(t.translucent) * 0.333333343;
    return o;
}

[shader("fragment")]
public D4GBuffer speedtree_ps_main<G : ID4SpeedTreeGraph>(D4Interpolants i)
{
    return d4WriteSpeedTree<AlphaTestOff>(G.evaluate(i), i);
}

/// The alpha-tested programs (`speed_tree_9_alpha_pbr`).
[shader("fragment")]
public D4GBuffer speedtree_tested_ps_main<G : ID4SpeedTreeGraph, A : IAlphaTest>(D4Interpolants i)
{
    return d4WriteSpeedTree<A>(G.evaluate(i), i);
}

/// The two-sided ones (`_DoubleSided`): their back faces turned.
[shader("fragment")]
public D4GBuffer speedtree_faced_ps_main<G : ID4SpeedTreeGraph, A : IAlphaTest, F : IFacing>(D4Interpolants i)
{
    return d4WriteSpeedTreeFaced<A, F>(G.evaluate(i), i);
}
