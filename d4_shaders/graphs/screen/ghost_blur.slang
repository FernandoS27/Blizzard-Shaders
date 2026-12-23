// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ghosts' motion blur (pass 2 on layer 23; the later blur passes, fork B): the scene behind
// them smeared as they move, or whether they move or not. Their colour is their earlier passes'
// (graphs/actor/monster/ghost.slang, graphs/vfx/actor_spectral.slang, actor_spirit_realm.slang).
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where the ghosts' blur passes leave what they read.
struct GhostBlurLayout
{
    /// The albedo's UV set, and the mesh's own normal, in `monster_ghost2`.
    [ForceInline] static float2 monsterUv(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] static float2 meshNormal(Interpolants i) { return i.texcoord9().xy; }
    /// The albedo's UV set in the spectral cat.
    [ForceInline] static float2 spectralUv(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::ghost
{
/// The monster's blur shows where its depth steps from one pixel to the next by more than this
/// share of it, whole a fifth above: a smoothstep from 0.00125 to 0.0015, as the game's compiler
/// folded it.
static const float kStepScale = asfloat(0x4579FFFDu);
static const float kStepOffset = asfloat(0xC09FFFFEu);
/// The mount's smear, by Ghost Spike.
static const float kSpikeSmear = 0.25;

/// How steeply the surface runs from the eye at this pixel, 0..1: 0 over all but the folds and
/// the silhouette.
float steepness(Interpolants i)
{
    float depth = -i.viewPosition().z;
    float jump = abs(ddyCoarse(depth) + ddxCoarse(depth));
    return saturate(smoothCurve(saturate((kStepScale / depth) * jump + kStepOffset)));
}

/// The ghosts' rim, twice over so it is whole from half way to the silhouette (Fresnel Double
/// Sided folds the far face's).
float blurRim(Interpolants i) { return saturate(powExp2(vfxRopeFacing(i), 1.0) * 2.0); }
} // namespace diablo4::ghost

/// `monster_ghost2`: the monster's streak, and a scatter of Ghost Radial Blur Intensity in a
/// direction of the vertex normal's own; both by the albedo's alpha, on the steep of the surface.
public struct GhostMonsterBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float shown = sampleMap(albedo, GhostBlurLayout.monsterUv(i)).w;
        float2 seed = GhostBlurLayout.meshNormal(i);
        float2 scatter = float2(hash(seed.x), hash(seed.y)) + kFloatEpsilon;
        float2 radial = ((shown * scatter) * mat(GhostRadialBlurIntensity)) * rsqrt(dot(scatter, scatter));
        float3 streak = vfx::ghostStreak(i, shown);
        return float4(streak.xy + radial, streak.z, ghost::steepness(i));
    }
};

/// The spiritborn's ruler and `sprint_cat_spectral`: the cat's streak, over all but its rim.
public struct GhostSpectralBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float shown = sampleMap(albedo, GhostBlurLayout.spectralUv(i)).w;
        return float4(vfx::ghostStreak(i, shown), 1.0 - ghost::blurRim(i));
    }
};

/// `X1_SpiritRealm`: the scene smeared toward the actor's origin, metres of the view for the
/// screen's UV, and out along the normal, on the rim; half as much over the tainted ones.
public struct GhostSpiritRealmBlur<let kTainted : bool> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4x4 view = scene::view();
        float3x4 world = draw::world();
        float3 origin = float3(world[0].w, world[1].w, world[2].w);
        float3 eye = float3(view[0].w, view[1].w, view[2].w);
        float3 inward = ((i.viewNormal() - i.viewPosition()) + eye) + mul((float3x3)view, origin);
        float rim = ghost::blurRim(i);
        return float4(inward, kTainted ? rim * 0.5 : rim);
    }
};

/// `mount_ghost_armor`: the scene smeared down and to the right by Ghost Spike, all over it.
public struct GhostMountBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float smear = (mat(GhostMotionBlurIntensity) * ghost::kSpikeSmear) * mat(GhostSpike);
        return float4(smear, smear, 0.0, 1.0);
    }
};
