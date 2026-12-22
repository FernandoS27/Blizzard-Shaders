// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The object motion blur: layer 23's surfaces write their motion on the screen
// to a target (roots/vfx/screen_vector_ps.slang); `PostFX Motion Blur Dilate`
// spreads it past their edges at half size, across and then down, and `PostFX
// Object Motion Blur` smears the scene along it.

#include "prelude.slangh"

namespace diablo4::motion_blur
{
/// The dilate's taps, in steps of its axis, and the weights by their distance;
/// `kTapSum` brings the seven to one.
static const float kTapStride = 5.0;
static const float kTapWeights[4] = { 0.21611, 0.19071, 0.13107, 0.07016 };
static const float kTapSum = 1.00001;

/// The farthest a pixel smears each way, in screens (as far down a 16:9 one as
/// across it), and the least worth it.
static const float2 kMaxSmear = 1.6 * float2(1.0, 9.0 / 16.0);
static const float kMinSmear = 0.00025;
/// The smear's taps each way.
static const int kTaps = 11;
static const float kTapSpacing = 1.0 / 11.0;
} // namespace diablo4::motion_blur

/// Engine slot 1 is the motion.
[shader("fragment")]
public float4 motion_blur_dilate_ps_main(Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    float2 axis = frame::dilateAxis();
    float2 motion = pass1.Sample(passSampler0, uv).xy * motion_blur::kTapWeights[0];
    [unroll]
    for (int tap = 3; tap > 0; --tap)
    {
        float2 step = axis * (motion_blur::kTapStride * tap);
        float2 pair = pass1.Sample(passSampler0, uv + step).xy + pass1.Sample(passSampler0, uv - step).xy;
        motion += pair * motion_blur::kTapWeights[tap];
    }
    return float4(motion * motion_blur::kTapSum, 1.0, 1.0);
}

/// Engine slot 1 is the scene, 6 the dilated motion.
[shader("fragment")]
public float4 object_motion_blur_ps_main(Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    float3 sum = pass1.Sample(passSampler1, uv).rgb;
    float weight = 1.0;

    float2 motion = pass6.Sample(passSampler0, uv).xy * frame::shutter();
    motion = clamp(motion, -motion_blur::kMaxSmear, motion_blur::kMaxSmear);
    if (length(motion) > motion_blur::kMinSmear)
    {
        [loop]
        for (int tap = 0; tap < motion_blur::kTaps; ++tap)
        {
            float t = tap * motion_blur::kTapSpacing;
            float fade = 1.0 - t * t;
            float3 behind = pass1.SampleLevel(passSampler1, uv - motion * t, 0.0).rgb;
            float3 ahead = pass1.SampleLevel(passSampler1, uv + motion * t, 0.0).rgb;
            sum += (ahead + behind) * fade;
            weight += 2.0 * fade;
        }
    }
    return float4(sum * (1.0 / weight), 1.0);
}
