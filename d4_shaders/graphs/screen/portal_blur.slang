// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The portals' motion blur (pass 1 on layer 23; the later blur passes, fork A): the uber portal's,
// the hell and town portals', the cinematics' topper's and the treasure goblin's. Their colour is
// pass 0's (graphs/vfx/actor_portal.slang, actor_parallax_portal.slang). Root:
// roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where a portal's blur leaves its map's UV (the mesh's second set).
struct PortalBlurLayout
{
    [ForceInline] static float2 motion(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::portalBlur
{
/// The smear along the direction @p map holds in the surface's tangent space. Its lanes are taken
/// as they are, 0..1, so it always leans toward the tangent, the bitangent and the normal.
float4 smear(Interpolants i, Texture2D<float4> map)
{
    float3 direction = tangentToView(sampleMap(map, PortalBlurLayout.motion(i)).xyz, i);
    return float4(vfx::smearAlong(direction), 0.0, 1.0);
}
} // namespace diablo4::portalBlur

/// `vfx_actor_uber_portal` and its `_noDOF` form; the hell and the town portals' program is the
/// same, their own map bound in the first height map's place.
public struct PortalBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i) { return portalBlur::smear(i, vfx::portalMotionMap2); }
};

/// `IGC_BLB_vfx_actor_unique_hellPortal_topper`: the portals' smear, cut where a mask laid over
/// the whole screen is half or under.
public struct PortalTopperBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 smear = portalBlur::smear(i, vfx::portalMotionMap1);
        float2 uv = scene::targetFromPixel(i.position().xy);
        portableClip(sampleMap(vfx::topperScreenMask, uv).x > 0.5 ? 1.0 : -1.0);
        return smear;
    }
};

/// `vfx_actor_unique_treasureGoblin_portal` and its `_noZBuffer` form: no motion, laid whole, so
/// what blurs behind the portal does not smear over it.
public struct PortalStill : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i) { return float4(0.0, 0.0, 0.0, 1.0); }
};
