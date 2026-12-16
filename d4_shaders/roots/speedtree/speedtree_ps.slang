// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `speedtree` (pixel): the SpeedTree G-buffer programs
// (`speed_tree_8_*_pbr`, `speed_tree_9_*_pbr`). Their template writes the
// basic targets with no metal, no emission and no alpha test, and packs a
// translucency into the four targets' w.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::speedtree
{
/// A SpeedTree surface: the basic one, its normal already in view space, and
/// the translucency (rgb, scaled) where it is on.
public struct Surface
{
    public diablo4::Surface surface;
    public float3 translucency;
    public bool translucent;
};

public interface IGraph
{
    static Surface evaluate(Interpolants i);
}

/// The translucency's w channels: x and z in 4 bits over flags (12 and 4 of
/// 255), y whole; all gamma-encoded. RT1.w marks a translucent pixel.
D4GBuffer writeSpeedTree<A : IAlphaTest>(Surface tree, Interpolants i)
{
    return writeSpeedTreeFaced<A, FacingNone>(tree, i);
}

D4GBuffer writeSpeedTreeFaced<A : IAlphaTest, F : IFacing>(Surface tree, Interpolants i)
{
    D4GBuffer o = gbuffer::writeGBufferPacked<A, F>(tree.surface, tree.surface.normal, gbuffer::encodeMetal(tree.surface.metal), i);
    if (tree.translucent)
        gbuffer::packTranslucency(o, tree.translucency, gbuffer::kTranslucentRt0Bits);
    o.rt1.w = float(tree.translucent) * gbuffer::kShadingIdStep;
    return o;
}
} // namespace diablo4::speedtree

[shader("fragment")]
public D4GBuffer speedtree_ps_main<G : speedtree::IGraph>(Interpolants i)
{
    return speedtree::writeSpeedTree<AlphaTestOff>(G.evaluate(i), i);
}

/// The alpha-tested programs (`speed_tree_9_alpha_pbr`).
[shader("fragment")]
public D4GBuffer speedtree_tested_ps_main<G : speedtree::IGraph, A : IAlphaTest>(Interpolants i)
{
    return speedtree::writeSpeedTree<A>(G.evaluate(i), i);
}

/// The two-sided ones (`_DoubleSided`): their back faces turned.
[shader("fragment")]
public D4GBuffer speedtree_faced_ps_main<G : speedtree::IGraph, A : IAlphaTest, F : IFacing>(Interpolants i)
{
    return speedtree::writeSpeedTreeFaced<A, F>(G.evaluate(i), i);
}
