// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_hollowSwipe`: the hollow monster with the noise vertex animation
// (graphs/actor/monster/hollow_noise.slang), its interpolants from TEXCOORD10 on one register
// down, swiped in from the bottom of its bounds over time; the albedo's alpha unused.

#include "prelude.slangh"
__include "graphs/actor/monster/hollow_noise";

/// The swipe: the bounds' height against the clock (or the dissolve, as the material
/// animates it), broken by a noise wrapped about the bounds and smoothed.
float hollowSwipeIn(float4 obj)
{
    float noise = sampleMap(actor::dissolveNoiseMap, actor::boundsCylinderUv(obj)).x;
    float clock = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(CharacterDissolve) * 2.0 : appearance::age() * mat(Speed);
    float x = (clock - actor::boundsAt(obj, 2)) + mat(SwipeNoiseContribution) * toSigned(noise);
    float lo = mad(mat(SwipeSmoothness), -0.5, 0.5);
    float s = saturate((x - lo) / (mad(mat(SwipeSmoothness), 0.5, 0.5) - lo));
    return smoothCurve(s);
}

/// The swipe's registers, one down from the noise vertex animation's.
public struct HollowSwipeUvs : IHollowMonsterUvs
{
    public static float vertexMask(Interpolants i) { return i.texcoord10().z; }
    public static float2 layerUv(Interpolants i) { return i.texcoord15().xy; }
    public static float2 baseUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord14().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord16().xy; }
    public static float2 metalUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord11().zw; }
}

/// The swipe: the alpha is the swipe's, not the albedo map's.
public struct HollowSwipe : IHollowMonsterPolicy
{
    public typealias Uvs = HollowSwipeUvs;
    public static float alpha(float albedoAlpha, actor::Pixel px) { return hollowSwipeIn(px.objectPos); }
}

public typealias HollowMonsterSwipe = HollowMonsterBody<HollowSwipe>;
