// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_apparitions`' depth pre-pass: the monster kept where a swipe of its world
// height leaves the albedo's alpha, dithered.

#include "prelude.slangh"

/// How far above the ground the swipe reaches, per unit of Alpha Swipe Falloff Max.
static const float kApparitionSwipeReach = 2.5;

struct ApparitionDepthUvs
{
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
};

/// On the pre-pass' root, the trees' (roots/speedtree/speedtree_prepass_ps.slang).
public struct MonsterApparitionDepth : speedtree::IDepthGraph
{
    public static float alpha(Interpolants i)
    {
        float height = vertex::applyRow(scene::inverseViewRow(2), i.viewPosition());
        float cover = sampleMap(albedo, ApparitionDepthUvs.albedo(i)).a;
        float low = mat(AlphaSwipeFalloffMin);
        float t = saturate((height - low) / (mat(AlphaSwipeFalloffMax) * kApparitionSwipeReach - low));
        float swiped = ((t * t) * cover) * (3.0 - t * 2.0);  // formula
        return swiped >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
    }
};
