// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The force sim: a map of pushes the world's movers leave, projected over the
// world (appearance::forceSimProjection), read by SpeedTree's glow and the props' motions.

#include "prelude.slangh"

namespace diablo4
{
/// The force sim fades out over its map's outer tenth: past 0.9, by 1 / (1 - 0.9) as
/// the game's compiler rounded it.
public static const float kForceSimEdge = 0.9;
public static const float kForceSimEdgeScale = asfloat(0x411FFFFEu);

/// How much of the force sim's push shows at @p uv on its map: 1 inside, fading
/// to 0 over the outer tenth on each axis.
[ForceInline] public float forceSimFade(float2 uv)
{
    float2 edge = saturate((abs(toSigned(uv)) - kForceSimEdge) * kForceSimEdgeScale);
    return (1.0 - edge.y) * (1.0 - edge.x);
}
}
