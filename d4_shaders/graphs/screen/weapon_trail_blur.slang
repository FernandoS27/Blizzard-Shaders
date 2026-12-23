// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The weapon trails' motion blur (`vfx_actor_weaponTrail*`, pass 1 on layer 23; the later blur
// passes, fork A): the scene smeared along the sweep, where the trail's shape and its swipe show.
// Their colour is pass 0's, graphs/vfx/weapon_trail.slang. Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where a trail's blur leaves its two UV sets, one pair to each (D4_VFX_PAIR_<name>).
struct WeaponTrailBlurLayout
{
    [ForceInline] static float2 shape(Interpolants i) { return vfxPackedPair(i, 7, D4_VFX_PAIR_shape); }
    /// The swipe's, scrolled by Swipe Scroll-Shape V Offset (0 in the trails that lack it).
    [ForceInline] static float2 swipe(Interpolants i)
    {
        float2 uv = vfxPackedPair(i, 7, D4_VFX_PAIR_alpha2);
        return float2(uv.x, mat(SwipeScrollShapeVOffset) + uv.y);
    }
};

/// The map that swipes along a trail's blur.
public interface IWeaponTrailBlurSwipe
{
    static float swipe(float2 uv);
}

/// The colour pass's second alpha.
public struct WeaponTrailSwipeAlpha2 : IWeaponTrailBlurSwipe
{
    public static float swipe(float2 uv) { return sampleMapWith(vfx::alpha2Map, vfxNoiseSampler, uv).x; }
};

/// `vfx_actor_weaponTrail_blur`: a map of the blur's own.
public struct WeaponTrailSwipeOwn : IWeaponTrailBlurSwipe
{
    public static float swipe(float2 uv) { return sampleMapWith(vfx::trailBlurSwipeMap, vfxNoiseSampler, uv).x; }
};

/// The scene smeared along the trail's V (its bitangent), where the shape and the swipe show: by
/// the draw's fade where the vertex passes it (kFaded), and not held to 1 in the
/// `_colorGradient_med` form (kClamped off).
public struct WeaponTrailBlur<S : IWeaponTrailBlurSwipe, let kFaded : bool, let kClamped : bool> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float swipe = S.swipe(WeaponTrailBlurLayout.swipe(i));
        float shape = sampleMap(vfx::shapeMap, WeaponTrailBlurLayout.shape(i)).x;
        float shown = (kFaded ? swipe * i.fade() : swipe) * shape;
        return float4(vfx::smearAlong(i.tangentFrame()[1]), 0.0, kClamped ? saturate(shown) : shown);
    }
};
