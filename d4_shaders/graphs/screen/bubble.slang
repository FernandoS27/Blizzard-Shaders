// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The later passes of Mephisto's bubbles and veins (fork C; pass 0 is
// graphs/vfx/actor_mephisto_bubble.slang): pass 1 smears the scene behind them (layer 23), and
// pass 2 bends it by the bubble's own two noises (layer 4). Root:
// roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// The bubble smears only what lies within this many metres behind it.
static const float kBubbleBlurReach = 5.0;
/// The power of the bubble's rim, which the game raises it to all the same.
static const float kBubbleRimPower = 1.0;
} // namespace diablo4::vfx

/// Where the bubble's distortion pass leaves its UV sets, two to an interpolant from TEXCOORD
/// kFirst: past uv1 on the forms a texture animates.
struct BubblePushLayout<let kFirst : int>
{
    [ForceInline] static float2 distortion1(Interpolants i) { return vfxPackedPair(i, kFirst, 0); }
    [ForceInline] static float2 noise1(Interpolants i) { return vfxPackedPair(i, kFirst, 1); }
    [ForceInline] static float2 noise2(Interpolants i) { return vfxPackedPair(i, kFirst, 2); }
};

/// Pass 1: each pixel smears the scene its own way, Motion Blur Intensity long: a hash of each
/// of its world coordinates, taken as a direction in the surface's tangent space. It fades out
/// as the scene falls behind the bubble.
public struct BubbleBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 world = worldPosition(i);
        float3 direction = tangentToView(float3(hash(world.x), hash(world.y), hash(world.z)), i);
        float reach = mat(MotionBlurIntensity) * (1.0 - forward::softFade(vfx::gapBehind(i), vfx::kBubbleBlurReach));
        return float4(-(direction.x * reach), direction.y * reach, 0.0, 1.0);
    }
};

/// Pass 2: the skinned uber's two alpha noises, each moved by its UV distortion and blended by
/// Noise Uber Blend Mode, push the scene along the screen's diagonal, one way where they are
/// bright and the other where they are dark; the push covers the bubble's face, not its rim.
public struct BubblePush<let kFirst : int> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = actor::vfxValues();
        float2 bend = toSigned(sampleMap(vfx::distortionMap1, BubblePushLayout<kFirst>.distortion1(i)).xy);
        float2 offset = VfxActorSkinned.distortion(values, bend);
        float2 uv2 = VfxDistortionMapped.move(BubblePushLayout<kFirst>.noise2(i), offset, mat(UVDistortionNoise2Strength));
        float2 uv1 = VfxDistortionMapped.move(BubblePushLayout<kFirst>.noise1(i), offset, mat(UVDistortionNoise1Strength));
        float noise2 = sampleMap(vfx::noiseMap2, uv2).x;
        float noise1 = sampleMap(vfx::noiseMap1, uv1).x;

        float3 P = i.viewPosition();
        float push = vfx::distortionStrength(values) * toSigned(VfxNoiseTwo.shape(noise1, noise2));
        float facing = dot(normalize(normalize(-P)), normalize(i.viewNormal()));
        return float4(vfx::pushAtDepth(float3(push, push, push), P.z, i.fade()),
                      1.0 - powExp2(1.0 - facing, vfx::kBubbleRimPower));
    }
};
