// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Root `speedtree_prepass` (pixel): SpeedTree 8's depth pre-pass, pass 1 of
// `speed_tree_8_alpha_pbr`. It keeps the leaves' covered pixels so their depth
// is written; pass 0 then draws only where that depth is. Its one target takes
// the alpha, which the pass's write mask drops.

implementing d4_shaders;

public interface ID4SpeedTreeDepthGraph
{
    /// The leaf's alpha, after its own discards.
    static float alpha(D4Interpolants i);
}

[shader("fragment")]
public float4 speedtree_prepass_ps_main<G : ID4SpeedTreeDepthGraph>(D4Interpolants i) : SV_Target
{
    float alpha = G.alpha(i);
    AlphaTestGreater.apply(alpha);
    return float4(0.0, 0.0, 0.0, alpha);
}
